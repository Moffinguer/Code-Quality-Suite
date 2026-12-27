#!/usr/bin/env python3
"""Slow checks: coverage of the changed lines, known vulnerabilities and SpotBugs.

scripts/slow-checks.sh calls this module: `plan <rules>` on the host to know what the project
asks for, and `run <check>` inside the suite image. Every check ends in one status: ok,
warning, error, not checked (it could not look) or nothing to check. Only error fails.

Environment of `run`: QS_ROOT (repository), QS_RULES (rules file), QS_SLOW_DIFF (diff of the
changed lines), QS_SLOW_REV and QS_GIT_DIR (read the lock files of that commit instead of the
work tree), QS_SLOW_HOST_ROOT (path of the repository on the host), QS_SLOW_DB (folder of a
downloaded osv database), QS_CI_FORMAT=github (annotations).
"""

import io
import json
import os
import re
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

import policy as P  # noqa: N812 - same alias as rules.py

TOOLS = {"coverage": "diff-cover", "dependencies": "osv-scanner", "java_bugs": "spotbugs"}
OK, WARNING, ERROR = "ok", "warning", "error"
NOT_CHECKED, NOTHING = "not checked", "nothing to check"
MIN_COVERAGE = 80
NO_PACKAGES = 128  # osv-scanner: the files name no package
RETRY = "retry the installation with QS_RETRY_FAILED=1"
FOREIGN_DIRS = {".git", "node_modules", "vendor", ".venv", "venv"}
BUILD_DIRS = {"target", "build", "__pycache__"}
# where the usual test runners write their report, at the top or in a module up to two folders down
COVERAGE_REPORTS = (
    "coverage.xml",
    "cobertura.xml",
    "cobertura-coverage.xml",
    "coverage/coverage.xml",
    "coverage/cobertura-coverage.xml",
    "target/site/cobertura/coverage.xml",
    "target/site/jacoco/jacoco.xml",
    "target/site/jacoco-aggregate/jacoco.xml",
    "build/reports/jacoco/test/jacocoTestReport.xml",
    "lcov.info",
    "coverage/lcov.info",
    "clover.xml",
    "coverage/clover.xml",
    "target/site/clover/clover.xml",
)
LOCKFILES = frozenset(
    (
        "Cargo.lock",
        "Gemfile.lock",
        "Pipfile.lock",
        "bun.lock",
        "buildscript-gradle.lockfile",
        "composer.lock",
        "conan.lock",
        "go.mod",
        "gradle.lockfile",
        "mix.lock",
        "package-lock.json",
        "packages.lock.json",
        "pdm.lock",
        "pnpm-lock.yaml",
        "poetry.lock",
        "pom.xml",
        "pubspec.lock",
        "pylock.toml",
        "renv.lock",
        "uv.lock",
        "yarn.lock",
    )
)
REQUIREMENTS_RX = re.compile(r"^[\w.-]*requirements[\w.-]*\.txt$")


def plan(data):
    """What the project asks for, as lines for the shell script.

    Args:
        data: the parsed rules file (dict), possibly empty.

    Returns:
        list[str]: `check <name> <tool>` per enabled check, plus for dependencies `db <folder>`
        when they use a downloaded database, or `network` when they may ask osv.dev.

    Raises:
        ValueError: the slow_checks section or data_class is not valid.
    """
    errors = [e for e in P.validate(data) if e.startswith(("slow_checks", "data_class"))]
    if errors:
        raise ValueError("; ".join(errors))
    cfg = P.get(data, "slow_checks")
    lines = [f"check {name} {TOOLS[name]}" for name in P.SLOW_CHECKS if name in cfg["run"]]
    if "dependencies" in cfg["run"]:
        if cfg["osv_database"]:
            lines.append(f"db {cfg['osv_database']}")
        elif not regulated(data):
            lines.append("network")
    return lines


def regulated(data):
    """Whether nothing about the project may be sent out.

    Args:
        data: the parsed rules file.

    Returns:
        bool: True when data_class is regulated.
    """
    return P.get(data, "data_class") == "regulated"


def load_rules(path):
    """Read a rules file.

    Args:
        path: the file; a missing one means no settings.

    Returns:
        dict: the parsed file.

    Raises:
        OSError, ValueError: unreadable file or not a JSON object.
    """
    if not os.path.isfile(path):
        return {}
    with open(path, encoding="utf-8-sig") as fh:
        data = json.load(fh)
    if not isinstance(data, dict):
        raise ValueError(f"{path}: not a JSON object")
    return data


def walk(root, skip):
    """List the files under a folder.

    Args:
        root: the folder.
        skip: names of the directories not entered.

    Returns:
        list[str]: sorted paths relative to root, with '/'.
    """
    found = []
    for folder, dirs, files in os.walk(root):
        dirs[:] = [d for d in dirs if d not in skip]
        rel = os.path.relpath(folder, root).replace(os.sep, "/")
        prefix = "" if rel == "." else rel + "/"
        found += [prefix + name for name in files]
    return sorted(found)


def run_tool(cmd, env=None):
    """Run one tool and capture its output.

    Args:
        cmd: the command and its arguments.
        env: extra environment variables.

    Returns:
        tuple: (status, stdout, stderr); status is None when the tool is not installed.
    """
    try:
        done = subprocess.run(
            cmd,
            capture_output=True,
            text=True,
            errors="replace",
            env={**os.environ, **(env or {})},
            check=False,
        )
    except FileNotFoundError:
        return None, "", f"{cmd[0]} is not installed; {RETRY}"
    return done.returncode, done.stdout, done.stderr


def why_failed(status, stderr):
    """One line saying why a tool gave no result.

    Args:
        status: exit status, or None when it is not installed.
        stderr: its error output.

    Returns:
        str: the last non-empty error line, or the exit status.
    """
    lines = [line.strip() for line in stderr.splitlines() if line.strip()]
    return lines[-1][:300] if lines else f"exit status {status}"


def find_reports(root, named):
    """Find the coverage reports to read.

    Args:
        root: the repository.
        named: the report of slow_checks.coverage_report, or ''.

    Returns:
        list[str]: paths relative to root; XML reports win over lcov ones, which diff-cover
        cannot mix.
    """
    if named:
        found = [named] if os.path.isfile(os.path.join(root, named)) else []
    else:
        found = [
            rel
            for rel in walk(root, FOREIGN_DIRS)
            if any(
                rel == name or (rel.endswith("/" + name) and rel[: -len(name)].count("/") <= 2)
                for name in COVERAGE_REPORTS
            )
        ]
    return [rel for rel in found if rel.endswith(".xml")] or found


def localise(text, root, host_root):
    """Turn the host paths of a report into the paths of this run.

    Args:
        text: the report.
        root: the repository here.
        host_root: the repository where the tests ran, or ''.

    Returns:
        str: the report with `host_root` replaced, whichever way its slashes point.
    """
    if not host_root:
        return text
    base = host_root.replace("\\", "/").rstrip("/")
    for form in (base, base.replace("/", "\\")):
        text = text.replace(form, root)
    return text


def source_roots(root, reports):
    """Source folders of JaCoCo reports, which name files by package only.

    Args:
        root: the repository.
        reports: report paths relative to root.

    Returns:
        list[str]: the existing src/main folders of the modules that wrote a report.
    """
    roots = []
    for rel in reports:
        module = re.split(r"(?:^|/)(?:target|build)/", rel)[0]
        for lang in ("java", "kotlin"):
            path = "/".join(filter(None, (module, "src/main", lang)))
            if os.path.isdir(os.path.join(root, path)) and path not in roots:
                roots.append(path)
    return roots


def measure(root, reports, diff):
    """Run diff-cover over copies of the reports.

    Args:
        root: the repository.
        reports: report paths relative to root.
        diff: the diff file.

    Returns:
        tuple: (parsed JSON report or None, why it is missing).
    """
    with tempfile.TemporaryDirectory() as tmp:
        copies = []
        for i, rel in enumerate(reports):
            with open(os.path.join(root, rel), encoding="utf-8", errors="replace") as fh:
                text = localise(fh.read(), root, os.environ.get("QS_SLOW_HOST_ROOT", ""))
            # why: diff-cover tells the format by the file name, so each copy keeps it
            copy = os.path.join(tmp, str(i), os.path.basename(rel))
            os.makedirs(os.path.dirname(copy))
            with open(copy, "w", encoding="utf-8") as fh:
                fh.write(text)
            copies.append(copy)
        out = os.path.join(tmp, "coverage.json")
        cmd = ["diff-cover", *copies, "--diff-file", diff, "--format", f"json:{out}", "-q"]
        roots = source_roots(root, reports)
        if roots:
            cmd += ["--src-roots", *roots]
        # why: diff-cover insists on a repository, and a worktree's .git does not work here
        gitdir = os.path.join(tmp, "git")
        run_tool(["git", "init", "-q", "--bare", gitdir])
        status, _, err = run_tool(cmd, {"GIT_DIR": gitdir, "GIT_WORK_TREE": root})
        if status != 0 or not os.path.isfile(out):
            return None, why_failed(status, err)
        with open(out, encoding="utf-8") as fh:
            return json.load(fh), ""


def judge_coverage(data, names):
    """Turn the diff-cover report into a result.

    Args:
        data: the parsed report.
        names: the coverage reports read, for the message.

    Returns:
        tuple: (status, message, details).
    """
    total = data["total_num_lines"]
    if not total:
        return NOTHING, f"{names} measures none of the changed lines", []
    percent = data["total_percent_covered"]
    message = f"{percent} % of the {total} changed lines are covered ({names})"
    if percent >= MIN_COVERAGE:
        return OK, message, []
    details = [
        f"{path}: not covered: {', '.join(map(str, stats['violation_lines']))}"
        for path, stats in sorted(data["src_stats"].items())
        if stats["violation_lines"]
    ]
    return WARNING, f"{message}, under {MIN_COVERAGE} %", details


def coverage(root, cfg):
    """Coverage of the changed lines, from the report the tests of the project wrote.

    Args:
        root: the repository.
        cfg: the slow_checks settings.

    Returns:
        tuple: (status, message, details).
    """
    diff = os.environ.get("QS_SLOW_DIFF", "")
    if not diff or not os.path.isfile(diff):
        return NOT_CHECKED, "no base commit to compare with", []
    if os.path.getsize(diff) == 0:
        return NOTHING, "no changed lines", []
    reports = find_reports(root, cfg["coverage_report"])
    if not reports:
        where = cfg["coverage_report"] or "the usual places (set slow_checks.coverage_report)"
        return NOT_CHECKED, f"no coverage report in {where}; run the tests first", []
    data, why = measure(root, reports, diff)
    if data is None:
        return NOT_CHECKED, why, []
    return judge_coverage(data, ", ".join(reports))


def is_lockfile(rel):
    """Whether a path is a lock file or manifest that osv-scanner reads.

    Args:
        rel: path with '/'.

    Returns:
        bool: True when it is one.
    """
    parts = rel.split("/")
    if FOREIGN_DIRS.union(BUILD_DIRS).intersection(parts[:-1]):
        return False
    if parts[-1] == "verification-metadata.xml":
        return parts[-2:-1] == ["gradle"]
    return parts[-1] in LOCKFILES or bool(REQUIREMENTS_RX.match(parts[-1]))


def export_lockfiles(root, dest):
    """Lock files to scan: those of the work tree, or of QS_SLOW_REV written under `dest`.

    Args:
        root: the repository.
        dest: an empty folder for the files of a commit.

    Returns:
        tuple: (folder that holds them, their paths relative to it).

    Raises:
        OSError: git cannot read the commit.
    """
    rev, gitdir = os.environ.get("QS_SLOW_REV", ""), os.environ.get("QS_GIT_DIR", "")
    if not rev:
        return root, [rel for rel in walk(root, FOREIGN_DIRS | BUILD_DIRS) if is_lockfile(rel)]
    git = ["git", f"--git-dir={gitdir}"]
    status, out, err = run_tool([*git, "ls-tree", "-r", "-z", "--name-only", rev])
    if status != 0:
        raise OSError(why_failed(status, err))
    names = [rel for rel in out.split("\0") if rel and is_lockfile(rel)]
    for rel in names:
        done = subprocess.run([*git, "show", f"{rev}:{rel}"], capture_output=True, check=True)
        path = os.path.join(dest, rel)
        os.makedirs(os.path.dirname(path), exist_ok=True)
        with open(path, "wb") as fh:
            fh.write(done.stdout)
    return dest, names


def fixed_versions(package, vulns):
    """Versions of a package that fix one vulnerability.

    Args:
        package: package name.
        vulns: the osv records of the vulnerability.

    Returns:
        list[str]: the versions, empty when none is published.
    """
    want = re.sub(r"[-_.]+", "-", package).lower()
    found = {
        event["fixed"]
        for vuln in vulns
        for affected in vuln.get("affected", [])
        if re.sub(r"[-_.]+", "-", affected.get("package", {}).get("name", "")).lower() == want
        for span in affected.get("ranges", [])
        if span.get("type") != "GIT"
        for event in span.get("events", [])
        if "fixed" in event
    }
    return sorted(found)


def vulnerabilities(report, base, ignore):
    """Read the findings of an osv-scanner JSON report.

    Args:
        report: the parsed report.
        base: folder the lock files were read from.
        ignore: vulnerability id or alias -> reason.

    Returns:
        tuple: (finding lines, ignored lines).
    """
    found, ignored = [], []
    for result in report.get("results") or []:
        source = os.path.relpath(result["source"]["path"], base).replace(os.sep, "/")
        for entry in result.get("packages", []):
            name, version = entry["package"]["name"], entry["package"].get("version", "?")
            for group in entry.get("groups", []):
                ids = [*group.get("ids", []), *group.get("aliases", [])]
                line = f"{source}: {name} {version}: {group['ids'][0]}"
                reason = next((ignore[i] for i in ids if i in ignore), None)
                if reason:
                    ignored.append(f"{line} ignored: {reason}")
                    continue
                records = [v for v in entry.get("vulnerabilities", []) if v["id"] in group["ids"]]
                fixed = fixed_versions(name, records)
                cve = next((i for i in ids if i.startswith("CVE-")), "")
                line += f" ({cve})" if cve else ""
                found.append(
                    line + (f"; fixed in {', '.join(fixed)}" if fixed else "; no fix published")
                )
    return found, ignored


def scan(base, names, database, ignore):
    """Run osv-scanner over lock files and judge its report.

    Args:
        base: folder that holds them.
        names: their paths relative to it.
        database: folder of a downloaded database, or '' to ask osv.dev.
        ignore: vulnerability id or alias -> reason.

    Returns:
        tuple: (status, message, details).
    """
    # why --no-resolve: resolving a manifest asks other services than osv.dev
    cmd = ["osv-scanner", "scan", "source", "--no-resolve", "--no-call-analysis=go"]
    cmd += ["--no-call-analysis=rust", "--verbosity", "error", "--format", "json"]
    env = {}
    if database:
        cmd.append("--offline")
        env["OSV_SCANNER_LOCAL_DB_CACHE_DIRECTORY"] = database
    for rel in names:
        # why: other names of a requirements file need the parser said
        parser = "requirements.txt:" if REQUIREMENTS_RX.match(rel.rsplit("/", 1)[-1]) else ""
        cmd += ["--lockfile", parser + os.path.join(base, rel)]
    status, out, err = run_tool(cmd, env)
    if status == NO_PACKAGES:
        return NOTHING, f"no package in {', '.join(names)}", []
    if status not in {0, 1}:
        return NOT_CHECKED, why_failed(status, err), []
    try:
        found, ignored = vulnerabilities(json.loads(out), base, ignore)
    except (ValueError, KeyError) as problem:
        return NOT_CHECKED, f"unreadable osv-scanner report: {problem}", []
    # why: a database that failed to load leaves an error beside the findings of the others
    partial = why_failed(status, err) if "Error " in err else ""
    details = found + ignored
    if found:
        more = f"; incomplete: {partial}" if partial else ""
        return ERROR, f"{len(found)} known vulnerability(ies){more}", details
    if partial:
        return NOT_CHECKED, partial, details
    return OK, f"no known vulnerability in {len(names)} file(s)", details


def dependencies(root, cfg):
    """Known vulnerabilities of the locked dependencies.

    Args:
        root: the repository.
        cfg: the slow_checks settings, with `regulated` for a regulated project.

    Returns:
        tuple: (status, message, details).
    """
    if cfg.get("regulated") and not cfg["osv_database"]:
        return NOT_CHECKED, "regulated data is not sent out; set slow_checks.osv_database", []
    database = os.environ.get("QS_SLOW_DB", "")
    if cfg["osv_database"] and not database:
        return NOT_CHECKED, f"no database folder at {cfg['osv_database']}", []
    with tempfile.TemporaryDirectory() as tmp:
        try:
            base, names = export_lockfiles(root, tmp)
        except (OSError, subprocess.CalledProcessError) as problem:
            return NOT_CHECKED, f"the lock files could not be read: {problem}", []
        if not names:
            return NOTHING, "no lock file or manifest", []
        return scan(base, names, database, cfg["ignore"])


def compiled_classes(root):
    """Class files of the project, without those of its tests.

    Args:
        root: the repository.

    Returns:
        list[str]: paths relative to root.
    """
    tests = re.compile(r"(^|/)(test-classes|classes/(java|kotlin)/test|out/test)/")
    return [
        rel for rel in walk(root, FOREIGN_DIRS) if rel.endswith(".class") and not tests.search(rel)
    ]


def spotbugs_findings(xml_text, sources):
    """Read the findings of a SpotBugs XML report.

    Args:
        xml_text: the report.
        sources: source files of the project, to name each finding by its repository path.

    Returns:
        list[str]: `path:line: TYPE: message`, sorted, without repeats.
    """
    found = set()
    for bug in ET.fromstring(xml_text).iter("BugInstance"):
        line = bug.find("SourceLine[@primary='true']")
        if line is None:
            line = bug.find("SourceLine")
        if line is None:
            line = bug.find(".//SourceLine")
        path, number = "?", "0"
        if line is not None:
            path, number = line.get("sourcepath", "?"), line.get("start", "0")
        path = next((s for s in sources if s == path or s.endswith("/" + path)), path)
        message = bug.findtext("LongMessage") or bug.findtext("ShortMessage") or ""
        found.add(f"{path}:{number}: {bug.get('type')}: {message}")
    return sorted(found)


def java_bugs(root, cfg):
    """SpotBugs over the classes the project already compiled.

    Args:
        root: the repository.
        cfg: the slow_checks settings (none of them applies).

    Returns:
        tuple: (status, message, details).
    """
    del cfg
    classes = compiled_classes(root)
    sources = [r for r in walk(root, FOREIGN_DIRS | BUILD_DIRS) if r.endswith(".java")]
    if not classes:
        if not sources:
            return NOTHING, "no Java source or class", []
        return NOT_CHECKED, "no compiled class; build the project first", []
    with tempfile.TemporaryDirectory() as tmp:
        listing, out = os.path.join(tmp, "classes.lst"), os.path.join(tmp, "spotbugs.xml")
        with open(listing, "w", encoding="utf-8") as fh:
            fh.write("\n".join(os.path.join(root, rel) for rel in classes) + "\n")
        cmd = ["spotbugs", "-textui", "-xml:withMessages", "-output", out]
        status, _, err = run_tool([*cmd, "-analyzeFromFile", listing])
        if status != 0 or not os.path.isfile(out) or not os.path.getsize(out):
            return NOT_CHECKED, why_failed(status, err), []
        with open(out, encoding="utf-8") as fh:
            found = spotbugs_findings(fh.read(), sources)
    if found:
        return ERROR, f"{len(found)} finding(s) in {len(classes)} class(es)", found
    return OK, f"no finding in {len(classes)} class(es)", []


CHECKS = {"coverage": coverage, "dependencies": dependencies, "java_bugs": java_bugs}


def report(name, status, message, details):
    """Print the result of one check.

    Args:
        name: the check.
        status: one of the five statuses.
        message: one line.
        details: further lines.

    Returns:
        int: 1 for an error, else 0.
    """
    mark = ""
    if os.environ.get("QS_CI_FORMAT") == "github":
        mark = {ERROR: "::error::", WARNING: "::warning::", NOT_CHECKED: "::warning::"}
        mark = mark.get(status, "")
    print(f"{mark}[qs:slow:{name}] {status.upper()}: {message}")
    for line in details:
        print(f"    {line}")
    return 1 if status == ERROR else 0


def main(argv):
    """Command line: `plan <rules>` or `run <check>`.

    Args:
        argv: the arguments after the program name.

    Returns:
        int: 0, 1 for a check with errors, 2 for bad settings or arguments.
    """
    try:
        if len(argv) == 2 and argv[0] == "plan":
            for line in plan(load_rules(argv[1])):
                print(line)
            return 0
        if len(argv) == 2 and argv[0] == "run" and argv[1] in CHECKS:
            root = os.environ.get("QS_ROOT", "/workspace")
            rules = os.environ.get("QS_RULES") or os.path.join(root, P.RULES_NAME)
            data = load_rules(rules)
            cfg = {**P.get(data, "slow_checks"), "regulated": regulated(data)}
            return report(argv[1], *CHECKS[argv[1]](root, cfg))
    except (OSError, ValueError) as err:
        print(f"[qs:slow] ERROR: {err}", file=sys.stderr)
        return 2
    print("usage: slow_checks.py plan <rules> | run <check>", file=sys.stderr)
    return 2


if __name__ == "__main__":
    # why: the console of a Windows host cannot print every package or file name
    if isinstance(sys.stdout, io.TextIOWrapper):
        sys.stdout.reconfigure(errors="replace")
    sys.exit(main(sys.argv[1:]))

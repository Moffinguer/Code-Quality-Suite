"""Scan the files of a run for secrets with a single Gitleaks process.

Usage: secret_scan.py [gitleaks options] -- FILE...

The files are copied, with their repository paths, to a temporary tree that Gitleaks scans
once. The working directory is the repository root. Every line about a finding or a failure
starts with the repository path; secrets are never printed.

Exit: 0 no secrets, 1 secrets found or a file that could not be scanned.
"""

import json
import os
import shutil
import signal
import subprocess
import sys
import tempfile

# why: shorter than the engine's limit, so that this process kills Gitleaks and removes the tree
# instead of being killed and leaving both behind
TIMEOUT = 270
PATH_OPTIONS = (
    "-c",
    "--config",
    "-b",
    "--baseline-path",
    "-i",
    "--gitleaks-ignore-path",
)
CONFIG_ENV = ("GITLEAKS_CONFIG", "GITLEAKS_CONFIG_TOML")


class ScanError(Exception):
    """Gitleaks did not finish the scan."""


def absolute_options(options, root):
    """Make the relative paths of Gitleaks options independent of the working directory.

    Args:
        options: the Gitleaks options, as `--name value` or `--name=value`.
        root: the folder the relative paths start from.

    Returns:
        tuple: (options with absolute paths, set of the option names given).
    """
    out, names, is_path = [], set(), False
    for option in options:
        name, equals, value = option.partition("=")
        if is_path:
            out.append(os.path.join(root, option))
            is_path = False
        elif name.startswith("-"):
            names.add(name)
            known = name in PATH_OPTIONS
            out.append(f"{name}={os.path.join(root, value)}" if known and equals else option)
            is_path = known and not equals
        else:
            out.append(option)
    return out, names


def stage(files, root, tree, follow):
    """Copy the files to scan into a tree that keeps their repository paths.

    Args:
        files: repository-relative paths.
        root: the repository root.
        tree: the folder to fill.
        follow: copy the target of a symbolic link instead of leaving the link out.

    Returns:
        dict: path -> reason, for the files that could not be copied.
    """
    failed = {}
    for rel in files:
        source = os.path.join(root, rel)
        # why: Gitleaks does not read links unless asked to; the target is scanned as a file
        if os.path.islink(source) and not follow:
            continue
        target = os.path.normpath(os.path.join(tree, rel))
        if not target.startswith(tree + os.sep):
            failed[rel] = "it is outside the repository"
            continue
        try:
            os.makedirs(os.path.dirname(target), exist_ok=True)
            shutil.copyfile(source, target)
        except OSError as e:
            failed[rel] = e.strerror or type(e).__name__
    return failed


def scan_environment(tree, names):
    """Environment of Gitleaks.

    Args:
        tree: the folder to scan.
        names: the option names given.

    Returns:
        dict: the process environment, with absolute config paths.
    """
    env = dict(os.environ)
    if env.get("GITLEAKS_CONFIG"):
        env["GITLEAKS_CONFIG"] = os.path.abspath(env["GITLEAKS_CONFIG"])
    chosen = names & {"-c", "--config"} or any(env.get(k) for k in CONFIG_ENV)
    # why: Gitleaks takes the config found at the top of the scanned folder; a run that happens
    # to include .gitleaks.toml must not change the rules used for every other file
    if not chosen and os.path.exists(os.path.join(tree, ".gitleaks.toml")):
        env["GITLEAKS_CONFIG_TOML"] = "[extend]\nuseDefault = true\n"
    return env


def scan(options, root, tree, report):
    """Run Gitleaks once over the tree.

    Args:
        options: the Gitleaks options of the run.
        root: the repository root, where relative paths and .gitleaksignore are looked up.
        tree: the folder to scan.
        report: the file for the JSON report.

    Returns:
        list: the findings of the report.

    Raises:
        ScanError: Gitleaks could not start, timed out, failed or wrote no readable report.
    """
    options, names = absolute_options(options, root)
    if not names & {"-i", "--gitleaks-ignore-path"}:
        options += ["--gitleaks-ignore-path", root]
    cmd = ["gitleaks", "dir", *options, "--report-format", "json", "--report-path", report, "."]
    try:
        done = subprocess.run(
            cmd,
            cwd=tree,
            env=scan_environment(tree, names),
            capture_output=True,
            text=True,
            errors="replace",
            timeout=TIMEOUT,
            stdin=subprocess.DEVNULL,
            check=False,
        )
    except subprocess.TimeoutExpired as e:
        raise ScanError(f"timeout after {TIMEOUT}s") from e
    except OSError as e:
        raise ScanError(f"gitleaks did not start: {e.strerror}") from e
    sys.stdout.write(done.stdout + done.stderr)
    try:
        with open(report, encoding="utf-8") as fh:
            findings = json.load(fh)
        found = [(f["File"], f["StartLine"], f["RuleID"]) for f in findings]
    except (OSError, ValueError, KeyError, TypeError) as e:
        raise ScanError(f"exit {done.returncode}, no readable report") from e
    if done.returncode != 0 and not found:
        raise ScanError(f"exit {done.returncode}")
    return found


def main(argv):
    """Scan the files named after `--` with the Gitleaks options before it.

    Args:
        argv: the command line without the program name.

    Returns:
        int: 0 no secrets, 1 secrets found or a file that could not be scanned.
    """
    cut = argv.index("--")
    options, files = argv[:cut], argv[cut + 1 :]
    root = os.getcwd()
    try:
        with tempfile.TemporaryDirectory(prefix="qs-secrets-") as work:
            tree = os.path.join(os.path.realpath(work), "tree")
            os.mkdir(tree)
            names = absolute_options(options, root)[1]
            failed = stage(files, root, tree, "--follow-symlinks" in names)
            for rel, reason in failed.items():
                print(f"{rel}: not scanned for secrets, it could not be copied: {reason}")
            found = scan(options, root, tree, os.path.join(work, "report.json"))
    # why: any failure must name every file, or the engine would blame only the files whose
    # names happen to appear in the output
    except Exception as e:
        reason = str(e) if isinstance(e, ScanError) else repr(e)
        for rel in files:
            print(f"{rel}: not scanned for secrets: {reason}")
        return 1
    for path, line, rule in sorted(found):
        print(f"{path}:{line}: secret found by rule {rule}")
    return 1 if found or failed else 0


if __name__ == "__main__":
    sys.stdout.reconfigure(encoding="utf-8", errors="replace")  # type: ignore[union-attr]
    # why: an interrupted run still removes the copies
    signal.signal(signal.SIGTERM, lambda *_: sys.exit(1))
    sys.exit(main(sys.argv[1:]))

#!/usr/bin/env python3
"""check-versions - compare every pinned tool version with its latest stable release.

  python3 tools/check-versions.py [--only npm,pip,github] [--json] [--verify-assets]

Sources: npm registry (dist-tags.latest), PyPI JSON (info.version), RubyGems, NuGet and GitHub
tags through `git ls-remote` (no API token, no rate limit), for github/url/jar/phar installs
hosted on GitHub and for what the install scripts download. Pre-releases (alpha, beta, rc, dev,
nightly, preview) are ignored. --verify-assets checks that the pinned release assets still
download (HTTP 200).

Status of each item: ok, update, held, floating (no exact version), distro (apt) or
"not checked" (the note says why).

Maintenance tool for the suite maintainer: it needs network; the hooks never run it.
"""

import argparse
import concurrent.futures as cf
import json
import os
import re
import shlex
import subprocess
import sys
import urllib.parse
import urllib.request

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
PRE = re.compile(r"(alpha|beta|rc|dev|nightly|preview|pre|snapshot|canary|next|insiders)", re.I)
PEP440_PRE = re.compile(r"\d(a|b|c|rc)\d*$|\.dev")
GH_URL = re.compile(r"https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/")
TAG = re.compile(r"^(.*?)(\d+(?:\.\d+)*)((?:-\d+)*)(-g[0-9a-f]+)?(.*)$")
EXACT = re.compile(r"v?\d+(\.\d+)*([.+-][0-9A-Za-z]+)*")
COMMIT = re.compile(r"[0-9a-f]{40}")
SEGMENT = r"([^;&|\n]*)"
FETCHES = re.compile(
    r"\b(curl|wget|git clone|cpanm|Install-Module|Pkg\.add|"
    r"(gem|pip3?|npm|cargo|go|composer|dotnet tool) (install|require|add))\b"
)


def http_json(url):
    """Fetch a URL and parse its body as JSON.

    Args:
        url: absolute HTTP(S) URL to request.
    Returns:
        The decoded JSON value.
    Raises:
        urllib.error.URLError: when the request fails or times out.
        ValueError: when the body is not valid JSON.
    """
    req = urllib.request.Request(
        url, headers={"Accept": "application/json", "User-Agent": "qs-check-versions"}
    )
    with urllib.request.urlopen(req, timeout=20) as r:
        return json.load(r)


def vkey(v):
    """Sort key that orders version strings by their numeric and alphabetic parts.

    Args:
        v: version string such as "1.10.2".
    Returns:
        A list of ints and strings, comparable with other keys.
    """
    return [int(x) if x.isdigit() else x for x in re.findall(r"\d+|[A-Za-z]+", v)]


def latest_npm(name):
    """Return the latest npm dist-tag version of a package.

    Args:
        name: npm package name, scoped names allowed.
    Returns:
        The version string of the "latest" dist-tag.
    Raises:
        urllib.error.URLError: when the registry is unreachable.
        KeyError: when the registry answer has no "version" field.
    """
    return http_json(
        "https://registry.npmjs.org/" + urllib.parse.quote(name, safe="@") + "/latest"
    )["version"]


def latest_pypi(name):
    """Return the highest stable PyPI release of a package.

    Args:
        name: PyPI project name.
    Returns:
        The newest release that is not a pre-release and not yanked, or the
        current info version when no such release exists.
    Raises:
        urllib.error.URLError: when PyPI is unreachable.
        KeyError: when the answer has no "info" or "version" field.
    """
    data = http_json(f"https://pypi.org/pypi/{name}/json")
    vers = [
        v
        for v, files in data.get("releases", {}).items()
        if files
        and not PRE.search(v)
        and not PEP440_PRE.search(v)
        and not any(f.get("yanked") for f in files)
    ]
    return max(vers, key=vkey) if vers else data["info"]["version"]


def latest_gem(name):
    """Return the latest stable version of a Ruby gem.

    Args:
        name: gem name.
    Returns:
        The version string RubyGems reports as latest.
    Raises:
        urllib.error.URLError: when the registry is unreachable.
        KeyError: when the answer has no "version" field.
    """
    return http_json(f"https://rubygems.org/api/v1/versions/{name}/latest.json")["version"]


def latest_nuget(name):
    """Return the highest stable version of a NuGet package.

    Args:
        name: package id, any case.
    Returns:
        The newest version without a pre-release suffix, or None when there is none.
    Raises:
        urllib.error.URLError: when the registry is unreachable.
        KeyError: when the answer has no "versions" field.
    """
    url = f"https://api.nuget.org/v3-flatcontainer/{name.lower()}/index.json"
    vers = [v for v in http_json(url)["versions"] if "-" not in v]
    return max(vers, key=vkey) if vers else None


_TAGS: dict[str, list[str]] = {}


def gh_tags(repo):
    """Return the tag names of a GitHub repository, cached per repository.

    Args:
        repo: "owner/name" of the GitHub repository.
    Returns:
        The tag names (without the refs/tags/ prefix); empty when the repository has none.
    Raises:
        subprocess.TimeoutExpired: when git ls-remote takes more than 60 seconds.
        OSError: when git cannot be started or cannot read the repository.
    """
    if repo not in _TAGS:
        done = subprocess.run(
            ["git", "ls-remote", "--tags", "--refs", f"https://github.com/{repo}"],
            capture_output=True,
            text=True,
            check=False,
            timeout=60,
        )
        if done.returncode:
            raise OSError(f"git ls-remote failed for {repo}")
        _TAGS[repo] = [
            line.split("refs/tags/", 1)[1]
            for line in done.stdout.splitlines()
            if "refs/tags/" in line
        ]
    return _TAGS[repo]


def _is_year(number):
    """Tell whether a dotted number starts with a year or a build counter.

    Args:
        number: digits and dots, such as "2026.08.04".
    Returns:
        True when the first part is 1000 or more.
    """
    return int(number.split(".")[0]) >= 1000


def latest_tag(repo, current):
    """Return the highest stable tag that follows the scheme of the pinned one.

    A scheme is prefix, dotted number, "-N" groups, optional "-g<commit>" and suffix
    ("v1.2.3", "dev-2026-08", "v0.0-4296-g0f262651"). An "-otpNN" suffix is a build
    variant: the plain release counts as well.

    Args:
        repo: "owner/name" of the GitHub repository.
        current: pinned tag, URL encoding allowed.
    Returns:
        The newest tag, the pinned one on a tie, or None when no tag follows the scheme.
    Raises:
        subprocess.TimeoutExpired, OSError: see gh_tags().
    """
    tag = urllib.parse.unquote(current)
    m = TAG.match(tag)
    if not m:
        return None
    prefix, num, rev, commit, suffix = m.groups()
    rx = re.compile(
        "^"
        + re.escape(prefix)
        + r"(\d+(?:\.\d+)*)((?:-\d+){"
        + str(rev.count("-"))
        + "})"
        + ("-g[0-9a-f]+" if commit else "")
        + (r"(?:-otp\d+)?" if re.fullmatch(r"-otp\d+", suffix) else re.escape(suffix))
        + "$"
    )
    found = []
    for t in gh_tags(repo):
        mm = rx.match(t)
        # why: a year is another scheme than a version ('v2017.11' is not newer than v1.2026.8)
        if mm and _is_year(mm.group(1)) == _is_year(num) and not PRE.search(t[len(prefix) :]):
            key = [int(x) for x in re.findall(r"\d+", mm.group(1) + mm.group(2))]
            found.append((key, t == tag, t))
    return max(found)[2] if found else None


def _same_major(repo, cur):
    """Node: stay on the pinned LTS line (v24.x), only report newer patch/minor releases."""
    major = cur.split(".")[0]
    vers = [t for t in gh_tags(repo) if re.fullmatch(re.escape(major) + r"\.\d+\.\d+", t)]
    return max(vers, key=vkey) if vers else None


def head_ok(url):
    """Check that an asset URL answers HTTP 200 to a HEAD request.

    Args:
        url: absolute URL of the asset.
    Returns:
        True for HTTP 200, False for any other status or error.
    """
    req = urllib.request.Request(url, method="HEAD", headers={"User-Agent": "qs-check-versions"})
    try:
        with urllib.request.urlopen(req, timeout=30) as r:
            return r.status == 200
    except Exception:
        return False


def _package_args(args):
    """Split the arguments of a package install command into package names and version.

    Args:
        args: text after "gem install" or "dotnet tool install".
    Returns:
        (names, version); version is "floating" when the command gives none.
    Raises:
        ValueError: on unbalanced quotes.
    """
    words = iter(shlex.split(args))
    names, version = [], "floating"
    for word in words:
        flag, eq, value = word.partition("=")
        if flag in ("-v", "--version"):
            version = (value if eq else next(words, "floating")).lstrip("= ")
        elif flag in ("-i", "--install-dir", "--tool-path", "--bindir", "-n"):
            if not eq:
                next(words, None)
        elif not word.startswith("-"):
            names.append(word)
    return names, version


def script_items(tid, script):
    """List what an install script downloads, in the shape of items().

    Args:
        tid: tool or runtime id that owns the script.
        script: shell or PowerShell text of the install entry.
    Returns:
        (tool, channel, name, current, []) tuples. current is "-" when there is no release
        source and "floating" without a version; empty when the script fetches nothing.
    Raises:
        ValueError: on unbalanced quotes in a package install command.
    """
    found = []
    for channel, command in (("gem", "gem install"), ("nuget", "dotnet tool install")):
        for m in re.finditer(rf"\b{command}\b{SEGMENT}", script):
            names, version = _package_args(m.group(1))
            found += [(channel, name, version) for name in names]
    for module, version in re.findall(r"\bgo install\s+(?:-\S+\s+)*(\S+?)@([^\s;&|]+)", script):
        repo = re.match(r"github\.com/([^/]+/[^/]+)", module)
        tag = "floating" if version == "latest" else version
        found.append(("go", repo.group(1), tag) if repo else ("go", module, "-"))
    commit = re.search(rf"\b(?:checkout|fetch)\b[^;&|\n]*\b({COMMIT.pattern})\b", script)
    for m in re.finditer(rf"\bgit clone\b{SEGMENT}", script):
        args = m.group(1)
        repo = re.search(r"https://github\.com/([\w.-]+/[\w.-]+?)(?:\.git)?(?=[\s\"']|$)", args)
        branch = re.search(r"(?:--branch|\s-b)[\s=]+([^\s\"']+)", args)
        version = commit.group(1) if commit else branch.group(1) if branch else "floating"
        found.append(("script", repo.group(1), version) if repo else ("script", args.strip(), "-"))
    found += [("script", repo, tag) for repo, tag in GH_URL.findall(script)]
    latest = r"https://github\.com/([\w.-]+/[\w.-]+)/releases/latest/"
    found += [("script", repo, "floating") for repo in re.findall(latest, script)]
    for name in re.findall(r"Pkg\.add\(\"([^\"]+)\"\)", script):
        found.append(("julia", name, "floating"))
    for args in re.findall(rf"\bInstall-Module\b{SEGMENT}", script):
        pinned = re.search(r"-RequiredVersion\s+['\"]?([\d.]+)", args)
        found.append(("psgallery", args.split()[0], pinned.group(1) if pinned else "floating"))
    if not found and FETCHES.search(script):
        found.append(("script", f"{tid}: unrecognised download", "-"))
    return [(tid, channel, name, version, []) for channel, name, version in found]


# why: one branch per install channel; splitting them would only move the branches around
def items(reg):  # noqa: C901, PLR0912
    """List every install of the registry.

    Args:
        reg: parsed registry.json.
    Returns:
        (tool, channel, name, current, asset_urls) tuples.
    Raises:
        KeyError: when an install entry lacks a required field.
        ValueError: see script_items().
    """
    out = []
    for tid, t in sorted(reg["tools"].items()):
        installs = t.get("install") or []
        for ins in installs:
            if "script" in ins:
                out.extend(script_items(tid, ins["script"]))
            elif "apt" in ins:
                # why: an apt package next to another install is only a helper of it
                if all("apt" in other for other in installs):
                    out.append((tid, "apt", " ".join(ins["apt"]), "ubuntu", []))
            elif "npm" in ins:
                for spec in ins["npm"]:
                    name, _, ver = spec.rpartition("@")
                    out.append((tid, "npm", name, ver, []))
            elif "pip" in ins:
                name, _, ver = ins["pip"]["pkg"].partition("==")
                out.append((tid, "pip", re.sub(r"\[.*\]", "", name), ver, []))
            elif "github" in ins:
                g = ins["github"]
                ver = g["tag"][1:] if g["tag"].startswith("v") else g["tag"]
                arch = g.get("arch") or {"amd64": "x86_64"}
                assets = [
                    f"https://github.com/{g['repo']}/releases/download/{g['tag']}/"
                    + g["asset"].format(tag=g["tag"], ver=ver, arch=a)
                    for a in arch.values()
                ]
                out.append((tid, "github", g["repo"], g["tag"], assets))
            else:
                for kind in ("url", "jar", "phar"):
                    if kind in ins:
                        u = ins[kind]["url"]
                        m = GH_URL.match(u)
                        arch = ins[kind].get("arch") or {}
                        urls = [u.format(arch=a) for a in arch.values()] if "{arch}" in u else [u]
                        hm = re.match(r"https://get\.helm\.sh/helm-(v[\d.]+)-", u)
                        if m:
                            out.append((tid, kind, m.group(1), m.group(2), urls))
                        elif hm:
                            out.append((tid, kind, "helm/helm", hm.group(1), urls))
                        else:
                            out.append((tid, kind, u, "-", urls))
    for rid, rt in sorted(reg["runtimes"].items()):
        m = re.search(r"(\d+\.\d+\.\d+)", rt.get("name", ""))
        if rid in RUNTIME_TAGS and m:
            repo, fmt = RUNTIME_TAGS[rid]
            out.append((f"runtime:{rid}", "runtime", repo, fmt.format(m.group(1)), []))
        for ins in rt.get("install") or []:
            if "github" in ins:
                g = ins["github"]
                out.append((f"runtime:{rid}", "github", g["repo"], g["tag"], []))
            elif "script" in ins and re.search(r"/latest|latest-v|mode=json", ins["script"]):
                out.append((f"runtime:{rid}", "script", rid, "floating", []))
            elif "script" in ins and rid not in RUNTIME_TAGS:
                out.extend(script_items(f"runtime:{rid}", ins["script"]))
            if "apt" in ins:
                out.append((f"runtime:{rid}", "apt", " ".join(ins["apt"]), "ubuntu", []))
    return out


# runtime id -> (GitHub repo whose tags carry the releases, tag format of the pinned version)
RUNTIME_TAGS = {
    "node": ("nodejs/node", "v{}"),
    "go": ("golang/go", "go{}"),
    "rust": ("rust-lang/rust", "{}"),
    "dart": ("dart-lang/sdk", "{}"),
    "julia": ("JuliaLang/julia", "v{}"),
}


# newer releases deliberately not taken (status "held"); revisit when the reason goes away
HELD = {
    (
        "npm",
        "typescript",
    ): "typescript-eslint 8.x supports typescript <6.1 (7.x is the native port)",
    ("npm", "graphql"): "graphql-schema-linter and @graphql-eslint require graphql ^16",
    ("github", "open-policy-agent/regal"): "the v2.x tags publish no release binaries",
}


def _unchecked_reason(current):
    """Tell why a pinned value cannot be compared with any release.

    Args:
        current: pinned value from items().
    Returns:
        The reason, or "" when a lookup is possible.
    """
    if current == "-":
        return "no release source known for this download"
    if COMMIT.fullmatch(current):
        return "pinned to a commit, not to a release"
    if "$" in current:
        return "the script builds the version"
    return ""


def _lookup(channel, name, current):
    """Ask the source of one pinned install for its latest stable release.

    Args:
        channel, name, current: fields of an items() tuple.
    Returns:
        (latest, note); latest is None when nothing could be compared, and note then says why.
    Lookup errors are not raised: they are reported in note.
    """
    reason = _unchecked_reason(current)
    if reason:
        return None, reason
    packages = {"npm": latest_npm, "pip": latest_pypi, "gem": latest_gem, "nuget": latest_nuget}
    tagged = ("github", "url", "jar", "phar", "runtime", "go", "script")
    try:
        if channel in packages:
            return packages[channel](name), ""
        if channel == "runtime" and name == "nodejs/node":
            return _same_major(name, current), ""
        if channel in tagged and current != "floating":
            latest = latest_tag(name, current)
            return latest, "" if latest else "no release tag follows the scheme of the pinned one"
    except Exception as e:  # why: one unreachable source must not hide the rest
        return None, f"lookup failed: {e.__class__.__name__}"
    return None, ""


def check(item, verify):
    """Compare one pinned install with its latest stable release.

    Args:
        item: (tool, channel, name, current, asset_urls) tuple from items().
        verify: when True, also check that the pinned and newer assets download.
    Returns:
        A dict with the keys tool, channel, name, current, latest, status and note.
    Errors from the source lookups are not raised: they are reported in note.
    """
    tid, ch, name, cur, assets = item
    latest, note = _lookup(ch, name, cur)
    if verify and assets:
        bad = [a for a in assets if not head_ok(a)]
        if bad:
            note = (
                (note + "; " if note else "")
                + "asset missing: "
                + ", ".join(os.path.basename(b) for b in bad)
            )
        if latest and latest not in (cur, urllib.parse.unquote(cur)):
            # why: a newer tag is useless if it ships no binaries
            # (some projects tag before releasing)
            enc = urllib.parse.quote(latest, safe="") if "%2F" in cur else latest
            nv, ov = re.sub(r"^\D*", "", latest), re.sub(r"^\D*", "", urllib.parse.unquote(cur))
            # why: one pass, so that 1.13.1 is not replaced again inside the new 1.13.13
            both = re.compile(f"{re.escape(cur)}|{re.escape(ov)}")
            cand = [both.sub(lambda m: enc if m[0] == cur else nv, a) for a in assets]
            missing = [c for c in cand if not head_ok(c)]
            note = (note + "; " if note else "") + (
                "new assets OK"
                if not missing
                else "new assets missing: " + os.path.basename(missing[0])
            )
    cur_cmp = urllib.parse.unquote(cur)
    floating = cur == "floating" or (ch in ("gem", "nuget") and not EXACT.fullmatch(cur))
    if floating:
        note = note or "no exact version in the registry"
    status = (
        "floating"
        if floating
        else "distro"
        if cur == "ubuntu"
        else "not checked"
        if not latest
        else "ok"
        if latest in (cur, cur_cmp)
        else "update"
    )
    if status == "update" and (ch, name) in HELD:
        status, note = "held", HELD[(ch, name)]
    return {
        "tool": tid,
        "channel": ch,
        "name": name,
        "current": cur_cmp,
        "latest": latest or "",
        "status": status,
        "note": note,
    }


def main(argv):
    """Command line entry point: print the status of every pinned tool.

    Args:
        argv: command line arguments, without the program name.
    Returns:
        0 after printing the table, or the JSON list with --json.
    Raises:
        SystemExit: on invalid arguments (argparse).
        OSError: when registry/registry.json cannot be read.
    """
    ap = argparse.ArgumentParser()
    ap.add_argument("--only", default="")
    ap.add_argument("--json", action="store_true")
    ap.add_argument("--verify-assets", action="store_true")
    a = ap.parse_args(argv)
    with open(os.path.join(ROOT, "registry", "registry.json"), encoding="utf-8") as fh:
        reg = json.load(fh)
    todo = [i for i in items(reg) if not a.only or i[1] in a.only.split(",")]
    seen, uniq = set(), []
    for i in todo:
        k = (i[1], i[2], i[3])
        if k not in seen:
            seen.add(k)
            uniq.append(i)
    with cf.ThreadPoolExecutor(8) as ex:
        res = list(ex.map(lambda i: check(i, a.verify_assets), uniq))
    if a.json:
        json.dump(res, sys.stdout, indent=1)
        return 0
    w = max(len(r["tool"]) for r in res)
    for r in sorted(res, key=lambda r: (r["status"] != "update", r["tool"])):
        print(
            f"{r['status']:<11} {r['tool']:<{w}} {r['channel']:<6} {r['name']:<40} "
            f"{r['current']:<22} "
            f"{r['latest']:<22} {r['note']}"
        )
    n = sum(r["status"] == "update" for r in res)
    skipped = sum(r["status"] == "not checked" for r in res)
    print(f"\n{len(res)} pinned items, {n} with a newer stable release, {skipped} not checked")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

#!/usr/bin/env python3
"""pin-checksums - print or refresh the sha256 of every direct download of the catalog.

  python3 tools/pin-checksums.py [--write] [TOOL...]   TOOL: tool or runtime id (default: all)

A value comes from the publisher when there is one (the GitHub release asset digest, or a
.sha256sum / .sha256 file next to the download); otherwise it is computed from two separate
downloads that must agree. Downloads are only hashed, never stored or run.
--write replaces in registry/src each pinned value that changed; a download without a pinned
value is only printed, to be added to its entry. GitHub API answers (60 requests an hour) are
cached in the temporary folder.

Maintenance tool for the suite maintainer: it needs network; the hooks never run it.
"""

import argparse
import glob
import hashlib
import json
import os
import re
import sys
import tempfile
import urllib.error
import urllib.parse
import urllib.request

import gen

AGENT = {"User-Agent": "qs-pin-checksums"}
CACHE = os.path.join(tempfile.gettempdir(), "qs-pin-checksums")
RELEASE = re.compile(r"https://github\.com/([^/]+/[^/]+)/releases/download/([^/]+)/([^/?]+)$")


def fetch(url):
    """Open a URL with a generic client name.

    Args:
        url: absolute HTTPS URL.
    Returns:
        The response object, to be used as a context manager.
    Raises:
        urllib.error.URLError: when the request fails or times out.
    """
    return urllib.request.urlopen(urllib.request.Request(url, headers=AGENT), timeout=300)


def release_digests(repo, tag):
    """Return the digests GitHub publishes for the assets of a release.

    Args:
        repo: "owner/name".
        tag: release tag, URL encoded as in the download URL.
    Returns:
        dict: asset name -> sha256 hex digest, without the assets that have none.
    Raises:
        urllib.error.URLError: when the API refuses the request (for example, the hourly limit).
    """
    cached = os.path.join(CACHE, f"{repo}@{tag}".replace("/", "_") + ".json")
    if not os.path.isfile(cached):
        with fetch(f"https://api.github.com/repos/{repo}/releases/tags/{tag}") as r:
            data = r.read()
        os.makedirs(CACHE, exist_ok=True)
        with open(cached, "wb") as fh:
            fh.write(data)
    with open(cached, encoding="utf-8") as fh:
        assets = json.load(fh)["assets"]
    return {
        a["name"]: a["digest"].removeprefix("sha256:")
        for a in assets
        if (a.get("digest") or "").startswith("sha256:")
    }


def published(url):
    """Return the checksum the publisher gives for a download.

    Args:
        url: download URL.
    Returns:
        str: the sha256 hex digest, or None when the publisher gives none.
    Raises:
        urllib.error.URLError: when the GitHub API cannot be read.
    """
    release = RELEASE.match(url)
    if release:
        repo, tag, asset = release.groups()
        return release_digests(repo, tag).get(urllib.parse.unquote(asset))
    for suffix in (".sha256sum", ".sha256"):
        try:
            with fetch(url + suffix) as r:
                words = r.read(1024).decode("ascii", "replace").split()
        except urllib.error.HTTPError:
            continue
        if words and gen.SHA256.fullmatch(words[0]):
            return words[0]
    return None


def hashed(url):
    """Download a file and hash it without keeping it.

    Args:
        url: download URL.
    Returns:
        str: the sha256 hex digest of the content.
    Raises:
        urllib.error.URLError: when the download fails.
    """
    digest = hashlib.sha256()
    with fetch(url) as r:
        while block := r.read(1 << 20):
            digest.update(block)
    return digest.hexdigest()


def checksum(url):
    """Find the value to pin for a download.

    Args:
        url: download URL.
    Returns:
        A pair (digest, origin) where origin is "publisher" or "computed".
    Raises:
        RuntimeError: when two downloads of the same URL differ.
        urllib.error.URLError: when the network fails.
    """
    value = published(url)
    if value:
        return value, "publisher"
    first, second = hashed(url), hashed(url)
    if first != second:
        raise RuntimeError(f"two downloads differ: {url}")
    return first, "computed"


def collect(names):
    """Group the catalog downloads by URL.

    Args:
        names: tool or runtime ids to keep; empty keeps all.
    Returns:
        dict: URL -> {"owners": [ids], "pinned": the sha256 in the catalog or None}.
    Raises:
        SystemExit: when a name has no direct download.
    """
    found, seen = {}, set()
    for owner, _, files in gen.downloads(gen.core.TOOLS, gen.core.RUNTIMES):
        if names and owner not in names:
            continue
        seen.add(owner)
        for url, sha in files.values():
            found.setdefault(url, {"owners": [], "pinned": sha})["owners"].append(owner)
    if set(names) - seen:
        sys.exit("no direct download: " + ", ".join(sorted(set(names) - seen)))
    return found


def rewrite(changes):
    """Replace old pinned values with new ones in the catalog sources.

    Args:
        changes: dict of old digest -> new digest.
    Returns:
        list: the source files that were written.
    Raises:
        OSError: when a source cannot be read or written.
    """
    written = []
    for path in glob.glob(os.path.join(gen.ROOT, "registry", "src", "*.py")):
        with open(path, encoding="utf-8", newline="") as fh:
            old = fh.read()
        new = old
        for before, after in changes.items():
            new = new.replace(before, after)
        if new != old:
            with open(path, "w", encoding="utf-8", newline="") as fh:
                fh.write(new)
            written.append(os.path.relpath(path, gen.ROOT))
    return written


def main(argv):
    """Print the checksum of every selected download and optionally refresh the catalog.

    Args:
        argv: command line arguments, without the program name.
    Returns:
        0 when every pinned value matches (or was rewritten), 1 otherwise.
    Raises:
        SystemExit: on a bad argument.
    """
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument("tools", nargs="*", metavar="TOOL")
    ap.add_argument("--write", action="store_true", help="refresh the values that changed")
    args = ap.parse_args(argv)
    changes, pending = {}, 0
    for url, info in collect(args.tools).items():
        try:
            value, origin = checksum(url)
        except (OSError, RuntimeError) as e:
            print(f"ERROR  {url}: {e}")
            pending += 1
            continue
        state = "ok" if value == info["pinned"] else "CHANGED" if info["pinned"] else "MISSING"
        if state == "CHANGED" and args.write:
            changes[info["pinned"]] = value
        elif state != "ok":
            pending += 1
        print(f"{state:7} {value} {origin:9} {','.join(info['owners'])} {url}", flush=True)
    for path in rewrite(changes):
        print(f"written: {path} (now run python3 tools/gen.py)")
    return 1 if pending else 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

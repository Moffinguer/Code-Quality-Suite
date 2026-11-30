#!/usr/bin/env python3
"""Run a flow check and downgrade baselined findings to notices (FJ5).

Usage: flow-baseline.py [--baseline FILE] -- COMMAND [ARGS...]

The command output is passed through. When QS_FC_WEEKLY is not 1 nothing changes. In weekly
mode the baseline file (`.github/history-baseline.json`) is read:
`{"generated_from": "<sha>", "findings": [{"sha": "<40-hex>", "check": "<name>"}, ...]}`.
An `::error` line becomes `::notice` when it names a listed commit: the first 10 characters of
the entry sha must appear in the line as a whole word (findings print 10-char prefixes). The
`check` field narrows the match when the line's check is recognisable (the line contains one of
subject_max, files, conventional, coauthor as a word): then the entry check must be that one.
A line with no recognisable check matches on the sha alone. Any other finding stays an error.

Exit code: the command's own code, except that a failing command whose every error is baselined
exits 0. A missing baseline file means an empty baseline; an unreadable one exits 2.
"""

import json
import os
import re
import subprocess
import sys

DEFAULT_BASELINE = ".github/history-baseline.json"


KNOWN_CHECKS = ("subject_max", "files", "conventional", "coauthor")


def load_baseline(path):
    """Read the baseline entries.

    Args:
        path: baseline file path; a missing file is an empty baseline.

    Returns:
        list: (sha prefix of 10 characters, check name or empty) tuples. Raises ValueError or
        OSError when the file is malformed.
    """
    if not os.path.exists(path):
        return []
    with open(path, encoding="utf-8") as fh:
        data = json.load(fh)
    entries = data.get("findings") if isinstance(data, dict) else None
    if not isinstance(entries, list):
        raise ValueError('baseline must have a "findings" list')
    out = []
    for item in entries:
        sha = item.get("sha") if isinstance(item, dict) else None
        if not isinstance(sha, str) or len(sha) < 10:
            raise ValueError("every finding needs a sha of at least 10 characters")
        out.append((sha[:10], str(item.get("check") or "")))
    return out


def is_baselined(line, entries):
    """Tell whether an error line is covered by the baseline.

    Args:
        line: one output line of the check.
        entries: tuples from load_baseline.

    Returns:
        bool: True when a listed sha (and, if recognisable, check) matches.
    """
    named = [c for c in KNOWN_CHECKS if re.search(rf"\b{c}\b", line)]
    for sha, check in entries:
        if not re.search(rf"\b{re.escape(sha)}\b", line):
            continue
        if not named or not check or check in named:
            return True
    return False


def classify(lines, entries):
    """Downgrade baselined error lines to notices.

    Args:
        lines: output lines of the check.
        entries: tuples from load_baseline.

    Returns:
        tuple: (new lines, number of errors left).
    """
    out, errors = [], 0
    for line in lines:
        text = line
        if line.startswith("::error"):
            if is_baselined(line, entries):
                text = "::notice" + line[len("::error") :]
            else:
                errors += 1
        out.append(text)
    return out, errors


def main(argv):
    """Entry point.

    Args:
        argv: command line arguments without the program name.

    Returns:
        int: exit code as described in the module doc.
    """
    path = DEFAULT_BASELINE
    if argv[:1] == ["--baseline"] and len(argv) > 1:
        path, argv = argv[1], argv[2:]
    if argv[:1] != ["--"] or len(argv) < 2:
        print("usage: flow-baseline.py [--baseline FILE] -- COMMAND [ARGS...]", file=sys.stderr)
        return 2
    proc = subprocess.run(
        argv[1:], stdout=subprocess.PIPE, stderr=subprocess.STDOUT, text=True, check=False
    )
    lines = proc.stdout.splitlines()
    if os.environ.get("QS_FC_WEEKLY") != "1":
        print(proc.stdout, end="")
        return proc.returncode
    try:
        entries = load_baseline(path)
    except (OSError, ValueError) as exc:
        print(f"::error::unreadable baseline {path}: {exc}")
        return 2
    lines, errors = classify(lines, entries)
    print("\n".join(lines))
    if proc.returncode != 0 and errors == 0 and any(x.startswith("::notice") for x in lines):
        return 0
    return proc.returncode


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

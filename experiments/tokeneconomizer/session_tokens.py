#!/usr/bin/env python3
"""Tokens per Claude Code session, before and after a date. Prints only numbers and fixed words.

Usage: session_tokens.py RECORDS_DIR --installed-at ISO_TIME
"""

import argparse
import contextlib
import json
import statistics
import sys
from datetime import UTC, datetime
from pathlib import Path

MIN_SESSIONS = 10
FIELDS = ("input_tokens", "cache_creation_input_tokens", "cache_read_input_tokens", "output_tokens")
COLUMNS = ("input", "cache_write", "cache_read", "output", "total")
REQUIRED = ("input_tokens", "output_tokens")


def parse_time(text):
    """Return an aware datetime for an ISO 8601 text (UTC when it has no zone).

    Raises ValueError when the text is not a time.
    """
    moment = datetime.fromisoformat(text.replace("Z", "+00:00"))
    return moment if moment.tzinfo else moment.replace(tzinfo=UTC)


def read_entries(path):
    """Yield the JSON object of each line of a record file, or None for a line that is not one."""
    with open(path, encoding="utf-8", errors="replace") as handle:
        for line in handle:
            if not line.strip():
                continue
            try:
                entry = json.loads(line)
            except ValueError:
                entry = None
            yield entry if isinstance(entry, dict) else None


def usage_of(entry):
    """Return (message id or None, token counts) of an assistant entry.

    Returns None for an entry that calls no model. Raises ValueError when the usage
    of an assistant entry does not have the known shape.
    """
    if entry.get("type") != "assistant":
        return None
    message = entry.get("message")
    usage = message.get("usage") if isinstance(message, dict) else None
    if not isinstance(usage, dict) or any(type(usage.get(name)) is not int for name in REQUIRED):
        raise ValueError("unknown usage")
    counts = [usage.get(name) or 0 for name in FIELDS]
    if any(type(count) is not int for count in counts):
        raise ValueError("unknown usage")
    return message.get("id"), counts


def read_session(path):
    """Read one session and its subagents.

    Returns a dict with `start`, `end` (datetimes or None), `calls` {key: counts} and
    `unknown` (True when something in the records was not recognised). A message is written
    once per content block, so the last record of each message id wins. Raises OSError.
    """
    session = {"start": None, "end": None, "calls": {}, "unknown": False}
    moments = []
    readable = 0
    files = [path, *sorted((path.with_suffix("") / "subagents").glob("*.jsonl"))]
    for file_number, file in enumerate(files):
        for line_number, entry in enumerate(read_entries(file)):
            if entry is None:
                continue
            readable += 1
            with contextlib.suppress(KeyError, TypeError, AttributeError, ValueError):
                moments.append(parse_time(entry["timestamp"]))
            try:
                found = usage_of(entry)
            except ValueError:
                session["unknown"] = True
                continue
            if found:
                key = found[0] or (str(path), file_number, line_number)
                session["calls"][key] = found[1]
    if moments:
        session["start"], session["end"] = min(moments), max(moments)
    if (not readable and path.stat().st_size) or (session["calls"] and not moments):
        session["unknown"] = True
    return session


def collect(records_dir, installed_at):
    """Split the sessions of a records folder around the install time.

    Returns ({"before": [...], "after": [...]}, {reason: number of sessions left out}).
    Each session is the list of its token counts plus their total. A message copied into a
    later session (a resumed or branched conversation) counts only in the first one.
    Raises OSError.
    """
    sides = {"before": [], "after": []}
    left_out = {"unknown format": 0, "no model calls": 0, "across the install": 0}
    usable = []
    for path in sorted(records_dir.glob("*.jsonl")):
        session = read_session(path)
        if session["unknown"]:
            left_out["unknown format"] += 1
        elif not session["calls"]:
            left_out["no model calls"] += 1
        else:
            usable.append(session)
    seen = set()
    for session in sorted(usable, key=lambda item: (item["start"], item["end"])):
        fresh = [counts for key, counts in session["calls"].items() if key not in seen]
        seen.update(session["calls"])
        if not fresh:
            left_out["no model calls"] += 1
        elif session["end"] < installed_at:
            sides["before"].append(totals(fresh))
        elif session["start"] >= installed_at:
            sides["after"].append(totals(fresh))
        else:
            left_out["across the install"] += 1
    return sides, left_out


def totals(calls):
    """Return the sum of each token field of the calls, followed by the sum of all of them."""
    sums = [sum(column) for column in zip(*calls, strict=True)]
    return [*sums, sum(sums)]


def table(sides):
    """Return the lines with the tokens of every session."""
    lines = ["side session " + " ".join(COLUMNS)]
    for side, sessions in sides.items():
        for number, values in enumerate(sessions, start=1):
            lines.append(f"{side} {number} " + " ".join(str(value) for value in values))
    return lines


def summary(sides):
    """Return the lines with the mean and median of each side and the change in percent.

    Both sides need at least one session.
    """
    lines = []
    for label, measure in (("mean", statistics.mean), ("median", statistics.median)):
        results = {}
        for side, sessions in sides.items():
            results[side] = [round(measure(column)) for column in zip(*sessions, strict=True)]
            lines.append(f"{label} {side} " + " ".join(str(value) for value in results[side]))
        changes = [
            f"{(after - before) * 100 / before:+.1f}%" if before else "n/a"
            for before, after in zip(results["before"], results["after"], strict=True)
        ]
        lines.append(f"{label} change " + " ".join(changes))
    return lines


def report(sides, left_out):
    """Return (text to print, exit code): 0 compared, 2 not compared."""
    lines = [f"sessions left out, {reason}: {count}" for reason, count in left_out.items()]
    lines += [f"sessions {side}: {len(sessions)}" for side, sessions in sides.items()]
    if not any(sides.values()) and left_out["unknown format"]:
        lines.append("the record format is unknown: nothing was measured")
        return "\n".join(lines), 2
    lines += table(sides)
    if any(len(sessions) < MIN_SESSIONS for sessions in sides.values()):
        lines.append(f"not compared: {MIN_SESSIONS} sessions or more are needed on each side")
        return "\n".join(lines), 2
    return "\n".join(lines + summary(sides)), 0


def main(argv=None):
    """Run the program with the given arguments. Returns the exit code, 0 or 2."""
    parser = argparse.ArgumentParser(description="Tokens per session before and after a date.")
    parser.add_argument("records_dir", type=Path, help="folder with the records of one project")
    parser.add_argument("--installed-at", required=True, type=parse_time, help="ISO 8601 time")
    args = parser.parse_args(argv)
    if not args.records_dir.is_dir():
        print("the records folder does not exist", file=sys.stderr)
        return 2
    try:
        sides, left_out = collect(args.records_dir, args.installed_at)
    except OSError:
        print("a record file cannot be read: nothing was measured", file=sys.stderr)
        return 2
    text, code = report(sides, left_out)
    print(text)
    return code


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
"""Merge the suite's Claude Code settings into a project's own settings.json.

Usage: settings-merge.py TEMPLATE DEST OWNED
       settings-merge.py --repath FILE    (the current suite path is read from stdin)

TEMPLATE is the suite template (placeholders already replaced), DEST the project's
.claude/settings.json (may be missing), OWNED a JSON file listing the rows the suite added to
that project (updated here). The result keeps the user's own keys and permission rows, adds or
refreshes the suite rows, and drops rows the suite added before but no longer ships (never a
deny row). A row the user already had when the suite first shipped it is the user's, not owned.
DEST may start with a UTF-8 BOM (kept on write) and contain // and /* */ comments (dropped).
A row that equals a shipped one except for the suite folder is the leftover of a suite that
moved: it goes away too (never a deny row).

--repath rewrites in FILE only the folder in front of the suite's own scripts when it is not the
current suite, and prints how many it rewrote.

Exit status: 0 on success, and also when DEST cannot be read (a warning is printed and the file
is left untouched); 1 on a bad command line or an invalid TEMPLATE.
"""

import json
import re
import sys
from pathlib import Path

HOOK_MARKS = ("qs-run.sh", "qs-guard.sh")
BOM = "\ufeff"
SCRIPTS = r"/scripts/(?:qs-run|ai-sync|ai-ask)\.sh"
ROW = re.compile(r"^(Bash\(bash )(?:/|[A-Za-z]:/)[^;&|]*(" + SCRIPTS + r":\*\))$")
# why: a folder with spaces is only followed right after "bash", where its start is certain
FOLDER = re.compile(
    r"(?:(?<=bash )|(?<=bash \"))(?:/|[A-Za-z]:/)(?:[^\s\"'`<>;&|]| (?![-/~$.]))*?(?="
    + SCRIPTS
    + r")"
    r"|(?<![^\s\"'`(=])(?:/|[A-Za-z]:/)[^\s\"'`<>;&|()]*?(?=" + SCRIPTS + r")"
)


def any_suite(row: str) -> str:
    """Return a suite script permission row with its folder blanked; other rows unchanged."""
    return ROW.sub(r"\1<SUITE>\2", row)


def same_folder(one: str, other: str) -> bool:
    """Tell whether two paths name one folder, in the C:/x or the /c/x spelling."""
    a, b = (re.sub(r"^([A-Za-z]):", r"/\1", p).rstrip("/") for p in (one, other))
    return a.lower() == b.lower() if re.match(r"/[A-Za-z]/", a) else a == b


def repath(path: Path, suite: str) -> int:
    """Point the suite script paths of the file at suite; return how many were rewritten.

    Every other byte of the file is kept. Raises OSError when the file cannot be read or written.
    """
    done = []

    def new(found):
        """Return the text that replaces one folder match, counting the rewrites."""
        if same_folder(found.group(0), suite):
            return found.group(0)
        done.append(found)
        return suite

    text = path.read_bytes().decode("utf-8", errors="surrogateescape")
    result = FOLDER.sub(new, text)
    if done:
        path.write_bytes(result.encode("utf-8", errors="surrogateescape"))
    return len(done)


def strip_comments(text: str) -> str:
    """Return text without // and /* */ comments found outside JSON strings."""
    out, i, n, in_str = [], 0, len(text), False
    while i < n:
        ch, two = text[i], text[i : i + 2]
        if in_str:
            out.append(ch)
            if ch == "\\" and i + 1 < n:
                out.append(text[i + 1])
                i += 1
            elif ch == '"':
                in_str = False
        elif ch == '"':
            in_str = True
            out.append(ch)
        elif two == "//":
            while i < n and text[i] != "\n":
                i += 1
            continue
        elif two == "/*":
            end = text.find("*/", i + 2)
            i = n if end < 0 else end + 1
        else:
            out.append(ch)
        i += 1
    return "".join(out)


def load(path: Path) -> tuple:
    """Return (object, had_bom) of the JSON file at path; ({}, False) when missing or empty.

    Raises json.JSONDecodeError when the content is not valid JSON.
    """
    if not path.is_file():
        return {}, False
    text = path.read_text(encoding="utf-8")
    bom = text.startswith(BOM)
    text = strip_comments(text.lstrip(BOM))
    return (json.loads(text) if text.strip() else {}), bom


def dedupe(rows: list) -> list:
    """Return rows without repeated entries, keeping the first occurrence and the order."""
    seen, out = [], []
    for row in rows:
        if row not in seen:
            seen.append(row)
            out.append(row)
    return out


def merge_rows(kind: str, current: list, shipped: list, owned: list) -> tuple:
    """Return (rows, newly_owned) for one permission list.

    Retired suite rows (owned, no longer shipped) go away except in deny. A shipped row the user
    already had and the suite never added stays the user's: it is not recorded as owned.
    """
    moved = {any_suite(r) for r in shipped}
    keep = [
        r
        for r in current
        if r in shipped
        or kind == "deny"
        or (r not in owned and (any_suite(r) == r or any_suite(r) not in moved))
    ]
    rows = dedupe(keep + [r for r in shipped if r not in keep])
    mine = [r for r in shipped if r in owned or r not in current]
    return rows, mine


def merge_hooks(current: dict, shipped: dict) -> dict:
    """Replace the suite's hook entries (commands naming a suite script) by the shipped ones."""
    out = dict(current)
    for event, entries in shipped.items():
        keep = [e for e in out.get(event, []) if not any(m in json.dumps(e) for m in HOOK_MARKS)]
        out[event] = keep + entries
    return out


def merge(tpl: dict, dst: dict, own: dict) -> tuple:
    """Return (merged settings, new owned rows) for the loaded template, project file, owned."""
    result = dict(dst)
    for key, val in tpl.items():
        if key == "hooks":
            result[key] = merge_hooks(dst.get(key, {}), val)
        elif key != "permissions" and key not in result:
            result[key] = val
    perms = dict(dst.get("permissions", {}))
    shipped, owned, mine = tpl.get("permissions", {}), own.get("permissions", {}), {}
    for kind in sorted(set(shipped) | set(owned) | set(perms)):
        rows, mine[kind] = merge_rows(
            kind, perms.get(kind, []), shipped.get(kind, []), owned.get(kind, [])
        )
        if rows:
            perms[kind] = rows
        else:
            perms.pop(kind, None)
    if perms:
        result["permissions"] = perms
    return result, {"permissions": {k: v for k, v in mine.items() if v}}


def main(argv: list) -> int:
    """Merge TEMPLATE into DEST and rewrite OWNED, or run --repath; return the exit status."""
    if len(argv) == 3 and argv[1] == "--repath":
        sys.stdout.write(str(repath(Path(argv[2]), sys.stdin.read().strip())))
        return 0
    if len(argv) != 4:
        print(__doc__, file=sys.stderr)
        return 1
    tpl_p, dst_p, own_p = (Path(a) for a in argv[1:])
    try:
        tpl, _ = load(tpl_p)
    except json.JSONDecodeError as exc:
        print(f"[settings-merge] invalid template: {exc}", file=sys.stderr)
        return 1
    try:
        dst, bom = load(dst_p)
        own, _ = load(own_p)
    except json.JSONDecodeError as exc:
        print(
            f"[settings-merge] WARN {dst_p}: invalid JSON ({exc}); suite rows not merged",
            file=sys.stderr,
        )
        return 0
    result, mine = merge(tpl, dst, own)
    dst_p.parent.mkdir(parents=True, exist_ok=True)
    dst_p.write_text((BOM if bom else "") + json.dumps(result, indent=2) + "\n", encoding="utf-8")
    own_p.parent.mkdir(parents=True, exist_ok=True)
    own_p.write_text(json.dumps(mine, indent=2) + "\n", encoding="utf-8")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

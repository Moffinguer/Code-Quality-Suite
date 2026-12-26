"""Gate scope: judge only the changed hunks of a file (default) or the whole file (full).

Scope hunks: a file is compared with its text at QS_BASE_REV; formatters may only change, and
findings only count on, the lines that differ. A file without an old version (new) or without a
usable base is judged whole. QS_GATE_SCOPE=full judges every file whole.
"""

import ast
import collections
import difflib
import os
import re

HUNK = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+\d+(?:,\d+)? @@")
LOCATED = re.compile(r"^(?P<path>[^\s:][^:]*):(?P<line>\d+)(?::\d+)?:")
TOKEN = re.compile(r"\w+|[^\w\s]")
# why: in these languages a line with another indentation can belong to another block
INDENTED = (
    ".py", ".pyi", ".pyx", ".bzl", ".star", ".yaml", ".yml", ".md", ".markdown", ".rst", ".pug",
    ".jade", ".haml", ".slim", ".sass", ".styl", ".coffee", ".nim", ".fs", ".fsi", ".fsx", ".hs",
    ".elm", ".gd",
)  # fmt: skip


def enabled(env=None):
    """Tell whether hunk scope is active.

    Args:
        env: the environment mapping (default os.environ).

    Returns:
        bool: True unless QS_GATE_SCOPE is "full" or there is no QS_BASE_REV.
    """
    env = os.environ if env is None else env
    return env.get("QS_GATE_SCOPE", "hunks") != "full" and bool(env.get("QS_BASE_REV"))


def _lines(blob):
    """Decode bytes to lines keeping line ends; None when not UTF-8 text."""
    try:
        return blob.decode("utf-8").splitlines(keepends=True)
    except UnicodeDecodeError:
        return None


def changed_ranges(old, new):
    """Line ranges of the new text that differ from the old text.

    Args:
        old: the old lines.
        new: the new lines.

    Returns:
        list[tuple[int, int]]: 1-based inclusive (first, last) ranges; an empty list when the
        texts are equal. A pure deletion marks the line after it.
    """
    out = []
    for tag, _, _, j1, j2 in difflib.SequenceMatcher(None, old, new, autojunk=False).get_opcodes():
        if tag != "equal":
            out.append((j1 + 1, max(j2, j1 + 1)))
    return out


def build(root, files, olds):
    """Scope of each file.

    Args:
        root: the work tree.
        files: repo-relative paths.
        olds: {path: bytes} of the files at the base revision (old_blobs).

    Returns:
        dict[str, list | None]: ranges per file; None (judge the whole file) for new files and
        for files that are not UTF-8 text. Empty dict when hunk scope is off.
    """
    if not enabled():
        return {}
    out = {}
    for f in files:
        old = olds.get(f)
        try:
            with open(os.path.join(root, f), "rb") as fh:
                new = fh.read()
        except OSError:
            out[f] = None
            continue
        a, b = (None if old is None else _lines(old)), _lines(new)
        out[f] = None if a is None or b is None else changed_ranges(a, b)
    return out


def touches(ranges, first, last):
    """True when [first, last] overlaps one of the ranges (None: whole file)."""
    return ranges is None or any(a <= last and first <= b for a, b in ranges)


def _pairs(a, b):
    """Split two texts into blocks (i1, i2, j1, j2) that can be exchanged one by one.

    Args:
        a: the lines before formatting.
        b: the lines after formatting.

    Returns:
        list[tuple]: line ranges of a and b. Lines that differ only in spaces are paired one to one.
    """
    # why: with the spaces, a re-indented line can match another line and the pairing shifts
    ka, kb = (["".join(ln.split()) for ln in x] for x in (a, b))
    out = []
    for tag, i1, i2, j1, j2 in difflib.SequenceMatcher(None, ka, kb, autojunk=False).get_opcodes():
        if tag != "delete" and i2 - i1 == j2 - j1:
            out += [(i1 + k, i1 + k + 1, j1 + k, j1 + k + 1) for k in range(i2 - i1)]
        else:
            out.append((i1, i2, j1, j2))
    return out


def _indent(lines):
    """The leading spaces of the first and the last line."""
    return [ln[: len(ln) - len(ln.lstrip())] for ln in lines[:1] + lines[-1:]]


def _join_indented(a, b, blocks, use):
    """Extend the chosen blocks to the whole indented group when their indentation changes.

    Args:
        a: the lines before formatting.
        b: the lines after formatting.
        blocks: the blocks of _pairs().
        use: the set of chosen block numbers; it is extended in place.
    """
    group = []
    for n, (i1, i2, j1, j2) in enumerate([*blocks, (0, 0, 0, 0)]):
        x, y = a[i1:i2], b[j1:j2]
        if n < len(blocks) and not (x == y and x[0].strip() and not x[0][:1].isspace()):
            group.append(n)
            continue
        if any(m in use and _shifts(a, b, blocks[m]) for m in group):
            use.update(group)
        group = []


def _shifts(a, b, block):
    """True when a block changes the indentation of its lines."""
    i1, i2, j1, j2 = block
    return _indent(a[i1:i2]) != _indent(b[j1:j2])


def _tokens(lines):
    """Count the words and symbols of some lines."""
    return collections.Counter(TOKEN.findall("".join(lines)))


def _unbalanced(a, b, blocks, use):
    """Blocks left out that hold text the chosen ones moved away or repeated.

    Args:
        a: the lines before formatting.
        b: the lines after formatting.
        blocks: the blocks of _pairs().
        use: the set of chosen block numbers.

    Returns:
        set[int]: block numbers to choose as well; empty when no text is lost or repeated.
    """
    diffs = {}
    for n, (i1, i2, j1, j2) in enumerate(blocks):
        if a[i1:i2] != b[j1:j2]:
            d = _tokens(b[j1:j2])
            d.subtract(_tokens(a[i1:i2]))
            diffs[n] = {t: c for t, c in d.items() if c}
    total, mine = collections.Counter(), collections.Counter()
    for n, d in diffs.items():
        for t, c in d.items():
            total[t] += c
            mine[t] += c if n in use else 0
    bad = {t for t in total if not min(0, total[t]) <= mine[t] <= max(0, total[t])}
    return {n for n, d in diffs.items() if n not in use and bad & set(d)}


def _meaning(text, ext):
    """What a text says in a language where the indentation counts.

    Args:
        text: the file content.
        ext: the lower-case file extension.

    Returns:
        A comparable value, or None when the language has no check or the text cannot be read.
    """
    try:
        if ext in {".py", ".pyi"}:
            tree = ast.parse(text)
            for node in ast.walk(tree):
                if isinstance(node, ast.Constant) and isinstance(node.value, str):
                    node.value = "".join(node.value.split())
            return ast.dump(tree)
        if ext in {".yaml", ".yml"}:
            import yaml  # noqa: PLC0415 - optional dependency, loaded on demand

            return [(type(e).__name__, getattr(e, "value", None)) for e in yaml.parse(text)]
    except Exception:  # noqa: BLE001 - any text that cannot be read has no check
        return None
    return None


def merge(old, new, ranges, path=""):
    """Keep the formatter changes that fall on the changed ranges, drop the rest.

    No text is lost or repeated: a change that moves text from one place to another is taken
    whole, and so is a change of indentation in a language where it has a meaning.

    Args:
        old: the text before formatting.
        new: the formatted text.
        ranges: the changed ranges of the old text (None: keep everything).
        path: the file name, to know its language.

    Returns:
        str: the old text with only the in-scope formatter changes applied; the whole formatted
        text when a part of it would change the meaning of the file.
    """
    if ranges is None:
        return new
    a, b = old.splitlines(keepends=True), new.splitlines(keepends=True)
    blocks = _pairs(a, b)
    use = {
        n
        for n, (i1, i2, _, _) in enumerate(blocks)
        if touches(ranges, i1 if i1 == i2 else i1 + 1, i2 + 1 if i1 == i2 else i2)
    }
    ext = os.path.splitext(path)[1].lower()
    more = use
    while more:
        use |= more
        if ext in INDENTED:
            _join_indented(a, b, blocks, use)
        more = _unbalanced(a, b, blocks, use)
    out = []
    for n, (i1, i2, j1, j2) in enumerate(blocks):
        out += b[j1:j2] if n in use else a[i1:i2]
    text = "".join(out)
    if text not in {old, new} and _meaning(text, ext) != _meaning(old, ext):
        return new
    return text


def merge_bytes(old, new, ranges, path=""):
    """merge() on bytes (UTF-8 with undecodable bytes preserved); returns bytes."""
    if ranges is None:
        return new
    dec = lambda b: b.decode("utf-8", "surrogateescape")  # noqa: E731
    return merge(dec(old), dec(new), ranges, path).encode("utf-8", "surrogateescape")


def _key(scope, path):
    """The scope key matching a path printed by a tool (suffix match), or None."""
    path = re.sub(r"\.orig$", "", path.split("\t")[0].strip())
    return next((k for k in scope if path == k or path.endswith("/" + k)), None)


def _hunk_hits(start, body, ranges):
    """True when a changed line of a diff hunk body lies on the ranges.

    Args:
        start: the first old line of the hunk.
        body: the hunk lines after its header.
        ranges: the changed ranges of the file (None: whole file).

    Returns:
        bool: True when a removed line, or an added line next to one, is in the ranges.
    """
    n, prev = start, ""
    for ln in body:
        was, prev = prev, ln[:1]
        if ln[:1] == "-":
            if touches(ranges, n, n):
                return True
            n += 1
        elif ln[:1] == "+" and was != "-":
            if touches(ranges, n - 1, n):
                return True
        elif ln[:1] == " ":
            n += 1
    return False


def filter_output(lines, scope):
    """Drop tool findings that are outside the changed ranges.

    Args:
        lines: the output lines of a failed tool (located findings or unified diff hunks).
        scope: {file: ranges or None} from build().

    Returns:
        tuple[list[str], dict]: the lines to show, and {file: kept finding count} for the files
        that had located findings (a count of 0 means all were out of scope).
    """
    kept, seen = [], {}
    cur, head, hunk, start = None, [], None, 0

    def close():
        """Keep the open hunk when it touches the changed ranges."""
        nonlocal hunk, head
        if hunk is None:
            return
        ok = _hunk_hits(start, hunk[1:], scope[cur])
        seen[cur] = seen.get(cur, 0) + (1 if ok else 0)
        if ok:
            kept.extend(head + hunk)
            head = []
        hunk = None

    for ln in lines:
        m, loc = HUNK.match(ln), LOCATED.match(ln)
        if hunk is not None and not m and ln[:1] in " +-\\" and not ln.startswith(("--- ", "+++ ")):
            hunk.append(ln)
            continue
        close()
        if ln.startswith(("--- ", "+++ ")):
            cur = _key(scope, ln[4:]) or cur
            head.append(ln)
        elif m and cur is not None:
            hunk, start = [ln], int(m.group(1))
        elif loc and _key(scope, loc["path"]):
            key = _key(scope, loc["path"])
            ok = touches(scope[key], int(loc["line"]), int(loc["line"]))
            seen[key] = seen.get(key, 0) + (1 if ok else 0)
            if ok:
                kept.append(ln)
        elif not ln.startswith("diff "):
            kept.append(ln)
    close()
    return kept, seen

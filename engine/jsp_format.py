"""Indent the HTML of a JSP page, changing only the spaces and tabs at the ends of its lines.

A line is never joined, split, added or removed. The formatter works on bytes, so encoding and
line endings stay as they are. A page that is not understood, or whose result does not pass the
checks of `_difference`, comes back untouched with the reason.
"""

import re
from typing import NamedTuple

import jsp_lexer as jsp
from jsp_lexer import Problem


def _tags(names):
    """Set of the tag names written in `names`."""
    return frozenset(names.split())


VOID_TAGS = _tags(
    "area base basefont bgsound br col embed frame hr img input isindex keygen link meta param "
    "source track wbr"
)
_PAGE_TAGS = frozenset(("html", "head", "body"))
OPTIONAL_END = _PAGE_TAGS | _tags(
    "caption colgroup dd dt li optgroup option p rp rt tbody td tfoot th thead tr"
)
HTML_TAGS = (
    VOID_TAGS
    | OPTIONAL_END
    | frozenset(jsp.RAW_ELEMENTS)
    | _tags(
        "a abbr acronym address applet article aside audio b bdi bdo big blockquote button canvas "
        "center cite code data datalist del details dfn dialog dir div dl em fieldset figcaption "
        "figure font footer form frameset h1 h2 h3 h4 h5 h6 header hgroup i iframe ins kbd label "
        "legend main map mark menu meter nav nobr noframes noscript object ol output picture "
        "progress q ruby s samp section select slot small span strike strong sub summary sup svg "
        "table template time title tt u ul var video"
    )
)
_CELLS = frozenset(("td", "th"))
_ROWS = _CELLS | {"tr", "caption", "colgroup"}
_GROUPS = _ROWS | {"thead", "tbody", "tfoot"}
_ENDED_BY = {
    "body": frozenset(("head",)),
    "li": frozenset(("li",)),
    "dt": frozenset(("dt", "dd")),
    "dd": frozenset(("dt", "dd")),
    "option": frozenset(("option",)),
    "optgroup": frozenset(("option", "optgroup")),
    "rt": frozenset(("rt", "rp")),
    "rp": frozenset(("rt", "rp")),
    "td": _CELLS,
    "th": _CELLS,
    "tr": _ROWS,
    "colgroup": _ROWS,
    "thead": _GROUPS,
    "tbody": _GROUPS,
    "tfoot": _GROUPS,
    **dict.fromkeys(
        _tags(
            "address article aside blockquote center details dialog dir div dl fieldset figcaption "
            "figure footer form h1 h2 h3 h4 h5 h6 header hgroup hr main menu nav ol p pre section "
            "table ul"
        ),
        frozenset(("p",)),
    ),
}
_BRACE = "{"
_CHOOSE = "c:choose"
_CHOICES = ("c:when", "c:otherwise")
_CODE = (jsp.SCRIPTLET, jsp.DECLARATION)
# why: the indentation grows with the depth, so without a limit a small page could fill the memory
_MAX_OPEN = 400

_BLANK = b" \t"
_ELSE = re.compile(rb"\belse\b")
_ANY_TYPE = re.compile(rb"content-?type", re.IGNORECASE)
_TYPE_IN_PAGE = re.compile(rb"contentType\s*=\s*[\"']([^\"']*)")
_TYPE_IN_CODE = re.compile(
    rb"(?:setContentType\s*\(|(?:set|add)Header\s*\(\s*\"content-type\"\s*,)\s*(?:\"([^\"]*))?",
    re.IGNORECASE,
)


class Result(NamedTuple):
    """Result of `format_page`.

    Attributes:
        data: the page, equal to the input when there is a problem.
        problem: why the page was left as it was (`line`, `reason`), or None.
    """

    data: bytes
    problem: Problem


class _LeftAsIsError(Exception):
    """The page is not understood; carries the Problem."""

    def __init__(self, line, reason):
        """Keep where (`line`, 1-based) and why (`reason`)."""
        super().__init__(reason)
        self.problem = Problem(line, reason)


class _Open:
    """A tag or brace that is open.

    Attributes:
        name: the tag name, in lower case for HTML, or "{".
        line: 1-based line where it was opened.
        level: indentation level of what closes it.
        explicit: it is a <p> with its own end tag.
        branches: how many branches of its if/else or choose have ended.
        left: tags that each of those branches left open.
    """

    __slots__ = ("branches", "explicit", "left", "level", "line", "name")

    def __init__(self, name, line, level, explicit=False):
        """Open `name` at `line` with `level`; no branch has ended yet."""
        self.name = name
        self.line = line
        self.level = level
        self.explicit = explicit
        self.branches = 0
        self.left = []

    def __str__(self):
        """How messages call it."""
        return '"{"' if self.name == _BRACE else f"<{self.name}>"


def _name(token):
    """Name of a tag as it is compared: HTML names ignore the case, custom names do not."""
    return token.name if ":" in token.name else token.name.lower()


def _unpaired(scriptlet):
    """Count the braces of some Java code that pair with code outside it.

    Returns:
        tuple[int, int]: closing and opening braces; None when the code is not understood.
    """
    code = jsp.braces(scriptlet)
    if code is None:
        return None
    closing = opening = 0
    for brace in code:
        if brace == ord("{"):
            opening += 1
        elif opening:
            opening -= 1
        else:
            closing += 1
    return closing, opening


def _required(items):
    """The open tags of `items` whose end tag cannot be left out."""
    return [item for item in items if item.name not in OPTIONAL_END]


def _names(items):
    """Names of open tags."""
    return [item.name for item in items]


class _Layout:
    """One pass that gives every line of a page its indentation."""

    def __init__(self, tokens, unit, preserve_tags):
        """Prepare the pass.

        Args:
            tokens: tokens of an understood page.
            unit: bytes of one indentation level.
            preserve_tags: names of more tags that keep their text.
        """
        self.tokens = tokens
        self.unit = unit
        self.keep = (*jsp.RAW_ELEMENTS, *jsp.KEEP_TEXT_TAGS, *preserve_tags)
        self.out = []
        self.stack = []
        self.slot = None  # why: index in `out` of the indentation; None when the line cannot move
        self.fresh = True  # why: true while the line holds nothing but closing tags and braces
        self.level = None
        self.explicit = self.paragraphs()

    def paragraphs(self):
        """Offsets of the <p> tags that have their own </p>.

        HTML ends a <p> at the next block element, but many pages write the block inside the
        paragraph and close it afterwards.
        """
        explicit = set()
        last = None
        for token in self.tokens:
            if token.name not in ("p", "P"):
                continue
            if token.kind == jsp.START_TAG:
                last = token.start
            elif last is not None:
                explicit.add(last)
                last = None
        return explicit

    def run(self):
        """Lay out the whole page.

        Returns:
            bytes: the page with its new indentation.

        Raises:
            _LeftAsIsError: tags or braces do not pair.
        """
        steps = {
            jsp.START_TAG: self.start_tag,
            jsp.END_TAG: self.end_tag,
            jsp.SCRIPTLET: self.code,
            jsp.DECLARATION: self.closed_code,
        }
        for token in self.tokens:
            if token.kind == jsp.TEXT:
                self.text(token.raw)
                continue
            self.out.append(token.raw)
            steps.get(token.kind, self.settle)(token)
            if token.parts:
                self.closed_code(*(p for p in jsp.walk(token.parts) if p.kind in _CODE))
            if b"\n" in token.raw:
                self.end_line()
                self.slot, self.fresh, self.level = None, False, self.depth()
        self.end_line()
        for item in self.stack:
            if item.name == _BRACE or ":" in item.name:
                raise _LeftAsIsError(item.line, f"{item} without end")
        return b"".join(self.out)

    def depth(self):
        """Level of a line that starts here."""
        return self.stack[-1].level + 1 if self.stack else 0

    def settle(self, _token=None):
        """Something that closes nothing is on the line: its level is known."""
        if self.fresh:
            if self.level is None:
                self.level = self.depth()
            self.end_line()
            self.fresh = False

    def align(self, level):
        """Something of `level` was closed; a line that starts so goes back to that level."""
        if self.fresh:
            self.level = level if self.level is None else min(self.level, level)

    def end_line(self):
        """Write the indentation of the line, unless it is blank or cannot move."""
        if self.fresh and self.level is not None and self.slot is not None:
            self.out[self.slot] = self.unit * self.level

    def text(self, raw):
        """Add template text, with the spaces at the ends of its lines replaced."""
        first, *lines = raw.split(b"\n")
        if first.strip(b" \t\r"):
            self.settle()
        if not lines:
            self.out.append(raw)
            return
        self.end_line()
        self.out.append(_right_bare(first))
        last = lines.pop()
        indent = self.unit * self.depth()
        for line in lines:
            bare = _right_bare(line.lstrip(_BLANK))
            self.out.append(b"\n" + indent + bare if bare.strip(b"\r") else b"\n" + bare)
        self.out += (b"\n", b"", last.lstrip(_BLANK))
        self.slot, self.fresh, self.level = len(self.out) - 2, True, None
        if self.out[-1]:
            self.settle()

    def push(self, name, line, level=None, explicit=False):
        """Open a tag or brace.

        Args:
            name: its name.
            line: its line.
            level: its level; by default one more than its parent, or the same on one line.
            explicit: it is a <p> with its own end tag.

        Returns:
            _Open: the new entry.

        Raises:
            _LeftAsIsError: too many are open.
        """
        if len(self.stack) >= _MAX_OPEN:
            raise _LeftAsIsError(line, "tags nested too deep")
        if level is None:
            parent = self.stack[-1] if self.stack else None
            if parent and parent.line == line:
                level = parent.level
            else:
                level = min(self.level, self.depth())
        item = _Open(name, line, level, explicit)
        self.stack.append(item)
        return item

    def start_tag(self, token):
        """Open the tag `token`, after ending the elements that it ends by itself."""
        name = _name(token)
        ends = _ENDED_BY.get(name, ())
        if ends:
            for at in range(len(self.stack) - 1, -1, -1):
                item = self.stack[at]
                if item.name not in OPTIONAL_END:
                    break
                if item.name in ends and (name == "p" or not item.explicit):
                    del self.stack[at:]
        self.settle()
        if name not in VOID_TAGS and not token.self_closing:
            self.push(name, token.line, explicit=token.start in self.explicit)

    def end_tag(self, token):
        """Close the element of the end tag `token`.

        Raises:
            _LeftAsIsError: it does not pair with the last tag that needs an end.
        """
        name = _name(token)
        if name in VOID_TAGS:
            self.settle()
            return
        if name in _CHOICES:
            self.choice(token)
            return
        at = len(self.stack) - 1
        while at >= 0 and self.stack[at].name != name and self.stack[at].name in OPTIONAL_END:
            at -= 1
        if at >= 0 and self.stack[at].name == name:
            item = self.stack[at]
            del self.stack[at:]
            self.align(item.level)
            if item.branches:
                self.join(item)
        elif name == "p":
            self.settle()
        elif at < 0 and not self.keeps_text(name) and _PAGE_TAGS.isdisjoint(_names(self.stack)):
            self.stack.clear()
            self.align(0)
        elif at >= 0 and name in _names(self.stack):
            raise _LeftAsIsError(self.stack[at].line, f"{self.stack[at]} without end")
        else:
            raise _LeftAsIsError(token.line, f"</{token.name}> without start")

    def keeps_text(self, name):
        """Tell whether the start of `name`, in another file, makes the text before it untouchable.

        Custom tags count too: JSP does not let them cross files.
        """
        return ":" in name or name in map(str.lower, self.keep)

    def code(self, token):
        """Close and open the braces of the scriptlet `token`.

        Raises:
            _LeftAsIsError: a brace closes nothing, or the Java code is not understood.
        """
        unpaired = _unpaired(token.raw)
        if unpaired is None:
            raise _LeftAsIsError(token.line, "string or comment without end in Java code")
        closing, opening = unpaired
        goes_on = closing and opening and _ELSE.search(token.raw)
        for left in range(closing, 0, -1):
            at = self.innermost(_BRACE, token, '"}" without start')
            brace = self.stack[at]
            self.end_branch(brace, at)
            self.align(brace.level)
            if left > 1 or not goes_on:
                self.join(brace)
        if closing and not opening:
            return
        self.settle()
        if goes_on:
            following = self.push(_BRACE, token.line, brace.level)
            following.branches, following.left = brace.branches, brace.left
            opening -= 1
        for _ in range(opening):
            self.push(_BRACE, token.line)

    def choice(self, token):
        """Close a c:when or c:otherwise, which are the branches of their c:choose.

        Raises:
            _LeftAsIsError: it is not open, or not directly inside a c:choose.
        """
        at = self.innermost(token.name, token, f"</{token.name}> without start")
        item = self.stack[at]
        if not at or self.stack[at - 1].name != _CHOOSE:
            raise _LeftAsIsError(item.line, f"{item} outside <{_CHOOSE}>")
        self.end_branch(self.stack[at - 1], at)
        self.align(item.level)

    def innermost(self, name, token, reason):
        """Index of the last open `name`.

        Raises:
            _LeftAsIsError: there is none, with `reason` and the line of `token`.
        """
        for at in range(len(self.stack) - 1, -1, -1):
            if self.stack[at].name == name:
                return at
        raise _LeftAsIsError(token.line, reason)

    def end_branch(self, holder, at):
        """Close the branch at index `at` and note in `holder` the tags that it leaves open.

        Raises:
            _LeftAsIsError: another branch left other tags open, or one that cannot be left.
        """
        left = self.stack[at + 1 :]
        del self.stack[at:]
        for item in left:
            if item.name == _BRACE or ":" in item.name:
                raise _LeftAsIsError(item.line, f"{item} without end")
        if holder.branches and _names(left) != _names(holder.left):
            left, before = _required(left), _required(holder.left)
            if _names(left) != _names(before):
                line = (left or before)[0].line
                raise _LeftAsIsError(line, "the branches of a condition open different tags")
        holder.left = left
        holder.branches += 1

    def join(self, holder):
        """After the last branch, keep open once the tags that every branch opened.

        Raises:
            _LeftAsIsError: there was a single branch and it left a tag open.
        """
        left = holder.left
        if holder.branches == 1:
            alone = _required(left)
            if alone:
                raise _LeftAsIsError(alone[0].line, f"{alone[0]} opened in only one branch")
            return
        if left:
            shift = left[0].level - holder.level
            for item in left:
                item.level -= shift
            self.stack += left

    def closed_code(self, *blocks):
        """Java code whose braces have to pair among themselves: they pair with nothing outside.

        Raises:
            _LeftAsIsError: they do not, or the code is not understood.
        """
        self.settle()
        opened = []
        for block in blocks:
            unpaired = _unpaired(block.raw)
            if unpaired is None:
                raise _LeftAsIsError(block.line, "string or comment without end in Java code")
            closing, opening = unpaired
            if closing > len(opened):
                raise _LeftAsIsError(block.line, '"}" without start')
            del opened[len(opened) - closing :]
            opened += [block.line] * opening
        if opened:
            raise _LeftAsIsError(opened[-1], '"{" without end')


def _right_bare(line):
    """The line without the spaces and tabs before its end; a CR counts as part of the end."""
    if line.endswith(b"\r"):
        return line[:-1].rstrip(_BLANK) + b"\r"
    return line.rstrip(_BLANK)


def _other_type(data, tokens):
    """Problem for a page that says its output is not HTML, or None."""
    if not _ANY_TYPE.search(data):
        return None
    for token in jsp.walk(tokens):
        if token.kind == jsp.DIRECTIVE or token.name == "jsp:directive.page":
            types = _TYPE_IN_PAGE.finditer(token.raw)
        elif token.kind in (*_CODE, jsp.EXPRESSION):
            types = _TYPE_IN_CODE.finditer(token.raw)
        else:
            continue
        for found in types:
            if b"html" not in (found[1] or b"").lower():
                line = token.line + token.raw.count(b"\n", 0, found.start())
                return Problem(line, "the content type is not HTML")
    return None


def _not_html(data, tokens):
    """Problem for a page whose output is not HTML, or None."""
    problem = _other_type(data, tokens)
    if problem:
        return problem
    if any(t.name.lower() in HTML_TAGS for t in tokens if t.kind in (jsp.START_TAG, jsp.END_TAG)):
        return None
    return Problem(1, "no HTML tag")


def _bare_lines(data):
    """Lines of `data` without the spaces and tabs that the formatter may change.

    The start of the first line and the end of the last one stay: they touch no line break.
    """
    lines = [_right_bare(line) for line in data.split(b"\n")]
    lines[-1] = data[data.rfind(b"\n") + 1 :]
    return [lines[0], *(line.lstrip(_BLANK) for line in lines[1:])]


def _edges(text):
    """Words of a text and whether it starts and ends with a space."""
    return text.split(), text[:1].isspace(), text[-1:].isspace()


def _difference(data, tokens, new, new_tokens):
    """Compare a page with its result, without trusting how the result was made.

    Args:
        data: the page.
        tokens: its tokens.
        new: the result.
        new_tokens: the tokens of the result.

    Returns:
        Problem: the first thing other than spaces at the ends of the lines that changed; None
        when the lines, the blocks, the tags and the texts are the same and in the same order.
    """
    before, after = _bare_lines(data), _bare_lines(new)
    if len(before) != len(after):
        return Problem(1, "check failed: the number of lines changed")
    if before != after:
        line = next(
            n for n, pair in enumerate(zip(before, after, strict=True), 1) if pair[0] != pair[1]
        )
        return Problem(line, "check failed: something other than indentation changed")
    if len(tokens) != len(new_tokens):
        return Problem(1, "check failed: the number of blocks changed")
    for old, now in zip(tokens, new_tokens, strict=True):
        same = old.raw == now.raw or (old.kind == jsp.TEXT and _edges(old.raw) == _edges(now.raw))
        if old.kind != now.kind or not same:
            return Problem(old.line, "check failed: a block changed")
    return None


def format_page(data, indent_size=2, use_tabs=False, preserve_tags=()):
    """Indent a JSP page.

    Args:
        data: the page, as bytes in an ASCII-compatible encoding.
        indent_size: spaces of one level.
        use_tabs: indent with one tab per level instead.
        preserve_tags: names of more tags that keep their text, such as "my:code" or "my:*".

    Returns:
        Result: the new page and None, or the same bytes and why it was left as it was.
    """
    page = jsp.lex(data, preserve_tags)
    problem = page.problem or _not_html(data, page.tokens)
    if problem:
        return Result(data, problem)
    unit = b"\t" if use_tabs else b" " * indent_size
    try:
        new = _Layout(page.tokens, unit, preserve_tags).run()
        if new == data:
            return Result(data, None)
        again = jsp.lex(new, preserve_tags)
        problem = again.problem or _difference(data, page.tokens, new, again.tokens)
        if not problem and _Layout(again.tokens, unit, preserve_tags).run() != new:
            problem = Problem(1, "check failed: a second run changes the page again")
    except _LeftAsIsError as left:
        problem = left.problem
    return Result(data, problem) if problem else Result(new, None)

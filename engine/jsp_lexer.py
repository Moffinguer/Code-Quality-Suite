"""Split a JSP page into tokens without losing one byte.

The lexer works on bytes, so it never needs to know the encoding (any ASCII-compatible one).
Joining the `raw` of the tokens of `lex()` gives back the input for every input, broken ones
included. What it does not understand is reported in `Page.problem`, never guessed: from that
point to the end the page is a single INVALID token.
"""

import bisect
import re
from typing import NamedTuple

TEXT = "text"
START_TAG = "start_tag"
END_TAG = "end_tag"
RAW = "raw"  # inside of an element that keeps its text
COMMENT = "comment"
DOCTYPE = "doctype"  # also every other <!...> and <?...>
CDATA = "cdata"
JSP_COMMENT = "jsp_comment"
DIRECTIVE = "directive"
DECLARATION = "declaration"
EXPRESSION = "expression"
SCRIPTLET = "scriptlet"
EL = "el"
QUOTE = "quote"  # only as a part: an attribute value of several lines
INVALID = "invalid"

RAW_ELEMENTS = ("script", "style", "pre", "textarea", "xmp")
KEEP_TEXT_TAGS = (
    "c:set",
    "c:param",
    "c:out",
    "fmt:message",
    "fmt:param",
    "jsp:attribute",
    "jsp:text",
    "jsp:scriptlet",
    "jsp:expression",
    "jsp:declaration",
    "sql:*",
    "x:*",
)

_MAX_DEPTH = 40
_JSP = {b"@": DIRECTIVE, b"!": DECLARATION, b"=": EXPRESSION}

_TEXT_STOP = re.compile(rb"<|[$#]\{")
_TAG_OPEN = re.compile(rb"</?([A-Za-z][A-Za-z0-9_.:-]*)")
_PREFIXED = rb"</?[A-Za-z][A-Za-z0-9_.-]*:[A-Za-z][A-Za-z0-9_.-]*"
_IS_PREFIXED = re.compile(_PREFIXED)
_PLAIN_VALUE = rb"[^%s<$#\\\r\n]*(?:[$#](?!\{)[^%s<$#\\\r\n]*)*"
# why: most tags hold nothing special; one match reads them, which keeps large pages fast
_SIMPLE_TAG = re.compile(
    rb"<([A-Za-z][A-Za-z0-9_.:-]*)"
    rb"(?:\s+[^\s\"'=<>/$#]+(?:\s*=\s*(?:\"" + _PLAIN_VALUE % (b'"', b'"') + rb"\""
    rb"|'" + _PLAIN_VALUE % (b"'", b"'") + rb"'"
    rb"|[^\s\"'=<>`$#/]+(?=[\s>])))?)*"
    rb"\s*(/?)>"
)
_SIMPLE_END = re.compile(rb"</([A-Za-z][A-Za-z0-9_.:-]*)\s*>")
_IN_TAG = re.compile(rb"(?P<space>\s+)|(?P<stop>[<>\"'=]|[$#]\{|/>)|[^\s<>\"'=$#/]+|.", re.S)
# why: a backslash escapes in the values of JSP and custom tags, not in those of HTML
_IN_QUOTE = {
    (b'"', False): re.compile(rb"\"|<|[$#]\{"),
    (b"'", False): re.compile(rb"'|<|[$#]\{"),
    (b'"', True): re.compile(rb"\\.|\"|<|[$#]\{", re.S),
    (b"'", True): re.compile(rb"\\.|'|<|[$#]\{", re.S),
}
_IN_EL = re.compile(
    rb"\\.|\"[^\"\\]*(?:\\.[^\"\\]*)*\"|'[^'\\]*(?:\\.[^'\\]*)*'|(?P<mark>[{}\"'])", re.S
)
_IN_COMMENT = re.compile(rb"-->|<%|[$#]\{")
_IN_DOCTYPE = re.compile(rb">|<%|[$#]\{|\"|'")
_IN_PI = re.compile(rb">|<%|[$#]\{")
_JAVA = re.compile(
    rb'"""(?:\\.|[^\\])*?"""'
    rb'|"[^"\\\r\n]*(?:\\.[^"\\\r\n]*)*"'
    rb"|'[^'\\\r\n]*(?:\\.[^'\\\r\n]*)*'"
    rb"|//[^\r\n]*"
    rb"|/\*.*?\*/"
    rb"|(?P<brace>[{}])"
    rb"|(?P<open>[\"']|/\*)",
    re.S,
)
_LONE_CR = re.compile(rb"\r(?!\n)")


class Token(NamedTuple):
    """One piece of a page.

    Attributes:
        kind: one of the kind constants of this module.
        raw: the bytes of the piece, exactly as in the input.
        start: offset of the first byte in the input.
        line: 1-based line of the first byte.
        name: the tag name as written (START_TAG, END_TAG), or the name of the element whose
            inside this is (RAW); "" for the rest.
        self_closing: the tag ends with "/>".
        parts: the pieces found inside, in order: JSP blocks, EL, tags and QUOTE (a quoted
            value that holds a line break). A line that starts inside a part is protected.
    """

    kind: str
    raw: bytes
    start: int
    line: int
    name: str = ""
    self_closing: bool = False
    parts: tuple = ()

    @property
    def end(self):
        """Offset of the first byte after the token."""
        return self.start + len(self.raw)


class Problem(NamedTuple):
    """Why a page is not understood: 1-based line and reason."""

    line: int
    reason: str


class Page(NamedTuple):
    """Result of `lex`: the tokens and the first problem, or None."""

    tokens: list
    problem: Problem


class _NotUnderstoodError(Exception):
    """Something is not understood; carries the offset and the reason."""

    def __init__(self, pos, reason):
        """Keep where (`pos`, a byte offset) and why (`reason`)."""
        super().__init__(reason)
        self.pos = pos
        self.reason = reason


class _Lexer:
    """One pass over one page. Every method only moves forward, so the time is linear."""

    def __init__(self, data, preserve_tags):
        """Prepare the pass.

        Args:
            data: the page, as bytes.
            preserve_tags: names of more tags that keep their text ("prefix:*" allowed).
        """
        self.data = data
        self.keep = frozenset(
            name if ":" in name else name.lower() for name in (*KEEP_TEXT_TAGS, *preserve_tags)
        )
        self.breaks = [m.start() for m in re.finditer(rb"\n", data)]

    def line(self, pos):
        """1-based line of the offset `pos`."""
        return bisect.bisect_left(self.breaks, pos) + 1

    def token(self, kind, start, end, **more):
        """Build the token of `data[start:end]`; `more` are the other fields of Token."""
        return Token(kind, self.data[start:end], start, self.line(start), **more)

    def tag_token(self, pos, end, name, closer, parts=()):
        """Token of the tag `data[pos:end]`; `closer` is what ends it, ">" or "/>"."""
        closing = self.data.startswith(b"</", pos)
        return self.token(
            END_TAG if closing else START_TAG,
            pos,
            end,
            name=name.decode("ascii"),
            self_closing=not closing and closer.startswith(b"/"),
            parts=tuple(parts),
        )

    def run(self):
        """Tokenize the whole page.

        Returns:
            Page: the tokens and the first problem found.
        """
        data = self.data
        tokens = []
        done = pos = 0
        problem = None
        try:
            while True:
                stop = _TEXT_STOP.search(data, pos)
                if not stop:
                    break
                start = stop.start()
                token = self.construct(start)
                if token is None:
                    pos = start + 1
                    continue
                if start > done:
                    tokens.append(self.token(TEXT, done, start))
                tokens.append(token)
                done = pos = token.end
                body = self.body(token)
                if body:
                    tokens.append(body)
                    done = pos = body.end
            if done < len(data):
                tokens.append(self.token(TEXT, done, len(data)))
        except _NotUnderstoodError as broken:
            problem = Problem(self.line(broken.pos), broken.reason)
            tokens.append(self.token(INVALID, done, len(data)))
        return Page(tokens, self.bad_bytes() or problem)

    def bad_bytes(self):
        """Problem for NUL bytes (also UTF-16) or a CR without LF, or None."""
        nul = self.data.find(b"\0")
        if nul >= 0:
            return Problem(self.line(nul), "NUL byte (binary or UTF-16 file)")
        cr = _LONE_CR.search(self.data)
        if cr:
            return Problem(self.line(cr.start()), "line ending of a single CR")
        return None

    def construct(self, pos):
        """Token that starts at `pos` in template text, or None when it is plain text.

        Raises:
            _NotUnderstoodError: the construct has no end.
        """
        data = self.data
        if data[pos] != ord("<"):
            return self.el(pos) if self.is_el(pos) else None
        mark = data[pos + 1 : pos + 2]
        if mark == b"%":
            return self.jsp(pos)
        if mark == b"!":
            return self.bang(pos)
        if mark == b"?":
            return self.declaration(pos, _IN_PI)
        if _TAG_OPEN.match(data, pos):
            return self.tag(pos, 0)
        return None

    def bang(self, pos):
        """Token of the comment, CDATA section or declaration at the "<!" of `pos`.

        Raises:
            _NotUnderstoodError: it has no end.
        """
        if self.data.startswith(b"<!--", pos):
            return self.comment(pos)
        if not self.data.startswith(b"<![CDATA[", pos):
            return self.declaration(pos, _IN_DOCTYPE)
        end = self.data.find(b"]]>", pos + 9)
        if end < 0:
            raise _NotUnderstoodError(pos, "CDATA section without end")
        return self.token(CDATA, pos, end + 3)

    def is_el(self, pos):
        """Tell whether the "${" or "#{" at `pos` opens an expression (not escaped)."""
        return pos == 0 or self.data[pos - 1] != ord("\\")

    def el(self, pos):
        """Token of the expression at `pos`, with its quotes and inner braces.

        Raises:
            _NotUnderstoodError: the expression or one of its strings has no end.
        """
        depth = 1
        for found in _IN_EL.finditer(self.data, pos + 2):
            mark = found["mark"]
            if mark == b"{":
                depth += 1
            elif mark == b"}":
                depth -= 1
                if not depth:
                    return self.token(EL, pos, found.end())
            elif mark:
                raise _NotUnderstoodError(found.start(), "quote without end in an expression")
        raise _NotUnderstoodError(pos, "expression without end")

    def jsp(self, pos):
        """Token of the JSP block at `pos`; it ends at the first "--%>" or "%>".

        Raises:
            _NotUnderstoodError: the block has no end.
        """
        data = self.data
        if data.startswith(b"<%--", pos):
            kind, skip, closer = JSP_COMMENT, 4, b"--%>"
        else:
            kind = _JSP.get(data[pos + 2 : pos + 3], SCRIPTLET)
            skip, closer = (2 if kind == SCRIPTLET else 3), b"%>"
        end = data.find(closer, pos + skip)
        if end < 0:
            raise _NotUnderstoodError(pos, "JSP block without end")
        return self.token(kind, pos, end + len(closer))

    def block(self, pos):
        """Token of the JSP block or expression that starts at `pos`, or None."""
        if self.data.startswith(b"<%", pos):
            return self.jsp(pos)
        if self.data[pos] != ord("<") and self.is_el(pos):
            return self.el(pos)
        return None

    def comment(self, pos):
        """Token of the HTML comment at `pos`; JSP blocks inside it are read whole.

        Raises:
            _NotUnderstoodError: the comment has no end.
        """
        parts = []
        at = pos + 2
        while True:
            found = _IN_COMMENT.search(self.data, at)
            if not found:
                raise _NotUnderstoodError(pos, "comment without end")
            if found[0] == b"-->":
                return self.token(COMMENT, pos, found.end(), parts=tuple(parts))
            part = self.block(found.start())
            if part:
                parts.append(part)
            at = part.end if part else found.start() + 1

    def declaration(self, pos, stops):
        """Token of the "<!...>" or "<?...>" at `pos`.

        Args:
            pos: offset of the "<".
            stops: pattern of what has to be looked at before the closing ">".

        Raises:
            _NotUnderstoodError: it has no end.
        """
        parts = []
        at = pos + 2
        while True:
            found = stops.search(self.data, at)
            if not found:
                break
            mark = found[0]
            if mark == b">":
                return self.token(DOCTYPE, pos, found.end(), parts=tuple(parts))
            if mark in (b'"', b"'"):
                end = self.data.find(mark, found.end())
                if end < 0:
                    break
                at = end + 1
                continue
            part = self.block(found.start())
            if part:
                parts.append(part)
            at = part.end if part else found.start() + 1
        raise _NotUnderstoodError(pos, "declaration without end")

    def tag(self, pos, depth):
        """Token of the start or end tag at `pos`, read whole.

        Args:
            pos: offset of the "<"; a tag name follows.
            depth: how many tags hold this one.

        Raises:
            _NotUnderstoodError: no end, a stray quote or "<", or tags nested too deep.
        """
        data = self.data
        simple = (_SIMPLE_END if data.startswith(b"</", pos) else _SIMPLE_TAG).match(data, pos)
        if simple:
            closer = simple[2] + b">" if simple.re is _SIMPLE_TAG else b">"
            return self.tag_token(pos, simple.end(), simple[1], closer)
        if depth > _MAX_DEPTH:
            raise _NotUnderstoodError(pos, "tags nested too deep inside a tag")
        opening = _TAG_OPEN.match(data, pos)
        escapes = b":" in opening[1]
        parts = []
        at = opening.end()
        equals = False  # why: true while a value may start here
        while at < len(data):
            found = _IN_TAG.match(data, at)
            stop = found["stop"]
            if found["space"]:
                at = found.end()
                continue
            if stop in (b">", b"/>"):
                return self.tag_token(pos, found.end(), opening[1], stop, parts)
            if stop in (b'"', b"'"):
                if not equals:
                    raise _NotUnderstoodError(at, "quote outside an attribute value")
                at = self.quoted(at, depth, escapes, parts)
            elif stop == b"=":
                at = found.end()
            elif stop:
                at = self.in_tag(at, depth, parts)
            else:
                # why: an unquoted value takes a "/" with it, so "a=b/>" is not self-closing
                at = found.end() + int(equals and data.startswith(b"/>", found.end()))
            equals = stop == b"="
        raise _NotUnderstoodError(pos, "tag without end")

    def in_tag(self, pos, depth, parts):
        """Read the "<", "${" or "#{" at `pos`, inside a tag but outside its quotes.

        Args:
            pos: offset of the character.
            depth: depth of the tag.
            parts: list that receives what starts there.

        Returns:
            int: offset where the walk of the tag goes on.

        Raises:
            _NotUnderstoodError: a "<" that opens neither a JSP block nor a custom tag.
        """
        if self.data[pos] == ord("<"):
            part = self.inner(pos, depth)
            if not part:
                raise _NotUnderstoodError(pos, '"<" inside a tag')
        else:
            part = self.block(pos)
            if not part:
                return pos + 2
        parts.append(part)
        return part.end

    def inner(self, pos, depth):
        """JSP block or custom tag that starts at the "<" of `pos` inside a tag, or None."""
        if self.data.startswith(b"<%", pos):
            return self.jsp(pos)
        if _IS_PREFIXED.match(self.data, pos):
            return self.tag(pos, depth + 1)
        return None

    def quoted(self, pos, depth, escapes, parts):
        """Read the quoted value at `pos` and add what it holds to `parts`.

        Args:
            pos: offset of the opening quote.
            depth: depth of the tag that owns the value.
            escapes: whether a backslash escapes the next character.
            parts: list that receives the parts, in order.

        Returns:
            int: offset after the closing quote.

        Raises:
            _NotUnderstoodError: the value has no end.
        """
        quote = self.data[pos : pos + 1]
        inside = []
        at = pos + 1
        while True:
            found = _IN_QUOTE[quote, escapes].search(self.data, at)
            if not found:
                raise _NotUnderstoodError(pos, "quote without end")
            if found[0] == quote:
                break
            start = found.start()
            if found[0].startswith(b"\\"):
                at = found.end()
                continue
            if found[0] == b"<":
                part = self.inner(start, depth)
            else:
                # why: where a backslash escapes, the one before "$" is already consumed
                part = self.el(start) if escapes else self.block(start)
            if part:
                inside.append(part)
            at = part.end if part else start + 1
        end = found.end()
        if self.line(pos) == self.line(end):
            parts.extend(inside)
        else:
            parts.append(self.token(QUOTE, pos, end, parts=tuple(inside)))
        return end

    def body(self, tag):
        """RAW token that follows `tag` when its element keeps its text, else None.

        Raises:
            _NotUnderstoodError: the element has no end tag.
        """
        if tag.kind != START_TAG or tag.self_closing:
            return None
        lower = tag.name.lower()
        if lower in RAW_ELEMENTS:
            end, parts = self.element_end(tag, lower)
        else:
            name = tag.name if ":" in tag.name else lower
            if name not in self.keep and name.split(":")[0] + ":*" not in self.keep:
                return None
            end, parts = self.tag_end(tag, name)
        return self.raw_token(tag, end, parts)

    def raw_token(self, tag, end, parts):
        """RAW token from the end of `tag` to `end`, or None when the element is empty."""
        if end == tag.end:
            return None
        return self.token(RAW, tag.end, end, name=tag.name, parts=tuple(parts))

    def element_end(self, tag, name):
        """Find where the inside of a script, style, pre, textarea or xmp element ends.

        Args:
            tag: the start tag.
            name: its name in lower case.

        Returns:
            tuple[int, list]: offset of the end tag and the JSP parts found before it.

        Raises:
            _NotUnderstoodError: there is no end tag.
        """
        stops = re.compile(rb"<%|[$#]\{|</" + name.encode("ascii") + rb"(?=[\s/>])", re.IGNORECASE)
        parts = []
        at = tag.end
        while True:
            found = stops.search(self.data, at)
            if not found:
                raise _NotUnderstoodError(tag.start, f"<{tag.name}> without end")
            if found[0].startswith(b"</"):
                return found.start(), parts
            part = self.block(found.start())
            if part:
                parts.append(part)
            at = part.end if part else found.start() + 1

    def tag_end(self, tag, name):
        """Find where the body of a tag that keeps its text ends.

        Custom tags are read whole, so an end tag written in one of their attributes does not
        count, and a tag of the same name inside the body needs its own end tag.

        Args:
            tag: the start tag.
            name: its name, in lower case when it has no prefix.

        Returns:
            tuple[int, list]: offset of the end tag and the parts found before it.

        Raises:
            _NotUnderstoodError: there is no end tag.
        """
        plain = b"" if ":" in name else rb"|</?" + re.escape(name.encode("ascii")) + rb"(?=[\s/>])"
        stops = re.compile(rb"<%|[$#]\{|" + _PREFIXED + plain, 0 if ":" in name else re.IGNORECASE)
        parts = []
        nested = 0
        at = tag.end
        while True:
            found = stops.search(self.data, at)
            if not found:
                raise _NotUnderstoodError(tag.start, f"<{tag.name}> without end")
            start = found.start()
            is_tag = found[0].startswith(b"<") and found[0] != b"<%"
            part = self.tag(start, 1) if is_tag else self.block(start)
            same = is_tag and part and (part.name if ":" in name else part.name.lower()) == name
            if same and part.kind == END_TAG:
                if not nested:
                    return start, parts
                nested -= 1
            elif same and not part.self_closing:
                nested += 1
            if part:
                parts.append(part)
            at = part.end if part else start + 1


def lex(data, preserve_tags=()):
    """Split a JSP page into tokens.

    Args:
        data: the page, as bytes in an ASCII-compatible encoding.
        preserve_tags: names of more tags that keep their text, such as "my:code", "my:*"
            or an HTML name.

    Returns:
        Page: `tokens`, whose `raw` joined is `data`, and `problem`, None when everything was
        understood. Pairing of tags and braces is not checked here.
    """
    return _Lexer(data, preserve_tags).run()


def walk(tokens):
    """Yield every token and, after each one, its parts, in the order of the page."""
    for token in tokens:
        yield token
        yield from walk(token.parts)


def braces(scriptlet):
    """Braces of a scriptlet that are Java code.

    Args:
        scriptlet: the raw bytes of a SCRIPTLET token.

    Returns:
        bytes: the "{" and "}" in order, without those in strings, characters and comments;
        None when a string or comment does not end inside the scriptlet.
    """
    found = bytearray()
    for match in _JAVA.finditer(scriptlet, 2, len(scriptlet) - 2):
        if match["open"]:
            return None
        if match["brace"]:
            found += match["brace"]
    return bytes(found)

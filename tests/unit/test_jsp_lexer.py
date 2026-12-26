"""Unit tests for engine/jsp_lexer.py."""

import os
import random
import sys
import time
import unittest

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "engine"))
import jsp_lexer as jsp

PAGE = b"""<%@ page contentType="text/html; charset=ISO-8859-1" %>\r
<!DOCTYPE html>\r
<%-- header <% --%>\r
<%! int n = 0; %>\r
<html>\r
<!--[if IE]> <p>old <%= n %></p> <![endif]-->\r
<head><script type="text/javascript">\r
  var s = "<% out.print("</script>"); %>"; if (1 < 2) {}\r
</script><style>p { color: red }</style></head>\r
<body class='${empty x ? "a}" : {1}}'>\r
<a href="<c:url value="/x"/>" title="a > b">caf\xe9 \\${no} <\\% no %></a>\r
<ul>\r
  <li <% if (a) { %>class="on"<% } %>>#{bean.name}</li>\r
  <li <c:if test="${b}">class="off"</c:if>\r
      data-x="one\r
two ${y}">\r
</ul>\r
<c:set var="v">  <b>  <c:set var="w" value="</c:set>"/> </c:set>\r
<fmt:message key="k"><fmt:param value="${1}"/></fmt:message>\r
<pre>\r
  <b>kept\r
</PRE><![CDATA[ <x> ]]><?xml version="1.0"?>\r
<br/><input value=a/b disabled></body></html>"""

BROKEN = (
    (b"a\n<% x", 2, "JSP block without end"),
    (b"<%-- x %>", 1, "JSP block without end"),
    (b"<!-- x", 1, "comment without end"),
    (b"<!DOCTYPE html", 1, "declaration without end"),
    (b"<![CDATA[ x", 1, "CDATA section without end"),
    (b"${a", 1, "expression without end"),
    (b"${'a}", 1, "quote without end in an expression"),
    (b'<a href="x>y</a>', 1, "quote without end"),
    (b"<a\nhref='x'", 1, "tag without end"),
    (b"<div <p>x</p>", 1, '"<" inside a tag'),
    (b'<a href="x"">y</a>', 1, "quote outside an attribute value"),
    (b"<p>\n<script>x", 2, "<script> without end"),
    (b"<c:set var='v'>x", 1, "<c:set> without end"),
    (b"a\0b", 1, "NUL byte (binary or UTF-16 file)"),
    (b"a\n<p>\rb", 2, "line ending of a single CR"),
    (b"<a:b x='" * 60, 1, "tags nested too deep inside a tag"),
)


def joined(page):
    """The bytes that the tokens of `page` add up to."""
    return b"".join(token.raw for token in page.tokens)


def only(data, kind, **options):
    """Raw bytes of the tokens and parts of `kind` in the page `data`, which must be understood."""
    page = jsp.lex(data, **options)
    assert page.problem is None, page.problem
    return [token.raw for token in jsp.walk(page.tokens) if token.kind == kind]


class Lossless(unittest.TestCase):
    """Joining the tokens gives back the input, also for broken pages."""

    def check(self, data):
        """Assert that `data` is rebuilt and that every token and part is where it says."""
        page = jsp.lex(data)
        self.assertEqual(joined(page), data)
        at = 0
        for token in page.tokens:
            self.assertEqual(token.start, at)
            at = token.end
        for token in jsp.walk(page.tokens):
            self.assertEqual(data[token.start : token.end], token.raw)
            self.assertEqual(token.line, data.count(b"\n", 0, token.start) + 1)
            previous = token.start
            for part in token.parts:
                self.assertTrue(previous <= part.start <= part.end <= token.end)
                previous = part.end

    def test_page(self):
        self.assertIsNone(jsp.lex(PAGE).problem)
        self.check(PAGE)

    def test_encodings_and_line_ends(self):
        text = PAGE.decode("latin-1")
        for data in (
            text.encode("utf-8"),
            b"\xef\xbb\xbf" + text.encode("utf-8"),
            text.replace("\r\n", "\n").encode("cp1252"),
        ):
            self.assertIsNone(jsp.lex(data).problem)
            self.check(data)

    def test_mutations(self):
        rng = random.Random(940)
        pieces = (b"<", b">", b"<%", b"%>", b"${", b"}", b'"', b"'", b"\\", b"<!--", b"-->")
        pieces += (b"<a:b ", b"</c:set>", b"<script>", b"/", b"=", b"\r", b"\0", b"\xff", b"\n")
        for _ in range(3000):
            data = bytearray(PAGE)
            for _ in range(rng.randint(1, 8)):
                at = rng.randrange(len(data) + 1)
                choice = rng.randrange(4)
                if choice == 0:
                    del data[at : at + rng.randint(1, 40)]
                elif choice == 1:
                    data[at:at] = rng.choice(pieces)
                elif choice == 2:
                    del data[at:]
                else:
                    data[at:at] = data[at // 2 : at // 2 + rng.randint(1, 60)]
            self.check(bytes(data))

    def test_random_bytes(self):
        rng = random.Random(941)
        alphabet = b"<>%$#{}!-=\"'/\\?[] \r\nabc:scriptpre\0\xe9"
        for _ in range(3000):
            self.check(bytes(rng.choices(alphabet, k=rng.randint(0, 60))))

    def test_broken(self):
        for data, line, reason in BROKEN:
            with self.subTest(data=data[:30]):
                self.assertEqual(jsp.lex(data).problem, (line, reason))
                self.check(data)


class Blocks(unittest.TestCase):
    """What the spec counts as a block is read whole."""

    def test_jsp_blocks_end_at_the_first_closer(self):
        data = b'<% a("%>") %><%= b %><%! c %><%@ d %><%-- <% --%>'
        self.assertEqual(only(data, jsp.SCRIPTLET), [b'<% a("%>'])
        self.assertEqual(only(data, jsp.EXPRESSION), [b"<%= b %>"])
        self.assertEqual(only(data, jsp.DECLARATION), [b"<%! c %>"])
        self.assertEqual(only(data, jsp.DIRECTIVE), [b"<%@ d %>"])
        self.assertEqual(only(data, jsp.JSP_COMMENT), [b"<%-- <% --%>"])

    def test_expressions(self):
        data = rb"""x ${f("}\"", {'{'})} #{y} \${z} <\% w %> <t:a v="\\${'q'}\"" />"""
        self.assertEqual(only(data, jsp.EL), [rb"""${f("}\"", {'{'})}""", b"#{y}", b"${'q'}"])
        self.assertEqual(only(data, jsp.SCRIPTLET), [])

    def test_tags_with_blocks_inside(self):
        data = b'<a href="<c:url value="/x>"/>"><li <% if (a) { %>class="on"<% } %>></li>'
        tags = [t for t in jsp.lex(data).tokens if t.kind == jsp.START_TAG]
        self.assertEqual([t.name for t in tags], ["a", "li"])
        self.assertEqual([p.raw for p in tags[0].parts], [b'<c:url value="/x>"/>'])
        self.assertEqual([p.kind for p in tags[1].parts], [jsp.SCRIPTLET, jsp.SCRIPTLET])

    def test_quoted_value_of_several_lines_is_a_part(self):
        self.assertEqual(only(b'<p a="1" b="2\n${x}">', jsp.QUOTE), [b'"2\n${x}"'])

    def test_self_closing(self):
        data = b'<br/><br /><a href=x/><c:set var="a"/>t<p>'
        tags = [t for t in jsp.lex(data).tokens if t.kind == jsp.START_TAG]
        self.assertEqual([t.self_closing for t in tags], [True, True, False, True, False])
        self.assertEqual(only(data, jsp.RAW), [])

    def test_comments_and_declarations(self):
        data = b'<!-- <% x("-->"); %> --><!DOCTYPE a PUBLIC ">"><![CDATA[>]]>'
        self.assertEqual(only(data, jsp.COMMENT), [data[:24]])
        self.assertEqual(only(data, jsp.DOCTYPE), [b'<!DOCTYPE a PUBLIC ">">'])
        self.assertEqual(only(data, jsp.CDATA), [b"<![CDATA[>]]>"])

    def test_raw_elements(self):
        for name in jsp.RAW_ELEMENTS:
            with self.subTest(name=name):
                inside = b'\n <p> <%= "</' + name.encode() + b'>" %> ${a}\n '
                data = f"<{name}>".encode() + inside + f"</{name.upper()} >".encode()
                self.assertEqual(only(data, jsp.RAW), [inside])
                self.assertEqual(only(data, jsp.EXPRESSION)[0][:3], b"<%=")

    def test_tags_that_keep_their_text(self):
        for name in ("c:set", "c:out", "fmt:message", "jsp:attribute", "sql:query", "x:out"):
            with self.subTest(name=name):
                data = f"<{name}> <b> </{name}>".encode()
                self.assertEqual(only(data, jsp.RAW), [b" <b> "])
        data = b'<c:set><c:set value="</c:set>">a</c:set></c:set>'
        self.assertEqual(only(data, jsp.RAW), [b'<c:set value="</c:set>">a</c:set>'])
        self.assertEqual(only(b"<c:if><b></c:if>", jsp.RAW), [])

    def test_preserve_tags(self):
        data = b"<my:code> <i> </my:code><Code> <code> </code> </code>"
        self.assertEqual(only(data, jsp.RAW), [])
        self.assertEqual(
            only(data, jsp.RAW, preserve_tags=("my:*", "code")), [b" <i> ", b" <code> </code> "]
        )


class Braces(unittest.TestCase):
    """Braces of scriptlets, outside Java strings and comments."""

    def test_code_braces(self):
        self.assertEqual(jsp.braces(b"<% } else { %>"), b"}{")
        code = b"""<% a("{\\"{", '{'); /* } */ if (x) { // }
        } { %>"""
        self.assertEqual(jsp.braces(code), b"{}{")

    def test_unfinished_string_or_comment(self):
        for code in (b'<% a("x %>', b"<% /* { %>", b"<% c = '{ %>"):
            self.assertIsNone(jsp.braces(code))


class Speed(unittest.TestCase):
    """The time grows with the size of the page, not with its square."""

    def test_two_megabytes(self):
        for unit in (PAGE, b"<a ", b"< ", b"<a:b <", b"a\n"):
            data = unit * (2_000_000 // len(unit))
            started = time.perf_counter()
            page = jsp.lex(data)
            self.assertLess(time.perf_counter() - started, 10, unit[:10])
            self.assertEqual(joined(page), data)


if __name__ == "__main__":
    unittest.main()

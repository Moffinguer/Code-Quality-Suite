"""Unit tests for engine/jsp_format.py.

Each page of tests/unit/jsp/ has its expected result: `<case>.out`, or `<case>.why` with the line
and the reason when it has to stay as it was.
"""

import os
import pathlib
import random
import re
import sys
import time
import unittest
from unittest import mock

sys.path.insert(0, os.path.join(os.path.dirname(__file__), "..", "..", "engine"))
import jsp_format as fmt
import jsp_lexer as jsp

HERE = pathlib.Path(__file__).parent
CASES = sorted(p.stem for p in (HERE / "jsp").glob("*.in"))
FORMATTED = [name for name in CASES if (HERE / "jsp" / f"{name}.out").exists()]
PIECES: tuple[bytes, ...] = (
    b"<div>",
    b"</div>",
    b"<%",
    b"%>",
    b"<% } %>",
    b"<% if (a) { %>",
    b"<% } else { %>",
    b"\n",
    b"  \n\t",
    b"\r\n",
    b" ",
    b"\t",
    b'"',
    b"<!--",
    b"-->",
    b"${",
    b"}",
    b"\\",
    b"\f",
    b"<pre>",
    b"</pre>",
    b"<li>",
    b"</p>",
    b"<c:set>",
    b"</c:set>",
    b"<",
    b"\xe9",
    b"<b/>",
)


def read(name):
    """Bytes of a fixture, with LF line ends whatever git did with them."""
    return (HERE / "jsp" / name).read_bytes().replace(b"\r\n", b"\n")


def formatted(page, **options):
    """Result of a page that has to be understood."""
    result = fmt.format_page(page, **options)
    assert result.problem is None, result.problem
    return result.data


def blocks(page):
    """Everything in a page that is not template text."""
    return [token.raw for token in jsp.lex(page).tokens if token.kind != jsp.TEXT]


class Fixtures(unittest.TestCase):
    """One small page per case."""

    def test_formatted(self):
        for name in FORMATTED:
            with self.subTest(name):
                want = read(f"{name}.out")
                self.assertEqual(formatted(read(f"{name}.in")).decode(), want.decode())
                self.assertEqual(formatted(want), want)

    def test_left_as_they_were(self):
        for name in sorted(set(CASES) - set(FORMATTED)):
            with self.subTest(name):
                page = read(f"{name}.in")
                result = fmt.format_page(page)
                self.assertEqual(result.data, page)
                self.assertEqual("{}: {}\n".format(*result.problem), read(f"{name}.why").decode())

    def test_encodings_and_line_ends(self):
        accents = "<p>\n   caf\u00e9 \u20ac\n</p>\n"
        for name in FORMATTED:
            page, want = (accents + read(f"{name}{end}").decode() for end in (".in", ".out"))
            want = want.replace("   caf", "  caf")
            if "<!DOCTYPE" in page or "header" in name or "footer" in name:
                continue
            for encoding, bom in (
                ("iso-8859-15", b""),
                ("cp1252", b""),
                ("utf-8", b"\xef\xbb\xbf"),
            ):
                for end in ("\n", "\r\n"):
                    with self.subTest(name, encoding=encoding, end=end):
                        old, new = (
                            bom + t.replace("\n", end).encode(encoding) for t in (page, want)
                        )
                        self.assertEqual(formatted(old), new)

    def test_mixed_line_ends_stay(self):
        self.assertEqual(formatted(b"<p> \r\na\t\n b \r\n</p>"), b"<p>\r\n  a\n  b\r\n</p>")

    def test_bytes_that_no_formatter_should_touch(self):
        for page, line in ((b"<p>\n\0</p>", 2), (b"<p>\r</p>", 1), ("<p>\n".encode("utf-16"), 1)):
            result = fmt.format_page(page)
            self.assertEqual((result.data, result.problem.line), (page, line))


class Options(unittest.TestCase):
    """The rules of the tool."""

    def test_indent(self):
        page = b"<ul>\n<li>\nx\n</li>\n</ul>"
        self.assertEqual(
            formatted(page, indent_size=4), b"<ul>\n    <li>\n        x\n    </li>\n</ul>"
        )
        self.assertEqual(formatted(page, use_tabs=True), b"<ul>\n\t<li>\n\t\tx\n\t</li>\n</ul>")

    def test_preserve_tags(self):
        page = b"<p>\n<my:code>\n a\n</my:code>\n</p>"
        self.assertEqual(
            formatted(page, preserve_tags=("my:*",)), b"<p>\n  <my:code>\n a\n</my:code>\n</p>"
        )
        orphan = b" a\n  b\n</code>"
        self.assertEqual(formatted(orphan), b" a\nb\n</code>")
        self.assertIsNotNone(fmt.format_page(orphan, preserve_tags=("Code",)).problem)


class Spaces(unittest.TestCase):
    """Spaces that touch no line break stay."""

    def test_ends_of_the_page(self):
        self.assertEqual(formatted(b"  <p>\na\n</p>  "), b"  <p>\n  a\n</p>  ")
        self.assertEqual(formatted(b"<p>a  b</p> <b> c </b>"), b"<p>a  b</p> <b> c </b>")
        self.assertEqual(formatted(b"<br> \n \t"), b"<br>\n")

    def test_deep_pages_do_not_fill_the_memory(self):
        page = b"<b>\n" * 100_000
        self.assertEqual(fmt.format_page(page).problem.reason, "tags nested too deep")

    def test_rows_closed_after_text_do_not_drift(self):
        row = b"x</td></tr><tr><td>\n"
        self.assertEqual(
            formatted(b"<table><tr><td>\n" + row * 4 + b"</td></tr></table>"),
            b"<table><tr><td>\n  " + row + (b"    " + row) * 3 + b"</td></tr></table>",
        )


class Safety(unittest.TestCase):
    """A wrong result is never returned."""

    PAGE = b"<p>\n<% a  %>\nb c\n</p>\n"

    def broken(self, *results):
        """Reason given for PAGE when the layout returns `results`, one per run."""
        with mock.patch.object(fmt._Layout, "run", side_effect=results):
            result = fmt.format_page(self.PAGE)
        self.assertEqual(result.data, self.PAGE)
        return result.problem.reason

    def test_checks(self):
        good = formatted(self.PAGE)
        self.assertIn("number of lines", self.broken(good + b"\n"))
        self.assertIn("other than indentation", self.broken(good.replace(b"b c", b"b  c")))
        self.assertIn("other than indentation", self.broken(good.replace(b"b c", b"b d")))
        self.assertIn("other than indentation", self.broken(b" " + good))
        self.assertIn("second run", self.broken(good, self.PAGE))

    def test_spaces_inside_a_block_are_noticed(self):
        page = b"<p>\n<%\na\n%>\n</p>"
        with mock.patch.object(fmt._Layout, "run", return_value=page.replace(b"\na", b"\n  a")):
            result = fmt.format_page(page)
        self.assertEqual((result.data, result.problem.line), (page, 2))
        self.assertIn("a block changed", result.problem.reason)

    def test_mutations(self):
        rng = random.Random(942)
        pages = [read(f"{name}.in") for name in FORMATTED]
        changed = 0
        for _ in range(6000):
            page = bytearray(rng.choice(pages))
            for _ in range(rng.randint(1, 4)):
                at = rng.randrange(len(page) + 1)
                if rng.random() < 0.3:
                    del page[at : at + rng.randint(1, 12)]
                else:
                    page[at:at] = rng.choice(PIECES)
            page = bytes(page)
            result = fmt.format_page(page)
            if result.problem:
                self.assertEqual(result.data, page)
                self.assertNotIn("check failed", result.problem.reason, page)
                continue
            changed += result.data != page
            self.assertEqual(
                re.sub(rb"(?<=\n)[ \t]+|[ \t]+(?=\r?\n)", b"", result.data),
                re.sub(rb"(?<=\n)[ \t]+|[ \t]+(?=\r?\n)", b"", page),
            )
            self.assertEqual(blocks(result.data), blocks(page))
            self.assertEqual(fmt.format_page(result.data), (result.data, None))
        self.assertGreater(changed, 1000)


class Speed(unittest.TestCase):
    """The limits are three times those of the spec, for slow machines."""

    def test_large_pages(self):
        unit = b"".join(read(f"{name}.in") for name in FORMATTED if name.startswith(("j08", "j09")))
        for size, limit in ((1_000_000, 3), (len(unit) * 1000 // unit.count(b"\n"), 0.3)):
            page = unit * (size // len(unit) + 1)
            started = time.perf_counter()
            formatted(page)
            self.assertLess(time.perf_counter() - started, limit, size)


if __name__ == "__main__":
    unittest.main()

"""Converter to Markdown: every type, tables, accents and the list of what was lost.

The documents are generated here. The PDF tests on real files need pdfplumber, which is only in
the converter image; they are skipped elsewhere.

python3 -m unittest discover -s tests/unit -v
"""

import importlib.util
import io
import os
import sys
import unittest
import zipfile
from unittest import mock

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
sys.path.insert(0, os.path.join(ROOT, "converter"))

import convert  # noqa: E402

W = 'xmlns:w="urn:w" xmlns:m="urn:m"'
P = 'xmlns:p="urn:p" xmlns:a="urn:a" xmlns:r="urn:o/relationships"'
S = 'xmlns="urn:s" xmlns:r="urn:o/relationships"'


def package(parts):
    """Return the bytes of a zip holding {name: text}."""
    out = io.BytesIO()
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as archive:
        for name, content in parts.items():
            archive.writestr(name, content)
    return out.getvalue()


def rels(*targets):
    """Return a relations part from (id, type, target) triples."""
    items = "".join(
        f'<Relationship Id="{i}" Type="urn:o/{t}" Target="{g}"/>' for i, t, g in targets
    )
    return f'<Relationships xmlns="urn:rels">{items}</Relationships>'


def paragraph(text, style=""):
    """Return a Word paragraph, optionally with a style."""
    props = f'<w:pPr><w:pStyle w:val="{style}"/></w:pPr>' if style else ""
    return f"<w:p>{props}<w:r><w:t>{text}</w:t></w:r></w:p>"


def docx(body, extra=None):
    """Return a Word document with that body, a localized heading style and optional parts."""
    heading = '<w:style w:styleId="Ttulo1"><w:name w:val="heading 1"/></w:style>'
    styles = f"<w:styles {W}>{heading}</w:styles>"
    parts = {
        "word/document.xml": f"<w:document {W}><w:body>{body}</w:body></w:document>",
        "word/styles.xml": styles,
    }
    return package({**parts, **(extra or {})})


def pdf(*pages):
    """Return a PDF file; each page is the text of its content stream."""
    count = len(pages)
    kids = " ".join(f"{4 + 2 * i} 0 R" for i in range(count))
    objects = [
        "<< /Type /Catalog /Pages 2 0 R >>",
        f"<< /Type /Pages /Kids [{kids}] /Count {count} >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
    ]
    for index, stream in enumerate(pages):
        objects.append(
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] "
            f"/Resources << /Font << /F1 3 0 R >> >> /Contents {5 + 2 * index} 0 R >>"
        )
        objects.append(f"<< /Length {len(stream.encode('cp1252'))} >>\nstream\n{stream}\nendstream")
    out, offsets = bytearray(b"%PDF-1.4\n"), []
    for number, body in enumerate(objects, 1):
        offsets.append(len(out))
        out += f"{number} 0 obj\n{body}\nendobj\n".encode("cp1252")
    start = len(out)
    out += f"xref\n0 {len(objects) + 1}\n0000000000 65535 f \n".encode()
    out += "".join(f"{o:010d} 00000 n \n" for o in offsets).encode()
    out += (
        f"trailer\n<< /Size {len(objects) + 1} /Root 1 0 R >>\nstartxref\n{start}\n%%EOF\n".encode()
    )
    return bytes(out)


def show(x, y, text):
    """Return the PDF operators that write text at a point."""
    return f"BT /F1 12 Tf {x} {y} Td ({text}) Tj ET\n"


class OfficeTest(unittest.TestCase):
    def test_docx_headings_lists_tables_accents(self):
        cell = "<w:tc>" + paragraph("{}") + "</w:tc>"
        rows = "".join(
            f"<w:tr>{cell.format(a)}{cell.format(b)}</w:tr>"
            for a, b in (("Año", "Niño"), ("2", "a|b"))
        )
        item = (
            '<w:p><w:pPr><w:numPr><w:ilvl w:val="0"/></w:numPr></w:pPr>'
            "<w:r><w:t>uno</w:t></w:r></w:p>"
        )
        text, lost = convert.convert(
            "docx", docx(paragraph("Introducción", "Ttulo1") + item + f"<w:tbl>{rows}</w:tbl>")
        )
        self.assertEqual(
            text, "# Introducción\n\n- uno\n\n| Año | Niño |\n| --- | --- |\n| 2 | a\\|b |\n"
        )
        self.assertEqual(lost, [])

    def test_docx_list_given_by_its_style(self):
        bullet = '<w:style w:styleId="Vieta"><w:name w:val="List Bullet"/><w:numPr/></w:style>'
        extra = {"word/styles.xml": f"<w:styles {W}>{bullet}</w:styles>"}
        text, _ = convert.convert("docx", docx(paragraph("uno", "Vieta"), extra))
        self.assertEqual(text, "- uno\n")

    def test_docx_reports_what_it_loses(self):
        extra = {
            "word/vbaProject.bin": "x",
            "word/media/image1.png": "x",
            "word/header1.xml": f"<w:hdr {W}>{paragraph('Confidencial')}</w:hdr>",
        }
        text, lost = convert.convert("docm", docx(paragraph("hola"), extra))
        self.assertIn("macros (not read, never run): 1", lost)
        self.assertIn("images or other media: 1", lost)
        self.assertIn("header texts: 1", lost)
        self.assertTrue(text.startswith(convert.NOTICE))
        self.assertNotIn("Confidencial", text)

    def test_document_type_is_refused(self):
        bomb = '<!DOCTYPE d [<!ENTITY a "a">]><w:document xmlns:w="urn:w"/>'
        with self.assertRaisesRegex(convert.RefusedError, "document type"):
            convert.convert("docx", package({"word/document.xml": bomb}))

    def test_huge_part_and_not_a_zip_are_refused(self):
        with (
            mock.patch.object(convert, "MAX_PART", 10),
            self.assertRaisesRegex(convert.RefusedError, "too much"),
        ):
            convert.convert("docx", docx(paragraph("x" * 100)))
        with self.assertRaisesRegex(convert.RefusedError, "Office"):
            convert.convert("xlsx", b"\xd0\xcf\x11\xe0 old format")

    def test_pptx_slides_in_order_with_tables_and_notes(self):
        def shape(text, kind=""):
            holder = f'<p:nvSpPr><p:nvPr><p:ph type="{kind}"/></p:nvPr></p:nvSpPr>' if kind else ""
            return (
                f"<p:sp>{holder}<p:txBody><a:p><a:r><a:t>{text}</a:t></a:r></a:p></p:txBody></p:sp>"
            )

        grid = (
            "<a:tbl><a:tr><a:tc><a:txBody><a:p><a:r><a:t>Café</a:t></a:r></a:p>"
            "</a:txBody></a:tc></a:tr></a:tbl>"
        )
        data = package(
            {
                "ppt/presentation.xml": f"<p:presentation {P}><p:sldIdLst>"
                '<p:sldId id="1" r:id="b"/>'
                '<p:sldId id="2" r:id="a"/></p:sldIdLst></p:presentation>',
                "ppt/_rels/presentation.xml.rels": rels(
                    ("a", "slide", "slides/a.xml"), ("b", "slide", "slides/b.xml")
                ),
                "ppt/slides/a.xml": f"<p:sld {P}>{shape('segunda')}{grid}</p:sld>",
                "ppt/slides/b.xml": f"<p:sld {P}>{shape('primera')}</p:sld>",
                "ppt/slides/_rels/b.xml.rels": rels(("n", "notesSlide", "../notesSlides/n.xml")),
                "ppt/notesSlides/n.xml": f"<p:notes {P}>{shape('3', 'sldNum')}"
                f"{shape('decir esto', 'body')}</p:notes>",
            }
        )
        text, lost = convert.convert("pptx", data)
        self.assertEqual(
            text,
            "## Slide 1\n\nprimera\n\nNotes:\n\ndecir esto\n\n"
            "## Slide 2\n\nsegunda\n\n| Café |\n| --- |\n",
        )
        self.assertEqual(lost, [])

    def test_xlsx_strings_dates_gaps_and_formulas(self):
        cells = (
            '<row><c r="A1" t="s"><v>0</v></c>'
            '<c r="C1" t="inlineStr"><is><t>Fecha</t></is></c></row>'
            '<row><c r="A2"><v>2.5</v></c><c r="B2"><f>A2*2</f></c>'
            '<c r="C2" s="1"><v>45292</v></c></row>'
        )
        data = package(
            {
                "xl/workbook.xml": f"<workbook {S}><sheets>"
                '<sheet name="Año" sheetId="1" state="visible" r:id="a"/></sheets></workbook>',
                "xl/_rels/workbook.xml.rels": rels(("a", "worksheet", "worksheets/s.xml")),
                "xl/sharedStrings.xml": f"<sst {S}><si><r><t>Núm</t></r>"
                "<r><t>ero</t></r></si></sst>",
                "xl/styles.xml": f'<styleSheet {S}><cellXfs><xf numFmtId="0"/>'
                '<xf numFmtId="14"/></cellXfs></styleSheet>',
                "xl/worksheets/s.xml": f"<worksheet {S}><sheetData>{cells}</sheetData></worksheet>",
            }
        )
        text, lost = convert.convert("xlsx", data)
        self.assertIn(
            "## Año\n\n| Número |  | Fecha |\n| --- | --- | --- |\n| 2.5 |  | 2024-01-01 |", text
        )
        self.assertEqual(lost, ["formulas with no stored result: 1"])


class TextTest(unittest.TestCase):
    def test_html_drops_scripts_and_keeps_tables(self):
        page = (
            '<html><head><meta charset="iso-8859-1"><style>p{}</style></head><body><h2>Título</h2>'
            "<script>alert(1)</script><p>Uno <a href='https://example.com/x'>enlace</a><br>dos</p>"
            "<ul><li>a<li>b</ul><table><tr><th>Ñ</th></tr><tr><td>é</td></tr></table>"
            "<img src=x></body></html>"
        )
        text, lost = convert.convert("html", page.encode("latin-1"))
        body = text.split("\n\n", 1)[1]
        self.assertEqual(
            body,
            "## Título\n\nUno [enlace](https://example.com/x)\ndos\n\n- a\n\n- b\n\n"
            "| Ñ |\n| --- |\n| é |\n",
        )
        self.assertEqual(lost, ["images: 1"])

    def test_csv_delimiters_and_encodings(self):
        text, lost = convert.convert("csv", 'nombre;nota\n"Peña; José";5\n'.encode("utf-8-sig"))
        self.assertEqual(text, "| nombre | nota |\n| --- | --- |\n| Peña; José | 5 |\n")
        self.assertEqual(lost, [])
        _, lost = convert.convert("csv", "a,b\ncañón,1\n".encode("cp1252"))
        self.assertIn("Windows-1252", lost[0])

    def test_text_binary_empty_and_unknown(self):
        self.assertEqual(convert.convert("txt", "línea\r\n".encode())[0], "línea\n")
        for kind, data, reason in (
            ("txt", b"\0\1", "binary"),
            ("txt", b" ", "no text"),
            ("exe", b"x", "unsupported"),
        ):
            with self.subTest(reason), self.assertRaisesRegex(convert.RefusedError, reason):
                convert.convert(kind, data)


class FakePage:
    """A pdfplumber page with given text lines and images and no table."""

    def __init__(self, lines, images=()):
        """Keep the content of the page."""
        self.lines, self.images = lines, list(images)

    def find_tables(self):
        """Return no table."""
        return []

    def filter(self, _keep):
        """Return the page itself: nothing is inside a table."""
        return self

    def extract_text_lines(self):
        """Return the lines in reading order."""
        return [{"top": top, "text": text} for top, text in enumerate(self.lines)]


class PdfPageTest(unittest.TestCase):
    def test_page_without_text_is_reported(self):
        losses = convert.Losses()
        self.assertEqual(convert.pdf_page(FakePage([], images=[1]), losses), "")
        self.assertEqual(convert.pdf_page(FakePage(["uno", "dos"]), losses), "uno\ndos")
        self.assertEqual(
            losses.lines(),
            ["images: 1", "pages with no text (scanned or drawn; there is no OCR): 1"],
        )


@unittest.skipUnless(
    importlib.util.find_spec("pdfplumber"), "pdfplumber is only in the converter image"
)
class PdfTest(unittest.TestCase):
    def test_text_table_accents_and_scanned_page(self):
        grid = "".join(f"100 {y} m 300 {y} l S\n" for y in (600, 580, 560))
        grid += "".join(f"{x} 600 m {x} 560 l S\n" for x in (100, 200, 300))
        cells = (
            show(105, 585, "Año")
            + show(205, 585, "Niño")
            + show(105, 565, "1")
            + show(205, 565, "café")
        )
        page = show(100, 700, "Introducción") + grid + cells + show(100, 500, "Fin")
        text, lost = convert.convert("pdf", pdf(page, "100 100 200 200 re f\n"))
        grid_text = "| Año | Niño |\n| --- | --- |\n| 1 | café |"
        self.assertIn(f"Introducción\n\n{grid_text}\n\nFin", text)
        self.assertEqual(lost, ["pages with no text (scanned or drawn; there is no OCR): 1"])

    def test_damaged_pdf_is_refused(self):
        with self.assertRaisesRegex(convert.RefusedError, "PDF"):
            convert.convert("pdf", b"%PDF-1.4 nonsense")


if __name__ == "__main__":
    unittest.main()

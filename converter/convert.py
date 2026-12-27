"""convert.py KIND: one untrusted document on stdin, its text as Markdown on stdout.

KIND is the extension of the document (see CONVERTERS). Nothing inside the document is run: the
office formats are read as zipped XML and only PDF needs a library (pdfplumber). What the text
does not hold is listed on stderr and at the top of the output. Exit: 0 converted, 1 refused.
"""

import csv
import io
import posixpath
import re
import sys
import zipfile
from collections import Counter
from datetime import datetime, timedelta
from functools import partial
from html.parser import HTMLParser
from xml.etree import ElementTree

MAX_OUTPUT = 20 * 1024 * 1024
MAX_PART = 64 * 1024 * 1024
MAX_ARCHIVE = 256 * 1024 * 1024
MAX_CELLS = 1_000_000
NOTICE = "> Converter notice, this text is not the whole document:"
DATE_FORMATS = set(range(14, 23)) | set(range(45, 48))
CONTENT_PARTS = (
    ("vbaProject.bin", "macros (not read, never run)"),
    ("/embeddings/", "embedded files"),
    ("/media/", "images or other media"),
    ("/charts/chart", "charts"),
    ("/diagrams/data", "diagrams"),
)


class RefusedError(Exception):
    """The document cannot be converted; the message says why."""


class Losses:
    """What the conversion leaves out, each kind counted once."""

    def __init__(self):
        """Start with nothing lost."""
        self.counts = Counter()

    def add(self, what, count=1):
        """Count something that the text does not hold.

        Args:
            what: the description shown to the user.
            count: how many of them.
        """
        if count:
            self.counts[what] += count

    def lines(self):
        """Return the losses as sorted lines, "what: count"."""
        return [f"{what}: {count}" for what, count in sorted(self.counts.items())]


def decode(data, losses):
    """Decode a text file.

    Args:
        data: the bytes of the file.
        losses: collects the doubt about the encoding.

    Returns:
        The text: by its byte order mark, else UTF-8, else Windows-1252.

    Raises:
        RefusedError: when the bytes are binary.
    """
    if data.startswith((b"\xff\xfe", b"\xfe\xff")):
        return data.decode("utf-16", "replace")
    if b"\0" in data:
        raise RefusedError("this is a binary file, not text")
    try:
        return data.decode("utf-8-sig")
    except UnicodeDecodeError:
        losses.add("text not in UTF-8, read as Windows-1252 (check the accents)")
        return data.decode("cp1252", "replace")


def table(rows):
    """Render rows of cells as a Markdown table whose first row is the header.

    Args:
        rows: lists of strings, possibly of different lengths.

    Returns:
        The table, or "" without any cell.

    Raises:
        RefusedError: when the table has more than MAX_CELLS cells.
    """
    width = max((len(row) for row in rows), default=0)
    if not width:
        return ""
    if width * len(rows) > MAX_CELLS:
        raise RefusedError(f"a table has more than {MAX_CELLS} cells")
    lines = []
    for row in rows:
        cells = [" ".join(str(c).split()).replace("|", "\\|") for c in row]
        lines.append("| " + " | ".join(cells + [""] * (width - len(cells))) + " |")
    lines.insert(1, "|" + " --- |" * width)
    return "\n".join(lines)


class Package:
    """An office document: a zip of XML parts, read with limits because it is not trusted."""

    def __init__(self, data, losses):
        """Open the package and record what it holds that is never read.

        Args:
            data: the bytes of the file.
            losses: collects macros, media and the other skipped parts.

        Raises:
            RefusedError: when it is not a zip, is encrypted or expands too much.
        """
        try:
            self.zip = zipfile.ZipFile(io.BytesIO(data))
        except zipfile.BadZipFile as error:
            raise RefusedError(
                "not a valid Office file (password protected or old format?)"
            ) from error
        infos = self.zip.infolist()
        if sum(i.file_size for i in infos) > MAX_ARCHIVE or any(
            i.file_size > MAX_PART for i in infos
        ):
            raise RefusedError("the file expands to too much data")
        self.names = {i.filename for i in infos}
        for name in self.names:
            for mark, what in CONTENT_PARTS:
                if mark in "/" + name and not name.endswith((".rels", "/")):
                    losses.add(what)

    def xml(self, name):
        """Parse one part.

        Args:
            name: the path of the part inside the zip.

        Returns:
            Its root element, or None when the package has no such part.

        Raises:
            RefusedError: when the part is damaged or declares a document type (entity attacks).
        """
        if name not in self.names:
            return None
        try:
            data = self.zip.read(name)
            if b"<!DOCTYPE" in data or b"\0<\0!\0D" in data:
                raise RefusedError(f"{name} declares a document type")
            return ElementTree.fromstring(data)
        except (
            ElementTree.ParseError,
            zipfile.BadZipFile,
            RuntimeError,
            NotImplementedError,
        ) as error:
            raise RefusedError(f"{name} cannot be read: {error}") from error

    def required(self, name):
        """Like xml, but the part must exist.

        Raises:
            RefusedError: when the package has no such part.
        """
        root = self.xml(name)
        if root is None:
            raise RefusedError(f"{name} is missing: is the extension right?")
        return root

    def rels(self, part):
        """Return the relations of a part as {id: (type, target path inside the zip)}.

        Args:
            part: the path of the part inside the zip.
        """
        folder, name = posixpath.split(part)
        root = self.xml(posixpath.join(folder, "_rels", name + ".rels"))
        out = {}
        for rel in root if root is not None else []:
            target = rel.get("Target", "")
            path = (
                target[1:]
                if target.startswith("/")
                else posixpath.normpath(posixpath.join(folder, target))
            )
            out[rel.get("Id")] = (rel.get("Type", "").rsplit("/", 1)[-1], path)
        return out


def local(name):
    """Return an XML tag or attribute name without its namespace."""
    return name.rsplit("}", 1)[-1]


def attr(element, name):
    """Return the attribute of that local name, whatever its namespace, or "".

    Args:
        element: an XML element.
        name: the local name of the attribute.
    """
    return next((v for k, v in element.attrib.items() if local(k) == name), "")


def rel_id(element):
    """Return the relation id (r:id) of an element, which may also have a plain id, or ""."""
    return next((v for k, v in element.attrib.items() if k.endswith("relationships}id")), "")


def walk(element):
    """Yield the element and its descendants, without the duplicate branch of alternate content."""
    yield element
    for child in element:
        if local(child.tag) != "Fallback":
            yield from walk(child)


def find(element, name):
    """Return the descendants (the element included) of that local name."""
    return [e for e in walk(element) if local(e.tag) == name]


def run_text(element):
    """Return the visible text of a paragraph or cell: text runs, tabs and line breaks."""
    out = []
    for node in walk(element):
        tag = local(node.tag)
        if tag == "t":
            out.append(node.text or "")
        elif tag == "tab" and not attr(node, "pos"):
            out.append("\t")
        elif tag in ("br", "cr"):
            out.append("\n")
    return "".join(out)


def word_styles(package):
    """Return {style id: Markdown prefix} of the heading and list styles of a Word document."""
    root = package.xml("word/styles.xml")
    out = {}
    for style in find(root, "style") if root is not None else []:
        names = [attr(n, "val").lower() for n in find(style, "name")]
        level = re.fullmatch(r"heading ([1-6])|(title)", names[0] if names else "")
        if level:
            out[attr(style, "styleId")] = "#" * int(level.group(1) or 1) + " "
        elif find(style, "numPr"):
            out[attr(style, "styleId")] = "- "
    return out


def word_blocks(element, styles):
    """Return the Markdown blocks of the body of a Word document.

    Args:
        element: the body, or a content control inside it.
        styles: the prefixes of word_styles.
    """
    blocks = []
    for child in element:
        tag = local(child.tag)
        if tag == "p":
            text = run_text(child).strip()
            if not text:
                continue
            prefix = next(
                (styles[attr(s, "val")] for s in find(child, "pStyle") if attr(s, "val") in styles),
                "",
            )
            if not prefix and find(child, "numPr"):
                level = next((attr(i, "val") for i in find(child, "ilvl")), "0")
                prefix = "  " * int(level if level.isdigit() else 0) + "- "
            blocks.append(prefix + text)
        elif tag == "tbl":
            rows = [
                [" ".join(run_text(p) for p in find(cell, "p")) for cell in find_direct(row, "tc")]
                for row in find_direct(child, "tr")
            ]
            blocks.append(table(rows))
        elif tag != "Fallback":
            blocks += word_blocks(child, styles)
    return blocks


def find_direct(element, name):
    """Return the nearest descendants of that local name, not looking inside them."""
    out = []
    for child in element:
        if local(child.tag) == name:
            out.append(child)
        elif local(child.tag) != "Fallback":
            out += find_direct(child, name)
    return out


def from_docx(data, losses):
    """Convert a Word document.

    Args:
        data: the bytes of the file.
        losses: collects what is left out.

    Returns:
        The Markdown text.

    Raises:
        RefusedError: see Package.
    """
    package = Package(data, losses)
    body = package.required("word/document.xml")
    losses.add("equations", len(find(body, "oMath")))
    for name in sorted(package.names):
        part = re.fullmatch(r"word/(header|footer|footnotes|endnotes|comments)\d*\.xml", name)
        if part and run_text(package.xml(name)).strip():
            losses.add(f"{part.group(1).rstrip('s')} texts")
    return "\n\n".join(word_blocks(body, word_styles(package)))


def slide_blocks(root):
    """Return the text and the tables of a slide, in the order of the file."""
    blocks = []
    for child in root:
        tag = local(child.tag)
        if tag == "txBody":
            lines = [run_text(p).strip() for p in find(child, "p")]
            blocks.append("\n".join(line for line in lines if line))
        elif tag == "tbl":
            rows = [
                [" ".join(run_text(p) for p in find(cell, "p")) for cell in find_direct(row, "tc")]
                for row in find_direct(child, "tr")
            ]
            blocks.append(table(rows))
        elif tag != "Fallback":
            blocks += slide_blocks(child)
    return [b for b in blocks if b]


def from_pptx(data, losses):
    """Convert a presentation: one section per slide, with its speaker notes.

    Args:
        data: the bytes of the file.
        losses: collects what is left out.

    Returns:
        The Markdown text.

    Raises:
        RefusedError: see Package.
    """
    package = Package(data, losses)
    main = "ppt/presentation.xml"
    root = package.required(main)
    rels = package.rels(main)
    blocks = []
    for number, slide in enumerate(find(root, "sldId"), 1):
        part = rels.get(rel_id(slide), ("", ""))[1]
        content = slide_blocks(package.required(part))
        notes = []
        for kind, target in package.rels(part).values():
            if kind == "notesSlide":
                for shape in find(package.required(target), "sp"):
                    if any(attr(p, "type") == "body" for p in find(shape, "ph")):
                        notes += slide_blocks(shape)
        if content or notes:
            blocks += [f"## Slide {number}", *content]
        if notes:
            blocks += ["Notes:", *notes]
    return "\n\n".join(blocks)


def date_styles(package):
    """Return the indexes of the cell styles of a workbook that show a date or a time.

    Args:
        package: the open workbook.

    Returns:
        Two sets of style indexes: dates, and other number formats.
    """
    root = package.xml("xl/styles.xml")
    dates, others = set(), set()
    if root is None:
        return dates, others
    custom = {attr(f, "numFmtId"): attr(f, "formatCode") for f in find(root, "numFmt")}
    for group in find_direct(root, "cellXfs"):
        for index, style in enumerate(find_direct(group, "xf")):
            number = attr(style, "numFmtId") or "0"
            code = re.sub(r'"[^"]*"|\[[^\]]*\]|\\.', "", custom.get(number, ""))
            if int(number) in DATE_FORMATS or re.search("[dmyhs]", code, re.IGNORECASE):
                dates.add(index)
            elif number != "0":
                others.add(index)
    return dates, others


def as_date(value, date1904):
    """Return a spreadsheet serial number as an ISO date, time or both.

    Args:
        value: the serial number as text.
        date1904: whether the workbook counts from 1904.

    Returns:
        The text, or the value itself when it is no valid date.
    """
    try:
        number = float(value)
        moment = datetime(1904, 1, 1) if date1904 else datetime(1899, 12, 30)
        moment += timedelta(seconds=round(number * 86400))
    except (ValueError, OverflowError):
        return value
    if 0 <= number < 1:
        return moment.strftime("%H:%M:%S")
    return moment.strftime("%Y-%m-%d" if number == int(number) else "%Y-%m-%d %H:%M:%S")


def column(reference):
    """Return the zero-based column of a cell reference such as "AB12", or None."""
    letters = re.match("[A-Z]{1,3}", reference)
    if not letters:
        return None
    number = 0
    for letter in letters.group():
        number = number * 26 + ord(letter) - ord("A") + 1
    return number - 1


def cell_value(cell, shared, styles, date1904, losses):
    """Return the text of one spreadsheet cell.

    Args:
        cell: the XML of the cell.
        shared: the shared strings of the workbook.
        styles: the result of date_styles.
        date1904: whether the workbook counts from 1904.
        losses: collects formulas without a stored value and dropped number formats.

    Raises:
        RefusedError: when the cell points outside the shared strings.
    """
    kind = attr(cell, "t")
    value = next((v.text or "" for v in find_direct(cell, "v")), "")
    style = int(attr(cell, "s") or 0)
    if kind == "inlineStr":
        return run_text(cell)
    if not value:
        losses.add("formulas with no stored result", len(find_direct(cell, "f")))
        return ""
    if kind == "s":
        if not value.isdigit() or int(value) >= len(shared):
            raise RefusedError("a cell points to a missing shared string")
        return shared[int(value)]
    if kind == "b":
        return "TRUE" if value == "1" else "FALSE"
    if kind in ("", "n") and style in styles[0]:
        return as_date(value, date1904)
    if kind in ("", "n") and style in styles[1]:
        losses.add("number formats (values shown as stored, e.g. 50% as 0.5)")
    return value


def sheet_rows(root, read_cell):
    """Return the non-empty rows of a sheet as lists of strings.

    Args:
        root: the XML of the sheet.
        read_cell: gives the text of a cell.

    Raises:
        RefusedError: when the sheet has more than MAX_CELLS cells.
    """
    rows, cells = [], 0
    for row in find(root, "row"):
        values = {}
        for position, cell in enumerate(find_direct(row, "c")):
            value = read_cell(cell)
            if value:
                at = column(attr(cell, "r"))
                values[position if at is None else at] = value
        if values:
            width = max(values) + 1
            cells += width
            if cells > MAX_CELLS:
                raise RefusedError(f"a sheet has more than {MAX_CELLS} cells")
            rows.append([values.get(i, "") for i in range(width)])
    return rows


def from_xlsx(data, losses):
    """Convert a workbook: one table per sheet, hidden sheets included and marked.

    Args:
        data: the bytes of the file.
        losses: collects what is left out.

    Returns:
        The Markdown text.

    Raises:
        RefusedError: see Package, cell_value and sheet_rows.
    """
    package = Package(data, losses)
    main = "xl/workbook.xml"
    root = package.required(main)
    rels = package.rels(main)
    strings = package.xml("xl/sharedStrings.xml")
    shared = []
    for item in find_direct(strings, "si") if strings is not None else []:
        # why: rPh holds the phonetic reading of East Asian text, which is not part of the value
        parts = [c for c in item if local(c.tag) != "rPh"]
        shared.append("".join(run_text(part) for part in parts))
    styles = date_styles(package)
    date1904 = any(attr(p, "date1904") in ("1", "true") for p in find(root, "workbookPr"))
    read_cell = partial(cell_value, shared=shared, styles=styles, date1904=date1904, losses=losses)
    blocks = []
    for sheet in find(root, "sheet"):
        part = rels.get(rel_id(sheet), ("", ""))[1]
        rows = sheet_rows(package.required(part), read_cell)
        if rows:
            hidden = " (hidden)" if attr(sheet, "state") in ("hidden", "veryHidden") else ""
            blocks += [f"## {attr(sheet, 'name')}{hidden}", table(rows)]
    return "\n\n".join(blocks)


class Html(HTMLParser):
    """Collect the visible text of a page as Markdown blocks; scripts and styles are dropped."""

    BLOCKS = frozenset(
        {
            "p",
            "div",
            "section",
            "article",
            "header",
            "footer",
            "nav",
            "main",
            "aside",
            "form",
            "ul",
            "ol",
            "blockquote",
            "dl",
            "dt",
            "dd",
            "figure",
            "figcaption",
            "body",
            "hr",
            "title",
        }
    )
    HIDDEN = frozenset({"script", "style", "template"})
    EMBEDDED = frozenset({"svg", "canvas", "iframe", "object", "video", "audio"})

    def __init__(self, losses):
        """Start an empty page.

        Args:
            losses: collects images and embedded content.
        """
        super().__init__(convert_charrefs=True)
        self.losses = losses
        self.blocks, self.buffer, self.tables, self.links, self.lists = [], [], [], [], []
        self.prefix, self.hidden, self.pre = "", 0, False

    def flush(self):
        """End the current block and append it, unless it is inside a table cell."""
        if self.tables:
            self.buffer.append(" ")
            return
        text = "".join(self.buffer)
        self.buffer = []
        if not self.pre:
            text = "\n".join(" ".join(line.split()) for line in text.split("\x01")).strip()
        if text:
            self.blocks.append(self.prefix + text)
            self.prefix = ""

    def handle_starttag(self, tag, attrs):
        """Open a block, list, table, link or image (HTMLParser callback)."""
        values = {k: v or "" for k, v in attrs}
        if tag in self.HIDDEN:
            self.hidden += 1
        elif tag in self.BLOCKS or tag in ("li", "pre", "table") or re.fullmatch("h[1-6]", tag):
            self.open_block(tag)
        elif tag in ("tr", "td", "th"):
            self.open_cell(tag)
        else:
            self.open_inline(tag, values)

    def open_block(self, tag):
        """Start a heading, paragraph, list, list item, preformatted block or table."""
        self.flush()
        if tag[0] == "h" and tag[1:].isdigit():
            self.prefix = "#" * int(tag[1]) + " "
        elif tag in ("ul", "ol"):
            self.lists.append(tag)
        elif tag == "li":
            self.prefix = "  " * max(len(self.lists) - 1, 0) + (
                "1. " if self.lists[-1:] == ["ol"] else "- "
            )
        elif tag == "pre":
            self.pre = True
        elif tag == "table":
            self.tables.append([])

    def open_cell(self, tag):
        """Start a table row or cell; a cell without a row gets one."""
        if not self.tables:
            return
        if tag == "tr" or not self.tables[-1]:
            self.tables[-1].append([])
        if tag != "tr":
            self.buffer = []

    def open_inline(self, tag, values):
        """Handle a line break, link, image or embedded object.

        Args:
            tag: the element name.
            values: its attributes.
        """
        if tag == "br":
            self.buffer.append("\n" if self.pre else "\x01")
        elif tag == "a":
            self.links.append((values.get("href", ""), len(self.buffer)))
        elif tag == "img":
            self.losses.add("images")
            if values.get("alt"):
                self.buffer.append(f"[image: {values['alt']}]")
        elif tag in self.EMBEDDED:
            self.losses.add("embedded content (drawings, frames, media)")

    def handle_endtag(self, tag):
        """Close what handle_starttag opened (HTMLParser callback)."""
        if tag in self.HIDDEN:
            self.hidden = max(self.hidden - 1, 0)
        elif tag in ("td", "th") and self.tables and self.tables[-1]:
            self.tables[-1][-1].append("".join(self.buffer).replace("\x01", " "))
            self.buffer = []
        elif tag == "table" and self.tables:
            rows = [row for row in self.tables.pop() if row]
            if self.tables:
                self.buffer.append(" ".join(" ".join(row) for row in rows))
            else:
                self.buffer = []
                self.blocks += [b for b in [table(rows)] if b]
        elif tag == "pre" and self.pre:
            text = "".join(self.buffer).strip("\n")
            self.buffer, self.pre = [], False
            if text:
                self.blocks.append(f"```\n{text}\n```")
        elif tag == "a" and self.links:
            href, start = self.links.pop()
            label = "".join(self.buffer[start:]).strip()
            if label and re.match(r"(https?|mailto):", href):
                self.buffer[start:] = [f"[{label}]({href})"]
        elif tag in self.BLOCKS or tag == "li" or re.fullmatch("h[1-6]", tag):
            self.flush()
            if tag in ("ul", "ol") and self.lists:
                self.lists.pop()

    def handle_data(self, data):
        """Keep the text that a reader would see (HTMLParser callback)."""
        if not self.hidden:
            self.buffer.append(data)


def from_html(data, losses):
    """Convert a web page.

    Args:
        data: the bytes of the file.
        losses: collects what is left out.

    Returns:
        The Markdown text.

    Raises:
        RefusedError: when the bytes are binary.
    """
    declared = re.search(rb"<meta[^>]+charset\s*=\s*[\"']?([\w-]+)", data[:4096], re.IGNORECASE)
    text = None
    if declared and not declared.group(1).lower().startswith(b"utf"):
        try:
            text = data.decode(declared.group(1).decode("ascii"))
        except (LookupError, UnicodeDecodeError):
            text = None
    page = Html(losses)
    page.feed(decode(data, losses) if text is None else text)
    page.close()
    while page.tables:
        page.handle_endtag("table")
    page.flush()
    return "\n\n".join(page.blocks)


def from_csv(data, losses):
    """Convert comma, semicolon, tab or bar separated values into one table.

    Args:
        data: the bytes of the file.
        losses: collects the doubt about the encoding.

    Returns:
        The Markdown table.

    Raises:
        RefusedError: when the file is binary or not valid CSV.
    """
    text = decode(data, losses)
    csv.field_size_limit(MAX_OUTPUT)
    try:
        dialect = csv.Sniffer().sniff(text[:65536], delimiters=",;\t|")
        delimiter = dialect.delimiter
    except csv.Error:
        first = text.split("\n", 1)[0]
        delimiter = max(",;\t|", key=first.count)
    try:
        return table(
            [row for row in csv.reader(io.StringIO(text, newline=""), delimiter=delimiter) if row]
        )
    except csv.Error as error:
        raise RefusedError(f"not valid CSV: {error}") from error


def from_text(data, losses):
    """Return a plain text file as it is, in UTF-8.

    Raises:
        RefusedError: when the file is binary.
    """
    return decode(data, losses).replace("\r\n", "\n")


def pdf_page(page, losses):
    """Return the text and the tables of one PDF page, from top to bottom.

    Args:
        page: a pdfplumber page.
        losses: collects images and pages without text.
    """
    tables = page.find_tables()
    boxes = [t.bbox for t in tables]

    def outside(item):
        """Tell whether a page object is not inside any table."""
        if item.get("object_type") != "char":
            return True
        x, y = (item["x0"] + item["x1"]) / 2, (item["top"] + item["bottom"]) / 2
        return not any(b[0] <= x <= b[2] and b[1] <= y <= b[3] for b in boxes)

    items = [
        (line["top"], False, line["text"]) for line in page.filter(outside).extract_text_lines()
    ]
    items += [
        (t.bbox[1], True, table([[c or "" for c in row] for row in t.extract()])) for t in tables
    ]
    losses.add("images", len(page.images))
    if not any(text for _, _, text in items):
        losses.add("pages with no text (scanned or drawn; there is no OCR)")
    blocks, lines = [], []
    for _, is_table, text in sorted(items, key=lambda item: item[0]):
        if is_table:
            blocks += ["\n".join(lines), text]
            lines = []
        else:
            lines.append(text)
    return "\n\n".join(b for b in [*blocks, "\n".join(lines)] if b)


def from_pdf(data, losses):
    """Convert a PDF.

    Args:
        data: the bytes of the file.
        losses: collects what is left out.

    Returns:
        The Markdown text.

    Raises:
        RefusedError: when the file is damaged or needs a password.
    """
    import pdfplumber  # noqa: PLC0415

    pages = []
    try:
        with pdfplumber.open(io.BytesIO(data)) as pdf:
            for page in pdf.pages:
                pages.append(pdf_page(page, losses))
                page.close()
    except (RefusedError, MemoryError):
        raise
    except Exception as error:  # why: the parser raises many unrelated types on a damaged file
        raise RefusedError(
            f"the PDF cannot be read (damaged or password protected): {type(error).__name__}"
        ) from error
    text = "\n\n".join(p for p in pages if p)
    if "(cid:" in text:
        losses.add("characters that the fonts of the PDF do not map to text", text.count("(cid:"))
    return text


CONVERTERS = {
    "pdf": from_pdf,
    "docx": from_docx,
    "docm": from_docx,
    "pptx": from_pptx,
    "pptm": from_pptx,
    "xlsx": from_xlsx,
    "xlsm": from_xlsx,
    "html": from_html,
    "htm": from_html,
    "csv": from_csv,
    "tsv": from_csv,
    "txt": from_text,
}


def convert(kind, data):
    """Convert one document.

    Args:
        kind: its extension in lower case, a key of CONVERTERS.
        data: the bytes of the file.

    Returns:
        The Markdown text, headed by the losses, and the list of losses.

    Raises:
        RefusedError: for an unknown kind or an unreadable, empty or oversized document.
    """
    if kind not in CONVERTERS:
        raise RefusedError(f"unsupported type .{kind} (supported: {', '.join(sorted(CONVERTERS))})")
    losses = Losses()
    text = CONVERTERS[kind](data, losses)
    text = "".join(c for c in text if c in "\n\t" or c.isprintable() or c.isspace()).strip()
    lost = losses.lines()
    if not text:
        raise RefusedError("no text found" + (f" ({'; '.join(lost)})" if lost else ""))
    if lost:
        text = "\n".join([NOTICE, *(f"> - {line}" for line in lost)]) + "\n\n" + text
    if len(text.encode("utf-8", "replace")) > MAX_OUTPUT:
        raise RefusedError(f"the text is larger than {MAX_OUTPUT // 1024 // 1024} MB")
    return text + "\n", lost


def main(argv):
    """Read the document from stdin and write the Markdown to stdout.

    Args:
        argv: the extension of the document.

    Returns:
        0 when converted; 1 when refused, with the reason on stderr.
    """
    try:
        text, lost = convert(argv[0].lower() if argv else "", sys.stdin.buffer.read())
    except RefusedError as error:
        print(f"refused: {error}", file=sys.stderr)
        return 1
    except MemoryError:
        print("refused: the document needs more memory than the limit", file=sys.stderr)
        return 1
    except (RecursionError, ValueError, KeyError, IndexError, OverflowError) as error:
        print(f"refused: the document is damaged: {type(error).__name__}", file=sys.stderr)
        return 1
    for line in lost:
        print(f"lost: {line}", file=sys.stderr)
    sys.stdout.buffer.write(text.encode("utf-8", "replace"))
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv[1:]))

#!/usr/bin/env python3
"""Build EPUBs and a SQLite search index while preserving Word footnotes.

Page anchors are based only on explicit Word page breaks; they are not guaranteed
to match printed PDF folios. Verify page assignments against the reference PDF.
"""
from __future__ import annotations
import argparse, html, json, re, shutil, sqlite3, subprocess, tempfile, unicodedata, zipfile
from pathlib import Path
from xml.etree import ElementTree as ET
from docx import Document
from docx.oxml.ns import qn
from ebooklib import epub

W_NS = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"
FN_TOKEN = re.compile(r"@@FN:(\d+)@@")

def normalize_arabic(value: str) -> str:
    value = unicodedata.normalize("NFKC", value)
    value = re.sub(r"[\u064B-\u065F\u0670]", "", value).replace("\u0640", "")
    value = re.sub("[إأآٱ]", "ا", value).replace("ى", "ي")
    value = re.sub(r"صلوة", "صلاة", value).replace("ة", "ه")
    return re.sub(r"\s+", " ", value).strip().casefold()

def convert_doc(source: Path, destination: Path):
    office = shutil.which("soffice") or shutil.which("libreoffice")
    if not office:
        raise RuntimeError("تحويل DOC يتطلب LibreOffice/soffice")
    with tempfile.TemporaryDirectory() as tmp:
        p = subprocess.run([office, "--headless", "--convert-to", "docx", "--outdir", tmp, str(source)],
                           capture_output=True, text=True, timeout=240)
        converted = Path(tmp) / (source.stem + ".docx")
        if p.returncode or not converted.exists():
            raise RuntimeError(p.stderr or p.stdout or "فشل تحويل DOC")
        shutil.copy2(converted, destination)

def load_footnotes(path: Path) -> dict[int, str]:
    """Read the separate Word footnotes part; ignore separator records (-1/-2)."""
    try:
        with zipfile.ZipFile(path) as archive:
            raw = archive.read("word/footnotes.xml")
    except (KeyError, zipfile.BadZipFile):
        return {}
    root = ET.fromstring(raw)
    notes = {}
    for node in root.findall(f".//{W_NS}footnote"):
        raw_id = node.get(W_NS + "id")
        if raw_id is None or int(raw_id) < 0:
            continue
        text = "".join(part.text or "" for part in node.iter(W_NS + "t")).strip()
        if text:
            notes[int(raw_id)] = text
    return notes

def paragraph_pages(p):
    """Return text chunks, preserving footnote reference positions as stable tokens."""
    chunks = [""]
    for node in p._p.iter():
        if node.tag in (W_NS + "t", W_NS + "delText"):
            chunks[-1] += node.text or ""
        elif node.tag == W_NS + "footnoteReference":
            note_id = node.get(W_NS + "id")
            if note_id is not None and int(note_id) >= 0:
                chunks[-1] += f"@@FN:{int(note_id)}@@"
        elif node.tag == W_NS + "br" and node.get(qn("w:type")) == "page":
            chunks.append("")
    return chunks

def extract_pages(path: Path):
    from docx.text.paragraph import Paragraph
    from docx.table import Table
    doc = Document(str(path))
    pages = [[]]
    footnotes = load_footnotes(path)
    page_note_ids = [set()]

    def add_paragraph(p):
        chunks = paragraph_pages(p)
        for idx, chunk in enumerate(chunks):
            if chunk.strip():
                tag = "h" if p.style and p.style.name.lower().startswith("heading") else "p"
                pages[-1].append((tag, chunk.strip()))
                page_note_ids[-1].update(int(v) for v in FN_TOKEN.findall(chunk) if int(v) in footnotes)
            if idx < len(chunks) - 1:
                pages.append([])
                page_note_ids.append(set())

    # Preserve document order, including paragraphs nested in tables.
    for child in doc.element.body.iterchildren():
        if child.tag == W_NS + "p":
            add_paragraph(Paragraph(child, doc))
        elif child.tag == W_NS + "tbl":
            table = Table(child, doc)
            for row in table.rows:
                for cell in row.cells:
                    for paragraph in cell.paragraphs:
                        add_paragraph(paragraph)

    # Append each referenced note once at the end of its source page.
    for blocks, note_ids in zip(pages, page_note_ids):
        for note_id in sorted(note_ids):
            blocks.append(("footnote", f"{note_id}||{footnotes[note_id]}"))
    while len(pages) > 1 and not pages[-1]:
        pages.pop()
    return doc, pages

def render_block(tag: str, value: str, page_number: int) -> str:
    if tag == "footnote":
        raw_id, note_text = value.split("||", 1)
        note_id = int(raw_id)
        return (f'<aside epub:type="footnote" class="footnote" id="fn-{page_number}-{note_id}">'
                f'<span class="footnote-number">{note_id}</span> {html.escape(note_text)} '
                f'<a class="footnote-back" href="#fnref-{page_number}-{note_id}" '
                f'aria-label="العودة إلى موضع الحاشية">↩</a></aside>')
    escaped = html.escape(value)
    escaped = FN_TOKEN.sub(
        lambda match: (f'<a epub:type="noteref" class="footnote-ref" '
                       f'id="fnref-{page_number}-{int(match.group(1))}" '
                       f'href="#fn-{page_number}-{int(match.group(1))}">'
                       f'[{int(match.group(1))}]</a>'),
        escaped,
    )
    return f"<{tag}>{escaped}</{tag}>"

def build_epub(number: int, pages, title: str, out: Path):
    book = epub.EpubBook()
    book.set_identifier(f"fiqh-volume-{number}")
    book.set_title(title)
    book.set_language("ar")
    css = epub.EpubItem(
        uid="style", file_name="style/book.css", media_type="text/css",
        content=("html,body{direction:rtl;text-align:right}body{line-height:1.9;font-family:serif}"
                 "p{margin:.4em 0}.footnote{font-size:.88em;border-top:1px solid #aaa;"
                 "margin-top:1.2em;padding-top:.5em}.footnote-ref{font-size:.78em;"
                 "vertical-align:super;text-decoration:none}.footnote-number{font-weight:bold}"
                 ".footnote-back{padding-inline-start:.5em;text-decoration:none}"),
    )
    book.add_item(css)
    chapters = []
    for n, blocks in enumerate(pages, 1):
        content = "".join(render_block(tag, txt, n) for tag, txt in blocks)
        xhtml = (
            '<?xml version="1.0" encoding="utf-8"?>'
            '<html xmlns="http://www.w3.org/1999/xhtml" '
            'xmlns:epub="http://www.idpf.org/2007/ops" lang="ar" xml:lang="ar" dir="rtl">'
            f'<head><title>{html.escape(title)} - {n}</title>'
            '<link rel="stylesheet" type="text/css" href="style/book.css"/></head>'
            f'<body dir="rtl" lang="ar"><a id="page-{n}"></a>{content}</body></html>'
        )
        chapter = epub.EpubHtml(title=f"الصفحة {n}", file_name=f"page{n:04d}.xhtml", lang="ar")
        chapter.content = xhtml
        chapter.add_item(css)
        book.add_item(chapter)
        chapters.append(chapter)
    book.toc = tuple(chapters)
    book.spine = ["nav", *chapters]
    book.add_item(epub.EpubNcx())
    book.add_item(epub.EpubNav())
    target = out / f"Alfiqh_{number}.epub"
    epub.write_epub(str(target), book)
    tmp = target.with_suffix(".tmp")
    with zipfile.ZipFile(target) as zin, zipfile.ZipFile(tmp, "w", zipfile.ZIP_DEFLATED) as zout:
        for item in zin.infolist():
            data = zin.read(item.filename)
            if item.filename.endswith("content.opf"):
                data = re.sub(rb"<package\b", b'<package xml:lang="ar" dir="rtl"', data, count=1)
            zout.writestr(item, data)
    tmp.replace(target)
    return target

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--titles", type=Path)
    args = ap.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    titles = json.loads(args.titles.read_text(encoding="utf-8")) if args.titles else {}
    dbp = args.output / "search-index.sqlite"
    if dbp.exists():
        dbp.unlink()
    db = sqlite3.connect(dbp)
    db.execute("CREATE TABLE books(book_id INTEGER PRIMARY KEY,title TEXT NOT NULL,epub_file TEXT NOT NULL,source_file TEXT NOT NULL)")
    db.execute("""CREATE TABLE search_index(
        text TEXT NOT NULL, normalized TEXT NOT NULL, book_id INTEGER NOT NULL,
        page_number INTEGER NOT NULL, content_type TEXT NOT NULL DEFAULT 'body',
        footnote_number INTEGER, anchor TEXT)""")
    db.execute("CREATE INDEX idx_search_normalized ON search_index(normalized)")
    db.execute("CREATE INDEX idx_search_book_page ON search_index(book_id, page_number)")
    db.execute("CREATE INDEX idx_search_type ON search_index(content_type, book_id)")
    db.execute("CREATE VIRTUAL TABLE search_fts USING fts5(text, content='search_index', content_rowid='rowid', tokenize='unicode61 remove_diacritics 1')")
    files = sorted([*args.input.glob("*.doc"), *args.input.glob("*.docx")], key=lambda p: p.name.lower())
    errors = []
    for src in files:
        match = re.search(r"(\d+)", src.stem)
        if not match:
            errors.append(f"{src.name}: لا يوجد رقم مجلد")
            continue
        number = int(match.group(1))
        title = titles.get(src.name, f"الفقه - الجزء {number}")
        try:
            if src.suffix.lower() == ".doc":
                with tempfile.TemporaryDirectory() as td:
                    converted = Path(td) / (src.stem + ".docx")
                    convert_doc(src, converted)
                    _, pages = extract_pages(converted)
            else:
                _, pages = extract_pages(src)
            epub_path = build_epub(number, pages, title, args.output)
            db.execute("INSERT INTO books VALUES(?,?,?,?)", (number, title, epub_path.name, src.name))
            for page_no, blocks in enumerate(pages, 1):
                body = " ".join(FN_TOKEN.sub("", text) for tag, text in blocks if tag != "footnote")
                if body.strip():
                    db.execute(
                        "INSERT INTO search_index(text,normalized,book_id,page_number,content_type,footnote_number,anchor) VALUES(?,?,?,?,?,?,?)",
                        (body, normalize_arabic(body), number, page_no, "body", None, f"page-{page_no}"),
                    )
                for tag, value in blocks:
                    if tag == "footnote":
                        raw_id, note_text = value.split("||", 1)
                        note_id = int(raw_id)
                        db.execute(
                            "INSERT INTO search_index(text,normalized,book_id,page_number,content_type,footnote_number,anchor) VALUES(?,?,?,?,?,?,?)",
                            (note_text, normalize_arabic(note_text), number, page_no, "footnote", note_id, f"fn-{page_no}-{note_id}"),
                        )
            db.commit()
            note_count = sum(1 for blocks in pages for tag, _ in blocks if tag == "footnote")
            print(f"OK {src.name}: {len(pages)} page segments, {note_count} footnotes -> {epub_path.name}")
        except Exception as exc:
            errors.append(f"{src.name}: {exc}")
            print(f"ERROR {src.name}: {exc}")
    # External-content FTS5 tables need an explicit rebuild after bulk inserts.
    db.execute("INSERT INTO search_fts(search_fts) VALUES ('rebuild')")
    db.commit()
    db.close()
    (args.output / "build-report.json").write_text(
        json.dumps({"files_seen": len(files), "errors": errors}, ensure_ascii=False, indent=2),
        encoding="utf-8",
    )
    if errors:
        raise SystemExit(f"انتهى البناء مع {len(errors)} أخطاء؛ راجع build-report.json")

if __name__ == "__main__":
    main()

#!/usr/bin/env python3
"""Build one EPUB per DOC/DOCX plus a portable SQLite search index.
Page anchors follow explicit Word page breaks only; they do not guarantee automatic
pagination or printed folio labels. Compare with the reference PDF before release.
"""
from __future__ import annotations
import argparse, html, json, re, shutil, sqlite3, subprocess, tempfile, unicodedata, zipfile
from pathlib import Path
from docx import Document
from docx.oxml.ns import qn
from ebooklib import epub

W_NS = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"

def normalize_arabic(value: str) -> str:
    value = unicodedata.normalize("NFKC", value)
    value = re.sub(r"[\u064B-\u065F\u0670]", "", value).replace("\u0640", "")
    value = re.sub("[إأآٱ]", "ا", value).replace("ى", "ي")
    value = re.sub(r"صلوة", "صلاة", value).replace("ة", "ه")
    return re.sub(r"\s+", " ", value).strip().casefold()

def convert_doc(source: Path, destination: Path):
    office = shutil.which("soffice") or shutil.which("libreoffice")
    if not office: raise RuntimeError("تحويل DOC يتطلب LibreOffice/soffice")
    with tempfile.TemporaryDirectory() as tmp:
        p = subprocess.run([office, "--headless", "--convert-to", "docx", "--outdir", tmp, str(source)], capture_output=True, text=True, timeout=240)
        converted = Path(tmp) / (source.stem + ".docx")
        if p.returncode or not converted.exists(): raise RuntimeError(p.stderr or p.stdout or "فشل تحويل DOC")
        shutil.copy2(converted, destination)

def paragraph_pages(p):
    chunks = [""]
    for node in p._p.iter():
        if node.tag in (W_NS + "t", W_NS + "delText"):
            chunks[-1] += node.text or ""
        elif node.tag == W_NS + "br" and node.get(qn("w:type")) == "page":
            chunks.append("")
    return chunks

def extract_pages(path: Path):
    from docx.text.paragraph import Paragraph
    from docx.table import Table
    doc = Document(str(path)); pages = [[]]

    def add_paragraph(p):
        chunks = paragraph_pages(p)
        for idx, chunk in enumerate(chunks):
            if chunk.strip():
                tag = "h" if p.style and p.style.name.lower().startswith("heading") else "p"
                pages[-1].append((tag, chunk.strip()))
            if idx < len(chunks)-1:
                pages.append([])

    # Walk top-level blocks in document order instead of appending tables at
    # the end. Page breaks inside table cells are also read paragraph-by-paragraph.
    for child in doc.element.body.iterchildren():
        if child.tag == W_NS + "p":
            add_paragraph(Paragraph(child, doc))
        elif child.tag == W_NS + "tbl":
            table = Table(child, doc)
            for row in table.rows:
                for cell in row.cells:
                    for p in cell.paragraphs:
                        add_paragraph(p)
    while len(pages)>1 and not pages[-1]:
        pages.pop()
    return doc, pages

def build_epub(number: int, pages, title: str, out: Path):
    book = epub.EpubBook()
    book.set_identifier(f"fiqh-volume-{number}")
    book.set_title(title)
    book.set_language("ar")
    css = epub.EpubItem(uid="style", file_name="style/book.css", media_type="text/css",
        content="html,body{direction:rtl;text-align:right}body{line-height:1.9;font-family:serif}p{margin:.4em 0}")
    book.add_item(css); chapters=[]
    for n, blocks in enumerate(pages, 1):
        content = "".join(f"<{tag}>{html.escape(txt)}</{tag}>" for tag, txt in blocks)
        xhtml = f'<?xml version="1.0" encoding="utf-8"?><html xmlns="http://www.w3.org/1999/xhtml" lang="ar" xml:lang="ar" dir="rtl"><head><title>{html.escape(title)} - {n}</title><link rel="stylesheet" type="text/css" href="style/book.css"/></head><body dir="rtl" lang="ar"><a id="page-{n}"></a>{content}</body></html>'
        chapter = epub.EpubHtml(title=f"الصفحة {n}", file_name=f"page{n:04d}.xhtml", lang="ar")
        chapter.content = xhtml; chapter.add_item(css); book.add_item(chapter); chapters.append(chapter)
    book.toc = tuple(chapters); book.spine = ["nav", *chapters]
    book.add_item(epub.EpubNcx()); book.add_item(epub.EpubNav())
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
    ap=argparse.ArgumentParser()
    ap.add_argument("--input", type=Path, required=True)
    ap.add_argument("--output", type=Path, required=True)
    ap.add_argument("--titles", type=Path)
    args=ap.parse_args(); args.output.mkdir(parents=True, exist_ok=True)
    titles=json.loads(args.titles.read_text(encoding="utf-8")) if args.titles else {}
    dbp=args.output/"search-index.sqlite"
    if dbp.exists(): dbp.unlink()
    db=sqlite3.connect(dbp)
    db.execute("CREATE TABLE books(book_id INTEGER PRIMARY KEY,title TEXT NOT NULL,epub_file TEXT NOT NULL,source_file TEXT NOT NULL)")
    db.execute("CREATE TABLE search_index(text TEXT NOT NULL, normalized TEXT NOT NULL, book_id INTEGER NOT NULL, page_number INTEGER NOT NULL)")
    db.execute("CREATE INDEX idx_search_normalized ON search_index(normalized)")
    db.execute("CREATE INDEX idx_search_book_page ON search_index(book_id, page_number)")
    # FTS5 External Content — يخزن فقط الفهرس المقلوب، النص مرة واحدة في search_index
    db.execute("CREATE VIRTUAL TABLE search_fts USING fts5(text, content='search_index', content_rowid=rowid, tokenize='unicode61 remove_diacritics 1')")
    # External-content FTS5 tables do not synchronize themselves. Keep the
    # inverted index in sync with the content table using explicit triggers.
    db.executescript("""
        CREATE TRIGGER search_index_ai AFTER INSERT ON search_index BEGIN
            INSERT INTO search_fts(rowid, text) VALUES (new.rowid, new.text);
        END;
        CREATE TRIGGER search_index_ad AFTER DELETE ON search_index BEGIN
            INSERT INTO search_fts(search_fts, rowid, text)
            VALUES ('delete', old.rowid, old.text);
        END;
        CREATE TRIGGER search_index_au AFTER UPDATE ON search_index BEGIN
            INSERT INTO search_fts(search_fts, rowid, text)
            VALUES ('delete', old.rowid, old.text);
            INSERT INTO search_fts(rowid, text) VALUES (new.rowid, new.text);
        END;
    """)
    files=sorted([*args.input.glob("*.doc"), *args.input.glob("*.docx")], key=lambda p:p.name.lower())
    errors=[]
    for src in files:
        m=re.search(r"(\d+)", src.stem)
        if not m: errors.append(f"{src.name}: لا يوجد رقم مجلد"); continue
        number=int(m.group(1)); title=titles.get(src.name, f"الفقه - الجزء {number}")
        try:
            if src.suffix.lower()==".doc":
                with tempfile.TemporaryDirectory() as td:
                    converted=Path(td)/(src.stem+".docx"); convert_doc(src, converted); _,pages=extract_pages(converted)
            else: _,pages=extract_pages(src)
            epub_path=build_epub(number,pages,title,args.output)
            db.execute("INSERT INTO books VALUES(?,?,?,?)",(number,title,epub_path.name,src.name))
            for page_no,blocks in enumerate(pages,1):
                text=" ".join(t for _,t in blocks)
                if text.strip():
                    db.execute("INSERT INTO search_index VALUES(?,?,?,?)",(text,normalize_arabic(text),number,page_no))
            db.commit(); print(f"OK {src.name}: {len(pages)} page segments -> {epub_path.name}")
        except Exception as e:
            errors.append(f"{src.name}: {e}"); print(f"ERROR {src.name}: {e}")
    db.close()
    (args.output/"build-report.json").write_text(json.dumps({"files_seen":len(files),"errors":errors},ensure_ascii=False,indent=2),encoding="utf-8")
    if errors: raise SystemExit(f"انتهى البناء مع {len(errors)} أخطاء؛ راجع build-report.json")
if __name__ == "__main__": main()

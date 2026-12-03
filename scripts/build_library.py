#!/usr/bin/env python3
"""Build searchable HTML books and a local SQLite FTS5 index from DOC/DOCX.

Legacy .doc files are first converted to .docx with LibreOffice. The original
Word files are never modified. Page numbers are deliberately not fabricated:
Word pagination varies by fonts, layout and renderer. Stable paragraph anchors
are stored so page mapping can be added after comparison with the reference PDFs.
"""
from __future__ import annotations

import argparse
import html
import json
import re
import shutil
import sqlite3
import subprocess
import tempfile
import unicodedata
import zipfile
from pathlib import Path
from xml.etree import ElementTree as ET

from docx import Document

W_NS = "{http://schemas.openxmlformats.org/wordprocessingml/2006/main}"


def normalize_arabic(value: str) -> str:
    """Canonicalize common Arabic spelling variants for search only.

    The original text is retained separately for display.
    """
    value = unicodedata.normalize("NFKC", value)
    value = re.sub(r"[\u064B-\u065F\u0670]", "", value)  # tashkeel
    value = value.replace("\u0640", "")  # tatweel
    value = re.sub("[إأآٱ]", "ا", value)  # alef variants
    value = value.replace("ى", "ي")       # alef maqsura / ya
    value = re.sub(r"صلوة", "صلاة", value)  # common classical spelling
    value = value.replace("ة", "ه")       # ta marbuta / ha equivalence
    value = re.sub(r"\s+", " ", value)
    return value.strip().casefold()


def paragraph_text(paragraph) -> str:
    return "".join(node.text or "" for node in paragraph._p.iter()
                   if node.tag in (W_NS + "t", W_NS + "delText"))


def extract_blocks(docx_path: Path):
    doc = Document(str(docx_path))
    blocks = []
    # Iterate body in source order, including paragraphs and tables.
    body = doc.element.body
    for child in body.iterchildren():
        if child.tag == W_NS + "p":
            from docx.text.paragraph import Paragraph
            p = Paragraph(child, doc)
            value = paragraph_text(p)
            if value.strip():
                style = p.style.name if p.style else ""
                blocks.append(("heading" if style.lower().startswith("heading") else "paragraph",
                               value.strip()))
        elif child.tag == W_NS + "tbl":
            from docx.table import Table
            table = Table(child, doc)
            for row in table.rows:
                cells = [re.sub(r"\s+", " ", c.text).strip() for c in row.cells]
                value = " | ".join(c for c in cells if c)
                if value:
                    blocks.append(("paragraph", value))
    return blocks


def convert_doc(source: Path, destination: Path):
    soffice = shutil.which("soffice") or shutil.which("libreoffice")
    if not soffice:
        raise RuntimeError("ملفات DOC تحتاج LibreOffice (soffice) لتحويلها إلى DOCX.")
    with tempfile.TemporaryDirectory() as tmp:
        tmpdir = Path(tmp)
        proc = subprocess.run(
            [soffice, "--headless", "--convert-to", "docx", "--outdir", str(tmpdir), str(source)],
            capture_output=True, text=True, timeout=180
        )
        converted = tmpdir / (source.stem + ".docx")
        if proc.returncode or not converted.exists():
            raise RuntimeError(f"فشل تحويل {source.name}: {proc.stderr or proc.stdout}")
        shutil.copy2(converted, destination)


def write_book(out_dir: Path, number: int, title: str, blocks):
    book_dir = out_dir / "books"
    book_dir.mkdir(parents=True, exist_ok=True)
    slug = f"volume-{number:03d}"
    html_path = book_dir / f"{slug}.html"
    pieces = []
    for idx, (kind, text) in enumerate(blocks):
        tag = "h2" if kind == "heading" else "p"
        pieces.append(f'<{tag} id="b{idx}">{html.escape(text)}</{tag}>')
    document = f"""<!doctype html>
<html lang="ar" dir="rtl"><head><meta charset="utf-8">
<meta name="viewport" content="width=device-width, initial-scale=1">
<title>{html.escape(title)}</title>
<style>body{{direction:rtl;text-align:justify;line-height:2;font-family:serif;padding:1rem}}
h2{{text-align:right}}p{{margin:.4em 0}}</style></head>
<body><h1>{html.escape(title)}</h1>{''.join(pieces)}</body></html>"""
    html_path.write_text(document, encoding="utf-8")
    return slug, html_path


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--input", required=True, type=Path, help="Directory containing Alfiqh_*.doc/docx")
    parser.add_argument("--output", required=True, type=Path)
    parser.add_argument("--titles", type=Path, help="Optional JSON map: filename -> Arabic title")
    args = parser.parse_args()
    args.output.mkdir(parents=True, exist_ok=True)
    titles = json.loads(args.titles.read_text(encoding="utf-8")) if args.titles else {}
    db_path = args.output / "search-index.sqlite"
    if db_path.exists():
        db_path.unlink()
    db = sqlite3.connect(db_path)
    db.execute("PRAGMA journal_mode=DELETE")
    db.execute("""CREATE TABLE books (
        book_id INTEGER PRIMARY KEY, title TEXT NOT NULL,
        html_file TEXT NOT NULL, source_file TEXT NOT NULL)""")
    db.execute("""CREATE VIRTUAL TABLE search_index USING fts5(
        text, normalized, book_id UNINDEXED, block_index UNINDEXED,
        anchor UNINDEXED, tokenize='unicode61 remove_diacritics 2')""")

    files = sorted([*args.input.glob("*.doc"), *args.input.glob("*.docx")],
                   key=lambda p: [int(x) if x.isdigit() else x.lower()
                                  for x in re.split(r"(\d+)", p.name)])
    if not files:
        raise SystemExit("لم أعثر على ملفات DOC أو DOCX في مجلد الإدخال.")
    errors = []
    for source in files:
        match = re.search(r"(\d+)", source.stem)
        if not match:
            errors.append(f"{source.name}: تعذر تحديد رقم المجلد من الاسم")
            continue
        number = int(match.group(1))
        title = titles.get(source.name, f"المجلد {number}")
        try:
            if source.suffix.lower() == ".doc":
                with tempfile.TemporaryDirectory() as tmp:
                    converted = Path(tmp) / (source.stem + ".docx")
                    convert_doc(source, converted)
                    blocks = extract_blocks(converted)
            else:
                blocks = extract_blocks(source)
            if not blocks:
                raise RuntimeError("لم يُستخرج أي نص")
            slug, _ = write_book(args.output, number, title, blocks)
            db.execute("INSERT OR REPLACE INTO books VALUES(?,?,?,?)",
                       (number, title, f"books/{slug}.html", source.name))
            for idx, (_, value) in enumerate(blocks):
                db.execute("INSERT INTO search_index(text,normalized,book_id,block_index,anchor) VALUES(?,?,?,?,?)",
                           (value, normalize_arabic(value), number, idx, f"b{idx}"))
            db.commit()
            print(f"OK {source.name}: {len(blocks)} مقطع")
        except Exception as exc:
            errors.append(f"{source.name}: {exc}")
            print(f"ERROR {source.name}: {exc}")
    db.close()
    (args.output / "build-report.json").write_text(
        json.dumps({"files_seen": len(files), "errors": errors}, ensure_ascii=False, indent=2),
        encoding="utf-8")
    if errors:
        raise SystemExit(f"اكتمل البناء مع {len(errors)} أخطاء؛ راجع build-report.json")


if __name__ == "__main__":
    main()

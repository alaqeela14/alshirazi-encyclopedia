#!/usr/bin/env python3
"""Build an Arabic full-text FTS4 database from EPUB and HTML source files.

Each EPUB spine XHTML document (or standalone HTML file) is stored as one
logical page. EPUB files are treated as volumes; standalone HTML files are
treated as individual volumes.
"""

from __future__ import annotations

import argparse
import re
import sqlite3
import sys
import unicodedata
from pathlib import Path

try:
    from bs4 import BeautifulSoup
    from ebooklib import epub, ITEM_DOCUMENT
except ImportError as exc:
    raise SystemExit(
        "Missing dependency. Install with: "
        "python -m pip install ebooklib beautifulsoup4"
    ) from exc


_DIACRITICS = re.compile(r"[\u064B-\u065F\u0670]")
_WHITESPACE = re.compile(r"\s+")
_VOLUME_NUMBER = re.compile(r"(\d+)")


def normalize_arabic(text: str, normalize_ta_marbuta: bool = False) -> str:
    """Normalize Arabic text consistently before indexing and searching."""
    text = unicodedata.normalize("NFKC", text)
    text = _DIACRITICS.sub("", text)
    text = text.replace("\u0640", "")  # tatweel
    for source in ("أ", "إ", "آ", "ٱ"):
        text = text.replace(source, "ا")
    text = text.replace("ى", "ي")
    if normalize_ta_marbuta:
        text = text.replace("ة", "ه")
    return _WHITESPACE.sub(" ", text).strip()


def html_to_text(content: bytes | str) -> tuple[str, str]:
    soup = BeautifulSoup(content, "html.parser")
    for node in soup(["script", "style", "noscript", "template", "svg"]):
        node.decompose()
    title = soup.title.get_text(" ", strip=True) if soup.title else ""
    text = soup.get_text(" ", strip=True)
    return title, _WHITESPACE.sub(" ", text).strip()


def discover_inputs(input_path: Path) -> list[Path]:
    if input_path.is_file():
        if input_path.suffix.lower() not in {".epub", ".html", ".htm"}:
            raise ValueError(f"Unsupported input file: {input_path}")
        return [input_path]
    if not input_path.is_dir():
        raise FileNotFoundError(f"Input path does not exist: {input_path}")
    files = sorted(
        p for p in input_path.rglob("*")
        if p.is_file() and p.suffix.lower() in {".epub", ".html", ".htm"}
    )
    if not files:
        raise FileNotFoundError(
            f"No .epub or .html files found under: {input_path}"
        )
    return files


def inferred_volume_number(path: Path, fallback: int) -> int:
    match = _VOLUME_NUMBER.search(path.stem)
    return int(match.group(1)) if match else fallback


def extract_epub(path: Path) -> tuple[str, str, list[tuple[str, str]]]:
    book = epub.read_epub(str(path))
    titles = book.get_metadata("DC", "title")
    authors = book.get_metadata("DC", "creator")
    title = str(titles[0][0]) if titles else path.stem
    author = str(authors[0][0]) if authors else ""
    documents: list[tuple[str, str]] = []
    # Follow EPUB spine order so logical page numbers match reading order.
    for spine_entry in book.spine:
        item = book.get_item_with_id(spine_entry[0])
        if item is None or item.get_type() != ITEM_DOCUMENT:
            continue
        _, text = html_to_text(item.get_content())
        if text:
            documents.append((item.get_name(), text))
    return title, author, documents


def extract_html(path: Path) -> tuple[str, str, list[tuple[str, str]]]:
    title, text = html_to_text(path.read_bytes())
    return title or path.stem, "", [(path.name, text)] if text else []


def create_schema(connection: sqlite3.Connection) -> None:
    connection.execute("PRAGMA foreign_keys = ON")
    connection.executescript(
        """
        CREATE TABLE volumes (
            id INTEGER PRIMARY KEY,
            number INTEGER NOT NULL,
            title TEXT NOT NULL,
            author TEXT NOT NULL DEFAULT ''
        );

        CREATE TABLE pages (
            id INTEGER PRIMARY KEY,
            volume_id INTEGER NOT NULL,
            page_number INTEGER NOT NULL,
            text TEXT NOT NULL,
            text_normalized TEXT NOT NULL,
            FOREIGN KEY(volume_id) REFERENCES volumes(id)
        );

        -- FTS4 uses the pages INTEGER PRIMARY KEY (id) as its rowid.
        -- content_rowid is an FTS5 option and is not accepted by FTS4.
        CREATE VIRTUAL TABLE pages_fts USING fts4(
            text_normalized,
            content='pages'
        );

        CREATE TRIGGER pages_ai AFTER INSERT ON pages BEGIN
            INSERT INTO pages_fts(rowid, text_normalized)
            VALUES (new.id, new.text_normalized);
        END;

        CREATE TRIGGER pages_ad AFTER DELETE ON pages BEGIN
            DELETE FROM pages_fts WHERE docid = old.id;
        END;

        CREATE TRIGGER pages_au AFTER UPDATE ON pages BEGIN
            DELETE FROM pages_fts WHERE docid = old.id;
            INSERT INTO pages_fts(rowid, text_normalized)
            VALUES (new.id, new.text_normalized);
        END;
        """
    )


def build_database(
    input_path: Path,
    output_path: Path,
    volume_number: int | None,
    normalize_ta_marbuta: bool,
) -> tuple[int, int, int]:
    sources = discover_inputs(input_path)
    output_path.parent.mkdir(parents=True, exist_ok=True)
    if output_path.exists():
        output_path.unlink()

    connection = sqlite3.connect(str(output_path))
    try:
        create_schema(connection)
        total_pages = 0
        for index, source in enumerate(sources, start=1):
            if source.suffix.lower() == ".epub":
                title, author, documents = extract_epub(source)
            else:
                title, author, documents = extract_html(source)

            number = (
                volume_number + index - 1
                if volume_number is not None
                else inferred_volume_number(source, index)
            )
            cursor = connection.execute(
                "INSERT INTO volumes(number, title, author) VALUES (?, ?, ?)",
                (number, title, author),
            )
            volume_id = int(cursor.lastrowid)
            for page_number, (_document_name, page_text) in enumerate(
                documents, start=1
            ):
                normalized = normalize_arabic(
                    page_text, normalize_ta_marbuta=normalize_ta_marbuta
                )
                if not normalized:
                    continue
                connection.execute(
                    """
                    INSERT INTO pages(
                        volume_id, page_number, text, text_normalized
                    ) VALUES (?, ?, ?, ?)
                    """,
                    (volume_id, page_number, page_text, normalized),
                )
                total_pages += 1

        connection.commit()
        volume_count = int(
            connection.execute("SELECT COUNT(*) FROM volumes").fetchone()[0]
        )
        page_count = int(
            connection.execute("SELECT COUNT(*) FROM pages").fetchone()[0]
        )
        # Verify the FTS table is queryable before reporting success.
        connection.execute(
            "SELECT rowid FROM pages_fts WHERE pages_fts MATCH ? LIMIT 1",
            ("ال",),
        ).fetchall()
        size_bytes = output_path.stat().st_size
        return volume_count, page_count, size_bytes
    finally:
        connection.close()


def main() -> int:
    parser = argparse.ArgumentParser(
        description="Build the Arabic FTS4 search database from EPUB/HTML files."
    )
    parser.add_argument(
        "--input", default="data/epub",
        help="Input file or directory (default: data/epub)",
    )
    parser.add_argument(
        "--output", default="assets/fiqh-library/fiqh_search.db",
        help="Output SQLite database path",
    )
    parser.add_argument(
        "--volume-number", type=int, default=None,
        help="Starting volume number; subsequent input files increment it",
    )
    parser.add_argument(
        "--normalize-ta-marbuta", action="store_true",
        help="Normalize ة to ه (disabled by default)",
    )
    args = parser.parse_args()

    try:
        volumes, pages, size = build_database(
            Path(args.input),
            Path(args.output),
            args.volume_number,
            args.normalize_ta_marbuta,
        )
    except (OSError, ValueError, sqlite3.Error) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 1

    print("FTS4 database created successfully")
    print(f"Volumes: {volumes}")
    print(f"Pages (EPUB spine documents / HTML files): {pages}")
    print(f"Database: {args.output}")
    print(f"Size: {size:,} bytes ({size / (1024 * 1024):.2f} MiB)")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())

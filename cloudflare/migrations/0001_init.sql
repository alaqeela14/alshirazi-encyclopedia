PRAGMA foreign_keys = ON;
CREATE TABLE IF NOT EXISTS books (
  book_id INTEGER PRIMARY KEY,
  title TEXT NOT NULL,
  epub_file TEXT NOT NULL
);
CREATE TABLE IF NOT EXISTS search_index (
  id INTEGER PRIMARY KEY,
  book_id INTEGER NOT NULL,
  page_number INTEGER NOT NULL,
  text TEXT NOT NULL,
  normalized TEXT NOT NULL,
  FOREIGN KEY (book_id) REFERENCES books(book_id)
);
CREATE INDEX IF NOT EXISTS idx_search_index_book_page ON search_index(book_id, page_number);
CREATE VIRTUAL TABLE IF NOT EXISTS search_fts
  USING fts5(normalized, content='search_index', content_rowid='id',
             tokenize='unicode61 remove_diacritics 2');

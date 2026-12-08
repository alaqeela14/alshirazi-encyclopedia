#!/usr/bin/env python3
import argparse, gzip, json, sqlite3
from pathlib import Path

SCHEMA = """
CREATE TABLE books(book_id INTEGER PRIMARY KEY, title TEXT NOT NULL, epub_file TEXT NOT NULL);
CREATE TABLE search_index(id INTEGER PRIMARY KEY, book_id INTEGER NOT NULL, page_number INTEGER NOT NULL, text TEXT NOT NULL, normalized TEXT NOT NULL);
CREATE VIRTUAL TABLE search_fts USING fts4(normalized, tokenize=unicode61);
CREATE INDEX idx_search_index_book_page ON search_index(book_id, page_number);
"""
def q(v):
    if v is None: return "NULL"
    if isinstance(v, (int, float)): return str(v)
    return "'" + str(v).replace("'", "''") + "'"

def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--input", required=True)
    ap.add_argument("--out", default="build/cloudflare")
    a = ap.parse_args()
    src = sqlite3.connect(a.input); src.row_factory = sqlite3.Row
    out = Path(a.out); sql_dir = out / "sql"; shards = out / "shards"
    sql_dir.mkdir(parents=True, exist_ok=True); shards.mkdir(parents=True, exist_ok=True)
    books = src.execute("SELECT book_id,title,epub_file FROM books ORDER BY book_id").fetchall()
    if len(books) != 121: raise SystemExit("Expected exactly 121 books")
    with (sql_dir / "000_books.sql").open("w", encoding="utf-8") as f:
        for b in books:
            f.write("INSERT INTO books(book_id,title,epub_file) VALUES(" +
                    ",".join(q(b[k]) for k in ("book_id","title","epub_file")) + ");\n")
    cursor = src.execute("SELECT rowid,book_id,page_number,text,normalized FROM search_index ORDER BY book_id,page_number,rowid")
    batch, statements, size, total = 1, [], 0, 0
    def flush():
        nonlocal batch, statements, size
        if statements:
            (sql_dir / ("data_%05d.sql" % batch)).write_text("\n".join(statements)+"\n", encoding="utf-8")
            batch += 1; statements=[]; size=0
    for r in cursor:
        vals=[r["rowid"],r["book_id"],r["page_number"],r["text"],r["normalized"]]
        ins="INSERT INTO search_index(id,book_id,page_number,text,normalized) VALUES("+",".join(q(v) for v in vals)+");"
        fts="INSERT INTO search_fts(rowid,normalized) VALUES("+q(r["rowid"])+","+q(r["normalized"])+");"
        n=len(ins.encode("utf-8"))+len(fts.encode("utf-8"))+2
        if size+n>55000 or len(statements)>=400: flush()
        statements.extend([ins,fts]); size+=n; total+=1
    flush()
    for b in books:
        number=int(b["book_id"]); path=shards/("Alfiqh_%d.sqlite" % number)
        if path.exists(): path.unlink()
        db=sqlite3.connect(path); db.executescript(SCHEMA)
        db.execute("INSERT INTO books VALUES(?,?,?)",(number,b["title"],b["epub_file"]))
        rows=src.execute("SELECT rowid,book_id,page_number,text,normalized FROM search_index WHERE book_id=? ORDER BY page_number,rowid",(number,))
        count=0
        for r in rows:
            db.execute("INSERT INTO search_index VALUES(?,?,?,?,?)",(r["rowid"],r["book_id"],r["page_number"],r["text"],r["normalized"]))
            db.execute("INSERT INTO search_fts(rowid,normalized) VALUES(?,?)",(r["rowid"],r["normalized"]))
            count+=1
        if count==0: raise SystemExit("No indexed text for volume %d" % number)
        db.commit(); db.close()
        with path.open("rb") as inp, gzip.open(str(path)+".gz","wb",compresslevel=6) as out_file:
            while True:
                block=inp.read(1024*1024)
                if not block: break
                out_file.write(block)
        path.unlink()
    manifest={"bookCount":len(books),"indexedRows":total,"sqlBatches":batch-1,"offlineVolumes":121}
    (out/"manifest.json").write_text(json.dumps(manifest,ensure_ascii=False,indent=2),encoding="utf-8")
    print(json.dumps(manifest,ensure_ascii=False))
    src.close()
if __name__=="__main__": main()

# Book conversion and search-index builder

This offline preparation tool converts the legacy Word collection into RTL HTML
books and a single SQLite FTS5 database. It is intentionally separate from the
Flutter runtime during the pilot phase.

## Requirements

- Python 3.10+
- `python-docx`
- SQLite built with FTS5 (the standard Python builds on supported desktop OSes
  normally include it)
- LibreOffice for legacy `.doc` conversion

Install:

```bash
python -m pip install -r requirements.txt
```

## Run

Put a test volume (and optionally its matching PDF for later visual comparison)
in a folder, then run:

```bash
python scripts/build_library.py --input ./word-sample --output ./pilot-output
```

The output contains `books/volume-NNN.html`, `search-index.sqlite`, and
`build-report.json`.

## Important pagination limitation

The builder records stable paragraph anchors, not invented printed page
numbers. Word's rendered pagination can change with fonts and page settings.
Before displaying original page numbers or replacing the PDF reader, compare
the converted pilot volume with its matching reference PDF and establish a
verified page-to-paragraph map. The Flutter app's existing PDF reader remains
unchanged during this pilot.

The FTS table stores both the original Arabic text and a normalized search
field. The same normalization is applied to the query by the eventual search
service. FTS5's tokenizer is used for indexing; the normalized field is
retained for future tokenizer/query tuning.

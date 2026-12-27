# Footnotes and reading/search audit

Date: 2026-12-27
Branch: feature/footnotes-preservation
Base: feature/full-library-apk-validation

## Confirmed root cause

The current source converter in scripts/build_library.py uses python-docx to read paragraphs and tables. Its paragraph_pages() collects only w:t / w:delText and page-break nodes. It does not read Word's separate word/footnotes.xml part and does not handle w:footnoteReference nodes. Therefore the current converter drops both footnote markers and footnote bodies before EPUB and SQLite generation.

The generated search_index currently has only text, normalized, book_id and page_number. It has no content-type discriminator or footnote number/anchor, so the app cannot distinguish a footnote hit from a body-text hit.

## Current Flutter path

- Search screen: lib/src/screens/search_screen.dart
- Search data access: lib/src/services/search_index_service.dart
- Database validation/opening: lib/src/services/database_helper.dart
- EPUB reader opened from search: lib/src/screens/epub_reader_screen.dart
- Existing PDF reader: lib/src/screens/reader_screen.dart

Search results call ensureEpub() and open the EPUB reader. The current EPUB reader uses epub_view's EpubView widget. This means footnote preservation must begin in the Word-to-EPUB converter and the search-index schema; changing reader styling alone cannot restore missing source data.

The existing PDF reader is separate and displays the PDF file using pdfx. It does not provide a structured footnote-search index.

## Important content integrity constraint

The converter currently treats explicit Word page breaks as page segments. These are not guaranteed to equal printed PDF page numbers. Footnotes can be assigned to a page only when the source document structure provides a reliable association. A visual comparison with the corresponding PDF is required before declaring page 44 or any other printed page correct.

## Implementation sequence

1. Parse word/footnotes.xml and w:footnoteReference, retaining numbered references in the body.
2. Add page-associated footnote records and a body/footnote discriminator to the SQLite search index.
3. Emit linked EPUB note references and footnote blocks with return links.
4. Extend SearchHit and SQL search so body and footnote results are distinguishable, with a footnote anchor.
5. Extend the reader to jump to and highlight the matching footnote; preserve note references and notes when copying.
6. Add fixture-based tests for documents with multiple notes, missing notes, table references and legacy DOC conversion.
7. Only then apply the visual refinements to search, reader and library screens, and build an APK.

## No production release yet

This audit is not a completed implementation. The branch is isolated; main has not been changed. No claim is made that the 121 EPUB files or the published SQLite database currently preserve footnotes.


## Implementation started on fix/footnotes-preservation

- Added Word `word/footnotes.xml` extraction and reads `w:footnoteReference` nodes from body paragraphs, including paragraphs inside tables.
- EPUB output now emits linked footnote markers, footnote blocks, and return links on the same source page segment.
- The generated SQLite `search_index` now has `content_type`, `footnote_number`, and `anchor` fields, with separate searchable rows for note text.
- SearchHit and the results list now identify footnote matches separately. Older databases remain readable; they continue to show body-only hits until rebuilt.
- Added a synthetic DOCX fixture test and a dedicated GitHub Actions validation workflow.

This is an implementation in progress, not yet a verified production rebuild. The currently published 121 EPUBs and SQLite index have not been regenerated from all original Word files. The existing Android build workflow also transforms the search FTS table to FTS4, so the rebuilt database must be validated against that final schema before an APK is produced. Footnote page placement remains tied to explicit Word page breaks and requires PDF comparison.

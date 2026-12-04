import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'database_helper.dart';

class SearchHit {
  const SearchHit({
    required this.bookId,
    required this.title,
    required this.epubFile,
    required this.pageNumber,
    required this.excerpt,
  });

  final int bookId;
  final String title;
  final String epubFile;
  final int pageNumber;
  final String excerpt;
}

/// Offline full-text search over all 121 volumes.
class SearchIndexService {
  SearchIndexService._(this._db, this.libraryDirectory);

  final Database _db;
  final Directory libraryDirectory;

  static Future<SearchIndexService> openOffline() async {
    final db = await DatabaseHelper.database;
    final documents = await getApplicationDocumentsDirectory();
    final libraryDirectory = Directory(
      p.join(documents.path, 'fiqh-library'),
    );
    await libraryDirectory.create(recursive: true);
    return SearchIndexService._(db, libraryDirectory);
  }

  static String normalizeArabic(String value) {
    var s = value;
    const marks =
        '\u064B\u064C\u064D\u064E\u064F\u0650\u0651\u0652\u0653\u0654\u0655\u0656\u0657\u0658\u0659\u065A\u065B\u065C\u065D\u065E\u065F\u0670';
    for (final rune in marks.runes) {
      s = s.replaceAll(String.fromCharCode(rune), '');
    }
    s = s.replaceAll('\u0640', '');
    s = s.replaceAll(RegExp('[إأآٱ]'), 'ا');
    s = s.replaceAll('ى', 'ي');
    s = s.replaceAll('صلوة', 'صلاة').replaceAll('ة', 'ه');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
  }

  Future<List<SearchHit>> search(String query, {int limit = 100}) async {
    final normalized = normalizeArabic(query);
    if (normalized.isEmpty) return const [];

    final terms = normalized
        .split(RegExp(r'\s+'))
        .where((term) => term.isNotEmpty)
        .toList(growable: false);
    if (terms.isEmpty) return const [];
    final matchExpression = terms
        .map((term) => '"' + term.replaceAll('"', '""') + '"')
        .join(' AND ');

    final rows = await _db.rawQuery('''
      SELECT s.book_id, b.title, b.epub_file, s.page_number,
             substr(s.text, max(1, instr(s.normalized, ?) - 70), 180) AS excerpt
      FROM search_fts
      JOIN search_index AS s ON s.rowid = search_fts.rowid
      JOIN books AS b ON b.book_id = s.book_id
      WHERE search_fts MATCH ?
      ORDER BY bm25(search_fts), s.book_id, s.page_number
      LIMIT ?
    ''', [terms.first, matchExpression, limit]);

    return rows.map((r) => SearchHit(
          bookId: r['book_id'] as int,
          title: r['title'] as String,
          epubFile: r['epub_file'] as String,
          pageNumber: int.parse(r['page_number'].toString()),
          excerpt: r['excerpt'] as String? ?? '',
        )).toList(growable: false);
  }

  /// Copies the selected EPUB from bundled assets to app storage.
  ///
  /// Falls back to downloading the EPUB from the release when it is not
  /// bundled, so search results always open.
  Future<String> ensureEpub(String fileName) async {
    final safeName = p.basename(fileName);
    if (safeName != fileName ||
        !RegExp(r'^Alfiqh_\d+\.epub$').hasMatch(safeName)) {
      throw const FormatException('اسم ملف الكتاب غير صالح');
    }

    final file = File(p.join(libraryDirectory.path, safeName));
    if (!await file.exists() || await file.length() == 0) {
      try {
        final data = await rootBundle.load('assets/fiqh-library/$safeName');
        await file.writeAsBytes(
          data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
          flush: true,
        );
      } catch (_) {
        // Not bundled (full build): fetch it from the release instead.
        await _downloadEpub(safeName, file);
      }
    }
    return file.path;
  }

  static Future<void> _downloadEpub(String fileName, File file) async {
    final url =
        'https://github.com/alaqeela14/alshirazi-encyclopedia/releases/download/fiqh-search-data-v1/$fileName';
    final client = HttpClient();
    try {
      final request = await client.getUrl(Uri.parse(url));
      final response = await request.close();
      if (response.statusCode != 200) {
        throw Exception('تعذّر تحميل الكتاب (HTTP ${response.statusCode})');
      }
      final temporary = File('${file.path}.tmp');
      if (await temporary.exists()) await temporary.delete();
      final sink = temporary.openWrite();
      try {
        await response.forEach(sink.add);
        await sink.flush();
      } finally {
        await sink.close();
      }
      await temporary.rename(file.path);
    } finally {
      client.close(force: true);
    }
  }

  Future<void> close() async {
    // DatabaseHelper owns the singleton database lifecycle.
  }
}

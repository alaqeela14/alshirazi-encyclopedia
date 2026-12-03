import 'dart:io';

import 'package:flutter/services.dart';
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

/// Fully offline search over the bundled pilot database.
class SearchIndexService {
  SearchIndexService._(this._db, this.libraryDirectory);

  final Database _db;
  final Directory libraryDirectory;

  static Future<SearchIndexService> openOffline() async {
    final db = await DatabaseHelper.database;
    final documents = await getApplicationDocumentsDirectory();
    final libraryDirectory = Directory(
      '${documents.path}${Platform.pathSeparator}fiqh-library',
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
    s = s.replaceAll(RegExp('[إأآٱ]'), 'ا').replaceAll('ى', 'ي');
    s = s.replaceAll('صلوة', 'صلاة').replaceAll('ة', 'ه');
    return s.replaceAll(RegExp(r'\s+'), ' ').trim().toLowerCase();
  }

  Future<List<SearchHit>> search(String query, {int limit = 100}) async {
    final normalized = normalizeArabic(query);
    if (normalized.isEmpty) return const [];

    // The bundled pilot database uses a normal SQLite table, not an FTS virtual
    // table, so LIKE is used instead of MATCH. Both stored text and query are
    // normalized using the same Arabic normalization rules.
    final rows = await _db.rawQuery('''
      SELECT s.book_id, b.title, b.epub_file, s.page_number,
             substr(s.text, max(1, instr(s.normalized, ?) - 70), 180) AS excerpt
      FROM search_index AS s
      JOIN books AS b ON b.book_id = s.book_id
      WHERE s.normalized LIKE ?
      ORDER BY s.book_id, s.page_number
      LIMIT ?
    ''', [normalized, '%$normalized%', limit]);

    return rows.map((r) => SearchHit(
      bookId: r['book_id'] as int,
      title: r['title'] as String,
      epubFile: r['epub_file'] as String,
      pageNumber: int.parse('${r['page_number']}'),
      excerpt: r['excerpt'] as String? ?? '',
    )).toList(growable: false);
  }

  /// Copies the bundled pilot EPUB to app storage; never downloads it.
  Future<String> ensureEpub(String fileName) async {
    final file = File(
      '${libraryDirectory.path}${Platform.pathSeparator}Alfiqh_1_pilot.epub',
    );
    if (!await file.exists() || await file.length() == 0) {
      final data = await rootBundle.load(
        'assets/fiqh-library/Alfiqh_1_pilot.epub',
      );
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
    }
    return file.path;
  }

  Future<void> close() async {
    // DatabaseHelper owns the singleton database lifecycle.
  }
}

import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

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

class SearchIndexService {
  SearchIndexService._(this._db, this.libraryDirectory);

  final Database _db;
  final Directory libraryDirectory;

  static const _databaseAsset = 'assets/fiqh-library/Alfiqh_1_pilot.db';
  static const _epubAsset = 'assets/fiqh-library/Alfiqh_1_pilot.epub';
  static const _databaseName = 'Alfiqh_1_pilot_v2.db';
  static const _epubName = 'Alfiqh_1_pilot.epub';

  /// Copies the bundled pilot library once, then opens its local SQLite index.
  /// Files are written to a temporary path first to avoid leaving partial copies.
  static Future<SearchIndexService> openFromAssets() async {
    final documents = await getApplicationDocumentsDirectory();
    final libraryDirectory = Directory(
      '${documents.path}${Platform.pathSeparator}fiqh-library',
    );
    final epubDirectory = Directory(
      '${libraryDirectory.path}${Platform.pathSeparator}epub',
    );
    await epubDirectory.create(recursive: true);

    final databaseFile = File(
      '${libraryDirectory.path}${Platform.pathSeparator}$_databaseName',
    );
    final epubFile = File(
      '${epubDirectory.path}${Platform.pathSeparator}$_epubName',
    );

    await _copyAssetIfMissing(_databaseAsset, databaseFile);
    await _copyAssetIfMissing(_epubAsset, epubFile);

    final db = await openDatabase(databaseFile.path, readOnly: true);
    return SearchIndexService._(db, libraryDirectory);
  }

  static Future<void> _copyAssetIfMissing(
    String assetPath,
    File destination,
  ) async {
    if (await destination.exists() && await destination.length() > 0) return;

    final data = await rootBundle.load(assetPath);
    final bytes = data.buffer.asUint8List(
      data.offsetInBytes,
      data.lengthInBytes,
    );
    final temporary = File('${destination.path}.tmp');
    await temporary.writeAsBytes(bytes, flush: true);
    if (await destination.exists()) await destination.delete();
    await temporary.rename(destination.path);
  }

  String get epubDirectory =>
      '${libraryDirectory.path}${Platform.pathSeparator}epub';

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
    final rows = await _db.rawQuery('''
      SELECT s.book_id, b.title, b.epub_file, s.page_number,
             substr(s.text, max(1, instr(s.normalized, ?) - 70), 180) AS excerpt
      FROM search_index AS s
      JOIN books AS b ON b.book_id = s.book_id
      WHERE s.normalized LIKE ?
      ORDER BY s.book_id, s.page_number
      LIMIT ?
    ''', [normalized, '%' + normalized + '%', limit]);

    return rows.map((r) => SearchHit(
      bookId: r['book_id'] as int,
      title: r['title'] as String,
      epubFile: r['epub_file'] as String,
      pageNumber: int.parse('${r['page_number']}'),
      excerpt: r['excerpt'] as String? ?? '',
    )).toList(growable: false);
  }

  Future<void> close() => _db.close();
}

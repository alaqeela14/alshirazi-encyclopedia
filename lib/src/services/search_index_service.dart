import 'dart:io';

import 'package:http/http.dart' as http;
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

  static const _releaseBase =
      'https://github.com/alaqeela14/alshirazi-encyclopedia/releases/download/fiqh-search-data-v1';
  static const _databaseName = 'search-index.sqlite';

  /// Downloads (when needed), validates, and opens the complete 121-volume index.
  /// A stale or truncated local database is removed and downloaded again once.
  static Future<SearchIndexService> openFromRemote() async {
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
    await libraryDirectory.create(recursive: true);

    if (await databaseFile.exists() && await databaseFile.length() > 0) {
      try {
        final db = await _openAndValidate(databaseFile);
        return SearchIndexService._(db, libraryDirectory);
      } catch (_) {
        // A previous interrupted/old download must not be treated as a valid index.
        await databaseFile.delete();
      }
    }

    await _download('$_releaseBase/$_databaseName', databaseFile);
    try {
      final db = await _openAndValidate(databaseFile);
      return SearchIndexService._(db, libraryDirectory);
    } catch (e) {
      if (await databaseFile.exists()) await databaseFile.delete();
      throw StateError('تم تنزيل ملف البحث، لكن تعذّر التحقق من قاعدة البيانات: $e');
    }
  }

  static Future<Database> _openAndValidate(File file) async {
    final db = await openDatabase(file.path, readOnly: true);
    try {
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('books', 'search_index')",
      );
      final names = tables.map((row) => row['name']).toSet();
      if (!names.contains('books') || !names.contains('search_index')) {
        throw const FormatException('قاعدة البحث لا تحتوي على جداول الكتب والفهرس المطلوبة');
      }
      await db.rawQuery('SELECT book_id, title, epub_file FROM books LIMIT 1');
      await db.rawQuery('SELECT book_id, page_number, normalized FROM search_index LIMIT 1');
      return db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  static Future<void> _download(String url, File destination) async {
    final temporary = File('${destination.path}.download');
    final client = http.Client();
    try {
      if (await temporary.exists()) await temporary.delete();
      final request = http.Request('GET', Uri.parse(url));
      final response = await client.send(request);
      if (response.statusCode != 200) {
        throw HttpException('تعذّر تنزيل ملف البحث (HTTP ${response.statusCode})');
      }
      final sink = temporary.openWrite();
      await response.stream.pipe(sink);
      if (!await temporary.exists() || await temporary.length() == 0) {
        throw const FileSystemException('ملف التنزيل فارغ');
      }
      if (await destination.exists()) await destination.delete();
      await temporary.rename(destination.path);
    } catch (_) {
      if (await temporary.exists()) await temporary.delete();
      rethrow;
    } finally {
      client.close();
    }
  }

  Future<String> ensureEpub(String fileName) async {
    final directory = Directory(
      '${libraryDirectory.path}${Platform.pathSeparator}epub',
    );
    await directory.create(recursive: true);
    final file = File('${directory.path}${Platform.pathSeparator}$fileName');
    if (!await file.exists() || await file.length() == 0) {
      await _download('$_releaseBase/$fileName', file);
    }
    return file.path;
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
    ''', [normalized, '%$normalized%', limit]);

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

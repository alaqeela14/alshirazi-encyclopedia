import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'search_index_service.dart';

/// فهارس مستقلة لكل مجلد؛ لا تحتاج إلى تنزيل قاعدة الموسوعة كاملة.
class OfflineVolumeSearchService {
  static const String _baseUrl = String.fromEnvironment('FIQH_SEARCH_API_URL');

  static Future<Directory> _directory() async {
    final docs = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(docs.path, 'fiqh-library', 'offline-indexes'));
    await dir.create(recursive: true);
    return dir;
  }

  static Future<File> _file(int volume) async {
    if (volume < 1 || volume > 121) throw ArgumentError.value(volume, 'volume');
    return File(p.join((await _directory()).path, 'Alfiqh_$volume.sqlite'));
  }

  static Future<Set<int>> availableVolumes() async {
    final dir = await _directory();
    final result = <int>{};
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final match = RegExp(r'^Alfiqh_([0-9]+)[.]sqlite.firstMatch(p.basename(entity.path));
      if (match != null) result.add(int.parse(match.group(1)!));
    }
    return result;
  }

  static Future<void> downloadVolume(int volume) async {
    if (_baseUrl.isEmpty) throw StateError('عنوان خادم البحث غير مضبوط في التطبيق.');
    final target = await _file(volume);
    if (await target.exists() && await target.length() > 0) return;
    final temp = File('${target.path}.tmp');
    if (await temp.exists()) await temp.delete();

    final baseUrl = _baseUrl.replaceFirst(RegExp(r'/+, "");
    final uri = Uri.parse('$baseUrl/api/offline/$volume');
    final response = await http.get(uri).timeout(const Duration(minutes: 3));
    if (response.statusCode != 200) {
      throw Exception('تعذّر تنزيل فهرس المجلد $volume (${response.statusCode})');
    }
    final bytes = gzip.decode(response.bodyBytes);
    await temp.writeAsBytes(bytes, flush: true);

    Database? db;
    try {
      db = await openDatabase(temp.path, readOnly: true);
      final count = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT COUNT(*) FROM search_index WHERE book_id = ?', [volume],
      )) ?? 0;
      if (count == 0) throw FormatException('الفهرس الخاص بالمجلد $volume فارغ');
      await db.close();
      db = null;
      await temp.rename(target.path);
    } catch (_) {
      await db?.close();
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  static Future<List<SearchHit>> search({
    required String query,
    required List<int> volumes,
    bool phrase = false,
    int limit = 100,
  }) async {
    final normalized = SearchIndexService.normalizeArabic(query);
    if (normalized.isEmpty || volumes.isEmpty) return const [];
    final terms = phrase
        ? [normalized]
        : normalized.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    final expression = phrase
        ? '"${normalized.replaceAll('"', '""')}"'
        : terms.map((x) => '"${x.replaceAll('"', '""')}"').join(' AND ');
    final hits = <SearchHit>[];

    for (final volume in volumes) {
      final file = await _file(volume);
      if (!await file.exists()) continue;
      final db = await openDatabase(file.path, readOnly: true);
      try {
        final rows = await db.rawQuery('''
          SELECT s.book_id, b.title, b.epub_file, s.page_number, s.text, s.normalized
          FROM search_fts
          JOIN search_index s ON s.id = search_fts.docid
          JOIN books b ON b.book_id = s.book_id
          WHERE search_fts MATCH ?
          ORDER BY s.page_number
          LIMIT ?
        ''', [expression, limit - hits.length]);

        for (final row in rows) {
          final text = row['text'] as String? ?? '';
          final norm = row['normalized'] as String? ?? '';
          var pos = -1;
          final matched = <String>[];
          for (final term in terms) {
            final found = norm.indexOf(term);
            if (found >= 0) {
              matched.add(term);
              if (pos < 0 || found < pos) pos = found;
            }
          }
          final start = pos > 65 ? pos - 65 : 0;
          final end = start + 190 < text.length ? start + 190 : text.length;
          var excerpt = text.substring(start, end);
          if (start > 0) excerpt = '…$excerpt';
          if (end < text.length) excerpt = '$excerpt…';
          hits.add(SearchHit(
            bookId: row['book_id'] as int,
            title: row['title'] as String,
            epubFile: row['epub_file'] as String,
            pageNumber: int.parse(row['page_number'].toString()),
            excerpt: excerpt,
            matchedTerms: matched,
          ));
          if (hits.length >= limit) break;
        }
      } finally {
        await db.close();
      }
      if (hits.length >= limit) break;
    }
    return hits;
  }
}
).firstMatch(p.basename(entity.path));
      if (match != null) result.add(int.parse(match.group(1)!));
    }
    return result;
  }

  static Future<void> downloadVolume(int volume) async {
    if (_baseUrl.isEmpty) throw StateError('عنوان خادم البحث غير مضبوط في التطبيق.');
    final target = await _file(volume);
    if (await target.exists() && await target.length() > 0) return;
    final temp = File('${target.path}.tmp');
    if (await temp.exists()) await temp.delete();

    final baseUrl = _baseUrl.replaceFirst(RegExp("/+$"), "");
    final uri = Uri.parse('$baseUrl/api/offline/$volume');
    final response = await http.get(uri).timeout(const Duration(minutes: 3));
    if (response.statusCode != 200) {
      throw Exception('تعذّر تنزيل فهرس المجلد $volume (${response.statusCode})');
    }
    final bytes = gzip.decode(response.bodyBytes);
    await temp.writeAsBytes(bytes, flush: true);

    Database? db;
    try {
      db = await openDatabase(temp.path, readOnly: true);
      final count = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT COUNT(*) FROM search_index WHERE book_id = ?', [volume],
      )) ?? 0;
      if (count == 0) throw FormatException('الفهرس الخاص بالمجلد $volume فارغ');
      await db.close();
      db = null;
      await temp.rename(target.path);
    } catch (_) {
      await db?.close();
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  static Future<List<SearchHit>> search({
    required String query,
    required List<int> volumes,
    bool phrase = false,
    int limit = 100,
  }) async {
    final normalized = SearchIndexService.normalizeArabic(query);
    if (normalized.isEmpty || volumes.isEmpty) return const [];
    final terms = phrase
        ? [normalized]
        : normalized.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    final expression = phrase
        ? '"${normalized.replaceAll('"', '""')}"'
        : terms.map((x) => '"${x.replaceAll('"', '""')}"').join(' AND ');
    final hits = <SearchHit>[];

    for (final volume in volumes) {
      final file = await _file(volume);
      if (!await file.exists()) continue;
      final db = await openDatabase(file.path, readOnly: true);
      try {
        final rows = await db.rawQuery('''
          SELECT s.book_id, b.title, b.epub_file, s.page_number, s.text, s.normalized
          FROM search_fts
          JOIN search_index s ON s.id = search_fts.docid
          JOIN books b ON b.book_id = s.book_id
          WHERE search_fts MATCH ?
          ORDER BY s.page_number
          LIMIT ?
        ''', [expression, limit - hits.length]);

        for (final row in rows) {
          final text = row['text'] as String? ?? '';
          final norm = row['normalized'] as String? ?? '';
          var pos = -1;
          final matched = <String>[];
          for (final term in terms) {
            final found = norm.indexOf(term);
            if (found >= 0) {
              matched.add(term);
              if (pos < 0 || found < pos) pos = found;
            }
          }
          final start = pos > 65 ? pos - 65 : 0;
          final end = start + 190 < text.length ? start + 190 : text.length;
          var excerpt = text.substring(start, end);
          if (start > 0) excerpt = '…$excerpt';
          if (end < text.length) excerpt = '$excerpt…';
          hits.add(SearchHit(
            bookId: row['book_id'] as int,
            title: row['title'] as String,
            epubFile: row['epub_file'] as String,
            pageNumber: int.parse(row['page_number'].toString()),
            excerpt: excerpt,
            matchedTerms: matched,
          ));
          if (hits.length >= limit) break;
        }
      } finally {
        await db.close();
      }
      if (hits.length >= limit) break;
    }
    return hits;
  }
}
), "");
    final uri = Uri.parse('$baseUrl/api/offline/$volume');
    final response = await http.get(uri).timeout(const Duration(minutes: 3));
    if (response.statusCode != 200) {
      throw Exception('تعذّر تنزيل فهرس المجلد $volume (${response.statusCode})');
    }
    final bytes = gzip.decode(response.bodyBytes);
    await temp.writeAsBytes(bytes, flush: true);

    Database? db;
    try {
      db = await openDatabase(temp.path, readOnly: true);
      final count = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT COUNT(*) FROM search_index WHERE book_id = ?', [volume],
      )) ?? 0;
      if (count == 0) throw FormatException('الفهرس الخاص بالمجلد $volume فارغ');
      await db.close();
      db = null;
      await temp.rename(target.path);
    } catch (_) {
      await db?.close();
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  static Future<List<SearchHit>> search({
    required String query,
    required List<int> volumes,
    bool phrase = false,
    int limit = 100,
  }) async {
    final normalized = SearchIndexService.normalizeArabic(query);
    if (normalized.isEmpty || volumes.isEmpty) return const [];
    final terms = phrase
        ? [normalized]
        : normalized.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    final expression = phrase
        ? '"${normalized.replaceAll('"', '""')}"'
        : terms.map((x) => '"${x.replaceAll('"', '""')}"').join(' AND ');
    final hits = <SearchHit>[];

    for (final volume in volumes) {
      final file = await _file(volume);
      if (!await file.exists()) continue;
      final db = await openDatabase(file.path, readOnly: true);
      try {
        final rows = await db.rawQuery('''
          SELECT s.book_id, b.title, b.epub_file, s.page_number, s.text, s.normalized
          FROM search_fts
          JOIN search_index s ON s.id = search_fts.docid
          JOIN books b ON b.book_id = s.book_id
          WHERE search_fts MATCH ?
          ORDER BY s.page_number
          LIMIT ?
        ''', [expression, limit - hits.length]);

        for (final row in rows) {
          final text = row['text'] as String? ?? '';
          final norm = row['normalized'] as String? ?? '';
          var pos = -1;
          final matched = <String>[];
          for (final term in terms) {
            final found = norm.indexOf(term);
            if (found >= 0) {
              matched.add(term);
              if (pos < 0 || found < pos) pos = found;
            }
          }
          final start = pos > 65 ? pos - 65 : 0;
          final end = start + 190 < text.length ? start + 190 : text.length;
          var excerpt = text.substring(start, end);
          if (start > 0) excerpt = '…$excerpt';
          if (end < text.length) excerpt = '$excerpt…';
          hits.add(SearchHit(
            bookId: row['book_id'] as int,
            title: row['title'] as String,
            epubFile: row['epub_file'] as String,
            pageNumber: int.parse(row['page_number'].toString()),
            excerpt: excerpt,
            matchedTerms: matched,
          ));
          if (hits.length >= limit) break;
        }
      } finally {
        await db.close();
      }
      if (hits.length >= limit) break;
    }
    return hits;
  }
}
).firstMatch(p.basename(entity.path));
      if (match != null) result.add(int.parse(match.group(1)!));
    }
    return result;
  }

  static Future<void> downloadVolume(int volume) async {
    if (_baseUrl.isEmpty) throw StateError('عنوان خادم البحث غير مضبوط في التطبيق.');
    final target = await _file(volume);
    if (await target.exists() && await target.length() > 0) return;
    final temp = File('${target.path}.tmp');
    if (await temp.exists()) await temp.delete();

    final baseUrl = _baseUrl.replaceFirst(RegExp("/+$"), "");
    final uri = Uri.parse('$baseUrl/api/offline/$volume');
    final response = await http.get(uri).timeout(const Duration(minutes: 3));
    if (response.statusCode != 200) {
      throw Exception('تعذّر تنزيل فهرس المجلد $volume (${response.statusCode})');
    }
    final bytes = gzip.decode(response.bodyBytes);
    await temp.writeAsBytes(bytes, flush: true);

    Database? db;
    try {
      db = await openDatabase(temp.path, readOnly: true);
      final count = Sqflite.firstIntValue(await db.rawQuery(
        'SELECT COUNT(*) FROM search_index WHERE book_id = ?', [volume],
      )) ?? 0;
      if (count == 0) throw FormatException('الفهرس الخاص بالمجلد $volume فارغ');
      await db.close();
      db = null;
      await temp.rename(target.path);
    } catch (_) {
      await db?.close();
      if (await temp.exists()) await temp.delete();
      rethrow;
    }
  }

  static Future<List<SearchHit>> search({
    required String query,
    required List<int> volumes,
    bool phrase = false,
    int limit = 100,
  }) async {
    final normalized = SearchIndexService.normalizeArabic(query);
    if (normalized.isEmpty || volumes.isEmpty) return const [];
    final terms = phrase
        ? [normalized]
        : normalized.split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
    final expression = phrase
        ? '"${normalized.replaceAll('"', '""')}"'
        : terms.map((x) => '"${x.replaceAll('"', '""')}"').join(' AND ');
    final hits = <SearchHit>[];

    for (final volume in volumes) {
      final file = await _file(volume);
      if (!await file.exists()) continue;
      final db = await openDatabase(file.path, readOnly: true);
      try {
        final rows = await db.rawQuery('''
          SELECT s.book_id, b.title, b.epub_file, s.page_number, s.text, s.normalized
          FROM search_fts
          JOIN search_index s ON s.id = search_fts.docid
          JOIN books b ON b.book_id = s.book_id
          WHERE search_fts MATCH ?
          ORDER BY s.page_number
          LIMIT ?
        ''', [expression, limit - hits.length]);

        for (final row in rows) {
          final text = row['text'] as String? ?? '';
          final norm = row['normalized'] as String? ?? '';
          var pos = -1;
          final matched = <String>[];
          for (final term in terms) {
            final found = norm.indexOf(term);
            if (found >= 0) {
              matched.add(term);
              if (pos < 0 || found < pos) pos = found;
            }
          }
          final start = pos > 65 ? pos - 65 : 0;
          final end = start + 190 < text.length ? start + 190 : text.length;
          var excerpt = text.substring(start, end);
          if (start > 0) excerpt = '…$excerpt';
          if (end < text.length) excerpt = '$excerpt…';
          hits.add(SearchHit(
            bookId: row['book_id'] as int,
            title: row['title'] as String,
            epubFile: row['epub_file'] as String,
            pageNumber: int.parse(row['page_number'].toString()),
            excerpt: excerpt,
            matchedTerms: matched,
          ));
          if (hits.length >= limit) break;
        }
      } finally {
        await db.close();
      }
      if (hits.length >= limit) break;
    }
    return hits;
  }
}

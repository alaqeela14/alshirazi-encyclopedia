import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

/// يدير قاعدة بيانات البحث دون اتصال لجميع المجلدات الـ121.
///
/// ترتيب resolución:
///   1. قاعدة البيانات المثبتة بالفعل على المسار المستهدف (يتم التحقق منها).
///   2. قاعدة البيانات المفردة المضمنة في assets (ينتجها CI).
///   3. القطع الموصوفة في search-index-manifest.json (نهج قديم).
///   4. التنزيل عند الطلب من إصدار GitHub (انظر [ensureDownloaded]).
///
/// واجهة المستخدم لا تتجمد مطلقًا: استدعي [ensureDownloaded] وراقبي [downloadProgress]
/// لعرض مؤشر التقدم الخاص بك.
class DatabaseHelper {
  DatabaseHelper._();

  static Database? _database;
  static Future<Database>? _opening;
  static Future<void>? _download;

  static double _downloadProgress = 0.0;
  static bool _isDownloading = false;
  static String? _downloadError;

  /// تقدم التنزيل عند الطلب، 0.0 .. 1.0.
  static double get downloadProgress => _downloadProgress;

  /// صحيح أثناء جلب القاعدة من الإصدار.
  static bool get isDownloading => _isDownloading;

  /// آخر خطأ في التنزيل، أو null.
  static String? get downloadError => _downloadError;

  /// صحيح عندما تكون قاعدة بيانات قابلة للاستخدام متوفرة.
  static bool get isReady => _database != null;

  /// صحيح عندما يكون جدول FTS5 افتراضي افتراضي متاحاً للبحث السريع.
  static bool get isFts5Available => _fts5Available;

  /// FTS4 متاح أيضاً في نسخة Android التي تجهزها عملية البناء.
  static bool get isFtsAvailable => _ftsAvailable;

  static bool _fts5Available = false;
  static bool _ftsAvailable = false;

  static const String _releaseUrl =
      'https://github.com/alaqeela14/alshirazi-encyclopedia/releases/download/fiqh-search-data-v1/search-index.sqlite';

  static Future<String> _databasePath() async {
    final dbPath = await getDatabasesPath();
    return p.join(dbPath, 'fiqh-search-index.sqlite');
  }

  static Future<Database> get database async {
    if (_database != null && _database!.isOpen) return _database!;
    _opening ??= _initDB();
    try {
      _database = await _opening!;
      return _database!;
    } finally {
      _opening = null;
    }
  }

  /// يحمل قاعدة البيانات عندما تكون غير متوفرة في assets أو على القرص.
  ///
  /// آمنة للاستدعاء المتكرر: المكالمات المتزامنة تشترك في نفس المستقبل.
  /// تعيد true عندما تكون قاعدة بيانات متوفرة بعد ذلك.
  static Future<bool> ensureDownloaded({String? url}) async {
    if (_database != null && _database!.isOpen) return true;

    if (_download != null) {
      await _download;
      return _database != null && _database!.isOpen;
    }

    _download = _downloadDatabase(url ?? _releaseUrl);
    try {
      await _download;
      return _database != null && _database!.isOpen;
    } finally {
      _download = null;
    }
  }

  static Future<void> _downloadDatabase(String url) async {
    _isDownloading = true;
    _downloadProgress = 0.0;
    _downloadError = null;

    final target = File(await _databasePath());
    final temporary = File('${target.path}.tmp');

    try {
      await Directory(p.dirname(target.path)).create(recursive: true);
      if (await temporary.exists()) await temporary.delete();

      final client = http.Client();
      IOSink? sink;
      try {
        final request = http.Request('GET', Uri.parse(url));
        final response = await client.send(request);

        if (response.statusCode != 200) {
          throw Exception('فشل تحميل قاعدة البحث (HTTP ${response.statusCode})');
        }

        final total = response.contentLength ?? 0;
        var received = 0;
        sink = temporary.openWrite();

        await response.stream.forEach((chunk) {
          sink!.add(chunk);
          received += chunk.length;
          if (total > 0) _downloadProgress = received / total;
        });

        await sink.flush();
        await sink.close();
        sink = null;

        if (total > 0 && await temporary.length() != total) {
          throw const FormatException('حجم قاعدة البحث المحمّلة غير مطابق');
        }

        await temporary.rename(target.path);
        _downloadProgress = 1.0;

        final db = await _openAndValidate(target.path);
        _database = db;
      } finally {
        try {
          await sink?.close();
        } catch (_) {}
        client.close();
      }
    } catch (e) {
      _downloadError = e.toString();
      if (await temporary.exists()) {
        try {
          await temporary.delete();
        } catch (_) {}
      }
      rethrow;
    } finally {
      _isDownloading = false;
    }
  }

  static Future<Database> _initDB() async {
    final path = await _databasePath();
    final file = File(path);

    // 1. قاعدة بيانات موجودة بالفعل.
    if (await databaseExists(path)) {
      try {
        return await _openAndValidate(path);
      } catch (_) {
        try {
          await file.delete();
        } catch (_) {}
      }
    }

    await Directory(p.dirname(path)).create(recursive: true);

    // 2. قاعدة بيانات مفردة مضمنة من قبل CI في assets/fiqh-library/.
    try {
      final data = await rootBundle.load('assets/fiqh-library/search-index.sqlite');
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      return await _openAndValidate(path);
    } catch (_) {
      // غير مضمّن؛ استمر.
    }

    // 3. القطع المجزأة legacy.
    try {
      final manifestText = await rootBundle.loadString(
        'assets/fiqh-library/search-index-manifest.json',
      );
      final manifest = jsonDecode(manifestText) as Map<String, dynamic>;
      final expectedBytes = manifest['totalBytes'] as int;
      final pieces = (manifest['pieces'] as List).cast<Map<String, dynamic>>();

      final temporary = File('$path.tmp');
      if (await temporary.exists()) await temporary.delete();

      final output = temporary.openWrite();
      try {
        for (final piece in pieces) {
          final assetName = piece['asset'] as String;
          final pieceLength = piece['length'] as int;
          final data = await rootBundle.load('assets/fiqh-library/$assetName');
          output.add(data.buffer.asUint8List(data.offsetInBytes, pieceLength));
        }
        await output.flush();
      } finally {
        await output.close();
      }

      if (await temporary.length() != expectedBytes) {
        throw const FormatException('حجم قاعدة البحث المنسوخة غير مطابق');
      }
      await temporary.rename(path);
      return await _openAndValidate(path);
    } catch (_) {
      // لا شيء مضمن: يجب على المتصل استخدام ensureDownloaded().
    }

    throw const FormatException(
      'قاعدة البحث غير متوفرة. استخدم ensureDownloaded() لتحميلها.',
    );
  }

  static Future<Database> _openAndValidate(String path) async {
    final db = await openDatabase(path, readOnly: true);
    try {
      // التحقق من وجود الجداول المطلوبة (search_index + search_fts FTS5)
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('books','search_index','search_fts')",
      );
      final names = tables.map((row) => row['name']).toSet();
      if (!names.containsAll({'books', 'search_index', 'search_fts'})) {
        throw const FormatException('قاعدة البحث الشاملة غير مكتملة (search_fts مفقود)');
      }

      final bookCount = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(*) FROM books'),
      );
      final indexedBooks = Sqflite.firstIntValue(
        await db.rawQuery('SELECT COUNT(DISTINCT book_id) FROM search_index'),
      );
      if (bookCount != 121 || indexedBooks != 121) {
        throw FormatException(
          'قاعدة البحث لا تضم جميع المجلدات (الكتب: $bookCount، المفهرس: $indexedBooks)',
        );
      }

      // التحقق من وجود بيانات نصية فعلية في الفهرس لكل مجلد على حدة
      final booksWithContent = Sqflite.firstIntValue(
        await db.rawQuery(
          'SELECT COUNT(DISTINCT book_id) FROM search_index '
          'WHERE text IS NOT NULL AND text != \'\'',
        ),
      );
      if (booksWithContent != 121) {
        throw FormatException(
          'قاعدة البحث لا تحتوي على نص مفهرس في جميع المجلدات '
          '(المجلدات ذات محتوى: $booksWithContent من 121)',
        );
      }

      // التحقق من الأعمدة المتوقعة (مع normalized، بدون anchor)
      final columns = await db.rawQuery('PRAGMA table_info(search_index)');
      final columnNames = columns.map((c) => c['name'] as String).toSet();
      if (!columnNames.containsAll({'text', 'normalized', 'book_id', 'page_number'})) {
        throw const FormatException('أعمدة قاعدة البحث غير متوقعة');
      }

      // اختبار استعلام فعلي على جدولين مجلدين متبعدين (1 و 121)
      await db.rawQuery(
        'SELECT COUNT(*) FROM search_index WHERE book_id = 1 LIMIT 1',
      );
      await db.rawQuery(
        'SELECT COUNT(*) FROM search_index WHERE book_id = 121 LIMIT 1',
      );

      // اكتشاف نوع محرك البحث: نسخة CI قد تجهز FTS4 لتوافق Android،
      // بينما قاعدة الإصدار الأصلية تستخدم FTS5.
      try {
        final definition = await db.rawQuery(
          "SELECT sql FROM sqlite_master WHERE type='table' AND name='search_fts'",
        );
        final sql = definition.isEmpty ? '' : (definition.first['sql']?.toString() ?? '');
        await db.rawQuery('SELECT rowid FROM search_fts LIMIT 1');
        _ftsAvailable = true;
        _fts5Available = sql.toLowerCase().contains('fts5');
      } catch (_) {
        _ftsAvailable = false;
        _fts5Available = false;
      }

      return db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  static Future<void> close() async {
    // لا نغلق القاعدة أثناء استعلام نشط؛ يُستدعى فقط عند إعادة الإعداد أو الإغلاق النهائي.
    await _database?.close();
    _database = null;
  }
}

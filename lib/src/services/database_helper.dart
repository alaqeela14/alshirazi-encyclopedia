import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:http/http.dart' as http;
import 'package:sqflite/sqflite.dart';

/// Handles the offline search database for all 121 volumes.
///
/// Resolution order:
///   1. Already-installed database at the target path (validated).
///   2. Single-file database bundled in assets (produced by CI).
///   3. Split pieces described by search-index-manifest.json (legacy).
///   4. Downloaded on demand from the GitHub release (see [ensureDownloaded]).
///
/// The UI never blocks: call [ensureDownloaded] and listen to [downloadProgress]
/// while showing your own progress indicator.
class DatabaseHelper {
  DatabaseHelper._();

  static Database? _database;
  static Future<Database>? _opening;
  static Future<void>? _download;

  static double _downloadProgress = 0.0;
  static bool _isDownloading = false;
  static String? _downloadError;

  /// Progress of the on-demand download, 0.0 .. 1.0.
  static double get downloadProgress => _downloadProgress;

  /// True while the database is being fetched from the release.
  static bool get isDownloading => _isDownloading;

  /// Last download error, or null.
  static String? get downloadError => _downloadError;

  /// True when a usable database is already available.
  static bool get isReady => _database != null;

  static const String _releaseUrl =
      'https://github.com/alaqeela14/alshirazi-encyclopedia/releases/download/fiqh-search-data-v1/search-index.sqlite';

  static String _databasePath() {
    final dbPath = getDatabasesPath();
    return p.join(dbPath, 'fiqh-search-index.sqlite');
  }

  static Future<Database> get database async {
    if (_database != null) return _database!;
    _opening ??= _initDB();
    try {
      _database = await _opening!;
      return _database!;
    } finally {
      _opening = null;
    }
  }

  /// Downloads the database when it is not available in assets or on disk.
  ///
  /// Safe to call repeatedly: concurrent calls share the same future.
  /// Returns true when a database is available afterwards.
  static Future<bool> ensureDownloaded({String? url}) async {
    // Already open?
    if (_database != null) return true;

    // Download already running?
    if (_download != null) {
      await _download;
      return _database != null;
    }

    _download = _downloadDatabase(url ?? _releaseUrl);
    try {
      await _download;
      return _database != null;
    } finally {
      _download = null;
    }
  }

  static Future<void> _downloadDatabase(String url) async {
    _isDownloading = true;
    _downloadProgress = 0.0;
    _downloadError = null;

    final target = File(_databasePath());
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
    final path = _databasePath();
    final file = File(path);

    // 1. Existing database.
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

    // 2. Single-file database bundled by CI into assets/fiqh-library/.
    try {
      final data = await rootBundle.load('assets/fiqh-library/search-index.sqlite');
      await file.writeAsBytes(
        data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes),
        flush: true,
      );
      return await _openAndValidate(path);
    } catch (_) {
      // Not bundled; continue.
    }

    // 3. Legacy split pieces.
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
      // Nothing bundled: the caller must use ensureDownloaded().
    }

    throw const FormatException(
      'قاعدة البحث غير متوفرة. استخدم ensureDownloaded() لتحميلها.',
    );
  }

  static Future<Database> _openAndValidate(String path) async {
    final db = await openDatabase(path, readOnly: true);
    try {
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('books','search_index','search_fts')",
      );
      final names = tables.map((row) => row['name']).toSet();
      if (!names.containsAll({'books', 'search_index', 'search_fts'})) {
        throw const FormatException('قاعدة البحث الشاملة غير مكتملة');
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

      await db.rawQuery('SELECT rowid FROM search_fts LIMIT 1');
      await db.rawQuery('SELECT book_id, title, epub_file FROM books LIMIT 1');
      await db.rawQuery(
        'SELECT book_id, page_number, normalized, text FROM search_index LIMIT 1',
      );
      return db;
    } catch (_) {
      await db.close();
      rethrow;
    }
  }

  static Future<void> close() async {
    await _database?.close();
    _database = null;
  }
}

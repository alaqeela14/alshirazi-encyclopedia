import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Opens the bundled, offline search database and copies it only on first run.
class DatabaseHelper {
  DatabaseHelper._();

  static Database? _database;
  static Future<Database>? _opening;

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

  static Future<Database> _initDB() async {
    final dbPath = await getDatabasesPath();
    final path = p.join(dbPath, 'Alfiqh_1_pilot.db');

    if (!await databaseExists(path)) {
      try {
        final ByteData data = await rootBundle.load(
          'assets/fiqh-library/Alfiqh_1_pilot.db',
        );
        final List<int> bytes = data.buffer.asUint8List(
          data.offsetInBytes,
          data.lengthInBytes,
        );
        await Directory(dbPath).create(recursive: true);
        await File(path).writeAsBytes(bytes, flush: true);
      } catch (e) {
        throw Exception('تعذّر تجهيز قاعدة البحث المحلية: $e');
      }
    }

    final db = await openDatabase(path, readOnly: true);
    try {
      final tables = await db.rawQuery(
        "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('books','search_index')",
      );
      final names = tables.map((row) => row['name']).toSet();
      if (!names.contains('books') || !names.contains('search_index')) {
        throw const FormatException('ملف قاعدة البحث غير صالح');
      }
      await db.rawQuery(
        'SELECT book_id, title, epub_file FROM books LIMIT 1',
      );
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

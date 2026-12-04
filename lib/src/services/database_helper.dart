import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

/// Installs the complete 121-volume offline search database from small assets.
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
    final path = p.join(dbPath, 'fiqh-search-index.sqlite');
    final file = File(path);

    if (await databaseExists(path)) {
      try {
        return await _openAndValidate(path);
      } catch (_) {
        await file.delete();
      }
    }

    await Directory(dbPath).create(recursive: true);
    final temporary = File('$path.tmp');
    if (await temporary.exists()) await temporary.delete();

    try {
      // The database is split into small pieces at build time. Loading one
      // piece at a time avoids allocating the entire 400+ MB database in RAM.
      final manifestText = await rootBundle.loadString(
        'assets/fiqh-library/search-index-manifest.json',
      );
      final manifest = jsonDecode(manifestText) as Map<String, dynamic>;
      final parts = (manifest['parts'] as List<dynamic>).cast<String>();
      final expectedBytes = manifest['size'] as int;
      if (parts.isEmpty || expectedBytes <= 0) {
        throw const FormatException('بيانات قاعدة البحث غير مكتملة');
      }

      final output = await temporary.open(mode: FileMode.write);
      try {
        for (final part in parts) {
          final data = await rootBundle.load('assets/fiqh-library/$part');
          final bytes = data.buffer.asUint8List(
            data.offsetInBytes,
            data.lengthInBytes,
          );
          await output.writeFrom(bytes);
        }
        await output.flush();
      } finally {
        await output.close();
      }

      if (await temporary.length() != expectedBytes) {
        throw const FormatException('حجم قاعدة البحث المنسوخة غير مطابق');
      }
      await temporary.rename(path);
    } catch (e) {
      if (await temporary.exists()) await temporary.delete();
      throw Exception('تعذّر تجهيز قاعدة البحث الشاملة: $e');
    }

    return _openAndValidate(path);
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

      await db.rawQuery(
        'SELECT rowid FROM search_fts LIMIT 1',
      );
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

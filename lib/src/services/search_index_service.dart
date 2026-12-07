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
    required this.matchedTerms,
  });

  final int bookId;
  final String title;
  final String epubFile;
  final int pageNumber;
  final String excerpt;
  /// الكلمات التي تطابقت فعليًا في هذه النتيجة (للتمييز في الواجهة).
  final List<String> matchedTerms;
}

/// محرك بحث كامل في النص لجميع المجلدات الـ121.
///
/// يعمل على جدول `search_index` مباشرة (أعمدة: text, normalized, book_id, page_number, anchor)
/// دون الاعتماد على جدول FTS افتراضي، لضمان التوافق مع قاعدة البيانات المنشورة.
class SearchIndexService {
  SearchIndexService._(this._db, this.libraryDirectory);

  final Database _db;
  final Directory libraryDirectory;

  /// عداد جيل الاستعلام: يُزاد مع كل بحث جديد لمنع ظهور نتائج استعلام سابق
  /// بعد كتابة استعلام أحدث (يمنع إظهار نتائج قديمة في واجهة المستخدم).
  int _searchGeneration = 0;

  /// العداد الحالي للجيل (للقراءة من الواجهة).
  int get currentGeneration => _searchGeneration;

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

  /// يبدأ جيل استعلام جديد ويعيد رقمه. يُستدعى في بداية كل عملية بحث.
  int _beginGeneration() {
    _searchGeneration++;
    return _searchGeneration;
  }

  /// يبحث في النص الكامل مع دعم:
  /// - [phrase] إذا كان صحيحًا، تُعالج الاستعلام كعبارة كاملة (تطابق دقيق)
  /// - [volumeNumbers] إذا كان غير فارغ، يقتصر البحث على هذه المجلدات فقط
  /// - إرجاع مقتطف نصي مع الكلمات المطابقة للتمييز
  Future<List<SearchHit>> search({
    required String query,
    int limit = 100,
    bool phrase = false,
    List<int>? volumeNumbers,
  }) async {
    final normalized = normalizeArabic(query);
    if (normalized.isEmpty) return const [];

    final generation = _beginGeneration();
    final useFts = DatabaseHelper.isFtsAvailable;
    final useFts5 = DatabaseHelper.isFts5Available;

    // بناء شروط SQL بناءً على توفر FTS5
    final terms = phrase
        ? [normalized]
        : normalized
            .split(RegExp(r'\s+'))
            .where((term) => term.isNotEmpty)
            .toList(growable: false);

    if (terms.isEmpty) return const [];

    final whereClauses = <String>[];
    final args = <Object?>[];
    late final List<Map<String, Object?>> rows;


    if (useFts) {
      // استخدام FTS5 للبحث السريع (External Content)
      // استعلام FTS5 يُطابق على عمود text (tokenized by unicode61)
      final ftsQuery = terms
          .map((term) => '"$term"')
          .join(' ');
      whereClauses.add('search_fts MATCH ?');
      args.add(ftsQuery);

      // تصفية مجلدات محددة إذا طُلب
      if (volumeNumbers != null && volumeNumbers.isNotEmpty) {
        final placeholders = volumeNumbers.map((_) => '?').join(',');
        whereClauses.add('s.book_id IN ($placeholders)');
        args.addAll(volumeNumbers);
      }

      final whereClause = whereClauses.join(' AND ');

      final orderClause = useFts5
          ? 'ORDER BY bm25(search_fts), s.book_id, s.page_number'
          : 'ORDER BY s.book_id, s.page_number';
      rows = await _db.rawQuery('''
        SELECT s.book_id, b.title, b.epub_file, s.page_number,
               s.text, s.normalized
        FROM search_fts
        JOIN search_index s ON s.rowid = search_fts.rowid
        JOIN books b ON b.book_id = s.book_id
        WHERE $whereClause
        $orderClause
        LIMIT ?
      ''', [...args, limit]);
    } else {
      // البديل: LIKE على جدول search_index (أبطأ ولكن متوافق)
      for (final term in terms) {
        whereClauses.add('s.normalized LIKE ?');
        args.add('%$term%');
      }

      if (volumeNumbers != null && volumeNumbers.isNotEmpty) {
        final placeholders = volumeNumbers.map((_) => '?').join(',');
        whereClauses.add('s.book_id IN ($placeholders)');
        args.addAll(volumeNumbers);
      }

      final whereClause = whereClauses.join(' AND ');

      rows = await _db.rawQuery('''
        SELECT s.book_id, b.title, b.epub_file, s.page_number,
               s.text, s.normalized
        FROM search_index s
        JOIN books b ON b.book_id = s.book_id
        WHERE $whereClause
        ORDER BY s.book_id, s.page_number
        LIMIT ?
      ''', [...args, limit]);
    }

    // تمت صفвание الاستعلامات أعلاه، والآن نتأكد من الجيل
    if (_searchGeneration != generation) {
      // استعلام أحدث بدأ أثناء تنفيذ هذا الاستعلام، تجاهل نتائجه
      return const [];
    }

    return rows.map((r) {
      final text = r['text'] as String? ?? '';
      final normalizedText = r['normalized'] as String? ?? '';

      // العثور على موقع أول مصطلح مطابق في النص المطوّر لإظهار مقتطف
      int matchPos = 0;
      List<String> foundTerms = [];
      for (final term in terms) {
        final pos = normalizedText.indexOf(term);
        if (pos >= 0) {
          if (matchPos == 0 || pos < matchPos) matchPos = pos;
          foundTerms.add(term);
        }
      }

      // استخراج مقتطف حول موقع المطابقة (حتى 200 حرف)
      final start = matchPos > 60 ? matchPos - 60 : 0;
      final end = (matchPos + 140) < text.length ? matchPos + 140 : text.length;
      String excerpt = text.substring(start, end);
      if (start > 0) excerpt = '…$excerpt';
      if (end < text.length) excerpt = '$excerpt…';

      return SearchHit(
        bookId: r['book_id'] as int,
        title: r['title'] as String,
        epubFile: r['epub_file'] as String,
        pageNumber: int.parse(r['page_number'].toString()),
        excerpt: excerpt,
        matchedTerms: foundTerms,
      );
    }).toList(growable: false);
  }

  /// نسخ ملف EPUB المحدد من الأصول المضمّنة إلى تخزين التطبيق.
  ///
  /// في حالة عدم وجوده في الأصول (بناء كامل)، يتم تنزيله من الإصدار.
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
        // غير مضمن (بناء كامل): جلبه من الإصدار بدلاً من ذلك.
        await _downloadEpub(safeName, file);
      }
    }
    return file.path;
  }

  /// تنزيل/فتح ملف EPUB مستقلاً عن وجود قاعدة البحث المحلية.
  static Future<String> ensureEpubStandalone(String fileName) async {
    final safeName = p.basename(fileName);
    if (safeName != fileName ||
        !RegExp(r'^Alfiqh_[0-9]+[.]epub.hasMatch(safeName)) {
      throw const FormatException('اسم ملف الكتاب غير صالح');
    }
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(documents.path, 'fiqh-library'));
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, safeName));
    if (!await file.exists() || await file.length() == 0) {
      await _downloadEpub(safeName, file);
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
    // DatabaseHelper يمتلك دورة حياة قاعدة البيانات الواحدة.
  }
}
).hasMatch(safeName)) {
      throw const FormatException('اسم ملف الكتاب غير صالح');
    }
    final documents = await getApplicationDocumentsDirectory();
    final directory = Directory(p.join(documents.path, 'fiqh-library'));
    await directory.create(recursive: true);
    final file = File(p.join(directory.path, safeName));
    if (!await file.exists() || await file.length() == 0) {
      await _downloadEpub(safeName, file);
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
    // DatabaseHelper يمتلك دورة حياة قاعدة البيانات الواحدة.
  }
}

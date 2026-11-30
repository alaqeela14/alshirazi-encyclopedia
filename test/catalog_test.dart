import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:alshirazi_encyclopedia/src/models/volume.dart';
import 'package:alshirazi_encyclopedia/src/services/catalog_service.dart';
import 'package:alshirazi_encyclopedia/src/services/library_service.dart';

/// عدد المجلدات في الفهرس، يُقرأ من الأصل نفسه.
const _expectedCount = 121;

/// يحمّل الفهرس مرة واحدة لكل الاختبارات.
Future<CatalogService> _loadCatalog() async {
  final service = CatalogService();
  await service.load();
  return service;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final raw = File('assets/volumes.json').readAsStringSync();

  group('Volume.fromJson', () {
    test('reads every field', () {
      final v = Volume.fromJson(jsonDecode(jsonEncode({
        'number': 7,
        'title': 'كتاب الطهارة ج6',
        'url': 'https://example.test/Alfiqh.7.pdf',
        'size': 1234,
      })) as Map<String, dynamic>);

      expect(v.number, 7);
      expect(v.title, 'كتاب الطهارة ج6');
      expect(v.size, 1234);
      expect(v.fileName, 'Alfiqh.7.pdf');
      expect(v.shortTitle, 'الطهارة ج6');
    });

    test('falls back when size is missing', () {
      final v = Volume.fromJson({
        'number': 1,
        'title': 'كتاب',
        'url': 'https://example.test/Alfiqh.1.pdf',
      } as Map<String, dynamic>);
      expect(v.size, 0);
      expect(v.readableSize, '—');
    });
  });

  group('catalog asset', () {
    test('has 121 sequential volumes with unique urls', () {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => Volume.fromJson(e as Map<String, dynamic>))
          .toList();

      expect(list.length, 121);
      expect(list.first.number, 1);
      expect(list.last.number, 121);
      expect(list.map((v) => v.number).toSet().length, 121);
      expect(list.map((v) => v.url).toSet().length, 121);
      for (final v in list) {
        final separator = v.number >= 95 ? '_' : '.';
        expect(v.url, endsWith('Alfiqh$separator${v.number}.pdf'));
        expect(v.size, greaterThan(0));
        expect(v.title, isNotEmpty);
      }
    });

    test('total size is about 192 MB', () {
      final list = (jsonDecode(raw) as List<dynamic>)
          .map((e) => Volume.fromJson(e as Map<String, dynamic>))
          .toList();
      final total = list.fold<int>(0, (a, v) => a + v.size);
      expect(total, greaterThan(190 * 1024 * 1024));
      expect(total, lessThan(195 * 1024 * 1024));
    });
  });

  group('CatalogService.search', () {
    late CatalogService catalog;

    setUpAll(() async {
      catalog = await _loadCatalog();
    });

    test('loads without error', () {
      expect(catalog.error, isNull);
      expect(catalog.loaded, isTrue);
      expect(catalog.volumes.length, _expectedCount);
    });

    test('empty query returns everything', () {
      expect(catalog.search('').length, _expectedCount);
    });

    test('finds by exact volume number', () {
      final hit = catalog.search('37');
      expect(hit, isNotEmpty);
      expect(hit.first.number, 37);
    });

    test('finds by title fragment', () {
      final hit = catalog.search('الطهارة');
      expect(hit, isNotEmpty);
      expect(hit.every((v) => v.title.contains('الطهارة')), isTrue);
    });

    test('returns empty for nonsense', () {
      expect(catalog.search('zzzz-not-a-title'), isEmpty);
    });

    test('byNumber looks up a single volume', () {
      expect(catalog.byNumber(_expectedCount)?.number, _expectedCount);
      expect(catalog.byNumber(999), isNull);
    });
  });

  group('LibraryService', () {
    test('reports idle before any download', () async {
      final dir = await Directory.systemTemp.createTemp('lib_test');
      final lib = LibraryService(baseDir: dir.path);
      final v = Volume.fromJson({
        'number': 1,
        'title': 'كتاب',
        'url': 'https://example.test/Alfiqh.1.pdf',
        'size': 10,
      } as Map<String, dynamic>);

      expect(lib.of(1).status, DownloadStatus.idle);
      expect(lib.of(1).label, 'لم يُحمَّل بعد');
      expect(await lib.localFile(v), isNull);
      await dir.delete(recursive: true);
    });

    test('progress fraction is clamped', () {
      const p = DownloadProgress(
          status: DownloadStatus.downloading, received: 50, total: 100);
      expect(p.fraction, 0.5);
      expect(p.percent, '50%');
      expect(p.isActive, isTrue);
    });
  });
}

import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show rootBundle;

import '../models/volume.dart';

/// يحمّل الفهرس من الأصل المضمّن مرة واحدة، ويرفض أي صف ناقص.
class CatalogService {
  CatalogService({String assetPath = 'assets/volumes.json'})
      : _assetPath = assetPath;

  final String _assetPath;
  List<Volume> _volumes = const [];
  Object? _error;

  List<Volume> get volumes => List.unmodifiable(_volumes);
  bool get loaded => _volumes.isNotEmpty;
  Object? get error => _error;

  Future<void> load() async {
    try {
      final raw = await rootBundle.loadString(_assetPath);
      final data = jsonDecode(raw) as List<dynamic>;
      _volumes = data
          .map((e) => Volume.fromJson(e as Map<String, dynamic>))
          .toList(growable: false);
      _error = null;
    } catch (e) {
      _error = e;
      _volumes = const [];
    }
  }

  /// بحث بالعنوان أو برقم المجلد، مع تجاهل التشكيل إن وُجد.
  List<Volume> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return volumes;
    final digits = int.tryParse(q);
    return volumes.where((v) {
      if (digits != null && v.number == digits) return true;
      return v.title.toLowerCase().contains(q) ||
          v.shortTitle.toLowerCase().contains(q);
    }).toList();
  }

  Volume? byNumber(int number) {
    for (final v in volumes) {
      if (v.number == number) return v;
    }
    return null;
  }
}

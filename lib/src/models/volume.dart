import 'package:flutter/foundation.dart';

/// نموذج بيانات المجلد كما يرد في `assets/volumes.json`.
class Volume {
  const Volume({
    required this.number,
    required this.title,
    required this.url,
    required this.size,
  });

  final int number;
  final String title;
  final String url;

  /// حجم ملف PDF بالبايت كما هو مسجّل في الإصدار.
  final int size;

  factory Volume.fromJson(Map<String, dynamic> json) => Volume(
        number: json['number'] as int,
        title: (json['title'] as String).trim(),
        url: json['url'] as String,
        size: (json['size'] as num?)?.toInt() ?? 0,
      );

  Map<String, dynamic> toJson() => {
        'number': number,
        'title': title,
        'url': url,
        'size': size,
      };

  /// حجم مقروء مثل «1.5 MB».
  String get readableSize {
    if (size <= 0) return '—';
    if (size < 1024 * 1024) return '${(size / 1024).toStringAsFixed(0)} KB';
    return '${(size / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  /// اسم الملف كما في الإصدار، وهو نفسه اسم الملف المحفوظ محليًا.
  String get fileName => url.split('/').last;

  /// العنوان المختصر المعروض في القوائم.
  String get shortTitle => title.replaceFirst(RegExp(r'^كتاب\s*'), '');

  @override
  String toString() => 'Volume($number, $title)';
}

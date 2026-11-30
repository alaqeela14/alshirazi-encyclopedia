import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/volume.dart';

enum DownloadStatus { idle, downloading, done, failed }

/// حالة تحميل مجلد واحد.
@immutable
class DownloadProgress {
  const DownloadProgress({
    required this.status,
    this.received = 0,
    this.total = 0,
    this.path,
    this.error,
  });

  final DownloadStatus status;
  final int received;
  final int total;
  final String? path;
  final String? error;

  double get fraction => total > 0 ? (received / total).clamp(0, 1) : 0;
  bool get isActive => status == DownloadStatus.downloading;
  bool get isDone => status == DownloadStatus.done;

  String get percent => '${(fraction * 100).toStringAsFixed(0)}%';

  String get label {
    switch (status) {
      case DownloadStatus.idle:
        return 'لم يُحمَّل بعد';
      case DownloadStatus.downloading:
        return 'جارٍ التحميل $percent';
      case DownloadStatus.done:
        return 'محفوظ على الجهاز';
      case DownloadStatus.failed:
        return 'تعذّر التحميل';
    }
  }

  DownloadProgress copyWith({
    DownloadStatus? status,
    int? received,
    int? total,
    String? path,
    String? error,
    bool clearError = false,
  }) =>
      DownloadProgress(
        status: status ?? this.status,
        received: received ?? this.received,
        total: total ?? this.total,
        path: path ?? this.path,
        error: clearError ? null : (error ?? this.error),
      );
}

/// يحفظ ملفات الكتب على الجهاز بعد أول تحميل، ثم يعيد استخدامها دون إنترنت.
class LibraryService extends ChangeNotifier {
  LibraryService({http.Client? client, String? baseDir})
      : _client = client ?? http.Client(),
        _baseDirOverride = baseDir;

  final http.Client _client;
  final String? _baseDirOverride;
  final Map<int, DownloadProgress> _state = {};
  Directory? _dir;
  bool _restored = false;

  static const _prefsKey = 'downloaded_volumes';

  Map<int, DownloadProgress> get state => Map.unmodifiable(_state);
  bool get restored => _restored;
  Directory? get directory => _dir;

  DownloadProgress of(int number) =>
      _state[number] ?? const DownloadProgress(status: DownloadStatus.idle);

  Future<Directory> _ensureDir() async {
    final cached = _dir;
    if (cached != null) return cached;
    final root = _baseDirOverride != null
        ? Directory(_baseDirOverride)
        : await getApplicationDocumentsDirectory();
    final dir = Directory('${root.path}${Platform.pathSeparator}volumes');
    if (!await dir.exists()) await dir.create(recursive: true);
    _dir = dir;
    return dir;
  }

  /// الملف المحلي إن كان موجودًا، وإلا null.
  Future<File?> localFile(Volume volume) async {
    final dir = await _ensureDir();
    final file = File('${dir.path}${Platform.pathSeparator}${volume.fileName}');
    return await file.exists() ? file : null;
  }

  Future<void> restore() async {
    if (_restored) return;
    _restored = true;
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey) ?? const <String>[];
    final dir = await _ensureDir();
    for (final name in saved) {
      final file = File('${dir.path}${Platform.pathSeparator}$name');
      if (!await file.exists()) continue;
      final number = _numberFromName(name);
      if (number == null) continue;
      final len = await file.length();
      _state[number] = DownloadProgress(
        status: DownloadStatus.done,
        received: len,
        total: len,
        path: file.path,
      );
    }
    notifyListeners();
  }

  int? _numberFromName(String name) {
    final m = RegExp(r'^Alfiqh[._](\d+)\.pdf').firstMatch(name);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  Future<void> _persistName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey) ?? <String>[];
    if (saved.contains(name)) return;
    saved.add(name);
    await prefs.setStringList(_prefsKey, saved);
  }

  Future<void> download(Volume volume) async {
    final existing = await localFile(volume);
    if (existing != null) {
      final len = await existing.length();
      _state[volume.number] = DownloadProgress(
        status: DownloadStatus.done,
        received: len,
        total: len,
        path: existing.path,
      );
      notifyListeners();
      return;
    }

    _state[volume.number] = DownloadProgress(
      status: DownloadStatus.downloading,
      total: volume.size,
    );
    notifyListeners();

    try {
      final dir = await _ensureDir();
      final target = File('${dir.path}${Platform.pathSeparator}${volume.fileName}');
      final partial = File('${target.path}.part');

      final response = await _client.send(http.Request('GET', Uri.parse(volume.url)));
      if (response.statusCode != 200) {
        final partialExists = await partial.exists();
        if (partialExists) await partial.delete();
        _state[volume.number] = DownloadProgress(
          status: DownloadStatus.failed,
          error: 'الخادم رد بالرمز ${response.statusCode}',
        );
        notifyListeners();
        return;
      }

      final expected = response.contentLength ?? volume.size;
      final sink = partial.openWrite();
      var received = 0;
      var lastTick = DateTime.now();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastTick).inMilliseconds > 120 || received >= expected) {
            lastTick = now;
            _state[volume.number] = DownloadProgress(
              status: DownloadStatus.downloading,
              received: received,
              total: expected > 0 ? expected : received,
            );
            notifyListeners();
          }
        }
        await sink.flush();
        await sink.close();
      } catch (_) {
        await sink.close();
        rethrow;
      }

      if (await partial.exists()) {
        if (await target.exists()) await target.delete();
        await partial.rename(target.path);
      }
      await _persistName(volume.fileName);

      final len = await target.length();
      _state[volume.number] = DownloadProgress(
        status: DownloadStatus.done,
        received: len,
        total: len,
        path: target.path,
      );
      notifyListeners();
    } catch (e) {
      _state[volume.number] = DownloadProgress(
        status: DownloadStatus.failed,
        received: 0,
        total: volume.size,
        error: e.toString(),
      );
      notifyListeners();
    }
  }

  Future<void> remove(Volume volume) async {
    final file = await localFile(volume);
    if (file != null && await file.exists()) await file.delete();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey) ?? <String>[];
    saved.remove(volume.fileName);
    await prefs.setStringList(_prefsKey, saved);
    _state.remove(volume.number);
    notifyListeners();
  }

  Future<void> clearAll() async {
    final dir = await _ensureDir();
    await for (final e in dir.list()) {
      if (e is File) await e.delete();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    _state.clear();
    notifyListeners();
  }

  /// إجمالي المساحة المستخدمة على الجهاز بالبايت.
  Future<int> usedBytes() async {
    final dir = await _ensureDir();
    var total = 0;
    await for (final e in dir.list()) {
      if (e is File) total += await e.length();
    }
    return total;
  }
}
).firstMatch(name);
    return m == null ? null : int.tryParse(m.group(1)!);
  }

  Future<void> _persistName(String name) async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey) ?? <String>[];
    if (saved.contains(name)) return;
    saved.add(name);
    await prefs.setStringList(_prefsKey, saved);
  }

  Future<void> download(Volume volume) async {
    final existing = await localFile(volume);
    if (existing != null) {
      final len = await existing.length();
      _state[volume.number] = DownloadProgress(
        status: DownloadStatus.done,
        received: len,
        total: len,
        path: existing.path,
      );
      notifyListeners();
      return;
    }

    _state[volume.number] = DownloadProgress(
      status: DownloadStatus.downloading,
      total: volume.size,
    );
    notifyListeners();

    try {
      final dir = await _ensureDir();
      final target = File('${dir.path}${Platform.pathSeparator}${volume.fileName}');
      final partial = File('${target.path}.part');

      final response = await _client.send(http.Request('GET', Uri.parse(volume.url)));
      if (response.statusCode != 200) {
        final partialExists = await partial.exists();
        if (partialExists) await partial.delete();
        _state[volume.number] = DownloadProgress(
          status: DownloadStatus.failed,
          error: 'الخادم رد بالرمز ${response.statusCode}',
        );
        notifyListeners();
        return;
      }

      final expected = response.contentLength ?? volume.size;
      final sink = partial.openWrite();
      var received = 0;
      var lastTick = DateTime.now();
      try {
        await for (final chunk in response.stream) {
          sink.add(chunk);
          received += chunk.length;
          final now = DateTime.now();
          if (now.difference(lastTick).inMilliseconds > 120 || received >= expected) {
            lastTick = now;
            _state[volume.number] = DownloadProgress(
              status: DownloadStatus.downloading,
              received: received,
              total: expected > 0 ? expected : received,
            );
            notifyListeners();
          }
        }
        await sink.flush();
        await sink.close();
      } catch (_) {
        await sink.close();
        rethrow;
      }

      if (await partial.exists()) {
        if (await target.exists()) await target.delete();
        await partial.rename(target.path);
      }
      await _persistName(volume.fileName);

      final len = await target.length();
      _state[volume.number] = DownloadProgress(
        status: DownloadStatus.done,
        received: len,
        total: len,
        path: target.path,
      );
      notifyListeners();
    } catch (e) {
      _state[volume.number] = DownloadProgress(
        status: DownloadStatus.failed,
        received: 0,
        total: volume.size,
        error: e.toString(),
      );
      notifyListeners();
    }
  }

  Future<void> remove(Volume volume) async {
    final file = await localFile(volume);
    if (file != null && await file.exists()) await file.delete();
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList(_prefsKey) ?? <String>[];
    saved.remove(volume.fileName);
    await prefs.setStringList(_prefsKey, saved);
    _state.remove(volume.number);
    notifyListeners();
  }

  Future<void> clearAll() async {
    final dir = await _ensureDir();
    await for (final e in dir.list()) {
      if (e is File) await e.delete();
    }
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove(_prefsKey);
    _state.clear();
    notifyListeners();
  }

  /// إجمالي المساحة المستخدمة على الجهاز بالبايت.
  Future<int> usedBytes() async {
    final dir = await _ensureDir();
    var total = 0;
    await for (final e in dir.list()) {
      if (e is File) total += await e.length();
    }
    return total;
  }
}

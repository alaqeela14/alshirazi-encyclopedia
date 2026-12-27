import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/volume.dart';
import '../services/catalog_service.dart';
import '../services/library_service.dart';
import '../services/database_helper.dart';
import '../services/search_index_service.dart';
import 'epub_reader_screen.dart' as epub;
import 'reader_screen.dart' as pdf;

enum _Mode { names, words, page, number }

/// مصدر البحث لخيار «بحث بالكلمات».
enum _SearchSource { offline, online }

/// اختيار المجلدات للبحث.
enum _VolumeSelection { all, single, multiple }

/// نوع البحث النصي.
enum _SearchType { word, words, phrase }

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, required this.catalog, required this.library});
  final CatalogService catalog;
  final LibraryService library;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  SearchIndexService? _index;
  final _query = TextEditingController();
  _Mode _mode = _Mode.words;
  int? _volumeNumber;
  List<SearchHit> _hits = [];
  List<Volume> _volumes = [];
  bool _searching = false, _openingBook = false;

  /// صحيح حتى تصبح قاعدة البيانات غير المتصلة جاهزة (مضمّنة أو محمّلة).
  bool _preparing = true;
  bool _preparingError = false;
  double _downloadProgress = 0.0;

  /// إعدادات «بحث بالكلمات».
  _SearchSource _source = _SearchSource.offline;
  _VolumeSelection _volumeSelection = _VolumeSelection.all;
  _SearchType _searchType = _SearchType.word;
  final List<int> _selectedVolumes = [];
  Set<int> _multipleSelected = {};

  /// عداد جيل البحث لمنع ظهور نتائج استعلام قديم بعد كتابة استعلام أحدث.
  int _searchGeneration = 0;

  String? _message;
  Timer? _debounce;
  List<String> _history = [];

  static const _historyKey = 'search_history_v1';

  @override
  void initState() {
    super.initState();
    _volumeNumber =
        widget.catalog.volumes.isEmpty ? null : widget.catalog.volumes.first.number;
    _loadHistory();
    _prepare();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey);
    if (!mounted || raw == null) return;
    try {
      final decoded = jsonDecode(raw) as List<dynamic>;
      setState(() => _history = decoded.cast<String>());
    } catch (_) {}
  }

  Future<void> _recordSearch(String q) async {
    _history.remove(q);
    _history.insert(0, q);
    if (_history.length > 50) _history = _history.sublist(0, 50);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_historyKey, jsonEncode(_history));
  }

  /// يفتح قاعدة البيانات إذا كانت متوفرة؛ وإلا يحملها في الخلفية
  /// مع ترك الواجهة تفاعلية بالكامل.
  Future<void> _prepare() async {
    if (!mounted) return;
    setState(() { _preparing = true; _preparingError = false; });

    // المسار السريع: قاعدة موجودة مسبقاً (مضمّنة أو محمّلة سابقاً)
    try {
      final opened = await SearchIndexService.openOffline();
      if (!mounted) { await opened.close(); return; }
      if (mounted) {
        setState(() { _index = opened; _preparing = false; });
      }
      return;
    } catch (_) {
      // غير متوفرة بعد؛ انتقل إلى مسار التنزيل
    }

    final ok = await DatabaseHelper.ensureDownloaded();
    if (!mounted) return;

    if (ok) {
      try {
        final opened = await SearchIndexService.openOffline();
        if (!mounted) { await opened.close(); return; }
        if (mounted) {
          setState(() {
            _index = opened;
            _preparing = false;
            _preparingError = false;
          });
        }
      } catch (_) {
        if (mounted) setState(() { _preparing = false; _preparingError = true; });
      }
    } else if (mounted) {
      setState(() { _preparing = false; _preparingError = true; });
    }
  }

  /// إعادة المحاولة بعد فشل، دون مغادرة الشاشة.
  Future<void> _retryPrepare() async {
    await DatabaseHelper.close();
    if (!mounted) return;
    setState(() { _index = null; _preparingError = false; });
    await _prepare();
  }

  String get _hint => switch (_mode) {
        _Mode.names => 'اكتب اسم الكتاب أو عنوانه',
        _Mode.words => 'اكتب الكلمة المراد البحث عنها',
        _Mode.page => 'أدخل رقم الصفحة',
        _Mode.number => 'أدخل رقم الموسوعة',
      };

  /// صحيح عندما يكون البحث متاحاً (لا تجميد، génération حديثة).
  bool get _canSearch =>
      !_searching && (_mode == _Mode.words ? _index != null : true);

  /// начинает جيل بحث جديد ويعيد رقمه. أي استدعاء لـ setState بعد استعلام أقدم
  /// سيتجاهل نتائجه لأن الجيل تغيّر.
  int _beginSearch() {
    _searchGeneration++;
    return _searchGeneration;
  }

  Future<void> _search({bool unfocus = true, bool recordHistory = true}) async {
    if (unfocus) FocusScope.of(context).unfocus();
    final q = _query.text.trim();
    if (q.isEmpty) {
      setState(() => _message = 'أدخل عبارة البحث أولاً');
      return;
    }
    if (recordHistory) await _recordSearch(q);

    final generation = _beginSearch();
    setState(() {
      _searching = true;
      _message = null;
      _hits = [];
      _volumes = [];
    });

    try {
      switch (_mode) {
        case _Mode.words:
          if (_index == null) {
            if (_searchGeneration != generation) break;
            _message = _preparing
                ? 'جارٍ تجهيز البحث، انتظر لحظات…'
                : 'تعذّر تجهيز البحث. اضغط إعادة المحاولة.';
            break;
          }
          final List<int>? volumes;
          switch (_volumeSelection) {
            case _VolumeSelection.all:
              volumes = null;
              break;
            case _VolumeSelection.single:
              volumes = _volumeNumber != null ? [_volumeNumber!] : null;
              break;
            case _VolumeSelection.multiple:
              volumes = _multipleSelected.isNotEmpty
                  ? _multipleSelected.toList()
                  : null;
              break;
          }
          final hits = await _index!.search(
            query: q,
            limit: 100,
            phrase: _searchType == _SearchType.phrase,
            volumeNumbers: volumes,
          );
          if (_searchGeneration != generation) break;
          if (!mounted) break;
          setState(() {
            _hits = hits;
            if (hits.isEmpty) _message = 'لا توجد كلمة مطابقة في الموسوعة';
          });
          break;

        case _Mode.names:
          final found = widget.catalog.search(q);
          if (_searchGeneration != generation) break;
          if (!mounted) break;
          setState(() {
            _volumes = found;
            if (found.isEmpty) _message = 'لا توجد كتب بهذا الاسم';
          });
          break;

        case _Mode.number:
          final v = int.tryParse(q);
          final found = v == null ? null : widget.catalog.byNumber(v);
          if (_searchGeneration != generation) break;
          if (!mounted) break;
          setState(() {
            if (found != null) _volumes = [found];
            else _message = 'لم نعثر على موسوعة بهذا الرقم';
          });
          break;

        case _Mode.page:
          final page = int.tryParse(q);
          final found = _volumeNumber == null
              ? null
              : widget.catalog.byNumber(_volumeNumber!);
          if (_searchGeneration != generation) break;
          if (!mounted) break;
          setState(() {
            if (page == null) {
              _message = 'أدخل رقم صفحة صحيحاً';
            } else if (found == null) {
              _message = 'لم نعثر على موسوعة بهذا الرقم';
            } else {
              _volumes = [found];
              _message = null;
            }
          });
          break;
      }
    } catch (_) {
      if (mounted && _searchGeneration == generation) {
        setState(() => _message = 'تعذّر إتمام البحث. حاول مرة أخرى.');
      }
    }
    if (mounted && _searchGeneration == generation) {
      setState(() => _searching = false);
    }
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _hits = [];
    _message = null;
    if (_mode != _Mode.words || value.trim().isEmpty) {
      setState(() {});
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 200), () {
      if (mounted) _search(unfocus: false, recordHistory: false);
    });
    setState(() {});
  }

  Future<void> _openHit(SearchHit hit) async {
    if (_openingBook) return;
    final generation = _searchGeneration;
    setState(() => _openingBook = true);
    try {
      final path = await _index!.ensureEpub(hit.epubFile);
      if (generation != _searchGeneration) return;
      if (!mounted) return;
      await Navigator.push(
        context,
        MaterialPageRoute(
          builder: (_) => epub.ReaderScreen(
            title: hit.title,
            epubPath: path,
            pageNumber: hit.pageNumber,
          ),
        ),
      );
    } catch (e) {
      if (generation != _searchGeneration) return;
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('تعذّر فتح الكتاب: $e')),
      );
    } finally {
      if (generation != _searchGeneration) return;
      if (mounted) setState(() => _openingBook = false);
    }
  }

  void _openVolume(Volume v) {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => pdf.ReaderScreen(
          volume: v,
          library: widget.library,
          initialPage:
              _mode == _Mode.page ? (int.tryParse(_query.text.trim()) ?? 1) : 1,
        ),
      ),
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _query.dispose();
    _index?.close();
    super.dispose();
  }

  /// بناء محتوى منطقة التحضير (التحميل الأول أو الخطأ).
  Widget _preparingBody() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: _preparingError
            ? Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.cloud_off, size: 44),
                  const SizedBox(height: 14),
                  const Text(
                    'تعذّر تجهيز البحث دون اتصال.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  if (DatabaseHelper.downloadError != null)
                    Text(
                      DatabaseHelper.downloadError!,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontSize: 12),
                    ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    onPressed: _retryPrepare,
                    icon: const Icon(Icons.refresh),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              )
            : Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const CircularProgressIndicator(),
                  const SizedBox(height: 18),
                  const Text(
                    'جارٍ تحميل فهرس البحث الشامل لأول مرة…',
                    textAlign: TextAlign.center,
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${(_downloadProgress * 100).round()}%',
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 4),
                  const Text(
                    'البحث بالأسماء والأرقام متاح الآن',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 12),
                  ),
                ],
              ),
      ),
    );
  }

  /// تمييز الكلمات المطابقة داخل المقتطف باستخدام Background.
  List<TextSpan> _highlightExcerpt(String excerpt, List<String> terms) {
    if (terms.isEmpty) return [TextSpan(text: excerpt)];
    final spans = <TextSpan>[];
    var remaining = excerpt;
    while (remaining.isNotEmpty) {
      int bestPos = remaining.length;
      String bestTerm = '';
      for (final term in terms) {
        final pos = remaining.indexOf(term);
        if (pos >= 0 && pos < bestPos) {
          bestPos = pos;
          bestTerm = term;
        }
      }
      if (bestTerm.isEmpty) {
        spans.add(TextSpan(text: remaining));
        break;
      }
      if (bestPos > 0) {
        spans.add(TextSpan(text: remaining.substring(0, bestPos)));
      }
      spans.add(TextSpan(
        text: remaining.substring(bestPos, bestPos + bestTerm.length),
        style: const TextStyle(
          backgroundColor: Color(0xFFFFEB3B),
          fontWeight: FontWeight.bold,
        ),
      ));
      remaining = remaining.substring(bestPos + bestTerm.length);
    }
    return spans;
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('البحث في الموسوعة'),
          actions: [
            IconButton(
              tooltip: 'سجل البحث',
              onPressed: _showHistory,
              icon: const Icon(Icons.history),
            ),
          ],
        ),
        body: Column(
          children: [
            // نوع البحث (الأربعة مسميات كما هي)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
              child: DropdownButtonFormField<_Mode>(
                value: _mode,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'نوع البحث',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(
                      value: _Mode.names, child: Text('بحث بأسماء الكتب')),
                  DropdownMenuItem(
                      value: _Mode.words, child: Text('بحث بالكلمات')),
                  DropdownMenuItem(
                      value: _Mode.page, child: Text('بحث برقم الصفحة')),
                  DropdownMenuItem(
                      value: _Mode.number, child: Text('بحث برقم الكتاب')),
                ],
                onChanged: (v) => setState(() {
                  _mode = v ?? _Mode.words;
                  _query.clear();
                  _hits = [];
                  _volumes = [];
                  _message = null;
                }),
              ),
            ),

            // ---- إعدادات خاصة بـ «بحث بالكلمات» فقط ----
            if (_mode == _Mode.words) ...[
              // ملاحظة: خيار البحث الأونلاين مخفي مؤقتاً حتى يتم توفير مصدر إلكتروني موثوق.
              // البحث يعمل حالياً عبر قاعدة البيانات المحلية (أوفلاين) فقط.

              // اختيار المجلدات: جميع / واحد / متعدد
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: SegmentedButton<_VolumeSelection>(
                  segments: const [
                    ButtonSegment(
                      value: _VolumeSelection.all,
                      label: Text('جميع المجلدات'),
                      icon: Icon(Icons.layers),
                    ),
                    ButtonSegment(
                      value: _VolumeSelection.single,
                      label: Text('مجلد واحد'),
                      icon: Icon(Icons.menu_book),
                    ),
                    ButtonSegment(
                      value: _VolumeSelection.multiple,
                      label: Text('مجلدات محددة'),
                      icon: Icon(Icons.menu_book_outlined),
                    ),
                  ],
                  selected: {_volumeSelection},
                  onSelectionChanged: (set) {
                    setState(() {
                      _volumeSelection = set.first;
                      if (_volumeSelection != _VolumeSelection.multiple) {
                        _multipleSelected.clear();
                      }
                    });
                  },
                ),
              ),

              // مجلد واحد
              if (_volumeSelection == _VolumeSelection.single)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: DropdownButtonFormField<int>(
                    value: _volumeNumber,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'اختر المجلد',
                      border: OutlineInputBorder(),
                    ),
                    items: widget.catalog.volumes
                        .map((v) => DropdownMenuItem(
                              value: v.number,
                              child: Text('المجلد ${v.number} — ${v.shortTitle}',
                                  overflow: TextOverflow.ellipsis),
                            ))
                        .toList(),
                    onChanged: (v) => setState(() => _volumeNumber = v),
                  ),
                ),

              // مجلدات محددة (تحديد متعدد)
              if (_volumeSelection == _VolumeSelection.multiple)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: widget.catalog.volumes.map((v) {
                      final selected = _multipleSelected.contains(v.number);
                      return FilterChip(
                        label: Text('${v.number}'),
                        selected: selected,
                        onSelected: (on) {
                          setState(() {
                            if (on) _multipleSelected.add(v.number);
                            else _multipleSelected.remove(v.number);
                          });
                        },
                      );
                    }).toList(),
                  ),
                ),

              // نوع البحث: كلمة / كلمات / عبارة
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: SegmentedButton<_SearchType>(
                  segments: const [
                    ButtonSegment(
                      value: _SearchType.word,
                      label: Text('كلمة واحدة'),
                      icon: Icon(Icons.text_fields),
                    ),
                    ButtonSegment(
                      value: _SearchType.words,
                      label: Text('عدة كلمات'),
                      icon: Icon(Icons.list),
                    ),
                    ButtonSegment(
                      value: _SearchType.phrase,
                      label: Text('عبارة كاملة'),
                      icon: Icon(Icons.format_quote),
                    ),
                  ],
                  selected: {_searchType},
                  onSelectionChanged: (set) =>
                      setState(() => _searchType = set.first),
                ),
              ),
            ],

            // حقل الإدخال
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
              child: TextField(
                controller: _query,
                autofocus: true,
                keyboardType: (_mode == _Mode.page || _mode == _Mode.number)
                    ? TextInputType.number
                    : TextInputType.text,
                textInputAction: TextInputAction.search,
                onChanged: _onQueryChanged,
                onSubmitted: (_) => _search(),
                decoration: InputDecoration(
                  hintText: _hint,
                  prefixIcon: const Icon(Icons.search),
                  suffixIcon: IconButton(
                    icon: const Icon(Icons.clear),
                    onPressed: () {
                      _debounce?.cancel();
                      _query.clear();
                      setState(() {
                        _hits = [];
                        _volumes = [];
                        _message = null;
                      });
                    },
                  ),
                  border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),

            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _canSearch ? _search : null,
                  icon: const Icon(Icons.search),
                  label: const Text('بحث'),
                ),
              ),
            ),
            if (_searching || _openingBook) const LinearProgressIndicator(),

            Expanded(
              child: _preparing && _mode == _Mode.words
                  ? _preparingBody()
                  : _hits.isNotEmpty
                      ? ListView.separated(
                          itemCount: _hits.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final h = _hits[i];
                            return ListTile(
                              leading: Icon(
                                h.contentType == 'footnote'
                                    ? Icons.sticky_note_2_outlined
                                    : Icons.menu_book_outlined,
                                color: h.contentType == 'footnote'
                                    ? Theme.of(context).colorScheme.secondary
                                    : Theme.of(context).colorScheme.primary,
                              ),
                              title: Text(
                                h.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              subtitle: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (h.contentType == 'footnote')
                                    Text(
                                      'حاشية رقم ${h.footnoteNumber ?? ''}',
                                      style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Theme.of(context).colorScheme.secondary,
                                      ),
                                    ),
                                  RichText(
                                    text: TextSpan(
                                      style: DefaultTextStyle.of(context)
                                          .style
                                          .copyWith(
                                              color: Theme.of(context)
                                                  .colorScheme
                                                  .onSurfaceVariant),
                                      children: _highlightExcerpt(
                                        h.excerpt,
                                        h.matchedTerms),
                                    ),
                                    maxLines: 3,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ],
                              ),
                              trailing: Text('ص ${h.pageNumber}'),
                              onTap:
                                  _openingBook ? null : () => _openHit(h),
                            );
                          },
                        )
                      : _volumes.isNotEmpty
                          ? ListView.separated(
                              itemCount: _volumes.length,
                              separatorBuilder: (_, __) =>
                                  const Divider(height: 1),
                              itemBuilder: (_, i) {
                                final v = _volumes[i];
                                return ListTile(
                                  leading: const Icon(Icons.menu_book),
                                  title: Text(v.title),
                                  subtitle:
                                      Text('رقم المجلد: ${v.number}'),
                                  trailing: const Icon(
                                      Icons.arrow_forward_ios, size: 16),
                                  onTap: () => _openVolume(v),
                                );
                              },
                            )
                          : Center(
                              child: Text(_message ??
                                  'اختر نوع البحث واكتب ما تريد البحث عنه')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showHistory() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(
                padding: EdgeInsets.all(14),
                child: Text('سجل البحث',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
              ),
              const Divider(height: 1),
              Flexible(
                child: _history.isEmpty
                    ? const Padding(
                        padding: EdgeInsets.all(24),
                        child: Text('لا توجد عمليات بحث سابقة'),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        itemCount: _history.length,
                        separatorBuilder: (_, __) =>
                            const Divider(height: 1),
                        itemBuilder: (_, index) {
                          final item = _history[index];
                          return ListTile(
                            leading: const Icon(Icons.history),
                            title: Text(item,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis),
                            onTap: () => Navigator.pop(sheetContext, item),
                            trailing: IconButton(
                              tooltip: 'حذف من السجل',
                              icon: const Icon(Icons.close, size: 19),
                              onPressed: () async {
                                _history.removeAt(index);
                                final prefs =
                                    await SharedPreferences.getInstance();
                                await prefs.setString(
                                    _historyKey, jsonEncode(_history));
                                Navigator.pop(sheetContext);
                                if (mounted) setState(() {});
                                await _showHistory();
                              },
                            ),
                          );
                        },
                      ),
              ),
            ],
          ),
        ),
      ),
    );
    if (selected != null && mounted) {
      _query.text = selected;
      await _search();
    }
  }
}

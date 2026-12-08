import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/volume.dart';
import '../services/catalog_service.dart';
import '../services/library_service.dart';
import '../services/search_index_service.dart';
import '../services/online_search_service.dart';
import '../services/offline_volume_search_service.dart';
import 'epub_reader_screen.dart' as epub;
import 'reader_screen.dart' as pdf;

enum _Mode { names, words, page, number }

/// مصدر البحث لخيار «بحث بالكلمات»: كامل عبر الشبكة أو فهارس مجلدات محلية.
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
  final _query = TextEditingController();
  _Mode _mode = _Mode.words;
  int? _volumeNumber;
  List<SearchHit> _hits = [];
  List<Volume> _volumes = [];
  bool _searching = false, _openingBook = false;

  /// صحيح حتى تصبح قاعدة البيانات غير المتصلة جاهزة (مضمّنة أو محمّلة).
  bool _preparing = true;
  Set<int> _offlineAvailable = {};

  /// إعدادات «بحث بالكلمات».
  _SearchSource _source = _SearchSource.online;
  _VolumeSelection _volumeSelection = _VolumeSelection.all;
  _SearchType _searchType = _SearchType.word;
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

  /// يكتشف الفهارس المنفصلة الموجودة على الجهاز دون فتح أو تنزيل قاعدة شاملة.
  Future<void> _prepare() async {
    if (!mounted) return;
    setState(() => _preparing = true);
    try {
      final available = await OfflineVolumeSearchService.availableVolumes();
      if (!mounted) return;
      setState(() {
        _offlineAvailable = available;
        _preparing = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() { _preparing = false; });
    }
  }

  List<int> _requestedVolumes() {
    switch (_volumeSelection) {
      case _VolumeSelection.all:
        return List<int>.generate(121, (i) => i + 1);
      case _VolumeSelection.single:
        return _volumeNumber == null ? [] : [_volumeNumber!];
      case _VolumeSelection.multiple:
        return _multipleSelected.toList()..sort();
    }
  }

  Future<void> _retryPrepare() async {
    final requested = _requestedVolumes();
    if (_volumeSelection == _VolumeSelection.all || requested.isEmpty) {
      setState(() => _message = 'اختر مجلداً واحداً أو مجلدات محددة لتنزيل فهارسها، تجنباً لتنزيل الموسوعة كاملة.');
      return;
    }
    setState(() { _preparing = true; _message = null; });
    try {
      for (final volume in requested) {
        if (!_offlineAvailable.contains(volume)) {
          await OfflineVolumeSearchService.downloadVolume(volume);
          if (!mounted) return;
          setState(() => _offlineAvailable = {..._offlineAvailable, volume});
        }
      }
      if (!mounted) return;
      setState(() { _preparing = false; });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('أصبحت فهارس ${requested.length} مجلداً متاحة دون إنترنت.')),
      );
    } catch (e) {
      if (!mounted) return;
      setState(() { _preparing = false; _message = 'تعذّر تنزيل الفهرس: $e'; });
    }
  }

  String get _hint => switch (_mode) {
        _Mode.names => 'اكتب اسم الكتاب أو عنوانه',
        _Mode.words => 'اكتب الكلمة المراد البحث عنها',
        _Mode.page => 'أدخل رقم الصفحة',
        _Mode.number => 'أدخل رقم الموسوعة',
      };

  /// صحيح عندما يكون البحث متاحاً (لا تجميد، génération حديثة).
  bool get _canSearch => !_searching &&
      (_mode == _Mode.words
          ? (_source == _SearchSource.online || _offlineAvailable.isNotEmpty)
          : true);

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
          if (_volumeSelection == _VolumeSelection.multiple &&
              _multipleSelected.isEmpty) {
            _message = 'حدّد المجلدات التي تريد البحث فيها أولاً.';
            break;
          }
          final List<int>? selected;
          switch (_volumeSelection) {
            case _VolumeSelection.all:
              selected = null;
              break;
            case _VolumeSelection.single:
              selected = _volumeNumber == null ? null : [_volumeNumber!];
              break;
            case _VolumeSelection.multiple:
              selected = _multipleSelected.isEmpty ? null : _multipleSelected.toList();
              break;
          }
          final List<SearchHit> hits;
          if (_source == _SearchSource.online) {
            hits = await OnlineSearchService.search(
              query: q,
              limit: 100,
              phrase: _searchType == _SearchType.phrase,
              volumeNumbers: selected,
            );
          } else {
            final available = selected == null
                ? (_offlineAvailable.toList()..sort())
                : selected.where(_offlineAvailable.contains).toList();
            if (available.isEmpty) {
              if (_searchGeneration == generation && mounted) {
                setState(() => _message = 'لا توجد فهارس محمّلة للمجلدات المحددة. اختر مجلداً ثم نزّل فهرسه.');
              }
              break;
            }
            hits = await OfflineVolumeSearchService.search(
              query: q, volumes: available, limit: 100,
              phrase: _searchType == _SearchType.phrase,
            );
          }
          if (_searchGeneration != generation) break;
          if (!mounted) break;
          setState(() {
            _hits = hits;
            if (hits.isEmpty) _message = 'لا توجد كلمة مطابقة في المجلدات المحددة';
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
      final path = await SearchIndexService.ensureEpubStandalone(hit.epubFile);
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
    super.dispose();
  }

  /// دعوة لتنزيل فهارس المجلدات التي يختارها المستخدم فقط.
  Widget _preparingBody() {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.cloud_download_outlined, size: 42),
            const SizedBox(height: 12),
            const Text('لا توجد فهارس محلية لهذا الاختيار بعد.',
              textAlign: TextAlign.center,
              style: TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
              'المجلدات المحمّلة دون إنترنت: ${_offlineAvailable.length} من 121. اختر مجلداً واحداً أو عدة مجلدات، ثم نزّل فهارسها فقط.',
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            FilledButton.icon(
              onPressed: _preparing ? null : _retryPrepare,
              icon: const Icon(Icons.download),
              label: Text(_preparing ? 'جارٍ التنزيل…' : 'تنزيل فهارس المجلدات المحددة'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 8),
              Text(_message!, textAlign: TextAlign.center),
            ],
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
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                child: SegmentedButton<_SearchSource>(
                  segments: const [
                    ButtonSegment(value: _SearchSource.online,
                      label: Text('عبر الإنترنت'), icon: Icon(Icons.cloud_outlined)),
                    ButtonSegment(value: _SearchSource.offline,
                      label: Text('دون إنترنت'), icon: Icon(Icons.offline_pin_outlined)),
                  ],
                  selected: {_source},
                  onSelectionChanged: (set) => setState(() {
                    _source = set.first;
                    _hits = [];
                    _message = null;
                  }),
                ),
              ),

              if (_source == _SearchSource.offline)
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'الفهارس المتاحة دون إنترنت: ${_offlineAvailable.length} من 121',
                      style: Theme.of(context).textTheme.bodySmall,
                    ),
                  ),
                ),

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

              if (_source == _SearchSource.offline &&
                  _offlineAvailable.isNotEmpty &&
                  _volumeSelection != _VolumeSelection.all &&
                  _requestedVolumes().any((v) => !_offlineAvailable.contains(v)))
                Padding(
                  padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                  child: SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: _preparing ? null : _retryPrepare,
                      icon: const Icon(Icons.download),
                      label: Text(_preparing
                          ? 'جارٍ تنزيل الفهارس…'
                          : 'تنزيل فهارس المجلدات المحددة'),
                    ),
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
              child: _mode == _Mode.words && _source == _SearchSource.offline &&
                      (_preparing || (_offlineAvailable.isEmpty && _message == null))
                  ? _preparingBody()
                  : _hits.isNotEmpty
                      ? ListView.separated(
                          itemCount: _hits.length,
                          separatorBuilder: (_, __) =>
                              const Divider(height: 1),
                          itemBuilder: (_, i) {
                            final h = _hits[i];
                            return ListTile(
                              title: Text(
                                h.title,
                                style: const TextStyle(
                                    fontWeight: FontWeight.bold),
                              ),
                              subtitle: RichText(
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

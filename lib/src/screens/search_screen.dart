import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:flutter/material.dart';
import '../models/volume.dart';
import '../services/catalog_service.dart';
import '../services/library_service.dart';
import '../services/search_index_service.dart';
import 'epub_reader_screen.dart' as epub;
import 'reader_screen.dart' as pdf;

enum _Mode { names, words, page, number }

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
  bool _loading = true, _searching = false, _openingBook = false;
  String? _message;
  int _searchGeneration = 0;
  List<String> _history = [];

  static const _historyKey = 'search_history_v1';

  @override
  void initState() {
    super.initState();
    _volumeNumber = widget.catalog.volumes.isEmpty ? null : widget.catalog.volumes.first.number;
    _loadHistory();
    _open();
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_historyKey);
    if (raw == null) return;
    try {
      final values = (jsonDecode(raw) as List).whereType<String>().toList();
      if (mounted) setState(() => _history = values);
    } catch (_) {
      if (mounted) setState(() => _history = []);
    }
  }

  Future<void> _recordSearch(String query) async {
    final value = query.trim();
    if (value.isEmpty) return;
    _history.remove(value);
    _history.insert(0, value);
    if (_history.length > 50) _history = _history.take(50).toList();
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_historyKey, jsonEncode(_history));
    if (mounted) setState(() {});
  }

  Future<void> _showHistory() async {
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setSheetState) => Directionality(
          textDirection: TextDirection.rtl,
          child: SafeArea(
            child: SizedBox(
              height: MediaQuery.of(sheetContext).size.height * 0.65,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: Row(
                      children: [
                        const Expanded(child: Text('سجل عمليات البحث', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold))),
                        if (_history.isNotEmpty)
                          TextButton.icon(
                            onPressed: () async {
                              _history.clear();
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.remove(_historyKey);
                              setSheetState(() {});
                              if (mounted) setState(() {});
                            },
                            icon: const Icon(Icons.delete_sweep_outlined, size: 18),
                            label: const Text('مسح الكل'),
                          ),
                      ],
                    ),
                  ),
                  const Divider(height: 1),
                  Expanded(
                    child: _history.isEmpty
                        ? const Center(child: Text('لا توجد عمليات بحث سابقة'))
                        : ListView.separated(
                            itemCount: _history.length,
                            separatorBuilder: (_, __) => const Divider(height: 1),
                            itemBuilder: (_, index) {
                              final item = _history[index];
                              return ListTile(
                                leading: const Icon(Icons.history),
                                title: Text(item, maxLines: 2, overflow: TextOverflow.ellipsis),
                                onTap: () => Navigator.pop(sheetContext, item),
                                trailing: IconButton(
                                  tooltip: 'حذف من السجل',
                                  icon: const Icon(Icons.close, size: 19),
                                  onPressed: () async {
                                    _history.removeAt(index);
                                    final prefs = await SharedPreferences.getInstance();
                                    await prefs.setString(_historyKey, jsonEncode(_history));
                                    setSheetState(() {});
                                    if (mounted) setState(() {});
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
        ),
      ),
    );
    if (selected != null && mounted) {
      _query.text = selected;
      await _search();
    }
  }

  Future<void> _open() async {
    if (mounted) setState(() { _loading = true; _message = null; });
    try {
      final opened = await SearchIndexService.openOffline();
      if (!mounted) {
        await opened.close();
        return;
      }
      final previous = _index;
      _index = opened;
      await previous?.close();
    } catch (_) {
      _message = 'تعذّر تجهيز البحث دون اتصال. يرجى إعادة فتح صفحة البحث.';
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  String get _hint => switch (_mode) {
    _Mode.names => 'اكتب اسم الكتاب أو عنوانه',
    _Mode.words => 'اكتب الكلمة المراد البحث عنها',
    _Mode.page => 'أدخل رقم الصفحة',
    _Mode.number => 'أدخل رقم الموسوعة',
  };

  Future<void> _search({bool unfocus = true, bool recordHistory = true}) async {
    if (unfocus) FocusScope.of(context).unfocus();
    final q = _query.text.trim();
    final generation = ++_searchGeneration;
    if (q.isEmpty) {
      if (mounted) setState(() {
        _searching = false;
        _hits = [];
        _volumes = [];
        _message = 'أدخل عبارة البحث أولاً';
      });
      return;
    }
    if (recordHistory) await _recordSearch(q);
    if (!mounted || generation != _searchGeneration) return;
    setState(() {
      _searching = true;
      _message = null;
      _hits = [];
      _volumes = [];
    });

    List<SearchHit> hits = [];
    List<Volume> volumes = [];
    String? message;
    try {
      switch (_mode) {
        case _Mode.words:
          if (_index == null) {
            message = 'تعذّر تجهيز البحث دون اتصال. يرجى إعادة فتح صفحة البحث.';
          } else {
            hits = await _index!.search(q);
            if (hits.isEmpty) message = 'لا توجد كلمة مطابقة في الموسوعة';
          }
          break;
        case _Mode.names:
          volumes = widget.catalog.search(q);
          if (volumes.isEmpty) message = 'لا توجد كتب بهذا الاسم';
          break;
        case _Mode.number:
          final v = int.tryParse(q);
          final found = v == null ? null : widget.catalog.byNumber(v);
          if (found != null) volumes = [found];
          else message = 'لم نعثر على موسوعة بهذا الرقم';
          break;
        case _Mode.page:
          final page = int.tryParse(q);
          final found = _volumeNumber == null ? null : widget.catalog.byNumber(_volumeNumber!);
          if (page == null || page < 1) message = 'أدخل رقم صفحة صحيحاً';
          else if (found == null) message = 'اختر رقم الموسوعة أولاً';
          else {
            volumes = [found];
            message = 'اضغط على الكتاب لفتحه، ثم انتقل إلى الصفحة المطلوبة ($page)';
          }
          break;
      }
    } catch (_) {
      message = 'تعذّر إتمام البحث. حاول مرة أخرى.';
    }
    if (!mounted || generation != _searchGeneration) return;
    setState(() {
      _hits = hits;
      _volumes = volumes;
      _message = message;
      _searching = false;
    });
  }

  void _onQueryChanged(String value) {
    // Run the indexed query immediately on each text change; a generation
    // counter prevents an older, slower query replacing newer results.
    if (value.trim().isEmpty) {
      _searchGeneration++;
      setState(() {
        _searching = false;
        _hits = [];
        _volumes = [];
        _message = null;
      });
      return;
    }
    if (_loading) {
      setState(() {});
      return;
    }
    _search(unfocus: false, recordHistory: false);
  }

  Future<void> _openHit(SearchHit hit) async {
    if (_openingBook) return;
    setState(() => _openingBook = true);
    try {
      final path = await _index!.ensureEpub(hit.epubFile);
      if (!mounted) return;
      await Navigator.push(context, MaterialPageRoute(
        builder: (_) => epub.ReaderScreen(
          title: hit.title, epubPath: path, pageNumber: hit.pageNumber,
        ),
      ));
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('تعذّر فتح الكتاب: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _openingBook = false);
    }
  }

  void _openVolume(Volume v) {
    Navigator.push(context, MaterialPageRoute(builder: (_) => pdf.ReaderScreen(volume: v, library: widget.library, initialPage: _mode == _Mode.page ? (int.tryParse(_query.text.trim()) ?? 1) : 1)));
  }

  @override
  void dispose() { _searchGeneration++; _query.dispose(); _index?.close(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        title: const Text('البحث في الموسوعة'),
        actions: [IconButton(tooltip: 'سجل البحث', onPressed: _showHistory, icon: const Icon(Icons.history))],
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
          child: DropdownButtonFormField<_Mode>(
            value: _mode,
            decoration: const InputDecoration(labelText: 'نوع البحث', prefixIcon: Icon(Icons.tune), border: OutlineInputBorder()),
            items: const [
              DropdownMenuItem(value: _Mode.names, child: Text('بحث بأسماء الكتب')),
              DropdownMenuItem(value: _Mode.words, child: Text('بحث بالكلمة داخل الكتب')),
              DropdownMenuItem(value: _Mode.page, child: Text('بحث برقم الصفحة')),
              DropdownMenuItem(value: _Mode.number, child: Text('بحث برقم الموسوعة')),
            ],
            onChanged: (v) => setState(() { _mode = v ?? _Mode.words; _query.clear(); _hits = []; _volumes = []; _message = null; }),
          ),
        ),
        if (_mode == _Mode.page)
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
            child: DropdownButtonFormField<int>(
              value: _volumeNumber, isExpanded: true,
              decoration: const InputDecoration(labelText: 'اختر رقم الموسوعة', border: OutlineInputBorder()),
              items: widget.catalog.volumes.map((v) => DropdownMenuItem(value: v.number, child: Text('الموسوعة ${v.number} — ${v.shortTitle}', overflow: TextOverflow.ellipsis))).toList(),
              onChanged: (v) => setState(() => _volumeNumber = v),
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
          child: TextField(
            controller: _query, autofocus: true,
            keyboardType: (_mode == _Mode.page || _mode == _Mode.number) ? TextInputType.number : TextInputType.text,
            textInputAction: TextInputAction.search,
            onChanged: _onQueryChanged,
            onSubmitted: (_) => _search(),
            decoration: InputDecoration(hintText: _hint, prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: () { _searchGeneration++; _query.clear(); setState(() { _searching = false; _hits = []; _volumes = []; _message = null; }); }),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(16))),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: SizedBox(width: double.infinity, child: FilledButton.icon(
            onPressed: _loading || _searching || (_mode == _Mode.words && _index == null) ? null : _search,
            icon: const Icon(Icons.search), label: const Text('بحث'))),
        ),
        if (_searching || _openingBook) const LinearProgressIndicator(),
        if (_loading && _mode == _Mode.words)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else
          Expanded(child: _hits.isNotEmpty
            ? ListView.separated(
                itemCount: _hits.length, separatorBuilder: (_, __) => const Divider(height: 1),
                itemBuilder: (_, i) { final h = _hits[i]; return ListTile(
                  title: Text(h.title, style: const TextStyle(fontWeight: FontWeight.bold)),
                  subtitle: Text(h.excerpt, maxLines: 3, overflow: TextOverflow.ellipsis),
                  trailing: Text('ص ${h.pageNumber}'), onTap: _openingBook ? null : () => _openHit(h)); })
            : _volumes.isNotEmpty
              ? ListView.separated(
                  itemCount: _volumes.length, separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) { final v = _volumes[i]; return ListTile(
                    leading: const Icon(Icons.menu_book), title: Text(v.title),
                    subtitle: Text('رقم الموسوعة: ${v.number}'), trailing: const Icon(Icons.arrow_forward_ios, size: 16),
                    onTap: () => _openVolume(v)); })
              : Center(child: Text(_message ?? 'اختر نوع البحث واكتب ما تريد البحث عنه'))),
      ]),
    ),
  );
}
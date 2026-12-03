import 'dart:async';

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
  Timer? _debounce;

  @override
  void initState() {
    super.initState();
    _volumeNumber = widget.catalog.volumes.isEmpty ? null : widget.catalog.volumes.first.number;
    _open();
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

  Future<void> _search({bool unfocus = true}) async {
    if (unfocus) FocusScope.of(context).unfocus();
    final q = _query.text.trim();
    if (q.isEmpty) { setState(() => _message = 'أدخل عبارة البحث أولاً'); return; }
    setState(() { _searching = true; _message = null; _hits = []; _volumes = []; });
    try {
      switch (_mode) {
        case _Mode.words:
          if (_index == null) { _message = 'تعذّر تجهيز البحث دون اتصال. يرجى إعادة فتح صفحة البحث.'; break; }
          _hits = await _index!.search(q);
          if (_hits.isEmpty) _message = 'لا توجد كلمة مطابقة في الموسوعة';
          break;
        case _Mode.names:
          _volumes = widget.catalog.search(q);
          if (_volumes.isEmpty) _message = 'لا توجد كتب بهذا الاسم';
          break;
        case _Mode.number:
          final v = int.tryParse(q);
          final found = v == null ? null : widget.catalog.byNumber(v);
          if (found != null) _volumes = [found];
          else _message = 'لم نعثر على موسوعة بهذا الرقم';
          break;
        case _Mode.page:
          final page = int.tryParse(q);
          final found = _volumeNumber == null ? null : widget.catalog.byNumber(_volumeNumber!);
          if (page == null || page < 1) _message = 'أدخل رقم صفحة صحيحاً';
          else if (found == null) _message = 'اختر رقم الموسوعة أولاً';
          else { _volumes = [found]; _message = 'اضغط على الكتاب لفتحه، ثم انتقل إلى الصفحة المطلوبة ($page)'; }
          break;
      }
    } catch (_) { _message = 'تعذّر إتمام البحث. حاول مرة أخرى.'; }
    if (mounted) setState(() => _searching = false);
  }

  void _onQueryChanged(String value) {
    _debounce?.cancel();
    _hits = [];
    _message = null;
    if (_mode != _Mode.words || value.trim().isEmpty || _loading) {
      setState(() {});
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 250), () {
      if (mounted) _search(unfocus: false);
    });
    setState(() {});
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
  void dispose() { _debounce?.cancel(); _query.dispose(); _index?.close(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('البحث في الموسوعة')),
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
              suffixIcon: IconButton(icon: const Icon(Icons.clear), onPressed: () { _debounce?.cancel(); _query.clear(); setState(() { _hits = []; _volumes = []; _message = null; }); }),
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
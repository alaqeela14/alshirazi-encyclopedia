import 'package:flutter/material.dart';

import '../services/search_index_service.dart';
import 'epub_reader_screen.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key});

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  SearchIndexService? _index;
  final _query = TextEditingController();
  List<SearchHit> _hits = const [];
  bool _loading = true;
  bool _searching = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _openIndex();
  }

  Future<void> _openIndex() async {
    try {
      _index = await SearchIndexService.openFromAssets();
    } catch (e) {
      _error = 'تعذّر تجهيز ملفات البحث التجريبية: $e';
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _search(String value) async {
    final index = _index;
    if (index == null) return;
    setState(() => _searching = true);
    try {
      final hits = await index.search(value);
      if (mounted) setState(() => _hits = hits);
    } catch (e) {
      if (mounted) setState(() => _error = 'تعذّر تنفيذ البحث: $e');
    }
    if (mounted) setState(() => _searching = false);
  }

  @override
  void dispose() {
    _query.dispose();
    _index?.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(title: const Text('البحث في الموسوعة')),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(14),
          child: TextField(
            controller: _query,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onSubmitted: _search,
            decoration: InputDecoration(
              hintText: 'ابحث في جميع المجلدات…',
              prefixIcon: const Icon(Icons.search),
              suffixIcon: IconButton(
                icon: const Icon(Icons.clear),
                onPressed: () {
                  _query.clear();
                  setState(() => _hits = const []);
                },
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
          ),
        ),
        if (_searching) const LinearProgressIndicator(),
        if (_loading)
          const Expanded(child: Center(child: CircularProgressIndicator()))
        else if (_error != null)
          Expanded(
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Text(_error!, textAlign: TextAlign.center),
              ),
            ),
          )
        else
          Expanded(
            child: _hits.isEmpty
                ? Center(
                    child: Text(
                      _query.text.isEmpty
                          ? 'اكتب عبارة للبحث في جميع المجلدات'
                          : 'لا توجد نتائج مطابقة',
                    ),
                  )
                : ListView.separated(
                    itemCount: _hits.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (context, i) {
                      final hit = _hits[i];
                      final epubPath =
                          '${indexDirectory(_index!)}'
                          '${_index!.libraryDirectory.path.isEmpty ? '' : '/'}'
                          '${hit.epubFile}';
                      return ListTile(
                        title: Text(
                          hit.title,
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 5),
                          child: Text(
                            hit.excerpt,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                        trailing: Text(
                          'ص ${hit.pageNumber}',
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        onTap: () {
                          Navigator.of(context).push(
                            MaterialPageRoute(
                              builder: (_) => ReaderScreen(
                                title: hit.title,
                                epubPath: epubPath,
                                pageNumber: hit.pageNumber,
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
          ),
      ]),
    ),
  );

  String indexDirectory(SearchIndexService service) =>
      service.epubDirectory.endsWith('/')
          ? service.epubDirectory
          : '${service.epubDirectory}/';
}

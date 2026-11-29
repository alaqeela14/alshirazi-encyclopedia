import 'package:flutter/material.dart';

import 'models/volume.dart';
import 'services/catalog_service.dart';
import 'services/library_service.dart';
import 'screens/reader_screen.dart';
import 'screens/settings_screen.dart';

const _green = Color(0xFF174B3A);
const _cream = Color(0xFFF7F6F1);

class FiqhEncyclopediaApp extends StatelessWidget {
  const FiqhEncyclopediaApp({super.key, required this.catalog});

  final CatalogService catalog;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'موسوعة الفقه',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: _green),
        scaffoldBackgroundColor: _cream,
        appBarTheme: const AppBarTheme(
          backgroundColor: _green,
          foregroundColor: Colors.white,
          centerTitle: true,
        ),
        cardTheme: CardThemeData(
          color: Colors.white,
          elevation: 0,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: const BorderSide(color: Color(0x14000000)),
          ),
        ),
        listTileTheme: const ListTileThemeData(iconColor: _green),
      ),
      home: LibraryScreen(catalog: catalog),
    );
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.catalog});

  final CatalogService catalog;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final LibraryService _library;
  String _query = '';
  bool _downloadedOnly = false;

  @override
  void initState() {
    super.initState();
    _library = LibraryService();
    _library.addListener(_onLibraryChanged);
    _library.restore();
  }

  void _onLibraryChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _library.removeListener(_onLibraryChanged);
    _library.dispose();
    super.dispose();
  }

  List<Volume> get _shown {
    var list = widget.catalog.search(_query);
    if (_downloadedOnly) {
      list = list
          .where((v) => _library.of(v.number).status == DownloadStatus.done)
          .toList();
    }
    return list;
  }

  Future<void> _open(Volume volume) async {
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => ReaderScreen(volume: volume, library: _library),
    ));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    final done = widget.catalog.volumes
        .where((v) => _library.of(v.number).status == DownloadStatus.done)
        .length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('موسوعة الفقه'),
          actions: [
            IconButton(
              tooltip: 'الإعدادات',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(
                  builder: (_) => SettingsScreen(
                    library: _library,
                    catalog: widget.catalog,
                  ),
                ));
                if (mounted) setState(() {});
              },
            ),
          ],
        ),
        body: widget.catalog.loaded
            ? RefreshIndicator(
                onRefresh: () async => setState(() {}),
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    _Header(downloaded: done, total: widget.catalog.volumes.length),
                    const _DownloadNotice(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      child: TextField(
                        onChanged: (v) => setState(() => _query = v),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'ابحث برقم المجلد أو عنوانه',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _query.isEmpty
                              ? null
                              : IconButton(
                                  tooltip: 'مسح',
                                  icon: const Icon(Icons.close),
                                  onPressed: () =>
                                      setState(() => _query = ''),
                                ),
                          filled: true,
                          fillColor: Colors.white,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(14),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
                      child: Row(
                        children: [
                          Text('${shown.length} مجلدًا',
                              style: const TextStyle(
                                  fontSize: 13, color: Colors.black54)),
                          const Spacer(),
                          FilterChip(
                            label: const Text('المحمّلة فقط'),
                            selected: _downloadedOnly,
                            onSelected: (v) =>
                                setState(() => _downloadedOnly = v),
                          ),
                        ],
                      ),
                    ),
                    if (shown.isEmpty)
                      const Padding(
                        padding: EdgeInsets.fromLTRB(24, 40, 24, 40),
                        child: Center(
                          child: Text('لا نتائج مطابقة',
                              style: TextStyle(color: Colors.black54)),
                        ),
                      )
                    else
                      ...shown.map((v) => _VolumeTile(
                            volume: v,
                            progress: _library.of(v.number),
                            onTap: () => _open(v),
                          )),
                    const SizedBox(height: 28),
                  ],
                ),
              )
            : _ErrorState(
                error: widget.catalog.error,
                onRetry: () async {
                  await widget.catalog.load();
                  if (mounted) setState(() {});
                },
              ),
      ),
    );
  }
}

class _DownloadNotice extends StatelessWidget {
  const _DownloadNotice();

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 14, 14, 2),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF2ED),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCFE0D6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.info_outline_rounded,
              size: 20, color: Color(0xFF174B3A)),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: const [
                Text(
                  'يجب تحميل الكتاب أولًا لتتمكّن من قراءته.',
                  style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: Color(0xFF174B3A),
                      height: 1.5),
                ),
                SizedBox(height: 3),
                Text(
                  'التحميل مطلوب في المرة الأولى فقط؛ بعدها يُحفظ الكتاب على جهازك ويُقرأ دون إنترنت.',
                  style: TextStyle(fontSize: 12.5, color: Colors.black54, height: 1.6),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.downloaded, required this.total});

  final int downloaded;
  final int total;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 22, 18, 20),
      decoration: const BoxDecoration(
        color: _green,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('المكتبة الفقهية',
              style: TextStyle(
                  color: Colors.white,
                  fontSize: 23,
                  fontWeight: FontWeight.bold)),
          const SizedBox(height: 6),
          Text('$total مجلدًا • سماحة السيد محمد الحسيني الشيرازي',
              style: TextStyle(
                  color: Colors.white.withAlpha(210), fontSize: 13)),
          const SizedBox(height: 14),
          Row(
            children: [
              const Icon(Icons.download_done_outlined,
                  color: Colors.white, size: 16),
              const SizedBox(width: 6),
              Text('المحمّل على الجهاز: $downloaded من $total',
                  style: const TextStyle(color: Colors.white, fontSize: 13)),
            ],
          ),
        ],
      ),
    );
  }
}

class _VolumeTile extends StatelessWidget {
  const _VolumeTile({
    required this.volume,
    required this.progress,
    required this.onTap,
  });

  final Volume volume;
  final DownloadProgress progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final done = progress.status == DownloadStatus.done;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 3),
      child: Card(
        child: ListTile(
          onTap: onTap,
          leading: CircleAvatar(
            backgroundColor: done ? _green : const Color(0xFFE8EDE9),
            foregroundColor: done ? Colors.white : _green,
            child: Text('${volume.number}',
                style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
          title: Text(volume.title,
              style: const TextStyle(fontWeight: FontWeight.w600)),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${volume.readableSize} • ${progress.label}',
                  style: TextStyle(
                      fontSize: 12,
                      color: progress.status == DownloadStatus.failed
                          ? Colors.red
                          : Colors.black54)),
              if (progress.isActive) ...[
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: progress.total > 0 ? progress.fraction : null,
                    minHeight: 4,
                    backgroundColor: const Color(0x22000000),
                  ),
                ),
              ],
            ],
          ),
          trailing: Icon(
            done
                ? Icons.remove_done_outlined
                : Icons.chevron_left_outlined,
            color: done ? _green : Colors.black38,
            semanticLabel: done ? 'إزالة الملف المحفوظ' : 'فتح',
          ),
        ),
      ),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});

  final Object? error;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const Icon(Icons.error_outline, size: 48, color: Colors.black38),
            const SizedBox(height: 12),
            const Text('تعذّر تحميل فهرس المجلدات',
                textAlign: TextAlign.center,
                style: TextStyle(fontWeight: FontWeight.bold)),
            if (error != null) ...[
              const SizedBox(height: 6),
              Text('$error',
                  textAlign: TextAlign.center,
                  style: const TextStyle(fontSize: 12, color: Colors.black54)),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh),
              label: const Text('إعادة المحاولة'),
            ),
          ],
        ),
      ),
    );
  }
}

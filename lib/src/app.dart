import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/volume.dart';
import 'services/catalog_service.dart';
import 'services/library_service.dart';
import 'screens/reader_screen.dart';
import 'screens/settings_screen.dart';

const _green = Color(0xFF174B3A);
const _cream = Color(0xFFF7F6F1);
const _description = 'موسوعة فقهية استدلالية لسماحة آية الله العظمى السيد محمد الحسيني الشيرازي (قدس سره)، تضم أكثر من ١٢١ مجلداً، أعدّتها مؤسسة العقيلة لتيسير مطالعة كتبها والاستفادة من بحوثها.';

class FiqhEncyclopediaApp extends StatefulWidget {
  const FiqhEncyclopediaApp({super.key, required this.catalog});
  final CatalogService catalog;

  @override
  State<FiqhEncyclopediaApp> createState() => _FiqhEncyclopediaAppState();
}

class _FiqhEncyclopediaAppState extends State<FiqhEncyclopediaApp> {
  bool _darkMode = false;

  @override
  void initState() {
    super.initState();
    _loadTheme();
  }

  Future<void> _loadTheme() async {
    final prefs = await SharedPreferences.getInstance();
    if (mounted) setState(() => _darkMode = prefs.getBool('dark_mode') ?? false);
  }

  Future<void> _setDarkMode(bool value) async {
    setState(() => _darkMode = value);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool('dark_mode', value);
  }

  @override
  Widget build(BuildContext context) {
    final dark = _darkMode;
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'موسوعة الفقه',
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.light,
        colorScheme: ColorScheme.fromSeed(seedColor: _green),
        scaffoldBackgroundColor: _cream,
        appBarTheme: const AppBarTheme(backgroundColor: _green, foregroundColor: Colors.white, centerTitle: true),
        cardTheme: CardThemeData(color: Colors.white, elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0x14000000)))),
        listTileTheme: const ListTileThemeData(iconColor: _green),
      ),
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xFF70B69A), brightness: Brightness.dark),
        scaffoldBackgroundColor: const Color(0xFF121A17),
        appBarTheme: const AppBarTheme(backgroundColor: Color(0xFF102F26), foregroundColor: Colors.white, centerTitle: true),
        cardTheme: CardThemeData(color: const Color(0xFF1D2924), elevation: 0, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: Color(0x22FFFFFF)))),
      ),
      home: LibraryScreen(catalog: widget.catalog, darkMode: dark, onDarkModeChanged: _setDarkMode),
    );
  }
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key, required this.catalog, required this.darkMode, required this.onDarkModeChanged});
  final CatalogService catalog;
  final bool darkMode;
  final ValueChanged<bool> onDarkModeChanged;

  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  late final LibraryService _library;
  String _query = '';
  bool _downloadedOnly = false;
  bool _downloadingAll = false;

  @override
  void initState() {
    super.initState();
    _library = LibraryService();
    _library.addListener(_onLibraryChanged);
    _library.restore();
  }

  void _onLibraryChanged() { if (mounted) setState(() {}); }

  @override
  void dispose() {
    _library.removeListener(_onLibraryChanged);
    _library.dispose();
    super.dispose();
  }

  List<Volume> get _shown {
    var list = widget.catalog.search(_query);
    if (_downloadedOnly) list = list.where((v) => _library.of(v.number).status == DownloadStatus.done).toList();
    return list;
  }

  Future<void> _downloadAll() async {
    if (_downloadingAll) return;
    final volumes = widget.catalog.volumes;
    final totalBytes = volumes.fold<int>(0, (sum, v) => sum + v.size);
    final totalMb = (totalBytes / (1024 * 1024)).toStringAsFixed(1);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تحميل جميع الكتب'),
        content: Text('سيتم تحميل ${volumes.length} مجلدًا، بحجم إجمالي تقريبي $totalMb MB. تأكد من توفر مساحة كافية واتصال بالإنترنت.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('بدء التحميل')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _downloadingAll = true);
    var completed = 0;
    for (final volume in volumes) {
      if (_library.of(volume.number).status != DownloadStatus.done) {
        await _library.download(volume);
      }
      if (_library.of(volume.number).status == DownloadStatus.done) completed++;
    }
    if (!mounted) return;
    setState(() => _downloadingAll = false);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text('اكتمل تحميل $completed من ${volumes.length} مجلدًا.')),
    );
  }

  Future<void> _open(Volume volume) async {
    await Navigator.of(context).push(MaterialPageRoute(builder: (_) => ReaderScreen(volume: volume, library: _library)));
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final shown = _shown;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Transform.translate(
            offset: const Offset(0, 3),
            child: const Text('موسوعة الفقه'),
          ),
          actions: [
            IconButton(
              tooltip: 'الإعدادات',
              icon: const Icon(Icons.settings_outlined),
              onPressed: () async {
                await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(
                  library: _library, catalog: widget.catalog,
                  darkMode: widget.darkMode, onDarkModeChanged: widget.onDarkModeChanged,
                )));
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
                    const _Header(),
                    const _DownloadNotice(),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
                      child: TextField(
                        onChanged: (v) => setState(() => _query = v),
                        textInputAction: TextInputAction.search,
                        decoration: InputDecoration(
                          hintText: 'ابحث برقم المجلد أو عنوانه',
                          prefixIcon: const Icon(Icons.search),
                          suffixIcon: _query.isEmpty ? null : IconButton(tooltip: 'مسح', icon: const Icon(Icons.close), onPressed: () => setState(() => _query = '')),
                          filled: true,
                          fillColor: Theme.of(context).cardColor,
                          border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide.none),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 8, 4),
                      child: Row(children: [
                        Text('${shown.length} مجلدًا', style: TextStyle(fontSize: 13, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        const Spacer(),
                        Wrap(
                          spacing: 5,
                          children: [
                            FilterChip(
                              label: Text(_downloadingAll ? 'جارٍ التحميل…' : 'تحميل جميع الكتب', style: const TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                              selected: false,
                              onSelected: _downloadingAll ? null : (_) => _downloadAll(),
                              showCheckmark: false,
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0),
                              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                              side: BorderSide(color: Colors.grey.shade400),
                              backgroundColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1D2924) : Colors.white,
                              labelStyle: TextStyle(color: Theme.of(context).colorScheme.onSurface),
                            ),
                            FilterChip(
                              label: const Text('المحمّلة فقط', style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600)),
                              selected: _downloadedOnly,
                              onSelected: (v) => setState(() => _downloadedOnly = v),
                              showCheckmark: false,
                              visualDensity: VisualDensity.compact,
                              materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 0),
                              labelPadding: const EdgeInsets.symmetric(horizontal: 4),
                              side: BorderSide(color: _downloadedOnly ? _green : Colors.grey.shade400),
                              backgroundColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1D2924) : Colors.white,
                              selectedColor: _green,
                              labelStyle: TextStyle(color: _downloadedOnly ? Colors.white : Theme.of(context).colorScheme.onSurface),
                            ),
                          ],
                        ),
                      ]),
                    ),
                    if (shown.isEmpty)
                      const Padding(padding: EdgeInsets.fromLTRB(24, 40, 24, 40), child: Center(child: Text('لا نتائج مطابقة')))
                    else
                      ...shown.map((v) => _VolumeTile(volume: v, progress: _library.of(v.number), onTap: () => _open(v))),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 22),
                      child: Column(
                        children: [
                          Text('جميع الحقوق محفوظة', textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                          Text('مؤسسة العقيلة الثقافية الخيرية', textAlign: TextAlign.center,
                              style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                        ],
                      ),
                    ),
                  ],
                ),
              )
            : _ErrorState(error: widget.catalog.error, onRetry: () async { await widget.catalog.load(); if (mounted) setState(() {}); }),
      ),
    );
  }
}

class _DownloadNotice extends StatefulWidget {
  const _DownloadNotice();
  @override
  State<_DownloadNotice> createState() => _DownloadNoticeState();
}
class _DownloadNoticeState extends State<_DownloadNotice> {
  bool _visible = true;
  @override
  Widget build(BuildContext context) {
    if (!_visible) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final fg = dark ? const Color(0xFFB8E0CC) : const Color(0xFF174B3A);
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 14, 14, 2),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(color: dark ? const Color(0xFF20382E) : const Color(0xFFEAF2ED), borderRadius: BorderRadius.circular(14), border: Border.all(color: dark ? const Color(0xFF365846) : const Color(0xFFCFE0D6))),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Icon(Icons.info_outline_rounded, size: 18, color: fg),
        const SizedBox(width: 8),
        Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('يجب تحميل الكتاب أولًا لتتمكّن من قراءته.', style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: fg, height: 1.5)),
          const SizedBox(height: 3),
          Text('التحميل مطلوب في المرة الأولى فقط؛ بعدها يُحفظ الكتاب على جهازك ويُقرأ دون إنترنت.', style: TextStyle(fontSize: 11.5, color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.5)),
        ])),
        IconButton(
          tooltip: 'إخفاء الملاحظة',
          visualDensity: VisualDensity.compact,
          constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
          padding: EdgeInsets.zero,
          icon: Icon(Icons.close, size: 17, color: fg),
          onPressed: () => setState(() => _visible = false),
        ),
      ]),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(18, 32, 18, 20),
      decoration: const BoxDecoration(color: _green, borderRadius: BorderRadius.vertical(bottom: Radius.circular(22))),
      child: const Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(_description, style: TextStyle(color: Color(0xFFE4EEE9), fontSize: 16, height: 1.8)),
      ]),
    );
  }
}

class _VolumeTile extends StatelessWidget {
  const _VolumeTile({required this.volume, required this.progress, required this.onTap});
  final Volume volume;
  final DownloadProgress progress;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final done = progress.status == DownloadStatus.done;
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 1),
      child: Card(child: ListTile(
        dense: true,
        visualDensity: const VisualDensity(vertical: -2),
        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 0),
        onTap: onTap,
        leading: CircleAvatar(backgroundColor: done ? _green : Theme.of(context).colorScheme.surfaceContainerHighest, foregroundColor: done ? Colors.white : Theme.of(context).colorScheme.onSurface, child: Text('${volume.number}', style: const TextStyle(fontWeight: FontWeight.bold))),
        title: Text(volume.title, style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.bold, color: Theme.of(context).brightness == Brightness.dark ? Colors.white : const Color(0xFF202923))),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('${volume.readableSize} • ${progress.label}', style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.normal, color: progress.status == DownloadStatus.failed ? Colors.red : muted)),
          if (progress.isActive) ...[
            const SizedBox(height: 6),
            ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: progress.total > 0 ? progress.fraction : null, minHeight: 4)),
          ],
        ]),
        trailing: Icon(done ? Icons.check_circle_outline_rounded : Icons.cloud_download_outlined, color: done ? _green : muted, semanticLabel: done ? 'كتاب محمّل' : 'كتاب غير محمّل'),
      )),
    );
  }
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({required this.error, required this.onRetry});
  final Object? error;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) {
    return Center(child: Padding(
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        const Icon(Icons.error_outline, size: 48),
        const SizedBox(height: 12),
        const Text('تعذّر تحميل فهرس المجلدات', textAlign: TextAlign.center, style: TextStyle(fontWeight: FontWeight.bold)),
        if (error != null) ...[const SizedBox(height: 6), Text('$error', textAlign: TextAlign.center, style: const TextStyle(fontSize: 12))],
        const SizedBox(height: 16),
        FilledButton.icon(onPressed: onRetry, icon: const Icon(Icons.refresh), label: const Text('إعادة المحاولة')),
      ]),
    ));
  }
}

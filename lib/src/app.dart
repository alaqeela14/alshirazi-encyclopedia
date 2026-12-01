import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'models/volume.dart';
import 'services/catalog_service.dart';
import 'services/library_service.dart';
import 'screens/reader_screen.dart';
import 'screens/settings_screen.dart';

const _green = Color(0xFF174B3A);
const _cream = Color(0xFFF8F9F7);
const _softGreen = Color(0xFFEAF1EC);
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
      home: _SplashScreen(child: LibraryScreen(catalog: widget.catalog, darkMode: dark, onDarkModeChanged: _setDarkMode)),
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
  bool _exitDialogShowing = false;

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

  Future<void> _confirmExit() async {
    if (_exitDialogShowing || !mounted) return;
    _exitDialogShowing = true;
    final shouldExit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد الخروج'),
        content: const Text('هل تريد الخروج من التطبيق؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('خروج'),
          ),
        ],
      ),
    );
    _exitDialogShowing = false;
    if (shouldExit == true) await SystemNavigator.pop();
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
      child: PopScope(
        canPop: false,
        onPopInvokedWithResult: (didPop, result) {
          if (!didPop) _confirmExit();
        },
        child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 82,
          backgroundColor: Colors.transparent,
          foregroundColor: Colors.white,
          title: Image.asset('assets/fiqh_logo.webp', height: 68, width: 220, fit: BoxFit.contain),
          elevation: 0,
          scrolledUnderElevation: 0,
          flexibleSpace: Stack(
            fit: StackFit.expand,
            children: [
              const DecoratedBox(
                decoration: BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topRight,
                    end: Alignment.bottomLeft,
                    colors: [Color(0xFF0B3B2D), Color(0xFF176247), Color(0xFF082D23)],
                  ),
                ),
              ),
              CustomPaint(painter: _HeaderPatternPainter()),
            ],
          ),
        ),
        bottomNavigationBar: NavigationBar(
          height: 64,
          backgroundColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF17231E) : Colors.white,
          indicatorColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF294638) : _softGreen,
          selectedIndex: _downloadedOnly ? 1 : 0,
          onDestinationSelected: (index) async {
            if (index == 0) setState(() => _downloadedOnly = false);
            if (index == 1) setState(() => _downloadedOnly = true);
            if (index == 2) {
              await Navigator.of(context).push(MaterialPageRoute(builder: (_) => SettingsScreen(
                library: _library, catalog: widget.catalog,
                darkMode: widget.darkMode, onDarkModeChanged: widget.onDarkModeChanged,
              )));
              if (mounted) setState(() {});
            }
          },
          destinations: const [
            NavigationDestination(icon: Icon(Icons.home_outlined), selectedIcon: Icon(Icons.home_rounded), label: 'الرئيسية'),
            NavigationDestination(icon: Icon(Icons.download_outlined), selectedIcon: Icon(Icons.download_done_rounded), label: 'المحمّلة'),
            NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: 'الإعدادات'),
          ],
        ),
        body: widget.catalog.loaded
            ? RefreshIndicator(
                onRefresh: () async => setState(() {}),
                child: ListView(
                  padding: EdgeInsets.zero,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 14, 14, 8),
                      child: const _Header(),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 8),
                      child: TextField(
                        onChanged: (v) => setState(() => _query = v),
                        textInputAction: TextInputAction.search,
                        style: TextStyle(fontSize: 13),
                        decoration: InputDecoration(
                          hintText: 'ابحث عن مجلد أو عنوان...',
                          hintStyle: TextStyle(fontSize: 12),
                          prefixIcon: const Icon(Icons.search_rounded, size: 22),
                          suffixIcon: _query.isEmpty ? null : IconButton(
                            tooltip: 'مسح',
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: () => setState(() => _query = ''),
                          ),
                          filled: true,
                          fillColor: Theme.of(context).brightness == Brightness.dark
                              ? const Color(0xFF202B26) : const Color(0xFFF0F2F0),
                          contentPadding: const EdgeInsets.symmetric(vertical: 14, horizontal: 12),
                          enabledBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: BorderSide(color: Theme.of(context).brightness == Brightness.dark ? Colors.white12 : const Color(0xFFE4E9E5)),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(18),
                            borderSide: const BorderSide(color: _green, width: 1.4),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 8),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: [
                          FilterChip(
                            label: Text(_downloadingAll ? 'جارٍ التحميل…' : 'تحميل جميع الكتب',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                            selected: false,
                            onSelected: _downloadingAll ? null : (_) => _downloadAll(),
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 0),
                            labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                            side: BorderSide(color: Colors.grey.shade400),
                            backgroundColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1D2924) : Colors.white,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                          FilterChip(
                            label: Text('الكتب المحمّلة',
                              style: const TextStyle(fontSize: 10, fontWeight: FontWeight.w600),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis),
                            selected: _downloadedOnly,
                            onSelected: (v) => setState(() => _downloadedOnly = v),
                            showCheckmark: false,
                            visualDensity: VisualDensity.compact,
                            materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                            padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 0),
                            labelPadding: const EdgeInsets.symmetric(horizontal: 2),
                            side: BorderSide(color: _downloadedOnly ? _green : Colors.grey.shade400),
                            backgroundColor: Theme.of(context).brightness == Brightness.dark ? const Color(0xFF1D2924) : Colors.white,
                            selectedColor: _green,
                            labelStyle: TextStyle(color: _downloadedOnly ? Colors.white : Theme.of(context).colorScheme.onSurface),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                        ],
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 5),
                      child: Align(
                        alignment: Alignment.centerRight,
                        child: Text(
                          '${shown.length} مجلدًا',
                          style: TextStyle(fontSize: 11, color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ),
                    ),
                    if (shown.isEmpty)
                      const Padding(padding: EdgeInsets.fromLTRB(24, 40, 24, 40), child: Center(child: Text('لا نتائج مطابقة')))
                    else
                      ...shown.map((v) => _VolumeTile(volume: v, progress: _library.of(v.number), onTap: () => _open(v))),
                    const SizedBox(height: 18),
                    const SizedBox(height: 44),
                  ],
                ),
              )
            : _ErrorState(error: widget.catalog.error, onRetry: () async { await widget.catalog.load(); if (mounted) setState(() {}); }),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();
  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: dark ? Colors.white12 : const Color(0xFFE7ECE8)),
        boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: dark ? 0.12 : 0.08), blurRadius: 18, offset: const Offset(0, 6))],
      ),
      child: Text(_description, textAlign: TextAlign.right,
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface, fontSize: 13, height: 1.75, fontWeight: FontWeight.w500)),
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
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
      child: Card(
        elevation: 3,
        shadowColor: Colors.black.withValues(alpha: 0.10),
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(23)),
        child: ListTile(
          dense: false,
          minVerticalPadding: 9,
          contentPadding: const EdgeInsets.symmetric(horizontal: 13, vertical: 1),
          onTap: onTap,
          leading: CircleAvatar(
            radius: 20,
            backgroundColor: Theme.of(context).brightness == Brightness.dark
                ? const Color(0xFF303B36)
                : const Color(0xFFEEF0ED),
            foregroundColor: Theme.of(context).brightness == Brightness.dark
                ? Colors.white
                : const Color(0xFF20251F),
            child: Text('${volume.number}', style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 14)),
          ),
          title: Text(volume.title, style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: Theme.of(context).colorScheme.onSurface)),
          subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const SizedBox(height: 3),
            Text(done ? volume.readableSize : '${progress.label}  •  ${volume.readableSize}', style: TextStyle(fontSize: 11.5, color: progress.status == DownloadStatus.failed ? Colors.red : muted)),
            if (progress.isActive) ...[
              const SizedBox(height: 7),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: progress.total > 0 ? progress.fraction : null, minHeight: 4)),
            ],
          ]),
          trailing: SizedBox(
            width: 40,
            child: Center(
              child: progress.isActive
                  ? const SizedBox(
                      width: 17,
                      height: 17,
                      child: CircularProgressIndicator(strokeWidth: 2, color: _green),
                    )
                  : done
                      ? const Icon(
                          Icons.check_rounded,
                          color: _green,
                          size: 20,
                          semanticLabel: 'كتاب محمّل',
                        )
                      : const Icon(
                          Icons.download_rounded,
                          color: _green,
                          size: 18,
                          semanticLabel: 'تحميل الكتاب',
                        ),
            ),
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

class _HeaderPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFFD9C47D).withValues(alpha: 0.14)..style = PaintingStyle.stroke..strokeWidth = 0.8;
    const gap = 34.0;
    for (double x = -gap; x < size.width + gap; x += gap) {
      for (double y = -gap; y < size.height + gap; y += gap) {
        final path = Path()..moveTo(x, y - gap / 2)..lineTo(x + gap / 2, y)..lineTo(x, y + gap / 2)..lineTo(x - gap / 2, y)..close();
        canvas.drawPath(path, paint);
      }
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _SplashScreen extends StatefulWidget {
  const _SplashScreen({required this.child});
  final Widget child;
  @override
  State<_SplashScreen> createState() => _SplashScreenState();
}
class _SplashScreenState extends State<_SplashScreen> {
  bool _finished = false;
  @override
  void initState() {
    super.initState();
    Future<void>.delayed(const Duration(milliseconds: 1500), () {
      if (mounted) setState(() => _finished = true);
    });
  }
  @override
  Widget build(BuildContext context) {
    if (_finished) return widget.child;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        backgroundColor: const Color(0xFFFAFBF9),
        body: Stack(fit: StackFit.expand, children: [
          CustomPaint(painter: _IslamicPatternPainter()),
          Center(child: TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 850),
            curve: Curves.easeOut,
            builder: (context, opacity, child) => Opacity(opacity: opacity, child: child),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Image.asset('assets/fiqh_logo.webp', width: 290, height: 104, fit: BoxFit.contain),
              const SizedBox(height: 22),
              Row(mainAxisSize: MainAxisSize.min, children: [
                Container(width: 62, height: 2, color: const Color(0xFF174B3A)),
                const Padding(padding: EdgeInsets.symmetric(horizontal: 10), child: Icon(Icons.auto_awesome, color: Color(0xFF174B3A), size: 19)),
                Container(width: 62, height: 2, color: const Color(0xFF174B3A)),
              ]),
            ]),
          )),
          const Positioned(bottom: 24, left: 0, right: 0, child: Center(
            child: Text('مؤسسة العقيلة الثقافية الخيرية', style: TextStyle(color: Color(0xFF668074), fontSize: 11)),
          )),
        ]),
      ),
    );
  }
}
class _IslamicPatternPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0xFF174B3A).withValues(alpha: 0.035)..style = PaintingStyle.stroke..strokeWidth = 1;
    const step = 42.0;
    for (double x = -step; x < size.width + step; x += step) {
      for (double y = -step; y < size.height + step; y += step) {
        final path = Path()..moveTo(x, y - step / 2)..lineTo(x + step / 2, y)..lineTo(x, y + step / 2)..lineTo(x - step / 2, y)..close();
        canvas.drawPath(path, paint);
        canvas.drawCircle(Offset(x, y), 5, paint);
      }
    }
  }
  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

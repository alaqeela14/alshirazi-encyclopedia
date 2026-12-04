import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:pdfx/pdfx.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/volume.dart';
import '../services/library_service.dart';

/// شاشة المجلد: تحميل الملف ثم قراءته داخل التطبيق نفسه.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.volume,
    required this.library,
    this.initialPage = 1,
    this.forceInitialPage = false,
  });

  final Volume volume;
  final LibraryService library;
  final int initialPage;
  final bool forceInitialPage;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  bool _busy = false;
  bool _checkingLocalFile = true;
  bool _hasLocalFile = false;
  String? _message;

  @override
  void initState() {
    super.initState();
    _checkSavedFile();
  }

  Future<void> _checkSavedFile() async {
    await widget.library.restore();
    final file = await widget.library.localFile(widget.volume);
    if (file != null) {
      await widget.library.download(widget.volume);
    }
    if (!mounted) return;
    setState(() {
      _hasLocalFile = file != null;
      _checkingLocalFile = false;
    });
  }

  DownloadProgress get _progress => widget.library.of(widget.volume.number);

  Future<void> _download() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    await widget.library.download(widget.volume);
    if (!mounted) return;
    setState(() => _busy = false);
    final p = _progress;
    if (p.status == DownloadStatus.done) {
      _open();
    } else if (p.status == DownloadStatus.failed) {
      setState(() => _message = p.error ?? 'تعذّر التحميل، حاول مجددًا.');
    }
  }

  Future<void> _open() async {
    final file = await widget.library.localFile(widget.volume);
    if (!mounted) return;
    if (file == null) {
      setState(() => _message = 'الملف غير موجود على الجهاز.');
      return;
    }
    final prefs = await SharedPreferences.getInstance();
    final savedPage = widget.forceInitialPage
        ? widget.initialPage
        : (prefs.getInt('reader_last_page_${widget.volume.number}') ?? widget.initialPage);
    await Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => _PdfReaderScreen(
        file: file,
        title: widget.volume.title,
        volumeNumber: widget.volume.number,
        initialPage: savedPage,
      ),
    ));
  }

  Future<void> _remove() async {
    await widget.library.remove(widget.volume);
    if (!mounted) return;
    setState(() { _message = 'تمت إزالة الملف المحفوظ.'; _hasLocalFile = false; });
  }

  @override
  Widget build(BuildContext context) {
    final p = _progress;
    final done = p.status == DownloadStatus.done || _hasLocalFile;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text('المجلد ${widget.volume.number}')),
        body: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const Icon(Icons.menu_book_rounded,
                size: 56, color: Color(0xFF174B3A)),
            const SizedBox(height: 14),
            Text(widget.volume.title,
                textAlign: TextAlign.center,
                style: const TextStyle(
                    fontSize: 21, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(
              'الحجم: ${widget.volume.readableSize} • ${p.label}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.black54, fontSize: 13),
            ),
            const SizedBox(height: 22),
            if (!done && !_checkingLocalFile) const _FirstTimeNotice(),
            if (p.isActive) ...[
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: p.total > 0 ? p.fraction : null,
                  minHeight: 8,
                  backgroundColor: const Color(0x22000000),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                p.total > 0
                    ? '${(p.received / 1048576).toStringAsFixed(1)} من '
                        '${(p.total / 1048576).toStringAsFixed(1)} MB'
                    : 'جارٍ التحميل…',
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 12, color: Colors.black54),
              ),
              const SizedBox(height: 16),
            ],
            if (_message != null) ...[
              Card(
                color: const Color(0xFFFFF4F2),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      const Icon(Icons.info_outline,
                          color: Colors.redAccent, size: 20),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(_message!,
                            style: const TextStyle(fontSize: 13)),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),
            ],
            if (_checkingLocalFile)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 18),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (done)
              FilledButton.icon(
                onPressed: _busy ? null : _open,
                icon: const Icon(Icons.menu_book_outlined),
                label: const Text('قراءة الكتاب'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              )
            else
              FilledButton.icon(
                onPressed: _busy ? null : _download,
                icon: _busy
                    ? const SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: Colors.white),
                      )
                    : const Icon(Icons.download_outlined),
                label: Text(_busy ? 'جارٍ التحميل…' : 'تحميل الكتاب'),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
              ),
            const SizedBox(height: 10),
            if (done)
              OutlinedButton.icon(
                onPressed: _busy ? null : _remove,
                icon: const Icon(Icons.delete_outline),
                label: const Text('إزالة الملف المحفوظ'),
              ),

          ],
        ),
      ),
    );
  }
}

/// قارئ PDF مدمج داخل التطبيق، مع تقليب الصفحات والتكبير باللمس.
class _PdfReaderScreen extends StatefulWidget {
  const _PdfReaderScreen({required this.file, required this.title, required this.volumeNumber, this.initialPage = 1});

  final File file;
  final String title;
  final int volumeNumber;
  final int initialPage;

  @override
  State<_PdfReaderScreen> createState() => _PdfReaderScreenState();
}

class _PdfReaderScreenState extends State<_PdfReaderScreen> {
  late final PdfControllerPinch _controller = PdfControllerPinch(
    document: PdfDocument.openFile(widget.file.path),
    initialPage: widget.initialPage,
  );

  @override
  void initState() {
    super.initState();
    _controller.pageListenable.addListener(_saveReadingPosition);
  }

  Future<void> _saveReadingPosition() async {
    final page = _controller.pageListenable.value;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt('reader_last_page_${widget.volumeNumber}', page);
  }

  Future<List<int>> _loadBookmarks() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString('reader_bookmarks_${widget.volumeNumber}') ?? '[]';
    try {
      return (jsonDecode(raw) as List).whereType<num>().map((v) => v.toInt()).toSet().toList()..sort();
    } catch (_) {
      return <int>[];
    }
  }

  Future<void> _addBookmark() async {
    final page = _controller.pageListenable.value;
    final prefs = await SharedPreferences.getInstance();
    final bookmarks = await _loadBookmarks();
    if (!bookmarks.contains(page)) bookmarks.add(page);
    bookmarks.sort();
    await prefs.setString('reader_bookmarks_${widget.volumeNumber}', jsonEncode(bookmarks));
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('تم حفظ الصفحة $page في العلامات المرجعية')));
  }

  Future<void> _showBookmarks() async {
    final bookmarks = await _loadBookmarks();
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('العلامات المرجعية', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 10),
                if (bookmarks.isEmpty)
                  const Padding(padding: EdgeInsets.all(20), child: Text('لا توجد علامات مرجعية لهذا المجلد بعد'))
                else
                  ConstrainedBox(
                    constraints: const BoxConstraints(maxHeight: 360),
                    child: ListView.builder(
                      shrinkWrap: true,
                      itemCount: bookmarks.length,
                      itemBuilder: (_, index) {
                        final page = bookmarks[index];
                        return ListTile(
                          leading: const Icon(Icons.bookmark_outline),
                          title: Text('الصفحة $page'),
                          onTap: () {
                            Navigator.pop(sheetContext);
                            _controller.jumpToPage(page);
                          },
                          trailing: IconButton(
                            tooltip: 'حذف العلامة',
                            icon: const Icon(Icons.delete_outline),
                            onPressed: () async {
                              bookmarks.remove(page);
                              final prefs = await SharedPreferences.getInstance();
                              await prefs.setString('reader_bookmarks_${widget.volumeNumber}', jsonEncode(bookmarks));
                              if (sheetContext.mounted) Navigator.pop(sheetContext);
                              if (mounted) _showBookmarks();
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
    );
  }

  @override
  void dispose() {
    _controller.pageListenable.removeListener(_saveReadingPosition);
    _controller.dispose();
    super.dispose();
  }

  Future<void> _goToPage() async {
    final totalPages = _controller.pagesCount;
    if (totalPages == null || totalPages < 1) return;

    final input = TextEditingController();
    String? errorText;

    final selectedPage = await showDialog<int>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: const Text('الانتقال إلى صفحة'),
            content: TextField(
              controller: input,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: false,
                signed: false,
              ),
              textDirection: TextDirection.ltr,
              textAlign: TextAlign.center,
              decoration: InputDecoration(
                hintText: 'أدخل رقم الصفحة',
                helperText: 'عدد صفحات الكتاب: $totalPages',
                errorText: errorText,
                border: const OutlineInputBorder(),
              ),
              onSubmitted: (_) {
                final page = _parsePageNumber(input.text);
                if (page != null && page >= 1 && page <= totalPages) {
                  Navigator.pop(dialogContext, page);
                } else {
                  setDialogState(() {
                    errorText = 'أدخل رقمًا من 1 إلى $totalPages';
                  });
                }
              },
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('إلغاء'),
              ),
              FilledButton(
                onPressed: () {
                  final page = _parsePageNumber(input.text);
                  if (page != null && page >= 1 && page <= totalPages) {
                    Navigator.pop(dialogContext, page);
                  } else {
                    setDialogState(() {
                      errorText = 'أدخل رقمًا من 1 إلى $totalPages';
                    });
                  }
                },
                child: const Text('انتقال'),
              ),
            ],
          ),
        ),
      ),
    );

    input.dispose();
    if (selectedPage != null && mounted) {
      _controller.jumpToPage(selectedPage);
    }
  }

  int? _parsePageNumber(String value) {
    final normalized = value.trim()
        .replaceAll('٠', '0').replaceAll('١', '1')
        .replaceAll('٢', '2').replaceAll('٣', '3')
        .replaceAll('٤', '4').replaceAll('٥', '5')
        .replaceAll('٦', '6').replaceAll('٧', '7')
        .replaceAll('٨', '8').replaceAll('٩', '9')
        .replaceAll('۰', '0').replaceAll('۱', '1')
        .replaceAll('۲', '2').replaceAll('۳', '3')
        .replaceAll('۴', '4').replaceAll('۵', '5')
        .replaceAll('۶', '6').replaceAll('۷', '7')
        .replaceAll('۸', '8').replaceAll('۹', '9');
    return int.tryParse(normalized);
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
          actions: [
            IconButton(tooltip: 'إضافة علامة مرجعية', onPressed: _addBookmark, icon: const Icon(Icons.bookmark_add_outlined)),
            IconButton(tooltip: 'العلامات المرجعية', onPressed: _showBookmarks, icon: const Icon(Icons.bookmarks_outlined)),
          ],
        ),
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        body: PdfViewPinch(
          controller: _controller,
          scrollDirection: Axis.vertical,
        ),
        bottomNavigationBar: SafeArea(
          child: Container(
            color: Theme.of(context).cardColor,
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
            child: ValueListenableBuilder<int>(
              valueListenable: _controller.pageListenable,
              builder: (context, page, _) => Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(
                    'الصفحة $page'
                        '${_controller.pagesCount == null ? '' : ' من ${_controller.pagesCount}'}',
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.primary,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(width: 14),
                  OutlinedButton.icon(
                    onPressed: _controller.pagesCount == null ? null : _goToPage,
                    icon: const Icon(Icons.find_in_page_outlined, size: 18),
                    label: const Text('الانتقال إلى صفحة'),
                    style: OutlinedButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 8,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// إشعار الزائر: القراءة تحتاج تحميلًا، والتحميل لمرة واحدة فقط.
class _FirstTimeNotice extends StatelessWidget {
  const _FirstTimeNotice();

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 20, color: colors.primary),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'يجب تحميل الكتاب أولًا لتتمكّن من قراءته.',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: colors.primary, height: 1.5),
                ),
                const SizedBox(height: 3),
                Text(
                  'تحتاج إلى التحميل في المرة الأولى فقط. بعد ذلك يبقى الكتاب محفوظًا على جهازك ويُقرأ دون إنترنت.',
                  style: TextStyle(fontSize: 12.5, color: colors.onSurfaceVariant, height: 1.6),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

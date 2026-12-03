import 'dart:io';

import 'package:epub_view/epub_view.dart';
import 'package:flutter/material.dart';

/// The converter creates one EPUB chapter for each sequential Word page segment.
/// epub_view scroll indexes paragraphs, not spine items, so use the TOC chapter's
/// startIndex to land at the first paragraph belonging to the requested page.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({super.key, required this.title, required this.epubPath, required this.pageNumber});
  final String title;
  final String epubPath;
  final int pageNumber;
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  late final EpubController _controller;
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    _controller = EpubController(document: EpubDocument.openFile(File(widget.epubPath)));
  }
  @override
  void dispose() { _controller.dispose(); super.dispose(); }

  @override
  Widget build(BuildContext context) => Directionality(
    textDirection: TextDirection.rtl,
    child: Scaffold(
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'العودة إلى نتائج البحث',
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).maybePop(),
        ),
        title: Text(widget.title, maxLines: 1, overflow: TextOverflow.ellipsis),
      ),
      body: SelectionArea(
        child: EpubView(
        controller: _controller,
        onDocumentLoaded: (_) {
          if (_opened) return;
          _opened = true;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            int? targetIndex;
            for (final chapter in _controller.tableOfContents()) {
              if (chapter.title?.trim() == 'الصفحة ${widget.pageNumber}') {
                targetIndex = chapter.startIndex;
                break;
              }
            }
            if (targetIndex != null) {
              _controller.jumpTo(index: targetIndex);
            }
          });
        },
        ),
      ),
    ),
  );
}

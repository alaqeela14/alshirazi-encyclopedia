import 'dart:io';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../models/volume.dart';
import '../services/library_service.dart';

/// شاشة المجلد: تحميل الملف ثم فتحه في قارئ PDF الخارجي.
class ReaderScreen extends StatefulWidget {
  const ReaderScreen({
    super.key,
    required this.volume,
    required this.library,
  });

  final Volume volume;
  final LibraryService library;

  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen> {
  bool _busy = false;
  String? _message;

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
    if (file == null) {
      setState(() => _message = 'الملف غير موجود على الجهاز.');
      return;
    }
    final uri = Uri.file(file.path);
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) {
      setState(() => _message =
          'تعذّر فتح الملف. ثبّت تطبيقًا لقراءة PDF ثم أعد المحاولة.');
    }
  }

  Future<void> _remove() async {
    await widget.library.remove(widget.volume);
    if (!mounted) return;
    setState(() => _message = 'تمت إزالة الملف المحفوظ.');
  }

  @override
  Widget build(BuildContext context) {
    final p = _progress;
    final done = p.status == DownloadStatus.done;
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
            const _FirstTimeNotice(),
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
            if (done)
              FilledButton.icon(
                onPressed: _busy ? null : _open,
                icon: const Icon(Icons.menu_book_outlined),
                label: const Text('فتح الكتاب'),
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
            const SizedBox(height: 26),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('مصدر الملف',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 6),
                    SelectableText(
                      widget.volume.url,
                      style: const TextStyle(fontSize: 12, color: Colors.black54),
                    ),
                    if (done && p.path != null) ...[
                      const Divider(height: 22),
                      const Text('المسار على الجهاز',
                          style: TextStyle(fontWeight: FontWeight.bold)),
                      const SizedBox(height: 6),
                      SelectableText(p.path!,
                          style:
                              const TextStyle(fontSize: 12, color: Colors.black54)),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'يُفتح الكتاب في تطبيق قارئ PDF المثبّت على جهازك. التحميل مطلوب في المرة الأولى فقط، وبعدها يُقرأ الكتاب دون إنترنت.',
              style: TextStyle(
                  fontSize: 12, color: Colors.black45, height: 1.6),
            ),
          ],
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
    return Container(
      margin: const EdgeInsets.only(bottom: 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFEAF2ED),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFCFE0D6)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          Icon(Icons.info_outline_rounded, size: 20, color: Color(0xFF174B3A)),
          SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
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
                  'تحتاج إلى التحميل في المرة الأولى فقط. بعد ذلك يبقى الكتاب محفوظًا على جهازك ويُقرأ دون إنترنت.',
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

/// تحويل مسار الملف إلى معالج قابل للفتح إن لزم.
String fileUri(File file) => Uri.file(file.path).toString();

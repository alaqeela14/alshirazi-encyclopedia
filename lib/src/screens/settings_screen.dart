import 'package:flutter/material.dart';

import '../models/volume.dart';
import '../services/catalog_service.dart';
import '../services/library_service.dart';

/// الإعدادات: مساحة التخزين، حذف الملفات، ومعلومات الإصدار.
class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.library,
    required this.catalog,
    required this.darkMode,
    required this.onDarkModeChanged,
  });

  final LibraryService library;
  final CatalogService catalog;
  final bool darkMode;
  final ValueChanged<bool> onDarkModeChanged;

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  int _used = 0;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    _refresh();
  }

  Future<void> _refresh() async {
    final used = await widget.library.usedBytes();
    if (!mounted) return;
    setState(() => _used = used);
  }

  Future<void> _clearAll() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('حذف كل الملفات المحفوظة؟'),
          content: const Text(
              'سيُحذف كل ما حُمّل من الكتب داخل التطبيق. يمكنك إعادة تحميل أي مجلد لاحقًا.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('حذف'),
            ),
          ],
        ),
      ),
    );
    if (ok != true) return;
    setState(() => _busy = true);
    await widget.library.clearAll();
    await _refresh();
    if (!mounted) return;
    setState(() => _busy = false);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('تم حذف الملفات المحفوظة')),
    );
  }

  String get _usedLabel {
    if (_used <= 0) return 'لا ملفات محفوظة';
    if (_used < 1048576) return '${(_used / 1024).toStringAsFixed(0)} KB';
    return '${(_used / 1048576).toStringAsFixed(1)} MB';
  }


  void _showAbout(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    const green = Color(0xFF174D3B);
    const gold = Color(0xFFB59A55);
    final foreground = dark ? const Color(0xFFECE9DF) : const Color(0xFF20251F);
    final panel = dark ? const Color(0xFF26352E) : const Color(0xFFF0EBDD);
    final ivory = dark ? const Color(0xFF17251F) : const Color(0xFFFFFCF3);

    showDialog<void>(
      context: context,
      barrierDismissible: true,
      barrierColor: Colors.black.withValues(alpha: 0.62),
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: Dialog(
          backgroundColor: Colors.transparent,
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(dialogContext).size.height * 0.90,
              maxWidth: 560,
            ),
            child: Container(
              decoration: BoxDecoration(
                color: ivory,
                borderRadius: BorderRadius.circular(34),
                border: Border.all(
                  color: dark ? const Color(0xFF526C5C) : const Color(0xFFE4D9BD),
                  width: 1.2,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.22),
                    blurRadius: 28,
                    offset: const Offset(0, 12),
                  ),
                ],
              ),
              child: Stack(
                children: [
                  Positioned.fill(
                    child: IgnorePointer(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(34),
                        child: CustomPaint(painter: _AboutPatternPainter(dark: dark)),
                      ),
                    ),
                  ),
                  Column(
                    children: [
                      Padding(
                        padding: const EdgeInsets.fromLTRB(18, 16, 18, 4),
                        child: Row(
                          children: [
                            const Spacer(),
                            Text(
                              'عن التطبيق',
                              style: TextStyle(
                                color: dark ? const Color(0xFFE7D59C) : green,
                                fontSize: 27,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const Spacer(),
                            Material(
                              color: dark ? const Color(0xFF34483D) : Colors.white,
                              shape: const CircleBorder(),
                              elevation: 2,
                              child: IconButton(
                                tooltip: 'إغلاق',
                                onPressed: () => Navigator.pop(dialogContext),
                                icon: Icon(Icons.close_rounded, color: foreground, size: 25),
                              ),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 34),
                        child: Row(
                          children: [
                            const Expanded(child: Divider(color: gold, thickness: 1)),
                            Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 8),
                              child: Icon(Icons.auto_awesome, color: gold, size: 17),
                            ),
                            const Expanded(child: Divider(color: gold, thickness: 1)),
                          ],
                        ),
                      ),
                      Expanded(
                        child: SingleChildScrollView(
                          padding: const EdgeInsets.fromLTRB(20, 16, 20, 14),
                          child: SelectionArea(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                RichText(
                                  textAlign: TextAlign.right,
                                  text: TextSpan(
                                    style: TextStyle(
                                      color: foreground,
                                      fontSize: 15.5,
                                      height: 1.8,
                                    ),
                                    children: const [
                                      TextSpan(text: 'موسوعة الفقه، لسماحة المرجع الديني آية الله العظمى '),
                                      TextSpan(
                                        text: 'السيد محمد الحسيني الشيرازي',
                                        style: TextStyle(color: green, fontWeight: FontWeight.w800),
                                      ),
                                      TextSpan(
                                        text: ' (رحمه الله)، موسوعة فقهية استدلالية شاملة تضم أكثر من ١٢١ مجلداً، تتناول مختلف أبواب الفقه الإسلامي، من الاجتهاد والتقليد إلى الديات، إضافة إلى بحوث ودراسات في مجالات السياسة والاقتصاد والاجتماع والإدارة والحكم في الإسلام وغيرها. وتمتاز بسعة مباحثها وعمق استدلالاتها واهتمامها بمعالجة القضايا الفقهية المستحدثة.',
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'وقد قامت مؤسسة العقيلة الثقافية الخيرية بإعداد هذا التطبيق؛ بهدف إتاحة الموسوعة للقراء والباحثين، وتيسير مطالعة كتبها والاستفادة من بحوثها العلمية.',
                                  textAlign: TextAlign.right,
                                  style: TextStyle(color: foreground, fontSize: 15, height: 1.8),
                                ),
                                const SizedBox(height: 18),
                                Container(
                                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 17),
                                  decoration: BoxDecoration(
                                    color: panel,
                                    borderRadius: BorderRadius.circular(25),
                                    border: Border.all(
                                      color: dark ? const Color(0xFF425A4B) : const Color(0xFFE8E0D0),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Text('إعداد وتطوير:', style: TextStyle(color: foreground, fontSize: 12.5, fontWeight: FontWeight.w800)),
                                      const SizedBox(height: 5),
                                      Row(
                                        children: [
                                          _AboutIcon(icon: Icons.menu_book_rounded, dark: dark),
                                          const SizedBox(width: 8),
                                          Expanded(child: Text('مؤسسة العقيلة الثقافية الخيرية', style: TextStyle(color: foreground, fontSize: 12.5, height: 1.4))),
                                        ],
                                      ),
                                      const SizedBox(height: 12),
                                      Row(
                                        children: [
                                          _AboutIcon(icon: Icons.phone_rounded, dark: dark),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Align(
                                              alignment: Alignment.centerRight,
                                              child: SelectableText(
                                                '00967779018414',
                                                textDirection: TextDirection.ltr,
                                                style: TextStyle(color: foreground, fontSize: 12, fontWeight: FontWeight.w700),
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 9),
                                      Row(
                                        children: [
                                          _AboutIcon(icon: Icons.email_rounded, dark: dark),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: SelectableText(
                                              'alaqeelafoundation@gmail.com',
                                              textDirection: TextDirection.ltr,
                                              style: TextStyle(color: foreground, fontSize: 11.5, fontWeight: FontWeight.w700),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Container(
                                  padding: const EdgeInsets.all(16),
                                  decoration: BoxDecoration(
                                    color: panel,
                                    borderRadius: BorderRadius.circular(25),
                                    border: Border.all(
                                      color: dark ? const Color(0xFF425A4B) : const Color(0xFFE8E0D0),
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [
                                      Row(
                                        children: [
                                          Icon(Icons.account_balance_outlined,
                                              color: dark ? const Color(0xFFE7D59C) : green,
                                              size: 21),
                                          const SizedBox(width: 9),
                                          Text(
                                            'عن المؤسسة',
                                            style: TextStyle(
                                              color: dark ? const Color(0xFFE7D59C) : green,
                                              fontSize: 18,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 10),
                                      Text(
                                        'مؤسسة العقيلة الثقافية الخيرية مؤسسة رسالية ثقافية خيرية، تنضوي تحت رعاية سماحة السيد مهدي الحسيني الشيرازي (دامت تأييداته).',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          color: foreground,
                                          fontSize: 14,
                                          height: 1.8,
                                        ),
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        'تسعى إلى نشر الوعي الديني والثقافي، ورعاية الأيتام والأسر المتعففة، وإقامة الدورات القرآنية والفقهية والثقافية، وتقديم المساعدات الإنسانية، والتعاون مع المؤسسات الخيرية، بما يسهم في بناء مجتمع واعٍ ومتكاتف.',
                                        textAlign: TextAlign.right,
                                        style: TextStyle(
                                          color: foreground,
                                          fontSize: 14,
                                          height: 1.8,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 18),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 17),
                                  decoration: BoxDecoration(
                                    color: dark ? const Color(0xFF3B3829) : const Color(0xFFF2E4BC),
                                    borderRadius: BorderRadius.circular(22),
                                    border: Border.all(color: dark ? const Color(0xFF806E42) : const Color(0xFFCBB477), width: 1.5),
                                    boxShadow: [
                                      BoxShadow(color: gold.withValues(alpha: 0.10), blurRadius: 8, offset: const Offset(0, 3)),
                                    ],
                                  ),
                                  child: Column(
                                    children: [
                                      Text(
                                        'إهداء ثواب هذا العمل',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: dark ? const Color(0xFFF0DCA1) : const Color(0xFF6B5727), fontSize: 13, fontWeight: FontWeight.w800),
                                      ),
                                      const SizedBox(height: 8),
                                      FittedBox(
                                        fit: BoxFit.scaleDown,
                                        child: RichText(
                                          softWrap: false,
                                          textAlign: TextAlign.center,
                                          textDirection: TextDirection.rtl,
                                          text: TextSpan(
                                            style: TextStyle(color: foreground, fontSize: 15, fontWeight: FontWeight.w700, height: 1.5),
                                          children: const [
                                            TextSpan(text: 'إلى روح الحاج عبدالخالق محمد عياش '),
                                            TextSpan(text: '(رحمه الله)', style: TextStyle(fontSize: 9)),
                                            ],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 7),
                                      Text(
                                        'إلى روحه، رحم الله من يقرأ سورة الفاتحة وسورة الإخلاص، مع الصلاة على محمد وآله (عليهم الصلاة والسلام).',
                                        textAlign: TextAlign.center,
                                        style: TextStyle(color: foreground.withValues(alpha: 0.82), fontSize: 11.5, height: 1.65),
                                      ),
                                    ],
                                  ),
                                ),
                                const SizedBox(height: 14),
                                Text(
                                  'جميع الحقوق محفوظة\nمؤسسة العقيلة الثقافية الخيرية',
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: foreground.withValues(alpha: 0.65), fontSize: 11.5, height: 1.7),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 18),
                        child: SizedBox(
                          width: double.infinity,
                          height: 54,
                          child: FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: green,
                              foregroundColor: const Color(0xFFE6D49A),
                              elevation: 3,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(30)),
                              textStyle: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
                            ),
                            onPressed: () => Navigator.pop(dialogContext),
                            child: const Text('إغلاق'),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final downloaded = widget.catalog.volumes
        .where((v) =>
            widget.library.of(v.number).status == DownloadStatus.done)
        .length;

    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الإعدادات')),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Card(
              child: SwitchListTile(
                secondary: const Icon(Icons.dark_mode_outlined),
                title: const Text('الوضع الليلي'),
                subtitle: const Text('تفعيل المظهر الداكن للتطبيق'),
                value: widget.darkMode,
                onChanged: widget.onDarkModeChanged,
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('التخزين',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$_usedLabel',
                                  style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold)),
                              const Text('المساحة المستخدمة',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.black54)),
                            ],
                          ),
                        ),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('$downloaded',
                                  style: const TextStyle(
                                      fontSize: 20,
                                      fontWeight: FontWeight.bold)),
                              const Text('مجلد محفوظ',
                                  style: TextStyle(
                                      fontSize: 12, color: Colors.black54)),
                            ],
                          ),
                        ),
                      ],
                    ),
                    const Divider(height: 26),
                    Row(
                      children: [
                        const Icon(Icons.folder_outlined,
                            size: 18, color: Colors.black54),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            widget.library.directory?.path ?? '—',
                            style: const TextStyle(
                                fontSize: 12, color: Colors.black54),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            Card(
              child: Column(
                children: [
                  ListTile(
                    leading: const Icon(Icons.delete_sweep_outlined),
                    title: const Text('حذف كل الملفات المحفوظة'),
                    subtitle: const Text('تحرير المساحة على الجهاز'),
                    trailing: _busy
                        ? const SizedBox(
                            width: 18,
                            height: 18,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : null,
                    onTap: _busy ? null : _clearAll,
                  ),
                  const Divider(height: 1),
                  ListTile(
                    leading: const Icon(Icons.info_outline),
                    title: const Text('عن التطبيق'),
                    subtitle: const Text(
                        'موسوعة الفقه — سماحة السيد محمد الحسيني الشيرازي'),
                    onTap: () => _showAbout(context),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
          ],
        ),
      ),
    );
  }
}

class _AboutIcon extends StatelessWidget {
  const _AboutIcon({required this.icon, required this.dark});
  final IconData icon;
  final bool dark;

  @override
  Widget build(BuildContext context) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(
          color: dark ? const Color(0xFF6C704B) : const Color(0xFFD8C58B),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: const Color(0xFF174D3B), size: 16),
      );
}

class _AboutPatternPainter extends CustomPainter {
  const _AboutPatternPainter({required this.dark});
  final bool dark;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = (dark ? Colors.white : const Color(0xFFB8A875)).withValues(alpha: 0.055)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 0.8;
    const step = 30.0;
    for (double x = 0; x < size.width; x += step) {
      for (double y = 0; y < size.height; y += step) {
        final path = Path()
          ..moveTo(x, y - 10)
          ..lineTo(x + 10, y)
          ..lineTo(x, y + 10)
          ..lineTo(x - 10, y)
          ..close();
        canvas.drawPath(path, paint);
      }
    }
    canvas.drawCircle(Offset(size.width, 0), 105, paint);
    canvas.drawCircle(Offset(0, size.height), 105, paint);
  }

  @override
  bool shouldRepaint(covariant _AboutPatternPainter oldDelegate) => oldDelegate.dark != dark;
}

/// عدد المجلدات المحفوظة، لأغراض العرض السريع.
int countDownloaded(LibraryService lib, CatalogService cat) =>
    cat.volumes
        .where((v) => lib.of(v.number).status == DownloadStatus.done)
        .length;

/// نص الحجم، مُعاد استخدامه في الشاشات.
String sizeLabel(Volume v) => v.readableSize;

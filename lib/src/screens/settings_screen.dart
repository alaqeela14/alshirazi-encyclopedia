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
    showDialog<void>(
      context: context,
      builder: (dialogContext) => Directionality(
        textDirection: TextDirection.rtl,
        child: AlertDialog(
          title: const Text('عن التطبيق'),
          content: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: MediaQuery.of(dialogContext).size.height * 0.68,
            ),
            child: SingleChildScrollView(
              child: SelectionArea(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'لسماحة المرجع الديني آية الله العظمى السيد محمد الحسيني الشيرازي (رحمه الله)، موسوعة فقهية استدلالية شاملة تضم أكثر من ١٢١ مجلداً، تتناول مختلف أبواب الفقه الإسلامي، من الاجتهاد والتقليد إلى الديات، إضافة إلى بحوث ودراسات في مجالات السياسة والاقتصاد والاجتماع والإدارة والحكم في الإسلام وغيرها. وتمتاز بسعة مباحثها وعمق استدلالاتها واهتمامها بمعالجة القضايا الفقهية المستحدثة.',
                      textAlign: TextAlign.right,
                      style: TextStyle(height: 1.7),
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'وقد قامت مؤسسة العقيلة الثقافية الخيرية بإعداد هذا التطبيق؛ بهدف إتاحة الموسوعة للقراء والباحثين، وتيسير مطالعة كتبها والاستفادة من بحوثها العلمية.',
                      textAlign: TextAlign.right,
                      style: TextStyle(height: 1.7),
                    ),
                    const SizedBox(height: 14),
                    const Text(
                      'إعداد وتطوير:\nمؤسسة العقيلة الثقافية الخيرية',
                      textAlign: TextAlign.right,
                      style: TextStyle(height: 1.8, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    const Text('للتواصل والاستفسار:', textAlign: TextAlign.right),
                    const SizedBox(height: 4),
                    const Text('الهاتف:', textAlign: TextAlign.right),
                    const SelectableText(
                      '00967779018414',
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                    ),
                    const SizedBox(height: 4),
                    const Text('البريد الإلكتروني:', textAlign: TextAlign.right),
                    const SelectableText(
                      'alaqeelafoundation@gmail.com',
                      textDirection: TextDirection.ltr,
                      textAlign: TextAlign.right,
                    ),
                    const SizedBox(height: 20),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                      decoration: BoxDecoration(
                        color: Theme.of(dialogContext).brightness == Brightness.dark
                            ? const Color(0xFF20382E)
                            : const Color(0xFFF3F0E7),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(
                          color: Theme.of(dialogContext).brightness == Brightness.dark
                              ? const Color(0xFF365846)
                              : const Color(0xFFD8C9A8),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          RichText(
                            textAlign: TextAlign.center,
                            textDirection: TextDirection.rtl,
                            text: TextSpan(
                              style: TextStyle(
                                color: Theme.of(dialogContext).brightness == Brightness.dark
                                    ? const Color(0xFFE4EEE9)
                                    : const Color(0xFF245B43),
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                height: 1.65,
                              ),
                              children: const [
                                TextSpan(text: 'إلى روح الحاج عبدالخالق محمد عياش '),
                                TextSpan(
                                  text: '(رحمه الله)',
                                  style: TextStyle(fontSize: 10),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'إلى روحه، رحم الله من يقرأ سورة الفاتحة وسورة الإخلاص، مع الصلاة على محمد وآله (عليهم الصلاة والسلام).',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                              fontSize: 10.5,
                              height: 1.65,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 18),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(8, 8, 8, 10),
                      child: Column(
                        children: [
                          Text(
                            'جميع الحقوق محفوظة',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                            ),
                          ),
                          Text(
                            'مؤسسة العقيلة الثقافية الخيرية',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontSize: 11.5,
                              color: Theme.of(dialogContext).colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('إغلاق'),
            ),
          ],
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
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('ملاحظة',
                        style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    Text(
                      'حجم الكتب كاملًا نحو 192 ميغابايت، لذلك لا تُضمَّن في التطبيق بل تُحمَّل عند الحاجة — التحميل مطلوب في المرة الأولى فقط. يُفضّل الاتصال بشبكة Wi-Fi عند تحميل عدة مجلدات.',
                      style: TextStyle(
                          fontSize: 10.5, color: Theme.of(context).colorScheme.onSurfaceVariant, height: 1.6),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// عدد المجلدات المحفوظة، لأغراض العرض السريع.
int countDownloaded(LibraryService lib, CatalogService cat) =>
    cat.volumes
        .where((v) => lib.of(v.number).status == DownloadStatus.done)
        .length;

/// نص الحجم، مُعاد استخدامه في الشاشات.
String sizeLabel(Volume v) => v.readableSize;

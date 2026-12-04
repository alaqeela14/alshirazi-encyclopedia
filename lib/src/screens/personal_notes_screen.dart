import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../services/catalog_service.dart';
import '../services/library_service.dart';
import 'reader_screen.dart';

class PersonalNotesScreen extends StatefulWidget {
  const PersonalNotesScreen({super.key, required this.catalog, required this.library});
  final CatalogService catalog;
  final LibraryService library;

  @override
  State<PersonalNotesScreen> createState() => _PersonalNotesScreenState();
}

class _PersonalNotesScreenState extends State<PersonalNotesScreen> {
  static const _storageKey = 'personal_notes_v1';
  List<Map<String, dynamic>> _notes = [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_storageKey);
    if (raw != null) {
      try {
        _notes = (jsonDecode(raw) as List)
            .whereType<Map>()
            .map((item) => Map<String, dynamic>.from(item))
            .toList();
      } catch (_) {
        _notes = [];
      }
    }
    if (mounted) setState(() => _loading = false);
  }

  Future<void> _save() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_storageKey, jsonEncode(_notes));
    if (mounted) setState(() {});
  }

  Future<void> _editNote({Map<String, dynamic>? existing}) async {
    final title = TextEditingController(text: existing?['title'] as String? ?? '');
    final body = TextEditingController(text: existing?['body'] as String? ?? '');
    final quote = TextEditingController(text: existing?['quote'] as String? ?? '');
    int? selectedVolume = existing?['volumeNumber'] as int?;
    final pageController = TextEditingController(
      text: existing?['pageNumber']?.toString() ?? '',
    );
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => Directionality(
          textDirection: TextDirection.rtl,
          child: AlertDialog(
            title: Text(existing == null ? 'ملاحظة جديدة' : 'تعديل الملاحظة'),
            content: SizedBox(
              width: 440,
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    TextField(
                      controller: title,
                      decoration: const InputDecoration(labelText: 'عنوان الملاحظة', border: OutlineInputBorder()),
                      textDirection: TextDirection.rtl,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: body,
                      minLines: 5,
                      maxLines: 10,
                      decoration: const InputDecoration(labelText: 'اكتب ملاحظتك أو الفائدة العلمية', alignLabelWithHint: true, border: OutlineInputBorder()),
                      textDirection: TextDirection.rtl,
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: quote,
                      minLines: 2,
                      maxLines: 4,
                      decoration: const InputDecoration(labelText: 'النص المقتبس (اختياري)', alignLabelWithHint: true, border: OutlineInputBorder()),
                      textDirection: TextDirection.rtl,
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<int?>(
                      value: selectedVolume,
                      isExpanded: true,
                      decoration: const InputDecoration(labelText: 'ربط الملاحظة بكتاب (اختياري)', border: OutlineInputBorder()),
                      items: [
                        const DropdownMenuItem<int?>(value: null, child: Text('ملاحظة عامة غير مرتبطة بكتاب')),
                        ...widget.catalog.volumes.map((v) => DropdownMenuItem<int?>(
                          value: v.number,
                          child: Text('المجلد ${v.number} — ${v.shortTitle}', overflow: TextOverflow.ellipsis),
                        )),
                      ],
                      onChanged: (value) => setDialogState(() => selectedVolume = value),
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: pageController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(labelText: 'رقم الصفحة (اختياري)', border: OutlineInputBorder()),
                    ),
                  ],
                ),
              ),
            ),
            actions: [
              TextButton(onPressed: () => Navigator.pop(dialogContext), child: const Text('إلغاء')),
              FilledButton(
                onPressed: () {
                  if (title.text.trim().isEmpty || body.text.trim().isEmpty) return;
                  final page = int.tryParse(pageController.text.trim());
                  Navigator.pop(dialogContext, {
                    'title': title.text.trim(),
                    'body': body.text.trim(),
                    'quote': quote.text.trim(),
                    'volumeNumber': selectedVolume,
                    'pageNumber': page != null && page > 0 ? page : null,
                  });
                },
                child: const Text('حفظ'),
              ),
            ],
          ),
        ),
      ),
    );
    title.dispose();
    body.dispose();
    quote.dispose();
    pageController.dispose();
    if (result == null) return;
    final now = DateTime.now().toIso8601String();
    if (existing == null) {
      _notes.insert(0, {...result, 'id': now, 'createdAt': now, 'updatedAt': now});
    } else {
      final index = _notes.indexWhere((n) => n['id'] == existing['id']);
      if (index >= 0) _notes[index] = {...existing, ...result, 'updatedAt': now};
    }
    await _save();
  }

  Future<void> _deleteNote(Map<String, dynamic> note) async {
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('حذف الملاحظة'),
        content: const Text('هل تريد حذف هذه الملاحظة؟'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('إلغاء')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('حذف')),
        ],
      ),
    );
    if (confirm == true) {
      _notes.removeWhere((n) => n['id'] == note['id']);
      await _save();
    }
  }

  Future<void> _openSource(Map<String, dynamic> note) async {
    final number = note['volumeNumber'] as int?;
    if (number == null) return;
    final volume = widget.catalog.byNumber(number);
    if (volume == null) return;
    await Navigator.push(context, MaterialPageRoute(
      builder: (_) => ReaderScreen(
        volume: volume,
        library: widget.library,
        initialPage: (note['pageNumber'] as int?) ?? 1,
        forceInitialPage: true,
      ),
    ));
  }

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: const Text('الملاحظات الشخصية')),
        floatingActionButton: FloatingActionButton.extended(
          onPressed: () => _editNote(),
          icon: const Icon(Icons.add),
          label: const Text('ملاحظة جديدة'),
        ),
        body: _loading
            ? const Center(child: CircularProgressIndicator())
            : _notes.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.sticky_note_2_outlined, size: 54, color: Theme.of(context).colorScheme.primary),
                          const SizedBox(height: 14),
                          const Text('لا توجد ملاحظات بعد', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                          const SizedBox(height: 7),
                          const Text('أضف فوائدك وتعليقاتك، واربطها بالمجلد والصفحة عند الحاجة.', textAlign: TextAlign.center),
                          const SizedBox(height: 16),
                          FilledButton.icon(onPressed: () => _editNote(), icon: const Icon(Icons.add), label: const Text('إضافة أول ملاحظة')),
                        ],
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.fromLTRB(14, 14, 14, 90),
                    itemCount: _notes.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) {
                      final note = _notes[index];
                      final number = note['volumeNumber'] as int?;
                      final page = note['pageNumber'] as int?;
                      final volume = number == null ? null : widget.catalog.byNumber(number);
                      return Card(
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Row(
                                children: [
                                  Expanded(child: Text(note['title'] as String? ?? 'ملاحظة', style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16))),
                                  IconButton(tooltip: 'تعديل', onPressed: () => _editNote(existing: note), icon: const Icon(Icons.edit_outlined)),
                                  IconButton(tooltip: 'حذف', onPressed: () => _deleteNote(note), icon: const Icon(Icons.delete_outline)),
                                ],
                              ),
                              Text(note['body'] as String? ?? '', style: const TextStyle(height: 1.7)),
                              if ((note['quote'] as String? ?? '').trim().isNotEmpty) ...[
                                const SizedBox(height: 8),
                                Container(
                                  padding: const EdgeInsets.all(10),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context).colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
                                    borderRadius: BorderRadius.circular(10),
                                  ),
                                  child: Text('«${note['quote']}»', style: const TextStyle(height: 1.6, fontStyle: FontStyle.italic)),
                                ),
                              ],
                              if (number != null) ...[
                                const SizedBox(height: 10),
                                Row(
                                  children: [
                                    const Icon(Icons.menu_book_outlined, size: 17),
                                    const SizedBox(width: 6),
                                    Expanded(child: Text('المجلد $number${volume == null ? '' : ' — ${volume.shortTitle}'}${page == null ? '' : ' • الصفحة $page'}', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant))),
                                    TextButton.icon(onPressed: () => _openSource(note), icon: const Icon(Icons.open_in_new, size: 16), label: const Text('فتح المصدر')),
                                  ],
                                ),
                              ] else
                                Padding(
                                  padding: const EdgeInsets.only(top: 8),
                                  child: Text('ملاحظة عامة', style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant)),
                                ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}

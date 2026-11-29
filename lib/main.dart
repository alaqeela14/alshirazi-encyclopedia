import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const FiqhEncyclopediaApp());
}

class FiqhEncyclopediaApp extends StatelessWidget {
  const FiqhEncyclopediaApp({super.key});

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF174B3A);
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'موسوعة الفقه',
      theme: ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(seedColor: green),
        scaffoldBackgroundColor: const Color(0xFFF7F6F1),
        appBarTheme: const AppBarTheme(
          backgroundColor: green,
          foregroundColor: Colors.white,
          centerTitle: true,
        ),
      ),
      home: const LibraryScreen(),
    );
  }
}

class Volume {
  const Volume({required this.number, required this.title});
  final int number;
  final String title;

  factory Volume.fromJson(Map<String, dynamic> json) => Volume(
    number: json['number'] as int,
    title: json['title'] as String,
  );
}

class LibraryScreen extends StatefulWidget {
  const LibraryScreen({super.key});
  @override
  State<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends State<LibraryScreen> {
  List<Volume> volumes = [];
  bool loading = true;
  String query = '';

  @override
  void initState() {
    super.initState();
    loadCatalog();
  }

  Future<void> loadCatalog() async {
    try {
      final raw = await rootBundle.loadString('assets/volumes.json');
      final data = jsonDecode(raw) as List<dynamic>;
      if (!mounted) return;
      setState(() {
        volumes = data.map((e) => Volume.fromJson(e as Map<String, dynamic>)).toList();
        loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => loading = false);
    }
  }

  List<Volume> get filtered {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return volumes;
    return volumes.where((v) =>
      v.title.toLowerCase().contains(q) || v.number.toString() == q
    ).toList();
  }

  @override
  Widget build(BuildContext context) {
    final shown = filtered;
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(
          title: const Text('موسوعة الفقه'),
          actions: [
            IconButton(
              tooltip: 'حول التطبيق',
              icon: const Icon(Icons.info_outline),
              onPressed: () => showAboutDialog(
                context: context,
                applicationName: 'موسوعة الفقه',
                applicationVersion: '1.0.0',
                children: const [
                  Text('موسوعة فقهية لسماحة السيد محمد الحسيني الشيرازي.'),
                ],
              ),
            ),
          ],
        ),
        body: loading
          ? const Center(child: CircularProgressIndicator())
          : volumes.isEmpty
            ? const Center(child: Text('تعذّر تحميل فهرس المجلدات'))
            : Column(
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.fromLTRB(18, 22, 18, 18),
                    decoration: const BoxDecoration(
                      color: Color(0xFF174B3A),
                      borderRadius: BorderRadius.vertical(bottom: Radius.circular(22)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('المكتبة الفقهية',
                          style: TextStyle(color: Colors.white, fontSize: 23, fontWeight: FontWeight.bold)),
                        const SizedBox(height: 6),
                        Text('121 مجلداً • سماحة السيد محمد الحسيني الشيرازي',
                          style: TextStyle(color: Colors.white.withOpacity(.82), fontSize: 13)),
                        const SizedBox(height: 16),
                        TextField(
                          onChanged: (v) => setState(() => query = v),
                          decoration: InputDecoration(
                            hintText: 'ابحث برقم المجلد أو عنوان الكتاب',
                            prefixIcon: const Icon(Icons.search),
                            filled: true,
                            fillColor: Colors.white,
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(14),
                              borderSide: BorderSide.none,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 16, 18, 8),
                    child: Row(children: [
                      const Text('فهرس المجلدات', style: TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
                      const Spacer(),
                      Text('${shown.length} مجلد', style: const TextStyle(color: Colors.black54)),
                    ]),
                  ),
                  Expanded(
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(14, 4, 14, 24),
                      itemCount: shown.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final v = shown[index];
                        return Card(
                          elevation: 0,
                          color: Colors.white,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(13),
                            side: const BorderSide(color: Color(0xFFE8E5DC)),
                          ),
                          child: ListTile(
                            leading: Container(
                              width: 43, height: 48,
                              alignment: Alignment.center,
                              decoration: BoxDecoration(
                                color: const Color(0xFFE9F0EB),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Text('${v.number}',
                                style: const TextStyle(color: Color(0xFF174B3A), fontWeight: FontWeight.bold)),
                            ),
                            title: Text(v.title, style: const TextStyle(fontWeight: FontWeight.w600)),
                            subtitle: const Text('تفاصيل المجلد'),
                            trailing: const Icon(Icons.menu_book_outlined, color: Color(0xFF174B3A)),
                            onTap: () => Navigator.push(context, MaterialPageRoute(
                              builder: (_) => VolumeDetailsScreen(volume: v),
                            )),
                          ),
                        );
                      },
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

class VolumeDetailsScreen extends StatelessWidget {
  const VolumeDetailsScreen({super.key, required this.volume});
  final Volume volume;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: TextDirection.rtl,
      child: Scaffold(
        appBar: AppBar(title: Text('المجلد ${volume.number}')),
        body: Padding(
          padding: const EdgeInsets.all(22),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Icon(Icons.menu_book_rounded, size: 64, color: Color(0xFF174B3A)),
              const SizedBox(height: 18),
              Text(volume.title, textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              const Text('تم تجهيز بيانات هذا المجلد في الفهرس. الخطوة التالية هي ربط ملفه بقارئ PDF داخل التطبيق.',
                textAlign: TextAlign.center, style: TextStyle(height: 1.7, color: Colors.black54)),
              const SizedBox(height: 22),
              const Card(
                child: Padding(
                  padding: EdgeInsets.all(14),
                  child: Text('سيُضاف قارئ الكتب والبحث داخل النصوص في المرحلة التالية.',
                    textAlign: TextAlign.center),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

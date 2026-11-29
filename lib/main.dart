import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'src/app.dart';
import 'src/models/volume.dart';
import 'src/services/catalog_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setPreferredOrientations(const [
    DeviceOrientation.portraitUp,
    DeviceOrientation.portraitDown,
  ]);
  final catalog = CatalogService();
  await catalog.load();
  runApp(FiqhEncyclopediaApp(catalog: catalog));
}

/// يُستخدم في الاختبارات فقط.
@visibleForTesting
List<Volume> parseVolumes(String raw) =>
    (jsonDecode(raw) as List<dynamic>)
        .map((e) => Volume.fromJson(e as Map<String, dynamic>))
        .toList();

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:alshirazi_encyclopedia/src/app.dart';
import 'package:alshirazi_encyclopedia/src/models/volume.dart';
import 'package:alshirazi_encyclopedia/src/screens/reader_screen.dart';
import 'package:alshirazi_encyclopedia/src/services/catalog_service.dart';
import 'package:alshirazi_encyclopedia/src/services/library_service.dart';

Volume _v(int n, String title) => Volume(
      number: n,
      title: title,
      url: 'https://example.test/Alfiqh.$n.pdf',
      size: 1024,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('lists volumes, filters by query, and shows download notice',
      (tester) async {
    final catalog = CatalogService();
    await catalog.load();

    await tester.pumpWidget(MaterialApp(
      home: LibraryScreen(catalog: catalog, darkMode: false, onDarkModeChanged: (_) {}),
    ));
    // Do not use pumpAndSettle here: the screen restores local library state
    // asynchronously and the refresh indicator may keep scheduled frames alive.
    await tester.pump();

    // The Arabic title is now part of the logo image in the app bar,
    // so verify the logo asset instead of looking for a duplicate text title.
    expect(
      find.byWidgetPredicate((widget) =>
          widget is Image &&
          widget.image is AssetImage &&
          (widget.image as AssetImage).assetName == 'assets/fiqh_logo.webp'),
      findsOneWidget,
    );
    expect(find.text('تحميل جميع الكتب'), findsOneWidget);
    expect(find.text('121 مجلدًا'), findsOneWidget);
    expect(find.text('يجب تحميل الكتاب أولًا لتتمكّن من قراءته.'), findsOneWidget);
    expect(find.textContaining('المرة الأولى فقط'), findsOneWidget);

    await tester.enterText(find.byType(TextField), 'الطهارة');
    await tester.pump();
    expect(find.text('15 مجلدًا'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '');
    await tester.pump();
    expect(find.text('121 مجلدًا'), findsOneWidget);

    // The footer is intentionally below all 121 volumes, so scroll to it
    // before asserting that it is present in the lazily-built ListView.
    await tester.scrollUntilVisible(
      find.text('جميع الحقوق محفوظة'),
      500,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pump();
    expect(find.text('جميع الحقوق محفوظة'), findsOneWidget);
    expect(find.text('مؤسسة العقيلة الثقافية الخيرية'), findsOneWidget);
  });

  testWidgets('shows error state when catalog fails', (tester) async {
    final catalog = CatalogService(assetPath: 'assets/missing.json');
    await catalog.load();

    await tester.pumpWidget(MaterialApp(
      home: LibraryScreen(catalog: catalog, darkMode: false, onDarkModeChanged: (_) {}),
    ));
    await tester.pump();

    expect(find.text('تعذّر تحميل فهرس المجلدات'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'إعادة المحاولة'), findsOneWidget);
  });

  testWidgets('reader screen offers download then open', (tester) async {
    final lib = LibraryService(baseDir: '.harness-tmp-test');
    final volume = _v(3, 'كتاب الطهارة ج2');

    await tester.pumpWidget(MaterialApp(
      home: ReaderScreen(volume: volume, library: lib),
    ));
    await tester.pump();

    expect(find.widgetWithText(FilledButton, 'تحميل الكتاب'), findsOneWidget);
    // The status is rendered as part of the size/status sentence.
    expect(find.textContaining('لم يُحمَّل بعد'), findsOneWidget);
    expect(find.text('يجب تحميل الكتاب أولًا لتتمكّن من قراءته.'), findsOneWidget);
  });
}

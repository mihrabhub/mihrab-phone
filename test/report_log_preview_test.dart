// Renders the report log, one report's details and the new report form, for review.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/screens/bug_report_panel.dart';
import 'package:mihrab_native/theme.dart';

Future<void> _fonts() async {
  final l = FontLoader('IBMPlexSansArabic');
  for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
    final f = File('assets/fonts/IBMPlexSansArabic-$w.ttf');
    if (f.existsSync()) l.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
  }
  await l.load();
  final icons = FontLoader('MaterialIcons')..addFont(Future.value(File(r'C:/disk D files/My_Git/tools/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf').readAsBytesSync().buffer.asByteData()));
  await icons.load();
}

final _reports = <Map<String, Object?>>[
  {
    'key': 'MR-7K3FQ-9XA2B', 'id': 'MR-7K3FQ-9XA2B', 'at': '2026-12-13T14:05', 'platform': 'google_forms',
    'type': 'Bug', 'section': 'prayer-calculation',
    'details': 'وقت الفجر متأخر دقيقتين عن التقويم الرسمي.', 'note': 'يتكرر كل يوم.',
    'tech': {'AppVersion': '1.0.4200', 'Platform': 'Android', 'OS': 'Android 15', 'Language': 'ar'},
    'place': {'Country': 'MA', 'City': 'Rabat', 'TimeZone': 'Africa/Casablanca', 'Method': 'morocco'},
  },
  {'key': 'gh-1', 'at': '2026-12-12T09:30', 'platform': 'github', 'type': 'Enhancement', 'section': 'new-feature', 'details': 'إضافة ودجت للشاشة الرئيسية'},
  {'key': 'MR-ABCDE-23456', 'id': 'MR-ABCDE-23456', 'at': '2026-12-10', 'section': 'qibla', 'platform': 'google_forms'},
];

void main() {
  testWidgets('report log preview', (t) async {
    await t.runAsync(_fonts);
    await t.binding.setSurfaceSize(const Size(1200, 1000));
    final key = GlobalKey();
    Widget cell(Widget child) => SizedBox(width: 390, height: 1000, child: SingleChildScrollView(padding: const EdgeInsets.all(8), child: child));
    final log = GlobalKey<State>();
    final det = GlobalKey<State>();
    final form = GlobalKey<State>();
    await t.pumpWidget(MihrabI18nScope(
      i18n: MihrabI18n.fallbackAr(),
      child: MaterialApp(
        theme: mihrabTheme(Brightness.light),
        home: Scaffold(
          body: Directionality(
            textDirection: TextDirection.rtl,
            child: RepaintBoundary(
              key: key,
              child: Row(children: [
                cell(BugReportPanel(key: log, reports: () => _reports)),
                cell(BugReportPanel(key: det, reports: () => _reports, onRequestDeletion: (_, _, _) async => true)),
                cell(BugReportPanel(key: form, reports: () => _reports)),
              ]),
            ),
          ),
        ),
      ),
    ));
    await t.pump();
    // Fold open the "how we handle" card in the first, open the first report in the second, the form in the third.
    await t.tap(find.descendant(of: find.byKey(log), matching: find.text('كيف نتعامل مع بلاغاتك')));
    await t.tap(find.descendant(of: find.byKey(det), matching: find.text('حساب مواقيت الصلاة')));
    await t.tap(find.descendant(of: find.byKey(form), matching: find.text('إضافة بلاغ')));
    await t.pump();
    expect(find.descendant(of: find.byKey(det), matching: find.text('Rabat')), findsOneWidget);
    expect(find.descendant(of: find.byKey(det), matching: find.text('طلب حذف هذا البلاغ')), findsOneWidget);
    expect(find.descendant(of: find.byKey(form), matching: find.text('تفاصيل البلاغ')), findsOneWidget);
    await t.runAsync(() async {
      final r = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await r.toImage(pixelRatio: 1.2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/report-preview/report-log.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}

// Renders the data plan windows on three pages' colours (book ivory, mushaf dark, Nabra navy) for review.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/core/net_guard.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/screens/bug_report_panel.dart';
import 'package:mihrab_native/theme.dart';

Future<void> _fonts() async {
  final fonts = {
    'IBMPlexSansArabic': ['Regular', 'Medium', 'SemiBold', 'Bold'],
    'Amiri': ['Regular', 'Bold'],
  };
  for (final e in fonts.entries) {
    final l = FontLoader(e.key);
    for (final w in e.value) {
      final f = File('assets/fonts/${e.key}-$w.ttf');
      if (f.existsSync()) l.addFont(Future.value(f.readAsBytesSync().buffer.asByteData()));
    }
    await l.load();
  }
  final icons = FontLoader('MaterialIcons')..addFont(Future.value(File(r'C:/disk D files/My_Git/tools/flutter/bin/cache/dart-sdk/bin/resources/devtools/assets/fonts/MaterialIcons-Regular.otf').readAsBytesSync().buffer.asByteData()));
  await icons.load();
}

Future<void> _shot(WidgetTester t, Brightness b, List<Widget> cells, String out) async {
  final key = GlobalKey();
  await t.pumpWidget(MihrabI18nScope(
    i18n: MihrabI18n.fallbackAr(),
    child: MaterialApp(
      theme: mihrabTheme(b),
      home: Directionality(
        textDirection: TextDirection.rtl,
        child: RepaintBoundary(
          key: key,
          child: Container(
            color: const Color(0xFF55524C),
            child: Row(children: [for (final c in cells) SizedBox(width: 390, height: 700, child: Center(child: c))]),
          ),
        ),
      ),
    ),
  ));
  await t.pump();
  await t.runAsync(() async {
    final r = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await r.toImage(pixelRatio: 1.5);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    File(out).writeAsBytesSync(data!.buffer.asUint8List());
  });
  await t.pumpWidget(const SizedBox());
  await t.pump(const Duration(seconds: 7));
}

void main() {
  testWidgets('unified windows', (t) async {
    await _fonts();
    t.view.physicalSize = const Size(1170, 720);
    t.view.devicePixelRatio = 1;
    const book = NetDialogStyle(surface: Color(0xFFFBF7EE), ink: Color(0xFF1D2E27), muted: Color(0xFF6B6556), accent: Color(0xFF967335), onAccent: Colors.white, border: Color(0x66BFA46E), dark: false);
    const mushaf = NetDialogStyle(surface: Color(0xFF1E1B16), ink: Color(0xFFEDE3CC), muted: Color(0xFFB3A78C), accent: Color(0xFFD8B26A), onAccent: Color(0xFF14120E), border: Color(0xFF4A4232), dark: true);
    await _shot(t, Brightness.dark, [buildLocationConsentForTest(), buildMeteredDialogForTest(NetFeature.recitation, 38884092, mushaf), buildMeteredDialogForTest(NetFeature.books, 23729275, book)], 'build/dialogs-dark.png');
    await _shot(t, Brightness.light, [buildLocationConsentForTest()], 'build/dialogs-light.png');
  });
}

// Renders the calendar sheet (the image/PDF page) to a PNG for review.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/screens/calendar_export.dart';

void main() {
  testWidgets('calendar sheet', (t) async {
    final fonts = {'Amiri': ['assets/fonts/Amiri-Regular.ttf', 'assets/fonts/Amiri-Bold.ttf']};
    for (final e in fonts.entries) {
      final l = FontLoader(e.key);
      for (final f in e.value) {
        l.addFont(Future.value(File(f).readAsBytesSync().buffer.asByteData()));
      }
      await l.load();
    }
    t.view.physicalSize = const Size(700, 900);
    t.view.devicePixelRatio = 1;
    final key = GlobalKey();
    const days = ['الاثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    await t.pumpWidget(MaterialApp(
      home: Center(
        child: RepaintBoundary(
          key: key,
          child: SizedBox.fromSize(
            size: calendarSheetSize,
            child: CalendarSheet(
              direction: TextDirection.rtl,
              title: 'مواقيت الصلاة · شعبان 1448',
              subtitle: '9 يناير – 7 فبراير 2027  ·  مكة المكرمة',
              columns: const ['هـ', 'م', 'اليوم', 'الفجر', 'الشروق', 'الظهر', 'العصر', 'المغرب', 'العشاء'],
              rows: [
                for (var i = 0; i < 30; i++)
                  CalendarSheetRow(
                    hijri: '${i + 1}',
                    gregorian: '${(i + 8) % 31 + 1}/${i < 23 ? 1 : 2}',
                    weekday: days[(i + 5) % 7],
                    times: const ['05:41', '07:02', '12:29', '15:35', '17:56', '19:26'],
                    friday: (i + 5) % 7 == 4,
                  ),
              ],
              note: 'تقويم أم القرى مع تطبيق الإزاحات المحلية',
              brandLine: 'محراب  •  مواقيت الصلاة',
            ),
          ),
        ),
      ),
    ));
    await t.runAsync(() async {
      final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
      final img = await b.toImage(pixelRatio: 2);
      final data = await img.toByteData(format: ui.ImageByteFormat.png);
      File('build/calendar-sheet.png').writeAsBytesSync(data!.buffer.asUint8List());
    });
  });
}

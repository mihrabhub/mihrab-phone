// Preview only: the hadith image dialog with sharh sections.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/screens/hadith_card.dart';

Future<void> _font(String family, List<String> files) async {
  final l = FontLoader(family);
  for (final f in files) {
    l.addFont(Future.value(ByteData.sublistView(File(f).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  setUpAll(() async {
    await _font('Amiri', ['assets/fonts/Amiri-Regular.ttf', 'assets/fonts/Amiri-Bold.ttf']);
    await _font('IBMPlexSansArabic', ['assets/fonts/IBMPlexSansArabic-Regular.ttf', 'assets/fonts/IBMPlexSansArabic-Bold.ttf']);
    final mi = File('C:/disk D files/My_Git/tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (mi.existsSync()) await _font('MaterialIcons', [mi.path]);
  });
  final samples = (jsonDecode(File('test/hadith_poster/samples.json').readAsStringSync()) as List).cast<Map>();
  // (sample, saved ratio, sections, open panel)
  final cases = {
    'd1_all_square_saved': (2, 'square', '111', 'sections'),
    'd2_none_square': (2, 'square', '000', 'ratios'),
    'd3_vocab_hidden_portrait': (0, 'portrait', '101', 'ratios'),
  };
  for (final c in cases.entries) {
    testWidgets(c.key, (t) async {
      t.view.physicalSize = const Size(460 * 2, 900 * 2);
      t.view.devicePixelRatio = 2;
      final h = samples[c.value.$1];
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'IBMPlexSansArabic'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(
            backgroundColor: const Color(0xFF1E1A16),
            body: Center(
              child: buildHadithImageDialog(
                text: h['hadith_text'],
                grade: h['grade'],
                rawi: '',
                book: h['attribution'],
                sharh: {'explanation': h['explanation'], 'vocabulary': h['vocabulary'], 'benefits': h['benefits']},
                prefs: {'hadithImageRatio': c.value.$2, 'hadithImageSections': c.value.$3},
              ),
            ),
          ),
        ),
      ));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      final open = c.value.$4 == 'sections' ? Icons.checklist_rounded : Icons.aspect_ratio_rounded;
      await t.tap(find.byIcon(open));
      await t.pump();
      if (c.value.$4 == 'ratios') {
        // picking a ratio must keep the picker open
        await t.tap(find.text('4:5').first);
        await t.pump();
      }
      for (var i = 0; i < 4; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/${c.key}.png'));
    });
  }
}

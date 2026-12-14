import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/fawaid/fawaid_image.dart';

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
    final mi = File('${Platform.environment['FLUTTER_ROOT'] ?? 'C:/disk D files/My_Git/tools/flutter'}/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (mi.existsSync()) await _font('MaterialIcons', [mi.path]);
  });

  final specs = {
    'quote': FaidahPosterSpec(
      head: PosterHead.quote,
      title: 'تيسير الكريم الرحمن',
      isBook: true,
      author: 'السعدي',
      place: 'ص 2',
      quote: '﴿ مَالِكِ يَوْمِ الدِّينِ ﴾ المالك: هو من اتصف بصفة الملك التي من آثارها أنه يأمر وينهى، ويثيب ويعاقب، ويتصرف بمماليكه بجميع أنواع التصرفات، وأضاف الملك ليوم الدين، وهو يوم القيامة، يوم يدان الناس فيه بأعمالهم.',
      points: const [PosterPoint('الله مالك وملك')],
    ),
    'lesson': FaidahPosterSpec(
      head: PosterHead.lesson,
      title: 'شرح بلوغ المرام',
      isBook: false,
      author: 'عبد العزيز بن باز',
      place: 'الدرس 2 — باب المياه',
      subPlace: fromSharhOf('شرح بلوغ المرام'),
      points: const [
        PosterPoint('الشرح رائع وممتع جدا'),
        PosterPoint('رائع جدا'),
        PosterPoint('هذا المقطع مهم', time: '00:02'),
        PosterPoint('مستحيل ما سمعت شيخ مثله', time: '01:06'),
      ],
    ),
    'whole': FaidahPosterSpec(
      head: PosterHead.whole,
      title: 'تيسير الكريم الرحمن في تفسير كلام المنان',
      isBook: true,
      author: 'عبد الرحمن السعدي',
      points: const [PosterPoint('تفسير سهل العبارة واضح المعنى'), PosterPoint('يعتني بالفوائد والاستنباطات')],
    ),
  };

  for (final e in specs.entries) {
    testWidgets('poster ${e.key}', (t) async {
      t.view.physicalSize = const Size(460 * 2.5, 820 * 2.5);
      t.view.devicePixelRatio = 2.5;
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: ThemeData(fontFamily: 'IBMPlexSansArabic'),
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(backgroundColor: const Color(0xFF1E1A16), body: Center(child: buildFaidahPosterDialog(e.value))),
        ),
      ));
      await t.pumpAndSettle();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/${e.key}.png'));
    });
  }
}

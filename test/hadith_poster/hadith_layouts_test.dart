// Preview only: three layouts for a hadith poster that carries vocabulary, a short sharh and benefits.
import 'dart:convert';
import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/widgets/honorifics.dart';
import 'package:mihrab_native/widgets/svg_canvas.dart';

const ink = Color(0xFF183E33);
const gold = Color(0xFFC3AA73);
const goldDeep = Color(0xFFAA8A4C);
const muted = Color(0xFF7F775F);
const patch = Color(0xFFF6EFDD);
const amiri = 'Amiri';

final sprigSvg = parseSvgString(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 112 26" fill="none">'
  '<path d="M2 13h25m58 0h25M26 13Q40 13 49 3L56 13 49 23Q40 13 26 13ZM86 13Q72 13 63 3L56 13 63 23Q72 13 86 13ZM33 13Q43 9 49 13Q43 17 33 13ZM79 13Q69 9 63 13Q69 17 79 13Z" stroke="#AA8A4C" stroke-width="1.35" stroke-linejoin="round"/>'
  '<circle cx="56" cy="13" r="2" fill="#AA8A4C"/></svg>',
);
final archSvg = parseSvgString(
  '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 60" fill="none">'
  '<path d="M6 57V28c0-12 12-15 18-24 6 9 18 12 18 24v29M2 57h44M15 57V30c0-6 6-9 9-13 3 4 9 7 9 13v27" stroke="#AA8A4C" stroke-width="1.9"/></svg>',
);

class Svg extends CustomPainter {
  Svg(this.s);
  final ParsedSvg s;
  @override
  void paint(Canvas c, Size z) => s.paintTo(c, z);
  @override
  bool shouldRepaint(_) => false;
}

class H {
  H(Map m)
      : text = m['hadith_text'],
        attribution = m['attribution'] ?? '',
        grade = m['grade'] ?? '',
        explanation = m['explanation'] ?? '',
        vocab = [for (final v in (m['vocabulary'] as List)) (v['word'] as String, v['meaning'] as String)],
        benefits = [for (final b in (m['benefits'] as List)) '$b'];
  final String text, attribution, grade, explanation;
  final List<(String, String)> vocab;
  final List<String> benefits;

  /// First sentences of the sharh, up to ~[max] chars, ending at a full stop.
  String shortSharh(int max) {
    final t = explanation.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (t.length <= max) return t;
    final cut = t.substring(0, max);
    final end = cut.lastIndexOf(RegExp(r'[.،؛]'));
    return '${cut.substring(0, end > max * 0.5 ? end : max).trim()}…';
  }
}

// ---------------------------------------------------------------- shared pieces
Widget crown(double k) {
  Widget sprig() => Opacity(opacity: .72, child: SizedBox(width: 40 * k, height: 10 * k, child: CustomPaint(painter: Svg(sprigSvg))));
  return Row(mainAxisSize: MainAxisSize.min, children: [
    sprig(),
    SizedBox(width: 7 * k),
    SizedBox(width: 17 * k, height: 22 * k, child: CustomPaint(painter: Svg(archSvg))),
    SizedBox(width: 7 * k),
    Transform.flip(flipX: true, child: sprig()),
  ]);
}

Widget brand(double k) => Column(mainAxisSize: MainAxisSize.min, children: [
      Text('محراب', style: TextStyle(fontFamily: amiri, color: const Color(0xFF406758), fontSize: 13 * k, fontWeight: FontWeight.w600, height: 1.2)),
      Text('حديث وتذكرة', style: TextStyle(fontFamily: amiri, color: const Color(0xFF8B7446), fontSize: 10 * k, height: 1.2)),
    ]);

Widget sectionTitle(String t, {double k = 1}) {
  Widget sprig() => Opacity(opacity: .7, child: SizedBox(width: 30 * k, height: 8 * k, child: CustomPaint(painter: Svg(sprigSvg))));
  return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
    sprig(),
    SizedBox(width: 6 * k),
    Text(t, style: TextStyle(fontFamily: amiri, color: goldDeep, fontSize: 12.5 * k, fontWeight: FontWeight.w700, height: 1.2)),
    SizedBox(width: 6 * k),
    Transform.flip(flipX: true, child: sprig()),
  ]);
}

Widget sheet(EdgeInsets pad, Widget child) => DecoratedBox(
      decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment.topCenter, radius: 1.2, colors: [Color(0xFFFCF9F1), Color(0xFFF3EDDD)])),
      child: Stack(children: [
        Positioned.fill(child: Container(margin: const EdgeInsets.all(9), decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: gold, width: 1.2)))),
        Positioned.fill(child: Container(margin: const EdgeInsets.all(13), decoration: BoxDecoration(borderRadius: BorderRadius.circular(7), border: Border.all(color: const Color(0x55C3AA73), width: .7)))),
        Positioned.fill(child: Padding(padding: pad, child: Directionality(textDirection: TextDirection.rtl, child: child))),
      ]),
    );

Widget frame(Widget child, {double padV = 10}) {
  Widget diamond() => Transform.rotate(
      angle: .785398, child: Container(width: 6, height: 6, decoration: BoxDecoration(color: patch, border: Border.all(color: gold, width: 1))));
  Widget sprig() => Container(color: patch, padding: const EdgeInsets.symmetric(horizontal: 3), child: SizedBox(width: 34, height: 8, child: CustomPaint(painter: Svg(sprigSvg))));
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Stack(clipBehavior: Clip.none, children: [
      Positioned.fill(child: Container(decoration: BoxDecoration(color: patch, borderRadius: BorderRadius.circular(12), border: Border.all(color: gold, width: 1.1)))),
      Positioned.fill(child: Container(margin: const EdgeInsets.all(4), decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: const Color(0x77C3AA73), width: .7)))),
      Padding(padding: EdgeInsets.fromLTRB(13, padV, 13, padV), child: child),
      Positioned(top: -3, left: -3, child: diamond()),
      Positioned(top: -3, right: -3, child: diamond()),
      Positioned(bottom: -3, left: -3, child: diamond()),
      Positioned(bottom: -3, right: -3, child: diamond()),
      Positioned(top: -4, left: 0, right: 0, child: Center(child: sprig())),
      Positioned(bottom: -4, left: 0, right: 0, child: Center(child: sprig())),
    ]),
  );
}

/// Hadith text: largest size in [min,max] that fits the box; honorifics compact, same ink.
class FitHadith extends StatelessWidget {
  const FitHadith(this.text, {super.key, required this.max, required this.min});
  final String text;
  final double max, min;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        TextStyle st(double s) => TextStyle(fontFamily: amiri, color: ink, fontSize: s, height: 1.75);
        bool fits(double s) {
          final tp = TextPainter(text: TextSpan(children: honorificSpans(text, st(s), color: ink, measure: true)), textDirection: TextDirection.rtl, textAlign: TextAlign.center)
            ..layout(maxWidth: c.maxWidth);
          return tp.height <= c.maxHeight;
        }
        var lo = min, hi = max;
        if (fits(max)) {
          lo = max;
        } else {
          for (var i = 0; i < 10; i++) {
            final m = (lo + hi) / 2;
            if (fits(m)) {
              lo = m;
            } else {
              hi = m;
            }
          }
        }
        return SizedBox(
            width: double.infinity,
            child: Text.rich(TextSpan(children: honorificSpans(text, st(lo), color: ink)), textAlign: TextAlign.center, textDirection: TextDirection.rtl));
      });
}

/// Hadith text at its natural height for a given size (for layouts where it must not shrink).
double hadithHeight(String text, double size, double width) {
  final tp = TextPainter(
      text: TextSpan(children: honorificSpans(text, TextStyle(fontFamily: amiri, fontSize: size, height: 1.75), color: ink, measure: true)),
      textDirection: TextDirection.rtl,
      textAlign: TextAlign.center)
    ..layout(maxWidth: width);
  return tp.height;
}

String ar(int n) => n.toString().split('').map((c) => '٠١٢٣٤٥٦٧٨٩'[int.parse(c)]).join();

Widget medal(int i, double fs) => Container(
      width: fs * 1.45,
      height: fs * 1.45,
      margin: EdgeInsets.only(top: fs * .15),
      alignment: Alignment.center,
      decoration: BoxDecoration(shape: BoxShape.circle, color: const Color(0xFFF1E7CC), border: Border.all(color: gold, width: .9)),
      child: Text(ar(i), style: TextStyle(fontFamily: amiri, color: goldDeep, fontSize: fs * .78, fontWeight: FontWeight.w700, height: 1.1)),
    );

/// As many numbered benefits as fit; then «و N فوائد أخرى».
class FitList extends StatelessWidget {
  const FitList(this.items, {super.key, required this.fs});
  final List<String> items;
  final double fs;
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, c) {
        final st = TextStyle(fontFamily: amiri, color: ink, fontSize: fs, height: 1.55);
        var used = 0.0;
        final rows = <Widget>[];
        var n = 0;
        for (var i = 0; i < items.length; i++) {
          final tp = TextPainter(text: TextSpan(text: items[i], style: st), textDirection: TextDirection.rtl)..layout(maxWidth: c.maxWidth - fs * 1.45 - 6);
          final h = tp.height + 4;
          final rest = i < items.length - 1 ? 14 : 0;
          if (used + h + rest > c.maxHeight - 6) break;
          used += h;
          n++;
          rows.add(Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [medal(i + 1, fs), const SizedBox(width: 6), Expanded(child: Text.rich(TextSpan(children: honorificSpans(items[i], st, color: ink))))]),
          ));
        }
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ...rows,
          if (n < items.length)
            Text('و${ar(items.length - n)} ${items.length - n < 11 ? 'فوائد أخرى' : 'فائدة أخرى'} في موسوعة الأحاديث',
                textAlign: TextAlign.center, style: const TextStyle(fontFamily: amiri, color: muted, fontSize: 9.5)),
        ]);
      });
}

Widget vocabLine((String, String) v, double fs, {int maxLines = 2}) => Text.rich(
      TextSpan(children: [
        TextSpan(text: v.$1, style: TextStyle(fontFamily: amiri, color: goldDeep, fontWeight: FontWeight.w700, fontSize: fs)),
        TextSpan(text: ': ${v.$2}', style: TextStyle(fontFamily: amiri, color: ink, fontSize: fs * .95)),
      ]),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      style: const TextStyle(height: 1.45),
    );

Widget gradeStrip(H h) => Row(children: [
      Container(
        padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
        decoration: BoxDecoration(color: const Color(0xFFEDE6D0), borderRadius: BorderRadius.circular(99), border: Border.all(color: const Color(0x99BCA367), width: .8)),
        child: Text(h.grade, style: const TextStyle(fontFamily: amiri, color: Color(0xFF244B39), fontSize: 11.5, fontWeight: FontWeight.w700, height: 1.3)),
      ),
      const SizedBox(width: 7),
      Expanded(
          child: Text(h.attribution, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: amiri, color: Color(0xFF65705B), fontSize: 10.5))),
    ]);

Widget footer() => Container(
      padding: const EdgeInsets.only(top: 5),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x66BBA36C), width: .8))),
      child: const Text('المصدر: موسوعة الأحاديث النبوية — HadeethEnc.com  •  محراب',
          textAlign: TextAlign.center, style: TextStyle(fontFamily: amiri, color: muted, fontSize: 8.8)),
    );

Widget panel(Widget child) => Container(
      padding: const EdgeInsets.fromLTRB(9, 6, 9, 6),
      decoration: BoxDecoration(color: const Color(0x66FFFDF6), borderRadius: BorderRadius.circular(8), border: Border.all(color: const Color(0x66BBA36C), width: .8)),
      child: child,
    );

Widget hugHadith(String text, {required double max, double cap = 300, double padV = 8}) {
  final hh = hadithHeight(text, max, 286) + 2;
  return SizedBox(height: (hh < cap ? hh : cap) + padV * 2 + 10, child: frame(FitHadith(text, max: max, min: 12), padV: padV));
}

// ---------------------------------------------------------------- layout A: vocab beside the brand at the top
Widget layoutA(H h) => sheet(
      const EdgeInsets.fromLTRB(24, 22, 24, 18),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(width: 92, child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [crown(.75), const SizedBox(height: 2), brand(.95)])),
            Container(width: .8, margin: const EdgeInsets.symmetric(horizontal: 8), color: const Color(0x66BBA36C)),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Text('غريب الكلمات', style: TextStyle(fontFamily: amiri, color: goldDeep, fontSize: 10.5, fontWeight: FontWeight.w700, height: 1.3)),
                for (final v in h.vocab.take(3)) vocabLine(v, 9.6, maxLines: 1),
              ]),
            ),
          ]),
        ),
        const SizedBox(height: 8),
        hugHadith(h.text, max: 21, padV: 9),
        const SizedBox(height: 6),
        gradeStrip(h),
        const SizedBox(height: 8),
        sectionTitle('شرح مختصر', k: .9),
        const SizedBox(height: 3),
        Text(h.shortSharh(190), maxLines: 4, overflow: TextOverflow.ellipsis, textAlign: TextAlign.justify,
            style: const TextStyle(fontFamily: amiri, color: ink, fontSize: 10.8, height: 1.55)),
        const SizedBox(height: 6),
        sectionTitle('من فوائد الحديث', k: .9),
        const SizedBox(height: 4),
        Expanded(flex: 3, child: FitList(h.benefits, fs: 10.8)),
        footer(),
      ]),
    );

// ---------------------------------------------------------------- layout B: hadith first, then a tabbed-look card with three rows
Widget layoutB(H h) => sheet(
      const EdgeInsets.fromLTRB(24, 20, 24, 18),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [crown(.7), const SizedBox(width: 6), Text('محراب', style: const TextStyle(fontFamily: amiri, color: Color(0xFF406758), fontSize: 12.5, fontWeight: FontWeight.w600))]),
        const SizedBox(height: 4),
        hugHadith(h.text, max: 22, padV: 8),
        const SizedBox(height: 5),
        gradeStrip(h),
        const SizedBox(height: 8),
        // vocabulary as small inline chips
        Wrap(spacing: 5, runSpacing: 4, alignment: WrapAlignment.center, children: [
          for (final v in h.vocab.take(4))
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
              decoration: BoxDecoration(color: const Color(0xFFF1E7CC), borderRadius: BorderRadius.circular(6)),
              child: Text.rich(TextSpan(children: [
                TextSpan(text: v.$1, style: const TextStyle(fontWeight: FontWeight.w700, color: goldDeep)),
                TextSpan(text: ' ${v.$2.length > 34 ? '${v.$2.substring(0, 34)}…' : v.$2}'),
              ]), style: const TextStyle(fontFamily: amiri, color: ink, fontSize: 9.4, height: 1.35)),
            ),
        ]),
        const SizedBox(height: 7),
        panel(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          const Text('الشرح', style: TextStyle(fontFamily: amiri, color: goldDeep, fontSize: 10.5, fontWeight: FontWeight.w700)),
          Text(h.shortSharh(170), maxLines: 3, overflow: TextOverflow.ellipsis, style: const TextStyle(fontFamily: amiri, color: ink, fontSize: 10.5, height: 1.5)),
        ])),
        const SizedBox(height: 6),
        sectionTitle('من فوائد الحديث', k: .85),
        const SizedBox(height: 3),
        Expanded(flex: 4, child: FitList(h.benefits, fs: 10.5)),
        footer(),
      ]),
    );

// ---------------------------------------------------------------- layout C: two-column lower half (vocab | benefits), sharh as a quote line
Widget layoutC(H h) => sheet(
      const EdgeInsets.fromLTRB(24, 22, 24, 18),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: crown(.85)),
        const SizedBox(height: 1),
        brand(.95),
        const SizedBox(height: 4),
        hugHadith(h.text, max: 21, padV: 8),
        const SizedBox(height: 5),
        gradeStrip(h),
        const SizedBox(height: 7),
        Container(
          padding: const EdgeInsets.fromLTRB(10, 5, 10, 5),
          decoration: const BoxDecoration(border: BorderDirectional(start: BorderSide(color: gold, width: 2.5))),
          child: Text(h.shortSharh(160), maxLines: 3, overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontFamily: amiri, color: Color(0xFF3A5146), fontSize: 10.6, height: 1.5, fontStyle: FontStyle.italic)),
        ),
        const SizedBox(height: 7),
        Expanded(
          flex: 4,
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Expanded(
              flex: 9,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                sectionTitle('الفوائد', k: .8),
                const SizedBox(height: 3),
                Expanded(child: FitList(h.benefits, fs: 10.2)),
              ]),
            ),
            Container(width: .8, margin: const EdgeInsets.symmetric(horizontal: 7), color: const Color(0x66BBA36C)),
            Expanded(
              flex: 7,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                sectionTitle('الغريب', k: .8),
                const SizedBox(height: 3),
                for (final v in h.vocab.take(3)) Padding(padding: const EdgeInsets.only(bottom: 3), child: vocabLine(v, 9.8, maxLines: 3)),
              ]),
            ),
          ]),
        ),
        footer(),
      ]),
    );

Future<void> font(String fam, List<String> f) async {
  final l = FontLoader(fam);
  for (final x in f) {
    l.addFont(Future.value(ByteData.sublistView(File(x).readAsBytesSync())));
  }
  await l.load();
}

void main() {
  setUpAll(() async {
    await font('Amiri', ['assets/fonts/Amiri-Regular.ttf', 'assets/fonts/Amiri-Bold.ttf']);
  });
  final samples = (jsonDecode(File('test/hadith_poster/samples.json').readAsStringSync()) as List).map((e) => H(e)).toList();
  final layouts = {'A': layoutA, 'B': layoutB, 'C': layoutC};
  for (final l in layouts.entries) {
    testWidgets('layout ${l.key}', (t) async {
      t.view.physicalSize = const Size(3 * 360 * 2 + 40, 640 * 2);
      t.view.devicePixelRatio = 2;
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Material(
          color: const Color(0xFF2A241E),
          child: Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
            for (final h in samples) SizedBox(width: 360, height: 640, child: MediaQuery(data: const MediaQueryData(textScaler: TextScaler.noScaling), child: l.value(h))),
          ]),
        ),
      ));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/layout_${l.key}.png'));
    });
  }
}

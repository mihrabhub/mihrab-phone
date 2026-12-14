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
        return ClipRect(child: OverflowBox(alignment: Alignment.topCenter, minHeight: 0, maxHeight: double.infinity, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          ...rows,
          if (n < items.length)
            Text('و${ar(items.length - n)} ${items.length - n < 11 ? 'فوائد أخرى' : 'فائدة أخرى'} في موسوعة الأحاديث',
                textAlign: TextAlign.center, style: const TextStyle(fontFamily: amiri, color: muted, fontSize: 9.5)),
        ])));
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

Future<void> font(String fam, List<String> f) async {
  final l = FontLoader(fam);
  for (final x in f) {
    l.addFont(Future.value(ByteData.sublistView(File(x).readAsBytesSync())));
  }
  await l.load();
}


// ================================================================ adaptive layout C
class Show {
  const Show(this.name, {this.sharh = true, this.vocab = true, this.ben = true});
  final String name;
  final bool sharh, vocab, ben;
  bool get lower => vocab || ben;
}

const sharhInk = Color(0xFF3A5146);
const rtl = TextDirection.rtl;

double textH(InlineSpan s, double w, {int? maxLines}) =>
    (TextPainter(text: s, textDirection: rtl, maxLines: maxLines)..layout(maxWidth: w)).height;

String clean(String t) => t.replaceAll(RegExp(r'\s+'), ' ').trim();

TextStyle sharhSt(double fs) => TextStyle(fontFamily: amiri, color: sharhInk, fontSize: fs, height: 1.55, fontStyle: FontStyle.italic);

InlineSpan sharhSpan(H h, double fs, {bool measure = false}) => TextSpan(children: [
      // Small inline label: names the section without costing a line.
      TextSpan(text: 'الشرح  ', style: TextStyle(fontFamily: amiri, color: goldDeep, fontSize: fs * .86, fontWeight: FontWeight.w700, height: 1.55)),
      ...honorificSpans(clean(h.explanation), sharhSt(fs), color: sharhInk, measure: measure),
    ]);

Widget sharhBox(H h, double fs, int? lines) => Container(
      padding: const EdgeInsets.fromLTRB(10, 4, 10, 4),
      decoration: const BoxDecoration(border: BorderDirectional(start: BorderSide(color: gold, width: 2.5))),
      child: Text.rich(sharhSpan(h, fs), maxLines: lines, overflow: lines == null ? null : TextOverflow.ellipsis, textAlign: TextAlign.justify),
    );

double sharhBoxH(H h, double fs, double w, {int? lines}) => textH(sharhSpan(h, fs, measure: true), w - 22.5, maxLines: lines) + 8;

const benFs = 10.2, vocFs = 9.8, titleH = 17.0;

double benItemH(String b, double w) => textH(TextSpan(text: b, style: TextStyle(fontFamily: amiri, fontSize: benFs, height: 1.55)), w - benFs * 1.45 - 6) + 4;
double benFull(H h, double w) => h.benefits.fold(6.0, (a, b) => a + benItemH(b, w));
double benMin(H h, double w) => h.benefits.take(2).fold(6.0 + (h.benefits.length > 2 ? 14 : 0), (a, b) => a + benItemH(b, w));
List<(String, String)> vocabOf(H h) => h.vocab.take(4).toList();
double vocH(H h, double w) => vocabOf(h).fold(0.0, (a, v) => a + 3 + textH(TextSpan(text: '${v.$1}: ${v.$2}', style: TextStyle(fontFamily: amiri, fontSize: vocFs, height: 1.45)), w, maxLines: 3));

/// Lower block: (full height, minimum height worth keeping).
(double, double) lowerNeed(H h, Show m, double w, bool stacked) {
  if (m.ben && m.vocab) {
    if (stacked) return (2 * titleH + 6 + benFull(h, w) + vocH(h, w), 2 * titleH + 6 + benMin(h, w) + vocH(h, w));
    final bw = (w - 14.8) * 9 / 16, vw = (w - 14.8) * 7 / 16;
    final v = vocH(h, vw);
    return (titleH + (benFull(h, bw) > v ? benFull(h, bw) : v), titleH + (benMin(h, bw) > v ? benMin(h, bw) : v));
  }
  if (m.ben) return (titleH + benFull(h, w), titleH + benMin(h, w));
  if (m.vocab) return (titleH + vocH(h, w), titleH + vocH(h, w));
  return (0, 0);
}

Widget lowerBlock(H h, Show m, {required bool stacked}) {
  Widget ben() => LayoutBuilder(builder: (context, c) {
        if (h.benefits.isEmpty || c.maxHeight < titleH + benItemH(h.benefits.first, c.maxWidth) + 20) {
          return const SizedBox.shrink();
        }
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          sectionTitle('الفوائد', k: .8),
          const SizedBox(height: 3),
          Expanded(child: FitList(h.benefits, fs: benFs)),
        ]);
      });
  Widget voc({bool center = false}) => LayoutBuilder(builder: (context, c) {
        Widget line((String, String) v) => Text.rich(
              TextSpan(children: [
                TextSpan(text: v.$1, style: const TextStyle(color: goldDeep, fontWeight: FontWeight.w700)),
                TextSpan(text: ': ${v.$2}', style: const TextStyle(color: ink)),
              ]),
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: center ? TextAlign.center : TextAlign.start,
              style: const TextStyle(fontFamily: amiri, fontSize: vocFs, height: 1.45),
            );
        // Keep only the words that fit whole.
        var used = titleH;
        final kept = <Widget>[];
        for (final v in vocabOf(h)) {
          final hh = 3 + textH(TextSpan(text: '${v.$1}: ${v.$2}', style: const TextStyle(fontFamily: amiri, fontSize: vocFs, height: 1.45)), c.maxWidth, maxLines: 3);
          if (used + hh > c.maxHeight) break;
          used += hh;
          kept.add(Padding(padding: const EdgeInsets.only(bottom: 3), child: line(v)));
        }
        if (kept.isEmpty) return const SizedBox.shrink();
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          sectionTitle(center ? 'غريب الكلمات' : 'الغريب', k: .8),
          const SizedBox(height: 3),
          ...kept,
        ]);
      });
  if (m.ben && m.vocab) {
    if (stacked) return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [Expanded(flex: 3, child: ben()), const SizedBox(height: 6), Flexible(flex: 2, child: voc())]);
    return Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Expanded(flex: 9, child: ben()),
      Container(width: .8, margin: const EdgeInsets.symmetric(horizontal: 7), color: const Color(0x66BBA36C)),
      Expanded(flex: 7, child: voc()),
    ]);
  }
  if (m.ben) return ben();
  return voc(center: true);
}

/// Body: [hadith frame] + grade + sharh + lower, sized so the sharh shows whole when possible.
/// The hadith shrinks from [maxS] toward [minS] only as far as needed to show the sharh.
Widget body(H h, Show m, {double? maxS, double? minS, bool stacked = false}) => LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth, b = c.maxHeight;
      final sfs = m.lower ? 10.8 : 12.2;
      final withHadith = maxS != null;
      const padV = 8.0, gradeH = 22.0;
      double frameH(double s) => hadithHeight(h.text, s, w - 26) + 2 + padV * 2 + 10;
      final fixed = (withHadith ? 5 + gradeH : 0) + (m.sharh ? 7 : 0) + (m.lower ? 7 : 0);
      final (lowFull, lowMin) = m.lower ? lowerNeed(h, m, w, stacked) : (0.0, 0.0);
      final shFull = m.sharh ? sharhBoxH(h, sfs, w) : 0.0;
      var s = maxS ?? 0;
      if (withHadith) {
        // Spare room: let the hadith grow (up to +25%) while everything still shows whole.
        var grown = false;
        for (s = maxS * 1.25; s > maxS; s -= .5) {
          if (b - fixed - frameH(s) >= shFull + lowFull) {
            grown = true;
            break;
          }
        }
        if (!grown) {
          for (s = maxS; s > minS!; s -= .5) {
            if (b - fixed - frameH(s) >= shFull + lowMin) break;
          }
        }
        if (s < minS!) s = minS;
      }
      final hh = withHadith ? frameH(s) : 0.0;
      int? lines;
      if (m.sharh) {
        final room = b - fixed - hh - lowMin;
        if (room < shFull) {
          final lh = sfs * 1.55;
          lines = ((room - 8) / lh).floor();
          if (lines < 2) lines = 2;
        }
      }
      final shH = m.sharh ? sharhBoxH(h, sfs, w, lines: lines) : 0.0;
      final fillsAll = b - fixed - hh - shH <= lowFull + 2;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (withHadith) ...[
            SizedBox(height: hh, child: frame(FitHadith(h.text, max: s, min: minS!), padV: padV)),
            const SizedBox(height: 5),
            SizedBox(height: gradeH, child: gradeStrip(h)),
          ],
          if (m.sharh) ...[const SizedBox(height: 7), sharhBox(h, sfs, lines)],
          if (m.lower) ...[
            const SizedBox(height: 7),
            if (fillsAll) Expanded(child: lowerBlock(h, m, stacked: stacked)) else SizedBox(height: lowFull, child: lowerBlock(h, m, stacked: stacked)),
          ],
        ],
      );
    });

enum Ratio { r916, r45, r11, r169 }

Size sizeOf(Ratio r) => switch (r) {
      Ratio.r916 => const Size(360, 640),
      Ratio.r45 => const Size(360, 450),
      Ratio.r11 => const Size(360, 360),
      Ratio.r169 => const Size(640, 360),
    };

Widget poster(H h, Show m, Ratio r) {
  if (r == Ratio.r169) {
    return sheet(
      const EdgeInsets.fromLTRB(24, 18, 24, 14),
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 290,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: crown(.7)),
                brand(.8),
                const SizedBox(height: 3),
                Expanded(child: frame(FitHadith(h.text, max: 25, min: 11), padV: 8)),
                const SizedBox(height: 4),
                gradeStrip(h),
              ]),
            ),
            Container(width: .8, margin: const EdgeInsets.symmetric(horizontal: 10), color: const Color(0x66BBA36C)),
            Expanded(child: body(h, m, stacked: true)),
          ]),
        ),
        const SizedBox(height: 4),
        footer(),
      ]),
    );
  }
  final (k, maxS, minS, pad) = switch (r) {
    Ratio.r916 => (1.0, 21.0, 15.0, const EdgeInsets.fromLTRB(24, 22, 24, 16)),
    Ratio.r45 => (.8, 18.0, 13.5, const EdgeInsets.fromLTRB(22, 18, 22, 14)),
    _ => (.72, 16.0, 12.5, const EdgeInsets.fromLTRB(22, 16, 22, 13)),
  };
  return sheet(
    pad,
    Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Center(child: crown(.85 * k)),
      brand(.95 * k),
      SizedBox(height: 4 * k),
      Expanded(child: body(h, m, maxS: maxS, minS: minS)),
      const SizedBox(height: 4),
      footer(),
    ]),
  );
}

const modes = [
  Show('الكل'),
  Show('بلا فوائد', ben: false),
  Show('بلا غريب', vocab: false),
  Show('شرح فقط', ben: false, vocab: false),
];

void main() {
  setUpAll(() async {
    await font('Amiri', ['assets/fonts/Amiri-Regular.ttf', 'assets/fonts/Amiri-Bold.ttf']);
  });
  final samples = (jsonDecode(File('test/hadith_poster/samples.json').readAsStringSync()) as List).map((e) => H(e)).toList();
  for (final r in Ratio.values) {
    testWidgets('adaptive ${r.name}', (t) async {
      final s = sizeOf(r);
      const gap = 14.0, label = 22.0;
      final w = samples.length * (s.width + gap) + gap, hgt = modes.length * (s.height + label + gap) + gap;
      t.view.physicalSize = Size(w * 1.5, hgt * 1.5);
      t.view.devicePixelRatio = 1.5;
      await t.pumpWidget(MaterialApp(
        debugShowCheckedModeBanner: false,
        home: Material(
          color: const Color(0xFF2A241E),
          child: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.noScaling),
            child: Column(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
              for (final m in modes) ...[
                SizedBox(height: label, child: Text(m.name, textDirection: rtl, style: const TextStyle(fontFamily: amiri, color: Color(0xFFE8D9B0), fontSize: 15))),
                Row(mainAxisAlignment: MainAxisAlignment.spaceEvenly, children: [
                  for (final h in samples) SizedBox(width: s.width, height: s.height, child: poster(h, m, r)),
                ]),
              ],
            ]),
          ),
        ),
      ));
      for (var i = 0; i < 5; i++) {
        await t.pump(const Duration(milliseconds: 50));
      }
      await t.runAsync(() => Future.delayed(const Duration(milliseconds: 300)));
      await t.pump();
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/adaptive_${r.name}.png'));
    });
  }
}

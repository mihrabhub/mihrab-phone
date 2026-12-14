// The wird's rewards, shown once after the portion that completes them: a memorized unit (juz / hizb), a full
// reading khatma, and the whole Quran memorized (a crown, after the hadith's meaning, drawn without any figure).
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../i18n.dart';
import '../theme.dart';

const _gold = Color(0xFFFAC775);
const _green = Color(0xFF5DCAA5);

/// Shows the reward [AppState.lastReward] names, if any, and clears it.
Future<void> showWirdReward(BuildContext context, AppState state) async {
  final r = state.lastReward;
  state.lastReward = null;
  if (r == null) return;
  final parts = r.split(':');
  final Widget page = switch (parts.first) {
    'hifzUnit' => _UnitReward(state: state, unit: parts[1], number: int.tryParse(parts[2]) ?? 1),
    'khatma' => _KhatmaReward(state: state, count: int.tryParse(parts[1]) ?? 1, days: int.tryParse(parts[2]) ?? 0),
    _ => _HifzDoneReward(state: state),
  };
  await Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 420),
    pageBuilder: (_, __, ___) => page,
    transitionsBuilder: (_, a, __, child) => FadeTransition(opacity: a, child: child),
  ));
}

/// A rising, fading entrance for the texts, after [delay] of [total].
class _In extends StatelessWidget {
  const _In({required this.t, required this.from, required this.child});
  final double t, from;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final v = Curves.easeOut.transform(((t - from) / .25).clamp(0.0, 1.0));
    return Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 10 * (1 - v)), child: child));
  }
}

abstract class _Animated extends StatefulWidget {
  const _Animated();
  Duration get length;
  Widget frame(BuildContext context, double t, double loop);
  @override
  State<_Animated> createState() => _AnimatedState();
}

class _AnimatedState extends State<_Animated> with TickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: widget.length)..forward();
  // The background keeps moving after the entrance: one 6-second loop.
  late final AnimationController _loop = AnimationController(vsync: this, duration: const Duration(seconds: 6))..repeat();
  @override
  void dispose() {
    _c.dispose();
    _loop.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: MihrabPalette.of(context).bgPrimary,
        body: SafeArea(
          child: Stack(children: [
            Positioned.fill(
              child: AnimatedBuilder(animation: Listenable.merge([_c, _loop]), builder: (context, _) => widget.frame(context, _c.value, _loop.value)),
            ),
            PositionedDirectional(
              top: 4,
              start: 4,
              child: IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: Icon(Icons.close_rounded, color: MihrabPalette.of(context).textSecondary),
              ),
            ),
          ]),
        ),
      );
}

Widget _buttons(BuildContext context, String primary, {VoidCallback? onPrimary, String? second, VoidCallback? onSecond}) {
  final p = MihrabPalette.of(context);
  return Padding(
    padding: const EdgeInsets.fromLTRB(28, 0, 28, 20),
    child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      SizedBox(
        height: 52,
        child: FilledButton(
          onPressed: onPrimary ?? () => Navigator.of(context).pop(),
          style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(26))),
          child: Text(primary, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      ),
      if (second != null) ...[
        const SizedBox(height: 8),
        SizedBox(
          height: 48,
          child: OutlinedButton(
            onPressed: onSecond,
            style: OutlinedButton.styleFrom(foregroundColor: p.textPrimary, side: BorderSide(color: p.borderStrong), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24))),
            child: Text(second, style: const TextStyle(fontSize: 14.5)),
          ),
        ),
      ],
    ]),
  );
}

// ---- A memorized unit ---------------------------------------------------------------------------------------------

class _UnitReward extends _Animated {
  const _UnitReward({required this.state, required this.unit, required this.number});
  final AppState state;
  final String unit;
  final int number;
  @override
  Duration get length => const Duration(milliseconds: 2200);

  @override
  Widget frame(BuildContext context, double t, double loop) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final juz = unit == 'juz';
    final total = juz ? 30 : 60;
    final mem = ((state.config['wirdPlan'] as Map?)?['memorizedUnits'] as List?)?.length ?? 0;
    final pop = Curves.elasticOut.transform((t / .45).clamp(0.0, 1.0));
    Widget ring(double from) {
      final v = ((t - from) / .5).clamp(0.0, 1.0);
      return Transform.scale(
        scale: .7 + 1.9 * v,
        child: Container(decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: _green.withValues(alpha: (1 - v) * .8), width: 2))),
      );
    }

    final name = juz ? i18n.tr('الجزء', 'juz') : i18n.tr('الحزب', 'hizb');
    return Column(children: [
      Expanded(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            SizedBox(
              width: 110,
              height: 110,
              child: Stack(fit: StackFit.expand, children: [
                ring(.12),
                ring(.3),
                Transform.scale(
                  scale: pop,
                  child: Container(
                    alignment: Alignment.center,
                    decoration: const BoxDecoration(shape: BoxShape.circle, color: _green),
                    child: Text('$number', style: TextStyle(fontSize: 42, fontWeight: FontWeight.w700, color: p.onAccent)),
                  ),
                ),
              ]),
            ),
            const SizedBox(height: 26),
            _In(t: t, from: .25, child: Text(i18n.tf('أتممت حفظ {name} {number}', 'You memorized {name} {number}', {'name': name, 'number': number}), style: TextStyle(fontFamily: kFontDisplay, fontSize: 28, color: p.textPrimary))),
            const SizedBox(height: 6),
            _In(t: t, from: .35, child: Text(i18n.tr('بارك الله لك فيما حفظت', 'May Allah bless what you memorized'), style: TextStyle(fontSize: 15, color: p.textSecondary))),
            const SizedBox(height: 18),
            _In(
              t: t,
              from: .45,
              child: Text((juz ? i18n.tf('{mem} من {total} جزءًا محفوظة', '{mem} of {total} juz memorized', {'mem': mem, 'total': total}) : i18n.tf('{mem} من {total} حزبًا محفوظة', '{mem} of {total} hizb memorized', {'mem': mem, 'total': total})), style: TextStyle(fontSize: 13, color: p.textSecondary)),
            ),
          ]),
        ),
      ),
      _In(t: t, from: .55, child: _buttons(context, i18n.tr('متابعة', 'Continue'))),
    ]);
  }
}

// ---- A reading khatma ---------------------------------------------------------------------------------------------

class _KhatmaReward extends _Animated {
  const _KhatmaReward({required this.state, required this.count, required this.days});
  final AppState state;
  final int count, days;
  @override
  Duration get length => const Duration(milliseconds: 6000);

  @override
  Widget frame(BuildContext context, double t, double loop) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final pop = Curves.easeOutBack.transform((t / .12).clamp(0.0, 1.0));
    final glow = .5 + .5 * math.sin(loop * math.pi * 2 * 2);
    final ordinal = const ['الأولى', 'الثانية', 'الثالثة', 'الرابعة', 'الخامسة', 'السادسة', 'السابعة', 'الثامنة', 'التاسعة', 'العاشرة'];
    final which = count <= 10 ? 'الختمة ${ordinal[count - 1]}' : 'الختمة $count';
    return Column(children: [
      Expanded(
        child: Center(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Transform.scale(
              scale: pop,
              child: Container(
                width: 104,
                height: 104,
                decoration: BoxDecoration(shape: BoxShape.circle, color: p.bgSurface, boxShadow: [
                  BoxShadow(color: _gold.withValues(alpha: .25 + .35 * glow), blurRadius: 20 + 16 * glow),
                ]),
                child: const Icon(Icons.menu_book_rounded, size: 50, color: _gold),
              ),
            ),
            const SizedBox(height: 26),
            _In(t: t, from: .06, child: Text(i18n.tr('ختمت القرآن', 'You completed the Quran'), style: TextStyle(fontFamily: kFontDisplay, fontSize: 34, color: _gold))),
            const SizedBox(height: 6),
            _In(
              t: t,
              from: .1,
              child: Text(
                i18n.tr(days > 0 ? '$which · في $days ${days == 1 ? 'يوم' : days == 2 ? 'يومين' : days <= 10 ? 'أيام' : 'يومًا'}' : which,
                    days > 0 ? 'Khatma $count · in $days days' : 'Khatma $count'),
                style: TextStyle(fontSize: 14, color: p.textSecondary),
              ),
            ),
            const SizedBox(height: 18),
            _In(t: t, from: .14, child: Text(i18n.tr('الحمد لله الذي بنعمته تتم الصالحات', 'Praise be to Allah, by whose grace good deeds are completed'), textAlign: TextAlign.center, style: TextStyle(fontSize: 15, color: p.textPrimary))),
          ]),
        ),
      ),
      _In(
        t: t,
        from: .18,
        child: _buttons(context, i18n.tr('ابدأ ختمة جديدة', 'Start a new khatma'),
            second: i18n.tr('في فضل قراءة القرآن', 'On reciting the Quran'), onSecond: () => showVirtues(context, _readingVirtues, i18n.tr('في فضل قراءة القرآن', 'On reciting the Quran'))),
      ),
    ]);
  }
}

// ---- The whole Quran memorized ------------------------------------------------------------------------------------

class _HifzDoneReward extends _Animated {
  const _HifzDoneReward({required this.state});
  final AppState state;
  @override
  Duration get length => const Duration(milliseconds: 9000);

  @override
  Widget frame(BuildContext context, double t, double loop) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final draw = Curves.easeInOutCubic.transform((t / .2).clamp(0.0, 1.0));
    final sweep = ((t - .2) / .1).clamp(0.0, 1.0);
    return Stack(children: [
      Positioned.fill(child: CustomPaint(painter: _Motes(t, loop))),
      Column(children: [
        Expanded(
          child: Center(
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              SizedBox(
                width: 260,
                height: 200,
                child: Stack(alignment: Alignment.center, children: [
                  Positioned.fill(child: CustomPaint(painter: _Halo(draw, loop))),
                  SizedBox(width: 190, height: 150, child: CustomPaint(painter: _Crown(draw, sweep, .5 + .5 * math.sin(loop * math.pi * 2 * 3)))),
                ]),
              ),
              const SizedBox(height: 22),
              _In(t: t, from: .22, child: Text(i18n.tr('أتممت حفظ القرآن', 'You memorized the Quran'), style: TextStyle(fontFamily: kFontDisplay, fontSize: 36, color: _gold))),
              const SizedBox(height: 8),
              _In(
                t: t,
                from: .27,
                child: Text(i18n.tr('ثلاثون جزءًا في صدرك\nالحمد لله الذي بنعمته تتم الصالحات', 'Thirty juz in your heart\nPraise be to Allah, by whose grace good deeds are completed'),
                    textAlign: TextAlign.center, style: TextStyle(fontSize: 15, height: 1.8, color: p.textSecondary)),
              ),
            ]),
          ),
        ),
        _In(
          t: t,
          from: .32,
          child: _buttons(
            context,
            i18n.tr('في فضل حفظ القرآن', 'On memorizing the Quran'),
            onPrimary: () => showVirtues(context, _hifzVirtues, i18n.tr('في فضل حفظ القرآن', 'On memorizing the Quran')),
            second: i18n.tr('ابدأ خطة التعاهد', 'Start the keeping plan'),
            onSecond: () => Navigator.of(context).pop(),
          ),
        ),
      ]),
    ]);
  }
}

/// A crown: a band with five rounded points, a pearl on each, a jewel row on the band. Drawn in as [draw]
/// goes 0→1, a light crossing it with [sweep], a soft pulse [pulse].
class _Crown extends CustomPainter {
  _Crown(this.draw, this.sweep, this.pulse);
  final double draw, sweep, pulse;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width, h = size.height;
    Offset o(double x, double y) => Offset(w * x, h * y);
    final body = Path()
      ..moveTo(w * .1, h * .78)
      ..lineTo(w * .06, h * .3)
      ..quadraticBezierTo(w * .2, h * .52, w * .28, h * .5)
      ..lineTo(w * .3, h * .16)
      ..quadraticBezierTo(w * .42, h * .44, w * .5, h * .42)
      ..lineTo(w * .5, h * .04)
      ..lineTo(w * .5, h * .42)
      ..quadraticBezierTo(w * .58, h * .44, w * .7, h * .16)
      ..lineTo(w * .72, h * .5)
      ..quadraticBezierTo(w * .8, h * .52, w * .94, h * .3)
      ..lineTo(w * .9, h * .78)
      ..close();
    final band = RRect.fromRectAndRadius(Rect.fromLTRB(w * .08, h * .76, w * .92, h * .94), Radius.circular(h * .05));
    canvas.save();
    canvas.translate(w / 2, h);
    canvas.scale(.6 + .4 * draw);
    canvas.translate(-w / 2, -h);
    final a = draw;
    canvas.drawPath(body, Paint()..color = _gold.withValues(alpha: .18 * pulse * a)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 14));
    final fill = Paint()
      ..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFFFFE7A8), _gold, Color(0xFFD99A3A)])
          .createShader(Offset.zero & size);
    canvas.saveLayer(Offset.zero & size, Paint()..color = Colors.white.withValues(alpha: a));
    canvas.drawPath(body, fill);
    canvas.drawRRect(band, fill);
    canvas.drawRRect(band, Paint()..color = const Color(0x33000000));
    for (final x in [.06, .3, .5, .7, .94]) {
      final c = x == .5 ? o(.5, .05) : o(x, x == .06 || x == .94 ? .3 : .16);
      canvas.drawCircle(c, h * (x == .5 ? .06 : .045), Paint()..color = const Color(0xFFFFF3D6));
    }
    for (final x in [.28, .5, .72]) {
      canvas.drawCircle(o(x, .85), h * .035, Paint()..color = x == .5 ? _green : const Color(0xFF0F6E56));
    }
    if (sweep > 0 && sweep < 1) {
      final sx = w * (1.3 - 1.6 * sweep);
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..blendMode = BlendMode.srcATop
          ..shader = LinearGradient(colors: [Colors.white.withValues(alpha: 0), Colors.white.withValues(alpha: .6), Colors.white.withValues(alpha: 0)])
              .createShader(Rect.fromLTWH(sx - w * .2, 0, w * .4, h)),
      );
    }
    canvas.restore();
    canvas.restore();
  }

  @override
  bool shouldRepaint(_Crown old) => old.draw != draw || old.sweep != sweep || old.pulse != pulse;
}

/// Soft golden motes rising from the bottom after the crown appears (round lights, nothing else).
class _Motes extends CustomPainter {
  _Motes(this.t, this.loop);
  final double t, loop;
  @override
  void paint(Canvas canvas, Size size) {
    if (t < .2) return;
    final rng = math.Random(7);
    for (var i = 0; i < 22; i++) {
      final x = rng.nextDouble() * size.width;
      final r = 1.5 + rng.nextDouble() * 3;
      // Whole cycles per loop, so the motes go on without a jump when the loop restarts.
      final cycles = 1 + rng.nextInt(2);
      final phase = (loop * cycles + rng.nextDouble()) % 1;
      final y = size.height * (1.05 - phase * 1.1);
      final alpha = math.sin(phase * math.pi) * .7 * ((t - .2) / .1).clamp(0.0, 1.0);
      canvas.drawCircle(Offset(x, y), r, Paint()..color = _gold.withValues(alpha: alpha)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1.5));
    }
  }

  @override
  bool shouldRepaint(_Motes old) => old.t != t || old.loop != loop;
}

/// Behind the crown: a warm glow that breathes, and soft rings widening out of it, over and over.
class _Halo extends CustomPainter {
  _Halo(this.shown, this.loop);
  final double shown, loop;
  @override
  void paint(Canvas canvas, Size size) {
    if (shown <= 0) return;
    final c = size.center(Offset(0, size.height * .08));
    final breathe = .5 + .5 * math.sin(loop * math.pi * 2 * 2);
    canvas.drawCircle(
      c,
      size.shortestSide * (.42 + .06 * breathe),
      Paint()
        ..shader = RadialGradient(colors: [_gold.withValues(alpha: (.28 + .2 * breathe) * shown), _gold.withValues(alpha: 0)])
            .createShader(Rect.fromCircle(center: c, radius: size.shortestSide * .5)),
    );
    for (var i = 0; i < 3; i++) {
      final v = (loop * 2 + i / 3) % 1;
      canvas.drawCircle(
        c,
        size.shortestSide * (.22 + .4 * v),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.6
          ..color = _gold.withValues(alpha: (1 - v) * .45 * shown),
      );
    }
  }

  @override
  bool shouldRepaint(_Halo old) => old.loop != loop || old.shown != shown;
}

// ---- Virtues: hadiths chosen and checked by the user, stored in the app (no download, no search) ---------------

class _Virtue {
  const _Virtue(this.text, this.source, this.grade);
  final String text, source, grade;
}

/// On reciting the Quran (for a completed reading).
const _readingVirtues = [
  _Virtue('مَنْ قَرَأَ حَرْفًا مِنْ كِتَابِ اللَّهِ فَلَهُ بِهِ حَسَنَةٌ، وَالحَسَنَةُ بِعَشْرِ أَمْثَالِهَا، لَا أَقُولُ: الم حَرْفٌ، وَلَكِنْ أَلِفٌ حَرْفٌ، وَلَامٌ حَرْفٌ، وَمِيمٌ حَرْفٌ.',
      'صحيح الترمذي', 'صحيح'),
  _Virtue('مَثَلُ الَّذِي يَقْرَأُ القُرْآنَ وَهُوَ حَافِظٌ لَهُ، مَعَ السَّفَرَةِ الكِرَامِ البَرَرَةِ، وَمَثَلُ الَّذِي يَقْرَأُ وَهُوَ يَتَعَاهَدُهُ، وَهُوَ عَلَيْهِ شَدِيدٌ؛ فَلَهُ أَجْرَانِ.',
      'صحيح البخاري', 'صحيح'),
  _Virtue('مَثَلُ الَّذِي يَقْرَأُ القُرْآنَ كَالأُتْرُجَّةِ: طَعْمُهَا طَيِّبٌ، وَرِيحُهَا طَيِّبٌ، وَالَّذِي لَا يَقْرَأُ القُرْآنَ كَالتَّمْرَةِ: طَعْمُهَا طَيِّبٌ، وَلَا رِيحَ لَهَا، وَمَثَلُ الفَاجِرِ الَّذِي يَقْرَأُ القُرْآنَ كَمَثَلِ الرَّيْحَانَةِ: رِيحُهَا طَيِّبٌ، وَطَعْمُهَا مُرٌّ، وَمَثَلُ الفَاجِرِ الَّذِي لَا يَقْرَأُ القُرْآنَ كَمَثَلِ الحَنْظَلَةِ: طَعْمُهَا مُرٌّ، وَلَا رِيحَ لَهَا.',
      'صحيح البخاري', 'صحيح'),
  _Virtue('يُقَالُ لِصَاحِبِ القُرْآنِ: اقْرَأْ وَارْتَقِ، وَرَتِّلْ كَمَا كُنْتَ تُرَتِّلُ فِي الدُّنْيَا، فَإِنَّ مَنْزِلَكَ عِنْدَ آخِرِ آيَةٍ تَقْرَؤُهَا.',
      'صحيح أبي داود', 'حسن صحيح'),
];

/// On memorizing the Quran.
const _hifzVirtues = [
  _Virtue('خَيْرُكُمْ مَنْ تَعَلَّمَ القُرْآنَ وَعَلَّمَهُ.', 'صحيح البخاري', 'صحيح'),
  _Virtue('يَجِيءُ القُرْآنُ يَوْمَ القِيَامَةِ فَيَقُولُ: يَا رَبِّ حَلِّهِ، فَيُلْبَسُ تَاجَ الكَرَامَةِ، ثُمَّ يَقُولُ: يَا رَبِّ زِدْهُ، فَيُلْبَسُ حُلَّةَ الكَرَامَةِ، ثُمَّ يَقُولُ: يَا رَبِّ ارْضَ عَنْهُ، فَيَرْضَى عَنْهُ، فَيَقُولُ: اقْرَأْ وَارْقَ، وَيُزَادُ بِكُلِّ آيَةٍ حَسَنَةً.',
      'صحيح الجامع', 'حسن'),
  _Virtue('مَنْ قَرَأَ القُرْآنَ وَتَعَلَّمَ وَعَمِلَ بِهِ أُلْبِسَ وَالِدَاهُ يَوْمَ القِيَامَةِ تَاجًا مِنْ نُورٍ ضَوْؤُهُ مِثْلُ الشَّمْسِ، وَيُكْسَى وَالِدَاهُ حُلَّتَيْنِ لَا يَقُومُ لَهُمَا الدُّنْيَا، فَيَقُولَانِ: بِمَ كُسِينَا هَذَا؟ فَيُقَالُ: بِأَخْذِ وَلَدِكُمَا القُرْآنَ.',
      'الترغيب والترهيب', 'إسناده صحيح أو حسن أو ما قاربهما'),
  _Virtue('يَؤُمُّ القَوْمَ أَقْرَؤُهُمْ لِكِتَابِ اللَّهِ، فَإِنْ كَانُوا فِي القِرَاءَةِ سَوَاءً، فَأَعْلَمُهُمْ بِالسُّنَّةِ، فَإِنْ كَانُوا فِي السُّنَّةِ سَوَاءً، فَأَقْدَمُهُمْ هِجْرَةً، فَإِنْ كَانُوا فِي الهِجْرَةِ سَوَاءً، فَأَقْدَمُهُمْ سِلْمًا، وَلَا يَؤُمَّنَّ الرَّجُلُ الرَّجُلَ فِي سُلْطَانِهِ، وَلَا يَقْعُدْ فِي بَيْتِهِ عَلَى تَكْرِمَتِهِ إِلَّا بِإِذْنِهِ.',
      'صحيح مسلم', 'صحيح'),
  _Virtue('بِئْسَ مَا لِأَحَدِهِمْ أَنْ يَقُولَ: نَسِيتُ آيَةَ كَيْتَ وَكَيْتَ، بَلْ نُسِّيَ، وَاسْتَذْكِرُوا القُرْآنَ؛ فَإِنَّهُ أَشَدُّ تَفَصِّيًا مِنْ صُدُورِ الرِّجَالِ مِنَ النَّعَمِ.',
      'صحيح البخاري', 'صحيح'),
];

Future<void> showVirtues(BuildContext context, List<_Virtue> list, String title) {
  final p = MihrabPalette.of(context);
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: p.bgSurfaceElevated,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: .8,
      maxChildSize: .95,
      builder: (_, ctrl) => ListView(controller: ctrl, padding: const EdgeInsets.fromLTRB(20, 18, 20, 28), children: [
        Text(title, style: TextStyle(fontFamily: kFontDisplay, fontSize: 24, color: p.textPrimary)),
        const SizedBox(height: 12),
        for (final h in list)
          Container(
            margin: const EdgeInsets.only(bottom: 12),
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(color: p.bgSurface, borderRadius: BorderRadius.circular(16)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('«${h.text}»', style: TextStyle(color: p.textPrimary, fontSize: 17, height: 2)),
              const SizedBox(height: 8),
              Text('${h.source} · ${h.grade}', style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
            ]),
          ),
      ]),
    ),
  );
}

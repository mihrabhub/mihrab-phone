// The calculator's first-visit welcome and its guided tour (approved preview). The tour dims the screen, lights one
// part, and a drawn hand moves to the buttons and sections that need showing, presses them, and the real thing
// happens (a section opens, the money log opens with example data, a sheet comes up). A touch anywhere continues;
// the step with a field waits for the user to type. Fields are never pressed by the hand: they are only lit.
// The money log in the tour holds example data in memory: the real log is never shown, touched or unlocked.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/svg_canvas.dart';

/// Parts the tour points at; the calculator and the money log attach them.
class ZakatTourKeys {
  static final country = GlobalKey(debugLabel: 'tour.country');
  static final logCard = GlobalKey(debugLabel: 'tour.logCard');
  static final cashSection = GlobalKey(debugLabel: 'tour.cash');
  static final bankField = GlobalKey(debugLabel: 'tour.bank');
  static final resultBar = GlobalKey(debugLabel: 'tour.result');
  static final why = GlobalKey(debugLabel: 'tour.why');
  static final whySheet = GlobalKey(debugLabel: 'tour.whySheet');
  static final logHawl = GlobalKey(debugLabel: 'tour.logHawl');
  static final logChart = GlobalKey(debugLabel: 'tour.logChart');
  static final logLegend = GlobalKey(debugLabel: 'tour.logLegend');
  static final bankInput = GlobalKey(debugLabel: 'tour.bankInput');
  static final logButtons = GlobalKey(debugLabel: 'tour.logButtons');
  static final logList = GlobalKey(debugLabel: 'tour.logList');
  static final logBack = GlobalKey(debugLabel: 'tour.logBack');
}

class TourStep {
  const TourStep({
    this.target,
    required this.title,
    required this.text,
    this.doLine,
    this.press,
    this.hover,
    this.before,
    this.after,
    this.waitInput = false,
    this.intro = false,
    this.grow = false,
    this.via,
    this.extra,
    this.soft = false,
    this.calm = false,
  });

  /// Text to read: no glowing frame, only a soft flash when it is lit.
  final bool calm;

  /// Lit together with [target] (a chart and its legend below it).
  final GlobalKey? extra;

  /// Press without the hand: a soft flash on the part only.
  final bool soft;

  /// What is lit (null: nothing; the bubble sits in the middle).
  final GlobalKey? target;
  final String title;
  final String text;

  /// What the user should do now, in its own coloured line.
  final String? doLine;

  /// The hand presses this, then [before] runs: what the press does.
  final GlobalKey? press;

  /// The hand points at this and stays, without pressing (a field to type in).
  final GlobalKey? hover;
  final Future<void> Function()? before;

  /// Runs when the user leaves the step (closing a sheet the step opened).
  final Future<void> Function()? after;

  /// Only the lit field answers; the step ends with the keyboard's ✓ or «التالي» once something was typed.
  final bool waitInput;

  /// A new page: shown bare for a moment, then a soft dim and a bubble about the whole page.
  final bool intro;

  /// After the press the light grows to the whole screen and the dim fades while the next page slides in.
  final bool grow;

  /// After [before], the light shrinks from the whole screen to this part first (coming back from a page).
  final GlobalKey? via;
}

class ZakatTour {
  static _TourOverlayState? _active;
  static final running = ValueNotifier<bool>(false);

  /// The last tour ended on «تخطّي» before its end: the welcome is offered again later.
  static bool skipped = false;

  /// The user typed in the lit field.
  static void inputDone() => _active?._typed();

  /// The keyboard's ✓ in the lit field.
  static void submitted() => _active?._submit();

  static Future<void> run(BuildContext context, List<TourStep> steps) async {
    if (_active != null) return;
    final done = Completer<void>();
    late OverlayEntry entry;
    running.value = true;
    skipped = false;
    entry = OverlayEntry(
      builder: (_) => _TourOverlay(
        steps: steps,
        onEnd: () {
          entry.remove();
          running.value = false;
          if (!done.isCompleted) done.complete();
        },
      ),
    );
    Overlay.of(context, rootOverlay: true).insert(entry);
    return done.future;
  }
}

/// A page route a little slower than usual, so the tour's light can follow it in.
Route<T> tourRoute<T>(WidgetBuilder builder) => PageRouteBuilder<T>(
      transitionDuration: const Duration(milliseconds: 520),
      reverseTransitionDuration: const Duration(milliseconds: 420),
      pageBuilder: (c, _, __) => builder(c),
      transitionsBuilder: (_, a, __, child) {
        final c = CurvedAnimation(parent: a, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: c,
          child: ScaleTransition(scale: Tween(begin: 0.94, end: 1.0).animate(c), child: child),
        );
      },
    );

class _TourOverlay extends StatefulWidget {
  const _TourOverlay({required this.steps, required this.onEnd});
  final List<TourStep> steps;
  final VoidCallback onEnd;
  @override
  State<_TourOverlay> createState() => _TourOverlayState();
}

class _TourOverlayState extends State<_TourOverlay> with TickerProviderStateMixin {
  int index = -1;
  Rect? hole;
  Rect? from;
  double dim = 0;
  bool bubble = false;
  bool busy = true;
  bool typed = false;
  bool leaving = false;
  Offset? hand;
  bool handDown = false;
  bool handHover = false;
  bool noHand = false;
  late final AnimationController move = AnimationController(vsync: this, duration: const Duration(milliseconds: 460));
  late final AnimationController ripple = AnimationController(vsync: this, duration: const Duration(milliseconds: 520));
  late final AnimationController flash = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
  late final AnimationController glow = AnimationController(vsync: this, duration: const Duration(milliseconds: 2200))..repeat();
  Timer? _follow;

  TourStep get step => widget.steps[index];
  Size get _screen => MediaQuery.of(context).size;
  Rect get _full => Offset.zero & _screen;

  @override
  void initState() {
    super.initState();
    ZakatTour._active = this;
    _follow = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (!mounted || index < 0 || busy || move.isAnimating) return;
      final r = _union(step);
      if (r != null && r != hole) {
        setState(() {
          from = null;
          hole = r;
        });
      }
      final hv = step.hover == null ? null : _rect(step.hover);
      if (hv != null && handHover && hand != hv.center) setState(() => hand = hv.center);
    });
    WidgetsBinding.instance.addPostFrameCallback((_) => _go(0));
  }

  @override
  void dispose() {
    if (ZakatTour._active == this) ZakatTour._active = null;
    _follow?.cancel();
    move.dispose();
    ripple.dispose();
    flash.dispose();
    glow.dispose();
    super.dispose();
  }

  Rect? _rect(GlobalKey? k) {
    final box = k?.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.attached || !box.hasSize) return null;
    return (box.localToGlobal(Offset.zero) & box.size).inflate(4);
  }

  Rect? _union(TourStep s) {
    final a = _rect(s.target), b = _rect(s.extra);
    return a == null ? b : (b == null ? a : a.expandToInclude(b));
  }

  Future<void> _wait(int ms) => Future.delayed(Duration(milliseconds: ms));

  /// Moves the light to [to] (scrolling it into view first).
  Future<void> _light(GlobalKey? k, {Rect? to}) async {
    final c = k?.currentContext;
    if (c != null && c.mounted) {
      await Scrollable.ensureVisible(c, duration: const Duration(milliseconds: 320), alignment: 0.3, alignmentPolicy: ScrollPositionAlignmentPolicy.explicit);
      await _wait(80);
    }
    if (!mounted) return;
    final next = to ?? (k == step.target ? _union(step) : _rect(k));
    setState(() {
      from = hole ?? (next == null ? null : next.inflate(40));
      hole = next;
    });
    move.forward(from: 0);
    await _wait(470);
  }

  /// Waits until the keyboard is gone (or a second and a half).
  Future<void> _keyboardDown() async {
    FocusManager.instance.primaryFocus?.unfocus();
    for (var i = 0; i < 30; i++) {
      await _wait(50);
      if (!mounted) return;
      if (MediaQuery.of(context).viewInsets.bottom == 0) break;
    }
    await _wait(150);
  }

  Future<void> _go(int i) async {
    busy = true;
    final leavingStep = index >= 0 ? step : null;
    if (leavingStep != null) {
      if (leavingStep.waitInput) await _keyboardDown();
      if (leavingStep.after != null) await leavingStep.after!();
    }
    if (!mounted) return;
    if (i >= widget.steps.length) return _finish();
    setState(() {
      index = i;
      bubble = false;
      typed = false;
      hand = null;
      handHover = false;
    });
    final s = step;

    if (s.press != null) {
      await _light(s.press);
      final r = _rect(s.press);
      if (r != null && mounted && s.soft) {
        // A soft flash on the part, no hand.
        setState(() {
          hand = r.center;
          noHand = true;
        });
        for (var k = 0; k < 2; k++) {
          ripple.forward(from: 0);
          await _wait(520);
        }
        setState(() {
          hand = null;
          noHand = false;
        });
      } else if (r != null && mounted) {
        // The hand comes in from below, presses, then leaves before anything moves.
        setState(() => hand = r.center + const Offset(30, 170));
        await _wait(30);
        setState(() => hand = r.center);
        await _wait(680);
        setState(() => handDown = true);
        ripple.forward(from: 0);
        await _wait(200);
        setState(() => handDown = false);
        await _wait(160);
        setState(() => hand = null);
      }
      if (s.grow && mounted) {
        // The card opens into the page: the light fills the screen while the dim fades.
        setState(() {
          from = hole;
          hole = _full;
          dim = 0;
        });
        move.forward(from: 0);
      }
    }
    if (s.before != null) await s.before!();
    if (!mounted) return;
    if (s.via != null) {
      // Back from a page: the light shrinks from the whole screen onto the card it came from.
      setState(() {
        from = _full;
        hole = _full;
        dim = 0.66;
      });
      await _light(s.via);
      await _wait(250);
    }

    if (s.intro) {
      // A new page: seen bare for a moment, then a soft dim and the bubble about the whole page.
      setState(() {
        hole = null;
        from = null;
        dim = 0;
      });
      await _wait(1000);
      if (!mounted) return;
      setState(() => dim = 0.5);
      await _wait(300);
    } else {
      if (dim < 0.6) setState(() => dim = 0.66);
      await _light(s.target);
      if (s.calm) flash.forward(from: 0);
    }
    if (!mounted) return;
    if (s.hover != null) {
      final r = _rect(s.hover);
      if (r != null) {
        setState(() => hand = r.center + const Offset(30, 170));
        await _wait(30);
        setState(() {
          hand = r.center;
          handHover = true;
        });
      }
    }
    setState(() => bubble = true);
    busy = false;
  }

  void _typed() {
    if (index >= 0 && step.waitInput && !typed) setState(() => typed = true);
  }

  void _submit() {
    if (index >= 0 && step.waitInput && typed && !busy) _go(index + 1);
  }

  void _next() {
    if (busy || !bubble) return;
    if (step.waitInput && !typed) return;
    _go(index + 1);
  }

  Future<void> _finish() async {
    if (leaving) return;
    leaving = true;
    setState(() {
      bubble = false;
      hand = null;
      dim = 0;
      hole = null;
    });
    await _wait(320);
    widget.onEnd();
  }

  Future<void> _skip() async {
    ZakatTour.skipped = true;
    if (index >= 0 && step.waitInput) await _keyboardDown();
    if (index >= 0 && step.after != null) await step.after!();
    _finish();
  }

  Widget _bubble(MihrabI18n i18n) {
    final s = step;
    final last = index == widget.steps.length - 1;
    final canNext = !s.waitInput || typed;
    return GestureDetector(
      onTap: _next,
      child: Material(
        color: const Color(0xFFF4FBF7),
        borderRadius: BorderRadius.circular(18),
        elevation: 8,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(s.title, style: const TextStyle(color: Color(0xFF06261C), fontSize: 19, fontWeight: FontWeight.w800, height: 1.3)),
            const SizedBox(height: 6),
            Text(s.text, style: const TextStyle(color: Color(0xFF173D33), fontSize: 16, height: 1.6)),
            if (s.doLine != null)
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: const Color(0xFFDDF3E8), borderRadius: BorderRadius.circular(10)),
                child: Row(children: [
                  const Icon(Icons.touch_app_rounded, size: 20, color: Color(0xFF0F6E56)),
                  const SizedBox(width: 8),
                  Expanded(child: Text(s.doLine!, style: const TextStyle(color: Color(0xFF0F6E56), fontSize: 15, fontWeight: FontWeight.w700))),
                ]),
              ),
            const SizedBox(height: 12),
            Row(children: [
              for (var i = 0; i < widget.steps.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsetsDirectional.only(end: 3),
                  width: i == index ? 12 : 4,
                  height: 4,
                  decoration: BoxDecoration(color: i <= index ? const Color(0xFF0F6E56) : const Color(0xFFB9CEC6), borderRadius: BorderRadius.circular(2)),
                ),
              const Spacer(),
              if (!last)
                TextButton(
                  onPressed: _skip,
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFF5E7A70), visualDensity: VisualDensity.compact),
                  child: Text(i18n.tr('تخطّي', 'Skip'), style: const TextStyle(fontSize: 14)),
                ),
              const SizedBox(width: 4),
              FilledButton(
                onPressed: canNext ? _next : null,
                style: FilledButton.styleFrom(
                  backgroundColor: const Color(0xFF0F6E56),
                  disabledBackgroundColor: const Color(0xFFB9CEC6),
                  foregroundColor: Colors.white,
                  padding: const EdgeInsets.symmetric(horizontal: 18),
                ),
                child: Text(last ? i18n.tr('تم', 'Done') : i18n.tr('التالي', 'Next'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
              ),
            ]),
          ]),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final size = MediaQuery.of(context).size;
    final pad = MediaQuery.of(context).padding;
    final kb = MediaQuery.of(context).viewInsets.bottom;
    final h = hole;
    final typing = index >= 0 && step.waitInput && !busy;
    final lit = h != null && h != _full;
    final below = !typing && (!lit || h.center.dy < size.height * 0.5);

    // Touches: while a field waits, only the lit part passes; otherwise every touch continues the tour.
    final blocks = <Widget>[
      if (typing && lit) ...[
        Positioned(left: 0, right: 0, top: 0, height: math.max(0, h.top), child: _absorb()),
        Positioned(left: 0, right: 0, top: h.bottom, bottom: 0, child: _absorb()),
        Positioned(left: 0, width: math.max(0, h.left), top: h.top, height: h.height, child: _absorb()),
        Positioned(left: h.right, right: 0, top: h.top, height: h.height, child: _absorb()),
      ] else
        Positioned.fill(child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: _next)),
    ];

    return Stack(children: [
      Positioned.fill(
        child: IgnorePointer(
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: dim),
            duration: const Duration(milliseconds: 420),
            builder: (_, d, __) => AnimatedBuilder(
              animation: Listenable.merge([move, glow, flash]),
              builder: (_, __) {
                final r = h == null ? null : (from == null ? h : Rect.lerp(from, h, Curves.easeInOutCubic.transform(move.value)));
                final calm = index >= 0 && step.calm;
                return CustomPaint(painter: _DimPainter(r, d, glow.value, full: r != null && r.width >= size.width && r.height >= size.height, calm: calm, flash: calm && flash.isAnimating ? flash.value : 1));
              },
            ),
          ),
        ),
      ),
      ...blocks,
      if (hand != null && !(handHover && (kb > 0 || typed)))
        AnimatedPositioned(
          duration: const Duration(milliseconds: 650),
          curve: Curves.easeInOutCubic,
          left: hand!.dx - 15,
          top: hand!.dy - 4,
          child: IgnorePointer(
            child: Stack(clipBehavior: Clip.none, children: [
              Positioned(
                left: -21,
                top: -26,
                child: AnimatedBuilder(
                  animation: ripple,
                  builder: (_, __) => Opacity(
                    opacity: ripple.isAnimating ? (1 - ripple.value) * 0.85 : 0,
                    child: Container(
                      width: 72,
                      height: 72,
                      alignment: Alignment.center,
                      child: Container(
                        width: 14 + 58 * ripple.value,
                        height: 14 + 58 * ripple.value,
                        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: Colors.white, width: 2.5)),
                      ),
                    ),
                  ),
                ),
              ),
              // Pointing at a field: a small nod, no press.
              if (!noHand) AnimatedBuilder(
                animation: glow,
                builder: (_, child) => Transform.translate(
                  offset: Offset(0, handHover ? 5 * math.sin(glow.value * 2 * math.pi * 2) : 0),
                  child: child,
                ),
                child: AnimatedScale(
                  scale: handDown ? 0.86 : 1,
                  alignment: const Alignment(-0.4, -1),
                  duration: const Duration(milliseconds: 140),
                  child: const SizedBox(width: 46, height: 56, child: CustomPaint(painter: _HandPainter())),
                ),
              ),
            ]),
          ),
        ),
      if (bubble && index >= 0)
        Positioned(
          left: 16,
          right: 16,
          top: !lit ? size.height * 0.32 : (below ? math.min(h.bottom + 14, size.height - kb - 260) : null),
          bottom: lit && !below ? math.max(size.height - h.top + 14, pad.bottom + kb + 16) : null,
          child: TweenAnimationBuilder<double>(
            key: ValueKey(index),
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 260),
            builder: (_, v, child) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, 10 * (1 - v)), child: child)),
            child: _bubble(i18n),
          ),
        ),
    ]);
  }

  Widget _absorb() => GestureDetector(behavior: HitTestBehavior.opaque, onTap: () {});
}

/// The dim with its lit hole, and a glowing frame whose colours turn around it and gently pulse.
class _DimPainter extends CustomPainter {
  _DimPainter(this.hole, this.dim, this.t, {required this.full, this.calm = false, this.flash = 1});
  final bool calm;
  final double flash;
  final Rect? hole;
  final double dim;
  final double t;
  final bool full;

  @override
  void paint(Canvas canvas, Size size) {
    final all = Path()..addRect(Offset.zero & size);
    final shade = Paint()..color = Colors.black.withValues(alpha: dim);
    if (hole == null || full) {
      canvas.drawPath(all, shade);
      return;
    }
    final pulse = 0.5 + 0.5 * math.sin(t * 2 * math.pi * 2);
    final r = RRect.fromRectAndRadius(hole!, const Radius.circular(16));
    canvas.drawPath(Path.combine(PathOperation.difference, all, Path()..addRRect(r)), shade);
    if (calm) {
      // A soft light that rises and fades once, then nothing over the text.
      final a = math.sin(flash * math.pi) * 0.16;
      if (a > 0.001) canvas.drawRRect(r, Paint()..color = Colors.white.withValues(alpha: a));
      return;
    }
    final shader = SweepGradient(
      colors: const [Color(0xFF7FD6AE), Color(0xFFF2D27A), Color(0xFFFFFFFF), Color(0xFF4FC3A1), Color(0xFF7FD6AE)],
      transform: GradientRotation(t * 2 * math.pi),
    ).createShader(hole!);
    canvas.drawRRect(r.inflate(2 + 3 * pulse), Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6
      ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 7));
    canvas.drawRRect(r, Paint()
      ..shader = shader
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3);
  }

  @override
  bool shouldRepaint(_DimPainter old) => true;
}

/// A flat pointing hand, fingertip at (15, 4) of a 46 × 56 box.
class _HandPainter extends CustomPainter {
  const _HandPainter();
  @override
  void paint(Canvas canvas, Size size) {
    final finger = Path()..addRRect(RRect.fromLTRBR(9.5, 1, 20.5, 32, const Radius.circular(5.5)));
    final palm = Path()..addRRect(RRect.fromLTRBR(7, 22, 41, 54, const Radius.circular(11)));
    final knuckles = Path()
      ..addRRect(RRect.fromLTRBR(19.5, 17, 29.5, 32, const Radius.circular(5)))
      ..addRRect(RRect.fromLTRBR(28.5, 19, 38.5, 33, const Radius.circular(5)))
      ..addRRect(RRect.fromLTRBR(35, 23, 43, 36, const Radius.circular(4)));
    final thumb = Path()
      ..addRRect(RRect.fromLTRBR(1, 30, 14, 41, const Radius.circular(5.5)).shift(const Offset(0, 0)));
    var hand = Path.combine(PathOperation.union, finger, palm);
    hand = Path.combine(PathOperation.union, hand, knuckles);
    hand = Path.combine(PathOperation.union, hand, thumb);
    canvas.drawShadow(hand, Colors.black, 3, false);
    canvas.drawPath(hand, Paint()..color = Colors.white);
    final line = Paint()
      ..color = const Color(0xFF06261C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.7
      ..strokeJoin = StrokeJoin.round;
    canvas.drawPath(hand, line);
    // Finger creases.
    final thin = Paint()
      ..color = const Color(0xFF06261C)
      ..strokeWidth = 1.2
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(29, 27), const Offset(29, 32), thin);
    canvas.drawLine(const Offset(37, 29), const Offset(37, 33), thin);
    canvas.drawLine(const Offset(20.5, 25), const Offset(20.5, 31), thin);
  }

  @override
  bool shouldRepaint(_HandPainter old) => false;
}

// ---- Welcome ----------------------------------------------------------------------------------------------------

/// ui-prefs `zakatTour`: 'done' (toured to the end), 'later' (asked again next visit: «remind me», a skipped or
/// unfinished tour), 'never'.
String? zakatTourState(AppState s) => s.uiPrefs['zakatTour'] as String?;
bool zakatWelcomeDue(AppState s) {
  final t = zakatTourState(s);
  return t == null || t == 'later';
}

/// Full-screen welcome, in the style of the Quran page's first questions. True: start the tour.
Future<bool> showZakatWelcome(BuildContext context, AppState s) async {
  final go = await Navigator.of(context).push<bool>(PageRouteBuilder<bool>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, __, ___) => _Welcome(state: s),
    transitionsBuilder: (_, a, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  ));
  return go == true;
}

class _Welcome extends StatefulWidget {
  const _Welcome({required this.state});
  final AppState state;
  @override
  State<_Welcome> createState() => _WelcomeState();
}

class _WelcomeState extends State<_Welcome> {
  bool remind = true;
  static const _gold = Color(0xFFD9B977);

  static final ParsedSvg _scale = parseSvgString(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 200 92" fill="none">'
    '<rect x="20" y="10" width="160" height="74" rx="14" fill="#16302A" stroke="#2A4A40"/>'
    '<path d="M100 22V66M60 30H140" stroke="#D9B977" stroke-width="2" stroke-linecap="round"/>'
    '<path d="M60 30L48 52H72ZM140 30L128 52H152Z" stroke="#D9B977" stroke-width="1.6" stroke-linejoin="round"/>'
    '<path d="M46 52Q60 60 74 52M126 52Q140 60 154 52" fill="#7FD6AE" fill-opacity=".35" stroke="#7FD6AE" stroke-width="1.4"/>'
    '<rect x="84" y="66" width="32" height="6" rx="3" fill="#D9B977"/>'
    '</svg>',
  );

  Future<void> _answer(bool go) async {
    await widget.state.saveUiPrefs({'zakatTour': go || remind ? 'later' : 'never'});
    if (mounted) Navigator.of(context).pop(go);
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    Widget point(IconData icon, String t) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(icon, size: 20, color: p.accentPrimary),
            const SizedBox(width: 10),
            Expanded(child: Text(t, style: TextStyle(color: p.textPrimary, fontSize: 15, height: 1.6))),
          ]),
        );
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _answer(false);
      },
      child: Scaffold(
        backgroundColor: p.bgPrimary,
        body: SafeArea(
          child: Column(children: [
            Expanded(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(24, 30, 24, 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(i18n.tr('حاسبة الزكاة', 'Zakat calculator'),
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: kFontDisplay, fontSize: 36, height: 1.5, fontWeight: FontWeight.w700, color: p.accentPrimary)),
                  Text(i18n.tr('تعينك على توثيق مالك وحساب قيمة زكاتك ومعرفة وقتها', 'Helps you keep track of your wealth, work out your zakat and know when it is due'),
                      textAlign: TextAlign.center, style: TextStyle(color: _gold.withValues(alpha: .9), fontSize: 14.5)),
                  const SizedBox(height: 22),
                  AspectRatio(aspectRatio: 200 / 92, child: CustomPaint(painter: _Svg(_scale))),
                  const SizedBox(height: 26),
                  point(Icons.place_outlined, i18n.tr('تُحسب على مذهب بلدك وقواعده.', 'Computed on your country\'s school and rules.')),
                  point(Icons.receipt_long_outlined, i18n.tr('سجلّ المال يتابع حولك ويحدد يوم زكاتك.', 'The money log follows your hawl and sets your zakat day.')),
                  point(Icons.lock_outline_rounded, i18n.tr('كل شيء على هاتفك، ولا يخرج منه شيء.', 'Everything stays on your phone.')),
                ]),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(i18n.tr('هل نأخذك في جولة قصيرة؟', 'A short tour?'), textAlign: TextAlign.center, style: TextStyle(color: p.textPrimary, fontSize: 16.5)),
                Text(i18n.tr('أقل من دقيقة', 'Under a minute'), textAlign: TextAlign.center, style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
                const SizedBox(height: 14),
                SizedBox(
                  height: 54,
                  child: FilledButton(
                    onPressed: () => _answer(true),
                    style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(27))),
                    child: Text(i18n.tr('نعم، لنبدأ', 'Yes, let\'s go'), style: const TextStyle(fontSize: 16.5, fontWeight: FontWeight.w700)),
                  ),
                ),
                const SizedBox(height: 8),
                SizedBox(
                  height: 50,
                  child: OutlinedButton(
                    onPressed: () => _answer(false),
                    style: OutlinedButton.styleFrom(foregroundColor: p.textPrimary, side: BorderSide(color: p.borderStrong), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25))),
                    child: Text(i18n.tr('لا، شكرًا', 'No, thanks'), style: const TextStyle(fontSize: 15)),
                  ),
                ),
                const SizedBox(height: 6),
                InkWell(
                  onTap: () => setState(() => remind = !remind),
                  borderRadius: BorderRadius.circular(8),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                      Checkbox(value: remind, onChanged: (v) => setState(() => remind = v ?? true), visualDensity: VisualDensity.compact, activeColor: p.accentPrimary),
                      Text(i18n.tr('ذكّرني لاحقًا', 'Remind me later'), style: TextStyle(color: p.textSecondary, fontSize: 13.5)),
                    ]),
                  ),
                ),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _Svg extends CustomPainter {
  const _Svg(this.svg);
  final ParsedSvg svg;
  @override
  void paint(Canvas canvas, Size size) => svg.paintTo(canvas, size);
  @override
  bool shouldRepaint(_Svg old) => old.svg != svg;
}

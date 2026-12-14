// The Nabra emblem and its motion — port of recitation.js assistantIcon() and recitation.css
// (.mihrab-ai-emblem is-entering / is-generating / is-revealing / is-settling keyframes, same timings and curves).

import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/scheduler.dart';
import 'package:material_ui/material_ui.dart';

enum NabraEmblemMode { still, entering, generating, streaming, settling }

class NabraEmblem extends StatefulWidget {
  const NabraEmblem({super.key, required this.size, this.mode = NabraEmblemMode.still, this.onDone});
  final double size;
  final NabraEmblemMode mode;
  /// Called when a one-shot mode (entering, settling) finishes.
  final VoidCallback? onDone;
  @override
  State<NabraEmblem> createState() => _NabraEmblemState();
}

class _NabraEmblemState extends State<NabraEmblem> with SingleTickerProviderStateMixin {
  late final Ticker _ticker = createTicker(_tick);
  Duration _t = Duration.zero;
  bool _reduced = false;

  void _tick(Duration d) {
    setState(() => _t = d);
    final once = switch (widget.mode) { NabraEmblemMode.entering => 1300, NabraEmblemMode.settling => 1200, _ => 0 };
    if (once > 0 && d.inMilliseconds >= once) {
      _ticker.stop();
      widget.onDone?.call();
    }
  }

  void _restart() {
    _ticker.stop();
    _t = Duration.zero;
    if (widget.mode != NabraEmblemMode.still && !_reduced) _ticker.start();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    if (!_ticker.isActive) _restart();
  }

  @override
  void didUpdateWidget(NabraEmblem old) {
    super.didUpdateWidget(old);
    if (old.mode != widget.mode) _restart();
  }

  @override
  void dispose() {
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: SizedBox.square(
          dimension: widget.size,
          child: CustomPaint(painter: _EmblemPainter(_reduced ? NabraEmblemMode.still : widget.mode, _t.inMicroseconds / 1e6)),
        ),
      );
}

/// A CSS keyframe track: (offset 0..1, value) pairs, eased per segment.
double _kf(double p, List<(double, double)> frames, Curve curve) {
  if (p <= frames.first.$1) return frames.first.$2;
  for (var i = 1; i < frames.length; i++) {
    final (o1, v1) = frames[i - 1];
    final (o2, v2) = frames[i];
    if (p <= o2) return o2 == o1 ? v2 : v1 + (v2 - v1) * curve.transform((p - o1) / (o2 - o1));
  }
  return frames.last.$2;
}

/// animation: dur curve delay both (one shot): progress clamped, before the delay = first frame.
double _once(double t, double dur, double delay) => ((t - delay) / dur).clamp(0.0, 1.0);
double _loop(double t, double dur, double delay) {
  final x = (t - delay) / dur;
  return x < 0 ? 0 : x - x.floorToDouble();
}

const _easeInOut = Cubic(0.42, 0, 0.58, 1);
const _standard = Cubic(0.4, 0, 0.2, 1);
const _out = Cubic(0.22, 1, 0.36, 1);
const _back = Cubic(0.34, 1.56, 0.64, 1);

class _EmblemPainter extends CustomPainter {
  _EmblemPainter(this.mode, this.t);
  final NabraEmblemMode mode;
  final double t;

  static final _outerPath = Path()
    ..moveTo(5, 30.5)
    ..lineTo(8, 30.5)
    ..lineTo(8, 18.5)
    ..cubicTo(8, 11.8, 12.2, 6.8, 18, 4)
    ..cubicTo(23.8, 6.8, 28, 11.8, 28, 18.5)
    ..lineTo(28, 30.5)
    ..lineTo(31, 30.5);
  static final _innerPath = Path()
    ..moveTo(11.8, 30.5)
    ..lineTo(11.8, 20.5)
    ..cubicTo(11.8, 16, 14.3, 12.6, 18, 10.6)
    ..cubicTo(21.7, 12.6, 24.2, 16, 24.2, 20.5)
    ..lineTo(24.2, 30.5);
  static final _outerShader = ui.Gradient.linear(const Offset(18, 3), const Offset(18, 32),
      const [Color(0xFF7FD8AB), Color(0xFF3B9377), Color(0xFF285D50)], const [0, .65, 1]);
  static final _innerShader = ui.Gradient.linear(const Offset(18, 9), const Offset(18, 30), const [Color(0xFFA6E3D2), Color(0xFF3B9377)]);

  /// stroke-dashoffset with pathLength=1: the drawn part is the first (1 - offset) of the path.
  static void _drawTrim(Canvas c, Path p, double offset, Paint paint) {
    if (offset >= 1 || paint.color.a == 0) return;
    if (offset <= 0) {
      c.drawPath(p, paint);
      return;
    }
    for (final m in p.computeMetrics()) {
      c.drawPath(m.extractPath(0, m.length * (1 - offset)), paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 36);

    // ---- per-mode state (defaults = the completed, still emblem) ----
    var thresholdScale = 1.0, thresholdOpacity = 1.0;
    var outerOff = 0.0, outerOp = 1.0, innerOff = 0.0, innerOp = 1.0;
    var barsOp = 1.0, barsDy = 0.0;
    final barScale = [1.0, 1.0, 1.0], barOp = [1.0, 1.0, 1.0];
    var barOriginBottom = false, glow = false;
    var waveScale = 0.0, waveOp = 0.0;
    final waveBar = List.filled(5, (1.0, 1.0));

    switch (mode) {
      case NabraEmblemMode.still:
        break;
      case NabraEmblemMode.entering:
        final th = _out.transform(_once(t, .45, 0));
        thresholdScale = th;
        thresholdOpacity = th;
        outerOff = 1 - _out.transform(_once(t, .75, .1));
        innerOff = 1 - _out.transform(_once(t, .65, .28));
        barOriginBottom = true;
        const timing = [(.45, .48), (.5, .56), (.45, .64)];
        for (var i = 0; i < 3; i++) {
          final x = _once(t, timing[i].$1, timing[i].$2);
          barScale[i] = _back.transform(x);
          barOp[i] = _back.transform(x).clamp(0.0, 1.0);
        }
      case NabraEmblemMode.generating:
        final p = _loop(t, 7, 0);
        final th = _kf(p, const [(0, 1), (.38, 1), (.44, 1.35), (.77, 1.35), (.84, 1), (1, 1)], _out);
        thresholdScale = th;
        thresholdOpacity = _kf(p, const [(0, 1), (.38, 1), (.44, .45), (.77, .45), (.84, 1), (1, 1)], _out);
        outerOff = _kf(p, const [(0, 0), (.35, 0), (.43, 1), (.79, 1), (.81, 1), (.92, 0), (1, 0)], _standard);
        outerOp = _kf(p, const [(0, 1), (.35, 1), (.43, 0), (.79, 0), (.81, 1), (.92, 1), (1, 1)], _standard);
        innerOff = _kf(p, const [(0, 0), (.34, 0), (.42, 1), (.80, 1), (.83, 1), (.94, 0), (1, 0)], _standard);
        innerOp = _kf(p, const [(0, 1), (.34, 1), (.42, 0), (.80, 0), (.83, 1), (.94, 1), (1, 1)], _standard);
        barsOp = _kf(p, const [(0, 1), (.34, 1), (.40, 0), (.82, 0), (.90, 1), (1, 1)], _easeInOut);
        barsDy = _kf(p, const [(0, 0), (.34, 0), (.40, 4), (.82, 4), (.90, 0), (1, 0)], _easeInOut);
        for (var i = 0; i < 3; i++) {
          barScale[i] = _kf(_loop(t, 1, .14 * i), const [(0, .72), (.5, 1.18), (1, .72)], _easeInOut);
        }
        waveScale = _kf(p, const [(0, 0), (.37, 0), (.44, 1), (.77, 1), (.84, 0), (1, 0)], _out);
        waveOp = waveScale;
        for (var i = 0; i < 5; i++) {
          final q = _loop(t, 1, .12 * i);
          waveBar[i] = (_kf(q, const [(0, .32), (.5, 1), (1, .32)], _easeInOut), _kf(q, const [(0, .7), (.5, 1), (1, .7)], _easeInOut));
        }
      case NabraEmblemMode.streaming:
        glow = true;
        for (var i = 0; i < 3; i++) {
          barScale[i] = _kf(_loop(t, .32, .07 * i), const [(0, .55), (.5, 1.2), (1, .55)], _easeInOut);
        }
      case NabraEmblemMode.settling:
        barOriginBottom = true;
        for (var i = 0; i < 3; i++) {
          barScale[i] = _kf(_once(t, 1.1, .05 * i), const [(0, 1.3), (.22, .62), (.44, 1.14), (.64, .9), (.82, 1.03), (1, 1)], _out);
        }
    }

    // threshold (origin 18, 30.5)
    if (thresholdScale > 0 && thresholdOpacity > 0) {
      final paint = Paint()
        ..color = const Color(0xFF7FD8AB).withValues(alpha: .65 * thresholdOpacity)
        ..strokeWidth = 2
        ..strokeCap = StrokeCap.round
        ..style = PaintingStyle.stroke;
      canvas.drawLine(Offset(18 - 7.5 * thresholdScale, 30.5), Offset(18 + 7.5 * thresholdScale, 30.5), paint);
    }
    Paint stroke(ui.Shader s, double w, double op) => Paint()
      ..shader = s
      ..color = Color.fromRGBO(0, 0, 0, op)
      ..strokeWidth = w
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round
      ..style = PaintingStyle.stroke;
    void withOpacity(double op, void Function() draw) {
      if (op <= 0) return;
      if (op >= 1) return draw();
      canvas.saveLayer(null, Paint()..color = Color.fromRGBO(0, 0, 0, op));
      draw();
      canvas.restore();
    }

    withOpacity(outerOp, () => _drawTrim(canvas, _outerPath, outerOff, stroke(_outerShader, 2.4, 1)));
    withOpacity(innerOp, () => _drawTrim(canvas, _innerPath, innerOff, stroke(_innerShader, 2.2, 1)));

    // inner bars
    withOpacity(barsOp, () {
      const rects = [Rect.fromLTWH(15.1, 21.5, 1.6, 5.5), Rect.fromLTWH(17.2, 18.5, 1.6, 8.5), Rect.fromLTWH(19.3, 21.5, 1.6, 5.5)];
      const colors = [Color(0xFF7FD8AB), Color(0xFFA6E3D2), Color(0xFF7FD8AB)];
      for (var i = 0; i < 3; i++) {
        final r = rects[i], s = math.max(0.0, barScale[i]);
        final h = r.height * s;
        final top = barOriginBottom ? r.bottom - h : r.center.dy - h / 2;
        final rr = RRect.fromRectAndRadius(Rect.fromLTWH(r.left, top + barsDy, r.width, h), const Radius.circular(.8));
        if (glow) canvas.drawRRect(rr, Paint()..color = const Color(0x887FD8AB)..maskFilter = const MaskFilter.blur(BlurStyle.normal, 1));
        canvas.drawRRect(rr, Paint()..color = colors[i].withValues(alpha: barOp[i].clamp(0.0, 1.0)));
      }
    });

    // sound wave (generating only; wrap scaled from 18, 30.5)
    if (waveScale > 0 && waveOp > 0) {
      withOpacity(waveOp.clamp(0.0, 1.0), () {
        canvas.save();
        canvas.translate(0, 30.5);
        canvas.scale(1, waveScale);
        canvas.translate(0, -30.5);
        final shader = ui.Gradient.linear(const Offset(0, 9), const Offset(0, 30), const [Color(0xFFA6E3D2), Color(0xFF3B9377)]);
        const xs = [7.0, 11.9, 16.8, 21.7, 26.6];
        for (var i = 0; i < 5; i++) {
          final (s, op) = waveBar[i];
          final h = 18 * s, top = 19.5 - h / 2;
          canvas.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(xs[i], top, 2.4, h), const Radius.circular(1.2)),
              Paint()
                ..shader = shader
                ..color = Color.fromRGBO(0, 0, 0, op));
        }
        canvas.restore();
      });
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_EmblemPainter o) => o.mode != mode || o.t != t;
}

// Zero-dependency exact SVG vector renderer and tile painter for:
// 1. All 42 extracted theme pattern SVGs (`assets/patterns/<id>-<mode>-{page,card,book}.svg`)
// 2. All exact inline SVG icons from Capacitor's `adhkar-ui.js` (and UI badges)
// Parses exact SVG geometry (<svg>, <g>, <path> with full M/L/H/V/C/S/Q/T/A/Z support,
// <circle>, <ellipse>, <rect>, <polygon>, <polyline>, <line>, transforms, stroke-dasharray).
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class _SvgDrawOp {
  const _SvgDrawOp({
    required this.path,
    this.fill,
    this.fillCurrentColor = false,
    this.stroke,
    this.strokeCurrentColor = false,
    this.strokeWidth = 1.0,
    this.strokeCap = StrokeCap.round,
    this.strokeJoin = StrokeJoin.round,
    this.dashArray,
    this.matrix,
  });

  final Path path;
  final Color? fill;
  final bool fillCurrentColor;
  final Color? stroke;
  final bool strokeCurrentColor;
  final double strokeWidth;
  final StrokeCap strokeCap;
  final StrokeJoin strokeJoin;
  final List<double>? dashArray;
  final Float64List? matrix;
}

class ParsedSvg {
  const ParsedSvg._(this.viewBox, this._ops);

  final Rect viewBox;
  final List<_SvgDrawOp> _ops;

  void paintTo(Canvas canvas, Size size, {Color? overrideStroke, double? overrideStrokeWidth, double opacity = 1.0}) {
    if (viewBox.width <= 0 || viewBox.height <= 0 || size.width <= 0 || size.height <= 0) return;
    canvas.save();
    canvas.scale(size.width / viewBox.width, size.height / viewBox.height);
    if (viewBox.left != 0 || viewBox.top != 0) {
      canvas.translate(-viewBox.left, -viewBox.top);
    }
    for (final op in _ops) {
      if (op.matrix != null) {
        canvas.save();
        canvas.transform(op.matrix!);
      }
      final fillColor = (overrideStroke != null && op.fillCurrentColor) ? overrideStroke : op.fill;
      if (fillColor != null) {
        final c = opacity < 1.0
            ? fillColor.withValues(alpha: (fillColor.a * opacity).clamp(0.0, 1.0))
            : fillColor;
        final p = Paint()
          ..style = PaintingStyle.fill
          ..isAntiAlias = true
          ..color = c;
        canvas.drawPath(op.path, p);
      }
      final strokeColor = op.stroke == null
          ? null
          : ((overrideStroke != null && op.strokeCurrentColor) ? overrideStroke : (overrideStroke ?? op.stroke));
      if (strokeColor != null) {
        final c = opacity < 1.0
            ? strokeColor.withValues(alpha: (strokeColor.a * opacity).clamp(0.0, 1.0))
            : strokeColor;
        final p = Paint()
          ..style = PaintingStyle.stroke
          ..isAntiAlias = true
          ..strokeWidth = overrideStrokeWidth ?? op.strokeWidth
          ..strokeCap = op.strokeCap
          ..strokeJoin = op.strokeJoin
          ..color = c;
        if (op.dashArray != null && op.dashArray!.length >= 2) {
          canvas.drawPath(_dashPath(op.path, op.dashArray!), p);
        } else {
          canvas.drawPath(op.path, p);
        }
      }
      if (op.matrix != null) {
        canvas.restore();
      }
    }
    canvas.restore();
  }
}

Path _dashPath(Path source, List<double> pattern) {
  final dest = Path();
  for (final metric in source.computeMetrics()) {
    var dist = 0.0;
    var idx = 0;
    var draw = true;
    while (dist < metric.length) {
      final len = math.max(0.2, pattern[idx % pattern.length]);
      final next = math.min(metric.length, dist + len);
      if (draw) {
        dest.addPath(metric.extractPath(dist, next), Offset.zero);
      }
      dist = next;
      draw = !draw;
      idx++;
    }
  }
  return dest;
}

class _StyleState {
  const _StyleState({
    this.fill,
    this.fillCurrentColor = false,
    this.fillOpacity = 1.0,
    this.stroke,
    this.strokeCurrentColor = false,
    this.strokeOpacity = 1.0,
    this.strokeWidth = 1.0,
    this.opacity = 1.0,
    this.strokeCap = StrokeCap.round,
    this.strokeJoin = StrokeJoin.round,
    this.dashArray,
    this.matrix,
  });

  final Color? fill;
  final bool fillCurrentColor;
  final double fillOpacity;
  final Color? stroke;
  final bool strokeCurrentColor;
  final double strokeOpacity;
  final double strokeWidth;
  final double opacity;
  final StrokeCap strokeCap;
  final StrokeJoin strokeJoin;
  final List<double>? dashArray;
  final Matrix4? matrix;
}

Color? _parseColor(String? raw) {
  if (raw == null) return null;
  final s = raw.trim().toLowerCase();
  if (s.isEmpty || s == 'none' || s == 'transparent') return null;
  if (s == 'currentcolor') return const Color(0xFFFFFFFF);
  if (s.startsWith('#')) {
    final hex = s.substring(1);
    if (hex.length == 3) {
      final r = int.parse(hex[0] * 2, radix: 16);
      final g = int.parse(hex[1] * 2, radix: 16);
      final b = int.parse(hex[2] * 2, radix: 16);
      return Color.fromARGB(255, r, g, b);
    }
    if (hex.length == 6) {
      return Color(0xFF000000 | int.parse(hex, radix: 16));
    }
    if (hex.length == 8) {
      final rgb = int.parse(hex.substring(0, 6), radix: 16);
      final a = int.parse(hex.substring(6, 8), radix: 16);
      return Color((a << 24) | rgb);
    }
  }
  final rgba = RegExp(r'rgba?\(\s*([\d.]+)\s*,\s*([\d.]+)\s*,\s*([\d.]+)(?:\s*,\s*([\d.]+))?\s*\)').firstMatch(s);
  if (rgba != null) {
    final r = double.parse(rgba.group(1)!).round().clamp(0, 255);
    final g = double.parse(rgba.group(2)!).round().clamp(0, 255);
    final b = double.parse(rgba.group(3)!).round().clamp(0, 255);
    final a = rgba.group(4) != null ? (double.parse(rgba.group(4)!) * 255).round().clamp(0, 255) : 255;
    return Color.fromARGB(a, r, g, b);
  }
  return null;
}

Matrix4? _parseTransform(String? raw, Matrix4? parent) {
  if (raw == null || raw.trim().isEmpty) return parent;
  final m = parent != null ? Matrix4.copy(parent) : Matrix4.identity();
  final re = RegExp(r'(translate|scale|rotate)\(([^)]+)\)');
  for (final match in re.allMatches(raw)) {
    final fn = match.group(1)!;
    final nums = RegExp(r'[-+]?(?:\d+\.?\d*|\.\d+)')
        .allMatches(match.group(2)!)
        .map((n) => double.parse(n.group(0)!))
        .toList();
    if (fn == 'translate' && nums.isNotEmpty) {
      m.translateByDouble(nums[0], nums.length > 1 ? nums[1] : 0.0, 0.0, 1.0);
    } else if (fn == 'scale' && nums.isNotEmpty) {
      final sx = nums[0];
      final sy = nums.length > 1 ? nums[1] : sx;
      m.scaleByDouble(sx, sy, 1.0, 1.0);
    } else if (fn == 'rotate' && nums.isNotEmpty) {
      final rad = nums[0] * math.pi / 180.0;
      if (nums.length >= 3) {
        m.translateByDouble(nums[1], nums[2], 0.0, 1.0);
        m.rotateZ(rad);
        m.translateByDouble(-nums[1], -nums[2], 0.0, 1.0);
      } else {
        m.rotateZ(rad);
      }
    }
  }
  return m;
}

Map<String, String> _parseAttrs(String attrStr) {
  final out = <String, String>{};
  final re = RegExp(r'''([a-zA-Z0-9_:-]+)\s*=\s*(?:"([^"]*)"|'([^']*)')''');
  for (final m in re.allMatches(attrStr)) {
    out[m.group(1)!] = m.group(2) ?? m.group(3) ?? '';
  }
  return out;
}

_StyleState _mergeStyle(_StyleState parent, Map<String, String> attrs) {
  var fill = parent.fill;
  var fillCurrentColor = parent.fillCurrentColor;
  if (attrs.containsKey('fill')) {
    final raw = attrs['fill']!.trim().toLowerCase();
    fillCurrentColor = raw == 'currentcolor';
    fill = _parseColor(raw);
  }
  var stroke = parent.stroke;
  var strokeCurrentColor = parent.strokeCurrentColor;
  if (attrs.containsKey('stroke')) {
    final raw = attrs['stroke']!.trim().toLowerCase();
    strokeCurrentColor = raw == 'currentcolor';
    stroke = _parseColor(raw);
  }
  final fillOpacity = attrs.containsKey('fill-opacity')
      ? (double.tryParse(attrs['fill-opacity']!) ?? parent.fillOpacity)
      : parent.fillOpacity;
  final strokeOpacity = attrs.containsKey('stroke-opacity')
      ? (double.tryParse(attrs['stroke-opacity']!) ?? parent.strokeOpacity)
      : parent.strokeOpacity;
  final opacity = attrs.containsKey('opacity')
      ? (double.tryParse(attrs['opacity']!) ?? 1.0) * parent.opacity
      : parent.opacity;
  final strokeWidth = attrs.containsKey('stroke-width')
      ? (double.tryParse(attrs['stroke-width']!) ?? parent.strokeWidth)
      : parent.strokeWidth;
  final cap = switch (attrs['stroke-linecap']) {
    'butt' => StrokeCap.butt,
    'square' => StrokeCap.square,
    'round' => StrokeCap.round,
    _ => parent.strokeCap,
  };
  final join = switch (attrs['stroke-linejoin']) {
    'miter' => StrokeJoin.miter,
    'bevel' => StrokeJoin.bevel,
    'round' => StrokeJoin.round,
    _ => parent.strokeJoin,
  };
  List<double>? dash = parent.dashArray;
  if (attrs.containsKey('stroke-dasharray')) {
    final nums = RegExp(r'[\d.]+')
        .allMatches(attrs['stroke-dasharray']!)
        .map((m) => double.parse(m.group(0)!))
        .toList();
    dash = nums.length >= 2 ? nums : null;
  }
  final matrix = _parseTransform(attrs['transform'], parent.matrix);
  return _StyleState(
    fill: fill,
    fillCurrentColor: fillCurrentColor,
    fillOpacity: fillOpacity,
    stroke: stroke,
    strokeCurrentColor: strokeCurrentColor,
    strokeOpacity: strokeOpacity,
    strokeWidth: strokeWidth,
    opacity: opacity,
    strokeCap: cap,
    strokeJoin: join,
    dashArray: dash,
    matrix: matrix,
  );
}

/// Parses an SVG string into a ready-to-paint [ParsedSvg].
ParsedSvg parseSvgString(
  String svg, {
  Color? defaultStroke,
  double defaultStrokeWidth = 1.6,
}) {
  Rect viewBox = const Rect.fromLTWH(0, 0, 24, 24);
  final ops = <_SvgDrawOp>[];
  final stack = <_StyleState>[
    _StyleState(stroke: defaultStroke, strokeWidth: defaultStrokeWidth),
  ];

  final tokenRe = RegExp(r'<(/?)([a-zA-Z0-9_-]+)([^>]*?)(/?)>');
  for (final m in tokenRe.allMatches(svg)) {
    final isClose = m.group(1) == '/';
    final tag = m.group(2)!.toLowerCase();
    final attrStr = m.group(3) ?? '';
    final isSelfClose = m.group(4) == '/';

    if (isClose) {
      if ((tag == 'g' || tag == 'svg') && stack.length > 1) {
        stack.removeLast();
      }
      continue;
    }

    final attrs = _parseAttrs(attrStr);
    final style = _mergeStyle(stack.last, attrs);

    if (tag == 'svg') {
      final vb = attrs['viewBox'];
      if (vb != null) {
        final nums = RegExp(r'[-+]?(?:\d+\.?\d*|\.\d+)')
            .allMatches(vb)
            .map((n) => double.parse(n.group(0)!))
            .toList();
        if (nums.length == 4) {
          viewBox = Rect.fromLTWH(nums[0], nums[1], nums[2], nums[3]);
        }
      } else {
        final w = double.tryParse(attrs['width'] ?? '') ?? 24;
        final h = double.tryParse(attrs['height'] ?? '') ?? 24;
        viewBox = Rect.fromLTWH(0, 0, w, h);
      }
      if (!isSelfClose) stack.add(style);
      continue;
    }

    if (tag == 'g') {
      if (!isSelfClose) stack.add(style);
      continue;
    }

    Path? path;
    switch (tag) {
      case 'path':
        final d = attrs['d'];
        if (d != null && d.isNotEmpty) path = _parsePathData(d);
      case 'circle':
        final cx = double.tryParse(attrs['cx'] ?? '0') ?? 0;
        final cy = double.tryParse(attrs['cy'] ?? '0') ?? 0;
        final r = double.tryParse(attrs['r'] ?? '0') ?? 0;
        if (r > 0) {
          path = Path()..addOval(Rect.fromCircle(center: Offset(cx, cy), radius: r));
        }
      case 'ellipse':
        final cx = double.tryParse(attrs['cx'] ?? '0') ?? 0;
        final cy = double.tryParse(attrs['cy'] ?? '0') ?? 0;
        final rx = double.tryParse(attrs['rx'] ?? '0') ?? 0;
        final ry = double.tryParse(attrs['ry'] ?? '0') ?? 0;
        if (rx > 0 && ry > 0) {
          path = Path()..addOval(Rect.fromCenter(center: Offset(cx, cy), width: rx * 2, height: ry * 2));
        }
      case 'rect':
        final x = double.tryParse(attrs['x'] ?? '0') ?? 0;
        final y = double.tryParse(attrs['y'] ?? '0') ?? 0;
        final w = double.tryParse(attrs['width'] ?? '0') ?? 0;
        final h = double.tryParse(attrs['height'] ?? '0') ?? 0;
        final rx = double.tryParse(attrs['rx'] ?? '0') ?? 0;
        final ry = double.tryParse(attrs['ry'] ?? '$rx') ?? rx;
        if (w > 0 && h > 0) {
          path = Path()
            ..addRRect(RRect.fromRectXY(Rect.fromLTWH(x, y, w, h), rx, ry));
        }
      case 'polygon':
      case 'polyline':
        final pts = RegExp(r'[-+]?(?:\d+\.?\d*|\.\d+)')
            .allMatches(attrs['points'] ?? '')
            .map((n) => double.parse(n.group(0)!))
            .toList();
        if (pts.length >= 4) {
          path = Path()..moveTo(pts[0], pts[1]);
          for (var i = 2; i + 1 < pts.length; i += 2) {
            path.lineTo(pts[i], pts[i + 1]);
          }
          if (tag == 'polygon') path.close();
        }
      case 'line':
        final x1 = double.tryParse(attrs['x1'] ?? '0') ?? 0;
        final y1 = double.tryParse(attrs['y1'] ?? '0') ?? 0;
        final x2 = double.tryParse(attrs['x2'] ?? '0') ?? 0;
        final y2 = double.tryParse(attrs['y2'] ?? '0') ?? 0;
        path = Path()
          ..moveTo(x1, y1)
          ..lineTo(x2, y2);
    }

    if (path != null) {
      final fAlpha = (style.fillOpacity * style.opacity).clamp(0.0, 1.0);
      final sAlpha = (style.strokeOpacity * style.opacity).clamp(0.0, 1.0);
      ops.add(_SvgDrawOp(
        path: path,
        fill: style.fill?.withValues(alpha: (style.fill!.a * fAlpha).clamp(0.0, 1.0)),
        fillCurrentColor: style.fillCurrentColor,
        stroke: style.stroke?.withValues(alpha: (style.stroke!.a * sAlpha).clamp(0.0, 1.0)),
        strokeCurrentColor: style.strokeCurrentColor,
        strokeWidth: style.strokeWidth,
        strokeCap: style.strokeCap,
        strokeJoin: style.strokeJoin,
        dashArray: style.dashArray,
        matrix: style.matrix?.storage,
      ));
    }
  }

  return ParsedSvg._(viewBox, ops);
}

/// Complete SVG path `d` parser supporting M/m, L/l, H/h, V/v, C/c, S/s, Q/q, T/t, A/a, Z/z.
/// Public access to the path-data parser (used by provider logos).
Path parseSvgPathData(String d) => _parsePathData(d);

Path _parsePathData(String d) {
  final path = Path();
  final tokens = RegExp(r'[a-zA-Z]|[-+]?(?:\d+\.\d+|\.\d+|\d+)(?:[eE][-+]?\d+)?')
      .allMatches(d)
      .map((m) => m.group(0)!)
      .toList();

  var i = 0;
  var cmd = '';
  var cx = 0.0, cy = 0.0;
  var sx = 0.0, sy = 0.0;
  var lastCtrlX = 0.0, lastCtrlY = 0.0;
  var lastCmd = '';

  bool isCmd(String s) => s.length == 1 && RegExp(r'[a-zA-Z]').hasMatch(s);
  double nextNum() => double.parse(tokens[i++]);
  // Arc flags are single digits and may be packed with what follows ("a.5.5 0 000 .975" = 0, 0, 0 .975).
  bool nextFlag() {
    final t = tokens[i];
    if (t.length > 1 && (t[0] == '0' || t[0] == '1')) {
      tokens[i] = t.substring(1);
      return t[0] == '1';
    }
    return nextNum() != 0;
  }

  while (i < tokens.length) {
    if (isCmd(tokens[i])) {
      cmd = tokens[i++];
    } else if (cmd == 'M') {
      cmd = 'L';
    } else if (cmd == 'm') {
      cmd = 'l';
    }
    switch (cmd) {
      case 'M':
      case 'm':
        final x = nextNum() + (cmd == 'm' ? cx : 0);
        final y = nextNum() + (cmd == 'm' ? cy : 0);
        path.moveTo(x, y);
        cx = sx = x;
        cy = sy = y;
      case 'L':
      case 'l':
        final x = nextNum() + (cmd == 'l' ? cx : 0);
        final y = nextNum() + (cmd == 'l' ? cy : 0);
        path.lineTo(x, y);
        cx = x;
        cy = y;
      case 'H':
      case 'h':
        final x = nextNum() + (cmd == 'h' ? cx : 0);
        path.lineTo(x, cy);
        cx = x;
      case 'V':
      case 'v':
        final y = nextNum() + (cmd == 'v' ? cy : 0);
        path.lineTo(cx, y);
        cy = y;
      case 'C':
      case 'c':
        final rel = cmd == 'c';
        final x1 = nextNum() + (rel ? cx : 0);
        final y1 = nextNum() + (rel ? cy : 0);
        final x2 = nextNum() + (rel ? cx : 0);
        final y2 = nextNum() + (rel ? cy : 0);
        final x = nextNum() + (rel ? cx : 0);
        final y = nextNum() + (rel ? cy : 0);
        path.cubicTo(x1, y1, x2, y2, x, y);
        lastCtrlX = x2;
        lastCtrlY = y2;
        cx = x;
        cy = y;
      case 'S':
      case 's':
        final rel = cmd == 's';
        final hasPrev = lastCmd == 'C' || lastCmd == 'c' || lastCmd == 'S' || lastCmd == 's';
        final x1 = hasPrev ? 2 * cx - lastCtrlX : cx;
        final y1 = hasPrev ? 2 * cy - lastCtrlY : cy;
        final x2 = nextNum() + (rel ? cx : 0);
        final y2 = nextNum() + (rel ? cy : 0);
        final x = nextNum() + (rel ? cx : 0);
        final y = nextNum() + (rel ? cy : 0);
        path.cubicTo(x1, y1, x2, y2, x, y);
        lastCtrlX = x2;
        lastCtrlY = y2;
        cx = x;
        cy = y;
      case 'Q':
      case 'q':
        final rel = cmd == 'q';
        final x1 = nextNum() + (rel ? cx : 0);
        final y1 = nextNum() + (rel ? cy : 0);
        final x = nextNum() + (rel ? cx : 0);
        final y = nextNum() + (rel ? cy : 0);
        path.quadraticBezierTo(x1, y1, x, y);
        lastCtrlX = x1;
        lastCtrlY = y1;
        cx = x;
        cy = y;
      case 'T':
      case 't':
        final rel = cmd == 't';
        final hasPrev = lastCmd == 'Q' || lastCmd == 'q' || lastCmd == 'T' || lastCmd == 't';
        final x1 = hasPrev ? 2 * cx - lastCtrlX : cx;
        final y1 = hasPrev ? 2 * cy - lastCtrlY : cy;
        final x = nextNum() + (rel ? cx : 0);
        final y = nextNum() + (rel ? cy : 0);
        path.quadraticBezierTo(x1, y1, x, y);
        lastCtrlX = x1;
        lastCtrlY = y1;
        cx = x;
        cy = y;
      case 'A':
      case 'a':
        final rel = cmd == 'a';
        final rx = nextNum();
        final ry = nextNum();
        final rot = nextNum();
        final largeArc = nextFlag();
        final sweep = nextFlag();
        final x = nextNum() + (rel ? cx : 0);
        final y = nextNum() + (rel ? cy : 0);
        path.arcToPoint(
          Offset(x, y),
          radius: Radius.elliptical(rx.abs(), ry.abs()),
          rotation: rot,
          largeArc: largeArc,
          clockwise: sweep,
        );
        cx = x;
        cy = y;
      case 'Z':
      case 'z':
        path.close();
        cx = sx;
        cy = sy;
      default:
        i++;
    }
    lastCmd = cmd;
  }
  return path;
}

/// Global in-memory cache of parsed SVG asset files so each pattern parses once per app lifetime.
class MihrabSvgCache {
  static final Map<String, ParsedSvg> _assetCache = {};
  static final Map<String, Future<ParsedSvg?>> _inflight = {};
  static final Map<String, ParsedSvg> _inlineCache = {};

  static ParsedSvg? getSync(String assetPath) => _assetCache[assetPath];

  static Future<ParsedSvg?> loadAsset(String assetPath) {
    final existing = _assetCache[assetPath];
    if (existing != null) return Future.value(existing);
    return _inflight.putIfAbsent(assetPath, () async {
      try {
        final raw = await rootBundle.loadString(assetPath);
        final parsed = parseSvgString(raw);
        _assetCache[assetPath] = parsed;
        return parsed;
      } catch (_) {
        return null;
      } finally {
        _inflight.remove(assetPath);
      }
    });
  }

  static ParsedSvg parseInlineIcon(String innerSvg) {
    return _inlineCache.putIfAbsent(
      innerSvg,
      () => parseSvgString(
        '<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="1.75" stroke-linecap="round" stroke-linejoin="round">$innerSvg</svg>',
        defaultStroke: const Color(0xFFFFFFFF),
        defaultStrokeWidth: 1.75,
      ),
    );
  }
}

/// Paints an exact SVG asset (`assets/patterns/<id>-<mode>-{page,card,book}.svg`) tiled seamlessly.
class MihrabTiledSvgPattern extends StatefulWidget {
  const MihrabTiledSvgPattern({
    super.key,
    required this.assetPath,
    this.tileSize = 98,
    this.opacity = 1.0,
  });

  final String assetPath;
  final double tileSize;
  final double opacity;

  @override
  State<MihrabTiledSvgPattern> createState() => _MihrabTiledSvgPatternState();
}

class _MihrabTiledSvgPatternState extends State<MihrabTiledSvgPattern> {
  static final Map<String, ui.ImageShader> _shaderCache = {};
  static final Set<String> _baking = {};

  ParsedSvg? _svg;
  ui.ImageShader? _shader;
  double _lastDpr = 1.0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, 2.0);
    if ((dpr - _lastDpr).abs() > 0.05) {
      _lastDpr = dpr;
      _ensureBaked();
    }
  }

  @override
  void didUpdateWidget(covariant MihrabTiledSvgPattern oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.assetPath != widget.assetPath) {
      _shader = null;
      _load();
    } else if (oldWidget.tileSize != widget.tileSize || oldWidget.opacity != widget.opacity) {
      _shader = null;
      _ensureBaked();
    }
  }

  String _cacheKey() =>
      '${widget.assetPath}|${widget.tileSize.round()}|${(widget.opacity * 100).round()}|${(_lastDpr * 10).round()}';

  void _ensureBaked() {
    final svg = _svg;
    if (svg == null || widget.tileSize <= 4 || widget.opacity <= 0) return;
    final key = _cacheKey();
    final existing = _shaderCache[key];
    if (existing != null) {
      if (_shader != existing && mounted) setState(() => _shader = existing);
      return;
    }
    if (_baking.contains(key)) return;
    _baking.add(key);

    final dpr = _lastDpr;
    final px = (widget.tileSize * dpr).round().clamp(16, 512);
    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder);
    canvas.scale(dpr, dpr);
    svg.paintTo(canvas, Size(widget.tileSize, widget.tileSize), opacity: widget.opacity);
    final pic = recorder.endRecording();
    pic.toImage(px, px).then((img) {
      pic.dispose();
      _baking.remove(key);
      if (_shaderCache.length >= 16) {
        final oldest = _shaderCache.keys.first;
        _shaderCache.remove(oldest);
      }
      final inv = 1.0 / dpr;
      final matrix = Float64List.fromList([
        inv, 0, 0, 0,
        0, inv, 0, 0,
        0, 0, 1, 0,
        0, 0, 0, 1,
      ]);
      final shader = ui.ImageShader(img, TileMode.repeated, TileMode.repeated, matrix);
      _shaderCache[key] = shader;
      if (mounted && _cacheKey() == key) {
        setState(() => _shader = shader);
      }
    }).catchError((_) {
      pic.dispose();
      _baking.remove(key);
    });
  }

  void _load() {
    final sync = MihrabSvgCache.getSync(widget.assetPath);
    if (sync != null) {
      _svg = sync;
      _ensureBaked();
      return;
    }
    MihrabSvgCache.loadAsset(widget.assetPath).then((parsed) {
      if (mounted && parsed != null) {
        setState(() => _svg = parsed);
        _ensureBaked();
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final svg = _svg;
    if (svg == null || widget.opacity <= 0) return const SizedBox.shrink();
    return IgnorePointer(
      child: RepaintBoundary(
        child: CustomPaint(
          painter: _TiledSvgPainter(
            svg: svg,
            tileSize: widget.tileSize,
            opacity: widget.opacity,
            shader: _shader,
          ),
        ),
      ),
    );
  }
}

class _TiledSvgPainter extends CustomPainter {
  _TiledSvgPainter({
    required this.svg,
    required this.tileSize,
    required this.opacity,
    this.shader,
  });

  final ParsedSvg svg;
  final double tileSize;
  final double opacity;
  final ui.ImageShader? shader;

  @override
  void paint(Canvas canvas, Size size) {
    if (tileSize <= 4) return;
    final s = shader;
    if (s != null) {
      // Single GPU-tiled draw call (>95% faster than vector tiling loops).
      canvas.drawRect(Offset.zero & size, Paint()..shader = s);
      return;
    }
    final recorder = ui.PictureRecorder();
    final tileCanvas = Canvas(recorder);
    svg.paintTo(tileCanvas, Size(tileSize, tileSize), opacity: opacity);
    final picture = recorder.endRecording();

    final cols = (size.width / tileSize).ceil() + 1;
    final rows = (size.height / tileSize).ceil() + 1;
    for (var r = 0; r < rows; r++) {
      for (var c = 0; c < cols; c++) {
        canvas.save();
        canvas.translate(c * tileSize, r * tileSize);
        canvas.drawPicture(picture);
        canvas.restore();
      }
    }
    picture.dispose();
  }

  @override
  bool shouldRepaint(covariant _TiledSvgPainter old) =>
      old.shader != shader || old.svg != svg || old.tileSize != tileSize || old.opacity != opacity;
}

/// Renders an exact 24×24 SVG icon (from Capacitor `adhkar-ui.js` or UI) crisply at any size/color.
class MihrabSvgIcon extends StatelessWidget {
  const MihrabSvgIcon({
    super.key,
    required this.innerSvg,
    this.size = 24,
    this.color,
    this.strokeWidth,
  });

  final String innerSvg;
  final double size;
  final Color? color;
  final double? strokeWidth;

  @override
  Widget build(BuildContext context) {
    final parsed = MihrabSvgCache.parseInlineIcon(innerSvg);
    final effectiveColor = color ?? IconTheme.of(context).color ?? const Color(0xFFFFFFFF);
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _SvgIconPainter(
          svg: parsed,
          color: effectiveColor,
          strokeWidth: strokeWidth,
        ),
      ),
    );
  }
}

class _SvgIconPainter extends CustomPainter {
  const _SvgIconPainter({
    required this.svg,
    required this.color,
    this.strokeWidth,
  });

  final ParsedSvg svg;
  final Color color;
  final double? strokeWidth;

  @override
  void paint(Canvas canvas, Size size) {
    svg.paintTo(canvas, size, overrideStroke: color, overrideStrokeWidth: strokeWidth);
  }

  @override
  bool shouldRepaint(covariant _SvgIconPainter old) =>
      old.svg != svg || old.color != color || old.strokeWidth != strokeWidth;
}

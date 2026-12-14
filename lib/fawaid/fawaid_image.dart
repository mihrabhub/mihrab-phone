// Shareable poster for saved benefits (fawaid), in the same ivory/gold style as the hadith image.
// One template, four heads: whole book/series, page range, audio lesson, and a quote.
import 'dart:ui' as ui;
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/svg_canvas.dart';
import 'fawaid_service.dart';

enum PosterHead { whole, range, lesson, quote }

class PosterPoint {
  const PosterPoint(this.text, {this.time = ''});
  final String text;
  final String time;
}

class FaidahPosterSpec {
  FaidahPosterSpec({
    required this.head,
    required this.title,
    required this.isBook,
    this.author = '',
    this.place = '',
    this.subPlace = '',
    this.quote = '',
    required this.points,
  });
  final PosterHead head;
  final String title;
  final bool isBook;
  final String author;

  /// Range: «من ص 12 إلى ص 20». Lesson: lesson title. Quote: «ص 45».
  final String place;

  /// Range: section title. Lesson: «من شرح …».
  final String subPlace;
  final String quote;
  final List<PosterPoint> points;
}

/// «من شرح X» without ever writing «شرح» twice.
String fromSharhOf(String title) {
  final t = title.trim();
  const starts = ['شرح', 'الشرح', 'تعليق', 'التعليق', 'التعليقات', 'تعليقات', 'الإيضاح', 'التوضيح', 'حاشية'];
  for (final s in starts) {
    if (t.startsWith('$s ') || t == s) return 'من $t';
  }
  return 'من شرح $t';
}

String _pageLabel(Faidah f, {bool to = false}) {
  final l = to ? f.pageToLabel : f.pageFromLabel;
  return l.isEmpty ? '${(to ? f.pageTo : f.pageFrom) + 1}' : l;
}

String rangePlaceOf(Faidah f) {
  final a = _pageLabel(f), b = _pageLabel(f, to: true);
  return f.pageTo > f.pageFrom && a != b ? 'من ص $a إلى ص $b' : 'ص $a';
}

String lessonPlaceOf(Faidah f) => f.chapterTitle.trim().isNotEmpty
    ? 'الدرس ${f.chapter + 1} — ${f.chapterTitle.trim()}'
    : 'الدرس ${f.chapter + 1}';

enum _Ratio { story, portrait, square, wide }

extension on _Ratio {
  String get label => switch (this) {
        _Ratio.story => '9:16',
        _Ratio.portrait => '4:5',
        _Ratio.square => '1:1',
        _Ratio.wide => '16:9',
      };
  String get hint => switch (this) {
        _Ratio.story => 'حالة / ستوري',
        _Ratio.portrait => 'منشور',
        _Ratio.square => 'مربع',
        _Ratio.wide => 'عرضي',
      };
  Size get canvas => switch (this) {
        _Ratio.story => const Size(360, 640),
        _Ratio.portrait => const Size(360, 450),
        _Ratio.square => const Size(360, 360),
        _Ratio.wide => const Size(640, 360),
      };
}

const _ink = Color(0xFF183E33);
const _gold = Color(0xFFC3AA73);
const _goldDeep = Color(0xFFAA8A4C);
const _muted = Color(0xFF7F775F);

_Ratio _lastRatio = _Ratio.story;

Future<void> showFaidahPoster(BuildContext context, FaidahPosterSpec spec) {
  if (spec.points.isEmpty && spec.quote.isEmpty) {
    showMihrabFeedback(context, 'لا توجد فوائد لإنشاء صورة.');
    return Future.value();
  }
  return showDialog<void>(context: context, builder: (_) => _PosterDialog(spec: spec));
}

class _PosterDialog extends StatefulWidget {
  const _PosterDialog({required this.spec});
  final FaidahPosterSpec spec;
  @override
  State<_PosterDialog> createState() => _PosterDialogState();
}

class _PosterDialogState extends State<_PosterDialog> {
  static const _channel = MethodChannel('mihrab/platform');
  final _key = GlobalKey();
  bool _busy = false;
  bool _showRatios = false;
  bool _showPick = false;
  _Ratio _ratio = _lastRatio;
  late final List<bool> _on = List.filled(widget.spec.points.length, true);

  static final ParsedSvg _sprig = parseSvgString(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 112 26" fill="none">'
    '<path d="M2 13h25m58 0h25M26 13Q40 13 49 3L56 13 49 23Q40 13 26 13ZM86 13Q72 13 63 3L56 13 63 23Q72 13 86 13ZM33 13Q43 9 49 13Q43 17 33 13ZM79 13Q69 9 63 13Q69 17 79 13Z" stroke="#AA8A4C" stroke-width="1.35" stroke-linejoin="round"/>'
    '<circle cx="56" cy="13" r="2" fill="#AA8A4C"/>'
    '</svg>',
  );
  static final ParsedSvg _arch = parseSvgString(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 60" fill="none">'
    '<path d="M6 57V28c0-12 12-15 18-24 6 9 18 12 18 24v29M2 57h44M15 57V30c0-6 6-9 9-13 3 4 9 7 9 13v27" stroke="#AA8A4C" stroke-width="1.9"/>'
    '</svg>',
  );

  FaidahPosterSpec get s => widget.spec;
  List<PosterPoint> get _points => [
        for (var i = 0; i < s.points.length; i++)
          if (_on[i]) s.points[i],
      ];

  // ------------------------------------------------------------------ capture
  Future<void> _run(String method, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final boundary = _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('no boundary');
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final res = await _channel.invokeMethod<bool>(method, {
        'bytes': data!.buffer.asUint8List(),
        'filename': 'mihrab-fawaid-${DateTime.now().millisecondsSinceEpoch}.png',
      });
      if (mounted) showMihrabFeedback(context, res == true ? ok : 'تعذّر إنشاء الصورة.');
    } catch (_) {
      if (mounted) showMihrabFeedback(context, 'تعذّر إنشاء الصورة.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ------------------------------------------------------------------ poster pieces
  Widget _crown(double k, {bool withName = false}) {
    Widget sprig() => Opacity(
          opacity: 0.72,
          child: SizedBox(width: 44 * k, height: 11 * k, child: CustomPaint(painter: _SvgPainter(_sprig))),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        sprig(),
        SizedBox(width: 8 * k),
        SizedBox(width: 19 * k, height: 24 * k, child: CustomPaint(painter: _SvgPainter(_arch))),
        if (withName) ...[
          SizedBox(width: 6 * k),
          Text('محراب',
              style: TextStyle(fontFamily: kFontDisplay, color: const Color(0xFF406758), fontSize: 14 * k, fontWeight: FontWeight.w600)),
        ],
        SizedBox(width: 8 * k),
        Transform.flip(flipX: true, child: sprig()),
      ],
    );
  }

  Widget _brand(double k, {bool subtitle = true}) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text('محراب',
              style: TextStyle(fontFamily: kFontDisplay, color: const Color(0xFF406758), fontSize: 13 * k, fontWeight: FontWeight.w600)),
          if (subtitle)
            Text('فوائد وتقييدات',
                style: TextStyle(fontFamily: kFontDisplay, color: const Color(0xFF8B7446), fontSize: 10.5 * k)),
        ],
      );

  Widget _diamond() => Center(
        child: SizedBox(
          width: 82,
          height: 8,
          child: Stack(alignment: Alignment.center, children: [
            Container(height: 0.8, color: const Color(0x88BBA36C)),
            Transform.rotate(angle: 0.785398, child: Container(width: 4.5, height: 4.5, color: const Color(0xFFB49A62))),
          ]),
        ),
      );

  /// The book title inside a gold oval.
  Widget _oval(String text, double size, {int lines = 2}) => Container(
        padding: EdgeInsets.symmetric(horizontal: size * 1.1, vertical: size * 0.38),
        decoration: BoxDecoration(
          color: const Color(0xFFF1E9D3),
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: _gold, width: 1.1),
        ),
        child: Text(
          text,
          textAlign: TextAlign.center,
          maxLines: lines,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(fontFamily: kFontDisplay, color: _ink, fontSize: size, fontWeight: FontWeight.w700, height: 1.35),
        ),
      );

  /// A framed place label (page range / lesson) with an icon sitting on its top edge.
  Widget _placeFrame(IconData icon, String main, String sub, double k) => Padding(
        padding: EdgeInsets.only(top: 11 * k),
        child: Stack(
          clipBehavior: Clip.none,
          alignment: Alignment.topCenter,
          children: [
            Container(
              width: double.infinity,
              padding: EdgeInsets.fromLTRB(12, 14 * k, 12, 8 * k),
              decoration: BoxDecoration(
                color: const Color(0x66FFFDF6),
                borderRadius: BorderRadius.circular(9),
                border: Border.all(color: const Color(0x99BCA367), width: 0.9),
              ),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(main,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontFamily: kFontDisplay, color: _ink, fontSize: 13 * k, fontWeight: FontWeight.w700, height: 1.4)),
                if (sub.isNotEmpty)
                  Text(sub,
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontFamily: kFontDisplay, color: const Color(0xFF85764F), fontSize: 10.5 * k, height: 1.4)),
              ]),
            ),
            Positioned(
              top: -11 * k,
              child: Container(
                padding: EdgeInsets.all(4 * k),
                decoration: BoxDecoration(
                  color: const Color(0xFFF8F3E6),
                  shape: BoxShape.circle,
                  border: Border.all(color: _gold, width: 1),
                ),
                child: Icon(icon, size: 13 * k, color: _goldDeep),
              ),
            ),
          ],
        ),
      );

  Widget _quoteBlock(double maxSize) {
    const patch = Color(0xFFF7F1E2);
    Widget mark(bool open) => Container(
          color: patch,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: Transform.flip(
            flipX: !open,
            flipY: !open,
            child: const Icon(Icons.format_quote_rounded, size: 26, color: _goldDeep),
          ),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Positioned.fill(
            child: Container(
              decoration: BoxDecoration(
                color: patch,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: _gold, width: 1.1),
              ),
            ),
          ),
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: const Color(0x66C3AA73), width: 0.7),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            child: _FitText(
              text: s.quote,
              maxSize: maxSize,
              minSize: 9,
              style: const TextStyle(fontFamily: kFontDisplay, color: _ink, height: 1.8),
            ),
          ),
          PositionedDirectional(top: -14, start: 14, child: mark(true)),
          PositionedDirectional(bottom: -14, end: 14, child: mark(false)),
        ],
      ),
    );
  }

  /// «الفوائد» between two sprigs.
  Widget _pointsTitle(double k) {
    Widget sprig() => Opacity(
          opacity: 0.7,
          child: SizedBox(width: 38 * k, height: 10 * k, child: CustomPaint(painter: _SvgPainter(_sprig))),
        );
    return Row(mainAxisAlignment: MainAxisAlignment.center, children: [
      sprig(),
      SizedBox(width: 8 * k),
      Text('الفوائد',
          style: TextStyle(fontFamily: kFontDisplay, color: _goldDeep, fontSize: 15 * k, fontWeight: FontWeight.w700)),
      SizedBox(width: 8 * k),
      Transform.flip(flipX: true, child: sprig()),
    ]);
  }

  Widget _footer({bool source = true}) {
    const small = TextStyle(fontFamily: kFontDisplay, color: _muted, fontSize: 9.2);
    final src = [s.title, if (s.author.isNotEmpty) s.author].join(' — ');
    return Container(
      padding: const EdgeInsets.only(top: 7),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x66BBA36C), width: 0.8))),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        if (source)
          Text('المصدر: $src',
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: small.copyWith(color: const Color(0xFF65705B))),
        const Text('محراب  •  فوائد وتقييدات', textAlign: TextAlign.center, style: small),
      ]),
    );
  }

  /// The head of the poster: changes with the kind.
  Widget _head(double k) {
    switch (s.head) {
      case PosterHead.whole:
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: _oval(s.title, 19 * k, lines: 3)),
          if (s.author.isNotEmpty) ...[
            SizedBox(height: 6 * k),
            Text(s.author,
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: kFontDisplay, color: const Color(0xFF85764F), fontSize: 12 * k)),
          ],
        ]);
      case PosterHead.range:
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: _oval(s.title, 14 * k)),
          SizedBox(height: 4 * k),
          _placeFrame(Icons.menu_book_rounded, s.place, s.subPlace, k),
        ]);
      case PosterHead.lesson:
        return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: _oval(s.title, 15 * k)),
          SizedBox(height: 6 * k),
          _placeFrame(Icons.headphones_rounded, s.place, s.author.isEmpty ? '' : 'للشيخ ${s.author}', k),
        ]);
      case PosterHead.quote:
        return const SizedBox.shrink();
    }
  }

  Widget _quoteRef() => Text(
        '${s.title}${s.place.isNotEmpty ? '  ·  ${s.place}' : ''}',
        textAlign: TextAlign.center,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(fontFamily: kFontDisplay, color: Color(0xFF85764F), fontSize: 11),
      );

  /// Points area, or quote + points for a quote poster.
  Widget _body(double fs, double quoteMax, double k) {
    final pts = _points;
    final more = s.isBook ? 'في الكتاب' : 'في الشرح';
    Widget pointsArea() => Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _pointsTitle(k),
          SizedBox(height: 10 * k),
          Flexible(child: _PointsFit(points: pts, maxFont: fs * 1.55, minFont: fs * 0.85, moreWhere: more)),
        ]);
    if (s.head != PosterHead.quote) {
      return pts.isEmpty ? const SizedBox.shrink() : pointsArea();
    }
    return Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Flexible(flex: 3, child: _quoteBlock(quoteMax)),
      const SizedBox(height: 6),
      _quoteRef(),
      if (pts.isNotEmpty) ...[
        const SizedBox(height: 10),
        Flexible(flex: 2, child: pointsArea()),
      ],
    ]);
  }

  Widget _sheet(EdgeInsets padding, Widget child) => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment.topCenter, radius: 1.2, colors: [Color(0xFFFCF9F1), Color(0xFFF3EDDD)]),
        ),
        child: Stack(children: [
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.all(9),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(10), border: Border.all(color: _gold, width: 1.2)),
            ),
          ),
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.all(13),
              decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7), border: Border.all(color: const Color(0x55C3AA73), width: 0.7)),
            ),
          ),
          Positioned.fill(
            child: Padding(padding: padding, child: Directionality(textDirection: TextDirection.rtl, child: child)),
          ),
        ]),
      );

  Widget _poster(_Ratio r) {
    switch (r) {
      case _Ratio.story:
      case _Ratio.portrait:
      case _Ratio.square:
        final k = r == _Ratio.story ? 1.1 : (r == _Ratio.portrait ? 1.0 : 0.9);
        final compact = r == _Ratio.square;
        return _sheet(
          r == _Ratio.story
              ? const EdgeInsets.fromLTRB(28, 32, 28, 24)
              : compact
                  ? const EdgeInsets.fromLTRB(24, 22, 24, 18)
                  : const EdgeInsets.fromLTRB(26, 26, 26, 20),
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (compact)
              ...[Center(child: _crown(0.8)), const SizedBox(height: 2), _brand(0.95, subtitle: false)]
            else ...[
              Center(child: _crown(k)),
              SizedBox(height: 4 * k),
              _brand(k),
              SizedBox(height: 8 * k),
              _diamond(),
            ],
            SizedBox(height: s.head == PosterHead.quote ? 4 : 12 * k),
            Expanded(
              child: s.head == PosterHead.quote
                  ? _body(r == _Ratio.story ? 13 : 12, r == _Ratio.story ? 25 : 19, compact ? 0.9 : k)
                  : Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _head(compact ? 0.9 : k),
                      SizedBox(height: 22 * k),
                      Flexible(child: _body(r == _Ratio.story ? 13 : 12, 17, compact ? 0.9 : k)),
                    ]),
            ),
            const SizedBox(height: 10),
            _footer(source: s.head != PosterHead.quote || !compact),
          ]),
        );
      case _Ratio.wide:
        return _sheet(
          const EdgeInsets.fromLTRB(26, 24, 26, 22),
          Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 196,
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Center(child: _crown(0.9)),
                const SizedBox(height: 3),
                _brand(1),
                const SizedBox(height: 10),
                if (s.head != PosterHead.quote) ...[_head(0.9), const Spacer()]
                else if (_points.isNotEmpty) ...[
                  _diamond(),
                  const SizedBox(height: 8),
                  Expanded(
                    child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      _pointsTitle(0.85),
                      const SizedBox(height: 6),
                      Flexible(child: _PointsFit(points: _points, maxFont: 15, minFont: 10, moreWhere: 'في الكتاب')),
                    ]),
                  ),
                  const SizedBox(height: 8),
                ] else
                  const Spacer(),
                _footer(),
              ]),
            ),
            Container(width: 0.8, margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6), color: const Color(0x66BBA36C)),
            Expanded(
              child: s.head == PosterHead.quote
                  ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                      Flexible(child: _quoteBlock(19)),
                      const SizedBox(height: 6),
                      _quoteRef(),
                    ])
                  : _body(12, 17, 0.9),
            ),
          ]),
        );
    }
  }

  // ------------------------------------------------------------------ dialog
  Widget _chip(MihrabPalette p, {required bool on, required VoidCallback onTap, required Widget child}) => Material(
        color: on ? p.accentPrimary.withValues(alpha: 0.16) : p.bgPrimary.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(13),
          side: BorderSide(color: on ? p.accentPrimary : p.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9), child: child),
        ),
      );

  Widget _ratioPicker(MihrabPalette p) => Padding(
        padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
        child: Row(children: [
          for (final r in _Ratio.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: _chip(
                  p,
                  on: r == _ratio,
                  onTap: () => setState(() {
                    _ratio = r;
                    _lastRatio = r; // picker stays open until its button is pressed again
                  }),
                  child: Column(children: [
                    SizedBox(
                      height: 26,
                      child: Center(
                        child: Container(
                          width: r.canvas.width >= r.canvas.height ? 28 : 28 * r.canvas.width / r.canvas.height,
                          height: r.canvas.width >= r.canvas.height ? 28 * r.canvas.height / r.canvas.width : 24,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(3),
                            border: Border.all(color: r == _ratio ? p.accentPrimary : p.textSecondary, width: 1.4),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(r.label,
                        textDirection: TextDirection.ltr,
                        style: TextStyle(
                            color: r == _ratio ? p.accentPrimary : p.textPrimary, fontSize: 12, fontWeight: FontWeight.w700)),
                    Text(r.hint, style: TextStyle(color: p.textSecondary, fontSize: 9.5)),
                  ]),
                ),
              ),
            ),
        ]),
      );

  Widget _pointPicker(MihrabPalette p) => ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 190),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
          shrinkWrap: true,
          children: [
            for (var i = 0; i < s.points.length; i++)
              CheckboxListTile(
                dense: true,
                visualDensity: VisualDensity.compact,
                contentPadding: EdgeInsets.zero,
                activeColor: p.accentPrimary,
                controlAffinity: ListTileControlAffinity.leading,
                value: _on[i],
                onChanged: (v) => setState(() => _on[i] = v ?? false),
                title: Text(
                  '${s.points[i].time.isNotEmpty ? '${s.points[i].time}  ' : ''}${s.points[i].text}',
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: p.textPrimary, fontSize: 13),
                ),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final canvas = _ratio.canvas;
    final title = switch (s.head) {
      PosterHead.whole => s.isBook ? 'صورة فوائد الكتاب' : 'صورة فوائد الشرح',
      PosterHead.range => 'صورة فوائد الصفحات',
      PosterHead.lesson => 'صورة فوائد الدرس',
      PosterHead.quote => 'صورة الاقتباس',
    };
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 760),
        child: Container(
          decoration: BoxDecoration(
            color: p.bgSecondary,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
              child: Row(children: [
                Expanded(child: Text(title, style: mihrabDisplayStyle(context, fontSize: 18, color: p.accentPrimary))),
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('إغلاق', style: TextStyle(color: p.textPrimary)),
                ),
              ]),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(
                  child: AspectRatio(
                    aspectRatio: canvas.width / canvas.height,
                    child: FittedBox(
                      child: RepaintBoundary(
                        key: _key,
                        child: SizedBox.fromSize(
                          size: canvas,
                          child: MediaQuery(
                            data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                            child: _poster(_ratio),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            if (_showRatios) _ratioPicker(p),
            if (_showPick) _pointPicker(p),
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: p.borderSubtle))),
              child: Row(children: [
                Material(
                  color: p.accentPrimary,
                  borderRadius: BorderRadius.circular(13),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _busy ? null : () => _run('saveImageToGallery', 'حُفظت الصورة في المعرض.'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Text('تحميل',
                          style: TextStyle(color: p.onAccent, fontSize: 13.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _chip(p,
                    on: false,
                    onTap: () => _busy ? null : _run('copyImageToClipboard', 'نُسخت الصورة.'),
                    child: Text('نسخ', style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600))),
                const Spacer(),
                if (s.points.length > 1) ...[
                  _chip(p,
                      on: _showPick,
                      onTap: () => setState(() {
                            _showPick = !_showPick;
                            _showRatios = false;
                          }),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.checklist_rounded, size: 17, color: p.textPrimary),
                        const SizedBox(width: 4),
                        Text('${_points.length}/${s.points.length}',
                            style: TextStyle(color: p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ])),
                  const SizedBox(width: 6),
                ],
                _chip(p,
                    on: _showRatios,
                    onTap: () => setState(() {
                          _showRatios = !_showRatios;
                          _showPick = false;
                        }),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(Icons.aspect_ratio_rounded, size: 17, color: p.textPrimary),
                      const SizedBox(width: 4),
                      Text(_ratio.label,
                          textDirection: TextDirection.ltr,
                          style: TextStyle(color: p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ])),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// Numbered points: picks the largest font that fits them all, else as many as fit + «و N فوائد أخرى».
class _PointsFit extends StatelessWidget {
  const _PointsFit({required this.points, required this.maxFont, required this.minFont, required this.moreWhere});
  final List<PosterPoint> points;
  final double maxFont;
  final double minFont;
  final String moreWhere;

  static const _gap = 9.0;
  static const _moreH = 18.0;

  static String _ar(int n) => n.toString().split('').map((c) => '٠١٢٣٤٥٦٧٨٩'[int.parse(c)]).join();

  TextStyle _style(double fs) => TextStyle(fontFamily: kFontDisplay, color: _ink, fontSize: fs, height: 1.65);
  double _medal(double fs) => fs * 1.45;

  double _h(PosterPoint pt, double fs, double w) {
    final tp = TextPainter(
      text: TextSpan(text: pt.text, style: _style(fs)),
      textDirection: TextDirection.rtl,
    )..layout(maxWidth: w - _medal(fs) - 8);
    final h = tp.height + (pt.time.isEmpty ? 0 : fs * 1.15);
    tp.dispose();
    return h;
  }

  double _total(double fs, double w, int n) {
    var t = 0.0;
    for (var i = 0; i < n; i++) {
      t += _h(points[i], fs, w) + (i == 0 ? 0 : _gap * 2 + 1);
    }
    return t;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      // 1) Largest font at which every point fits.
      double? fs;
      if (_total(maxFont, w, points.length) <= c.maxHeight) {
        fs = maxFont;
      } else if (_total(minFont, w, points.length) <= c.maxHeight) {
        var lo = minFont, hi = maxFont;
        for (var i = 0; i < 10; i++) {
          final mid = (lo + hi) / 2;
          if (_total(mid, w, points.length) <= c.maxHeight) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        fs = lo;
      }
      var count = points.length;
      var maxLinesFirst = 0;
      if (fs == null) {
        // 2) Not all fit even small: as many as fit, then a «more» line.
        fs = minFont;
        count = 0;
        while (count < points.length && _total(fs, w, count + 1) <= c.maxHeight - _moreH) {
          count++;
        }
        if (count == 0) {
          count = 1;
          maxLinesFirst = ((c.maxHeight - _moreH - (points[0].time.isEmpty ? 0 : fs * 1.15)) / (fs * 1.65)).floor().clamp(1, 40);
        }
      }
      final rest = points.length - count;
      final f = fs;
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < count; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: _gap),
                child: SizedBox(height: 1, child: CustomPaint(painter: _DotsPainter())),
              ),
            _row(i, f, maxLines: maxLinesFirst > 0 ? maxLinesFirst : null),
          ],
          if (rest > 0)
            SizedBox(
              height: _moreH,
              child: Align(
                alignment: Alignment.bottomCenter,
                child: Text('و${_arabicCount(rest)} $moreWhere',
                    style: const TextStyle(fontFamily: kFontDisplay, color: _muted, fontSize: 10)),
              ),
            ),
        ],
      );
    });
  }

  static String _arabicCount(int n) => switch (n) {
        1 => 'فائدة أخرى',
        2 => 'فائدتان أخريان',
        < 11 => '${_ar(n)} فوائد أخرى',
        _ => '${_ar(n)} فائدة أخرى',
      };

  Widget _row(int i, double fs, {int? maxLines}) {
    final pt = points[i];
    final m = _medal(fs);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Container(
        width: m,
        height: m,
        margin: EdgeInsets.only(top: fs * 0.2),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          color: const Color(0xFFF1E7CC),
          border: Border.all(color: _gold, width: 1),
        ),
        child: Text(_ar(i + 1),
            style: TextStyle(fontFamily: kFontDisplay, color: _goldDeep, fontSize: fs * 0.78, fontWeight: FontWeight.w700, height: 1.1)),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
          if (pt.time.isNotEmpty)
            Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.schedule_rounded, size: fs * 0.78, color: _goldDeep),
              const SizedBox(width: 3),
              Text(pt.time,
                  textDirection: TextDirection.ltr,
                  style: TextStyle(color: _goldDeep, fontSize: fs * 0.72, fontWeight: FontWeight.w700, height: 1.5)),
            ]),
          Text(pt.text, maxLines: maxLines, overflow: maxLines == null ? null : TextOverflow.ellipsis, style: _style(fs)),
        ]),
      ),
    ]);
  }
}

class _DotsPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()..color = const Color(0x99BBA36C);
    final cx = size.width / 2;
    final half = size.width * 0.38;
    for (var x = cx - half; x <= cx + half; x += 5) {
      canvas.drawCircle(Offset(x, 0.5), 0.75, paint);
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _FitText extends StatelessWidget {
  const _FitText({required this.text, required this.style, required this.maxSize, required this.minSize});
  final String text;
  final TextStyle style;
  final double maxSize;
  final double minSize;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      bool fits(double size) {
        final tp = TextPainter(
          text: TextSpan(text: text, style: style.copyWith(fontSize: size)),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: c.maxWidth);
        final ok = tp.height <= c.maxHeight;
        tp.dispose();
        return ok;
      }

      var best = minSize;
      if (fits(maxSize)) {
        best = maxSize;
      } else if (fits(minSize)) {
        var lo = minSize, hi = maxSize;
        for (var i = 0; i < 10; i++) {
          final mid = (lo + hi) / 2;
          if (fits(mid)) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        best = lo;
      }
      return ClipRect(
        child: Text(text, textAlign: TextAlign.center, textDirection: TextDirection.rtl, style: style.copyWith(fontSize: best)),
      );
    });
  }
}

class _SvgPainter extends CustomPainter {
  const _SvgPainter(this.svg);
  final ParsedSvg svg;
  @override
  void paint(Canvas canvas, Size size) => svg.paintTo(canvas, size);
  @override
  bool shouldRepaint(covariant _SvgPainter old) => old.svg != svg;
}

@visibleForTesting
Widget buildFaidahPosterDialog(FaidahPosterSpec spec) => _PosterDialog(spec: spec);

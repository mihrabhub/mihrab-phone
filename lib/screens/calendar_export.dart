// One Hijri month of prayer times as an A4 sheet, in the app's ivory and gold image style (the same paper, double
// gold frame, arch crown and footer as the hadith and fawaid images). The same sheet is the image and the PDF page.
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/svg_canvas.dart';

const _ink = Color(0xFF183E33);
const _gold = Color(0xFFC3AA73);
const _goldDeep = Color(0xFFAA8A4C);
const _muted = Color(0xFF7F775F);

/// A4 in points.
const calendarSheetSize = Size(595, 842);

class CalendarSheetRow {
  const CalendarSheetRow({required this.hijri, required this.gregorian, required this.weekday, required this.times, this.friday = false});
  final String hijri, gregorian, weekday;
  final List<String> times;
  final bool friday;
}

class CalendarSheet extends StatelessWidget {
  const CalendarSheet({
    super.key,
    required this.direction,
    required this.title,
    required this.subtitle,
    required this.columns,
    required this.rows,
    required this.note,
    required this.brandLine,
  });

  final TextDirection direction;
  final String title, subtitle, note, brandLine;

  /// Hijri day, Gregorian date, weekday, then the six times.
  final List<String> columns;
  final List<CalendarSheetRow> rows;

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

  Widget _crown() {
    Widget sprig() => Opacity(opacity: .72, child: SizedBox(width: 48, height: 12, child: CustomPaint(painter: _Svg(_sprig))));
    return Row(mainAxisSize: MainAxisSize.min, children: [
      sprig(),
      const SizedBox(width: 8),
      SizedBox(width: 20, height: 25, child: CustomPaint(painter: _Svg(_arch))),
      const SizedBox(width: 8),
      Transform.flip(flipX: true, child: sprig()),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    const base = TextStyle(fontFamily: kFontDisplay, color: _ink, decoration: TextDecoration.none);
    final rowH = ((560) / rows.length.clamp(28, 31)).clamp(16.0, 19.5);
    final flex = [10, 13, 13, 12, 12, 12, 12, 12, 12];
    Widget line(List<String> cells, TextStyle style) => Row(children: [
          for (var i = 0; i < cells.length; i++)
            Expanded(
              flex: flex[i],
              child: Center(
                child: FittedBox(fit: BoxFit.scaleDown, child: Text(cells[i], maxLines: 1, style: style)),
              ),
            ),
        ]);

    return Directionality(
      textDirection: direction,
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: RadialGradient(center: Alignment.topCenter, radius: 1.2, colors: [Color(0xFFFCF9F1), Color(0xFFF3EDDD)]),
        ),
        child: Stack(children: [
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.all(14),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(12), border: Border.all(color: _gold, width: 1.3)),
            ),
          ),
          Positioned.fill(
            child: Container(
              margin: const EdgeInsets.all(19),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(9), border: Border.all(color: const Color(0x55C3AA73), width: .8)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(36, 30, 36, 26),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Center(child: _crown()),
              const SizedBox(height: 3),
              Text('محراب', textAlign: TextAlign.center, style: base.copyWith(color: const Color(0xFF406758), fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Center(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 26, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF1E9D3),
                    borderRadius: BorderRadius.circular(999),
                    border: Border.all(color: _gold, width: 1.1),
                  ),
                  child: Text(title, style: base.copyWith(fontSize: 19, fontWeight: FontWeight.w700)),
                ),
              ),
              const SizedBox(height: 5),
              Text(subtitle, textAlign: TextAlign.center, style: base.copyWith(color: _muted, fontSize: 11)),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.symmetric(vertical: 6),
                decoration: BoxDecoration(
                  color: const Color(0xFFEFE5CB),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: const Color(0x99BCA367), width: .8),
                ),
                child: line(columns, base.copyWith(color: _goldDeep.withValues(alpha: 1), fontSize: 10.5, fontWeight: FontWeight.w700)),
              ),
              for (var i = 0; i < rows.length; i++)
                Container(
                  height: rowH,
                  decoration: BoxDecoration(
                    color: rows[i].friday ? const Color(0x33C3AA73) : (i.isOdd ? const Color(0x66FFFDF6) : null),
                    border: const Border(bottom: BorderSide(color: Color(0x40BBA36C), width: .5)),
                  ),
                  child: line(
                    [rows[i].hijri, rows[i].gregorian, rows[i].weekday, ...rows[i].times],
                    base.copyWith(
                      fontSize: 10.5,
                      fontWeight: rows[i].friday ? FontWeight.w700 : FontWeight.w500,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.only(top: 7),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: Color(0x66BBA36C), width: .8))),
                child: Column(children: [
                  Text(note, textAlign: TextAlign.center, style: base.copyWith(color: const Color(0xFF65705B), fontSize: 9.5)),
                  Text(brandLine, textAlign: TextAlign.center, style: base.copyWith(color: _muted, fontSize: 9.5)),
                ]),
              ),
            ]),
          ),
        ]),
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
  bool shouldRepaint(covariant _Svg old) => old.svg != svg;
}

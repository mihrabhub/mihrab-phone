// The Hijri calendar with the prayer times: Umm al-Qura with the local shifts applied (the app's own calendar),
// month by month for this Hijri year and the next, each day with its six times. A month is saved (straight into
// Downloads) or shared as a PDF page, an image or a CSV file.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hijri.dart';
import '../core/hijri_sync.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/file_export.dart';
import 'calendar_export.dart';

const _ids = ['fajr', 'sunrise', 'dhuhr', 'asr', 'maghrib', 'isha'];

Future<void> openHijriCalendar(BuildContext context, AppState state) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => HijriCalendarPage(state: state)));

class HijriCalendarPage extends StatefulWidget {
  const HijriCalendarPage({super.key, required this.state});
  final AppState state;
  @override
  State<HijriCalendarPage> createState() => _HijriCalendarPageState();
}

class _Row {
  const _Row(this.hijri, this.date, this.times);
  final int hijri;
  final DateTime date;
  final Map<String, String> times;
}

class _HijriCalendarPageState extends State<HijriCalendarPage> {
  late final HijriCalendar cal = hijriCalendarOf(widget.state);
  late final HijriDate? today = cal.of(DateTime.now());
  late final int firstYear = today?.year ?? 1448;
  late int year = today?.year ?? 1448, month = today?.month ?? 1;
  final _cache = <String, List<_Row>>{};

  int get _index => (year - firstYear) * 12 + month - 1;

  void _move(int d) {
    final i = (_index + d).clamp(0, 23);
    setState(() {
      year = firstYear + i ~/ 12;
      month = i % 12 + 1;
    });
  }

  List<_Row> _rows() => _cache.putIfAbsent('$year-$month', () {
        final start = cal.monthStart(year, month);
        if (start == null) return const [];
        final out = <_Row>[];
        for (var d = 0; d < cal.monthLength(year, month); d++) {
          final g = DateTime(start.year, start.month, start.day + d);
          final prayers = (widget.state.dayAt(g)?['prayers'] as List?) ?? const [];
          out.add(_Row(d + 1, g, {
            for (final p in prayers)
              if (p is Map) '${p['id']}': '${p['time24'] ?? ''}',
          }));
        }
        return out;
      });

  String _names(MihrabI18n i18n, String id) => switch (id) {
        'fajr' => i18n.tr('الفجر', 'Fajr'),
        'sunrise' => i18n.tr('الشروق', 'Sunrise'),
        'dhuhr' => i18n.tr('الظهر', 'Dhuhr'),
        'asr' => i18n.tr('العصر', 'Asr'),
        'maghrib' => i18n.tr('المغرب', 'Maghrib'),
        _ => i18n.tr('العشاء', 'Isha'),
      };

  String _title() => '${hijriMonthNames[month - 1]} $year';

  String _two(int n) => n.toString().padLeft(2, '0');
  String _fileName(ExportFormat f) => 'mihrab-calendar-$year-${_two(month)}.${f.ext}';

  List<String> _weekdays(MihrabI18n i18n) =>
      i18n.tr('الاثنين الثلاثاء الأربعاء الخميس الجمعة السبت الأحد', 'Monday Tuesday Wednesday Thursday Friday Saturday Sunday').split(' ');

  /// The month's file in the chosen format.
  Future<Uint8List> _build(BuildContext context, MihrabI18n i18n, ExportFormat f) async {
    final rows = _rows();
    final days = _weekdays(i18n);
    String greg(DateTime d) => '${d.year}-${_two(d.month)}-${_two(d.day)}';
    if (f == ExportFormat.csv) {
      return csvBytes([
        [i18n.tr('التاريخ الهجري', 'Hijri date'), i18n.tr('التاريخ الميلادي', 'Gregorian date'), i18n.tr('اليوم', 'Day'), for (final id in _ids) _names(i18n, id)],
        for (final r in rows)
          ['${r.hijri} ${_title()}', greg(r.date), days[r.date.weekday - 1], for (final id in _ids) r.times[id] ?? ''],
      ]);
    }
    final place = '${widget.state.location['city'] ?? ''}';
    final months = i18n.tr('يناير فبراير مارس أبريل مايو يونيو يوليو أغسطس سبتمبر أكتوبر نوفمبر ديسمبر', 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec').split(' ');
    final range = rows.isEmpty
        ? ''
        : '${rows.first.date.day} ${months[rows.first.date.month - 1]} – ${rows.last.date.day} ${months[rows.last.date.month - 1]} ${rows.last.date.year}';
    final sheet = CalendarSheet(
      direction: i18n.textDirection,
      title: '${i18n.tr('مواقيت الصلاة', 'Prayer times')} · ${_title()}',
      subtitle: [range, if (place.isNotEmpty) place].join('  ·  '),
      columns: [i18n.tr('هـ', 'AH'), i18n.tr('م', 'AD'), i18n.tr('اليوم', 'Day'), for (final id in _ids) _names(i18n, id)],
      rows: [
        for (final r in rows)
          CalendarSheetRow(
            hijri: '${r.hijri}',
            gregorian: '${r.date.day}/${r.date.month}',
            weekday: days[r.date.weekday - 1],
            times: [for (final id in _ids) r.times[id] ?? '-'],
            friday: r.date.weekday == DateTime.friday,
          ),
      ],
      note: i18n.tr('تقويم أم القرى مع تطبيق الإزاحات المحلية', 'Umm al-Qura calendar with local shifts applied'),
      brandLine: i18n.tr('محراب  •  مواقيت الصلاة', 'Mihrab  •  Prayer times'),
    );
    final png = await renderWidgetPng(context, sheet, calendarSheetSize, pixelRatio: f == ExportFormat.pdf ? 4 : 3);
    return f == ExportFormat.pdf ? pdfFromPages([png]) : png;
  }

  Future<void> _export(MihrabI18n i18n, {required bool share}) async {
    final f = await pickExportFormat(context, share: share);
    if (f == null || !mounted) return;
    try {
      final bytes = await _build(context, i18n, f);
      if (!mounted) return;
      share ? await shareExportFile(context, _fileName(f), bytes) : await saveToDownloads(context, _fileName(f), bytes);
    } catch (_) {
      if (mounted) showMihrabFeedback(context, i18n.tr('تعذّر إنشاء الملف.', 'Could not create the file.'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final rows = _rows();
    final months = i18n.tr('يناير فبراير مارس أبريل مايو يونيو يوليو أغسطس سبتمبر أكتوبر نوفمبر ديسمبر', 'Jan Feb Mar Apr May Jun Jul Aug Sep Oct Nov Dec').split(' ');
    final head = TextStyle(color: p.textSecondary, fontSize: 11, fontWeight: FontWeight.w600);
    Widget cell(String t, {TextStyle? style, int flex = 1}) => Expanded(
          flex: flex,
          child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: Text(t, style: style))),
        );
    return Scaffold(
      backgroundColor: p.bgPrimary,
      appBar: AppBar(
        backgroundColor: p.bgPrimary,
        foregroundColor: p.textPrimary,
        elevation: 0,
        title: Text(i18n.tr('التقويم الهجري', 'Hijri calendar'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: [
          IconButton(tooltip: i18n.tr('مشاركة', 'Share'), onPressed: () => _export(i18n, share: true), icon: const Icon(Icons.share_outlined)),
          IconButton(tooltip: i18n.tr('تحميل', 'Download'), onPressed: () => _export(i18n, share: false), icon: const Icon(Icons.download_outlined)),
        ],
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(10, 0, 10, 24), children: [
        Row(children: [
          IconButton(onPressed: _index > 0 ? () => _move(-1) : null, icon: Icon(Icons.chevron_left_rounded, color: p.accentPrimary, size: 30)),
          Expanded(
            child: Column(children: [
              Text(_title(), style: TextStyle(color: p.textPrimary, fontSize: 18, fontWeight: FontWeight.w700)),
              if (rows.isNotEmpty)
                Text('${rows.first.date.day} ${months[rows.first.date.month - 1]} – ${rows.last.date.day} ${months[rows.last.date.month - 1]} ${rows.last.date.year}',
                    style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
            ]),
          ),
          IconButton(onPressed: _index < 23 ? () => _move(1) : null, icon: Icon(Icons.chevron_right_rounded, color: p.accentPrimary, size: 30)),
        ]),
        const SizedBox(height: 6),
        Container(
          padding: const EdgeInsets.symmetric(vertical: 8),
          decoration: BoxDecoration(color: p.bgSurfaceElevated, borderRadius: const BorderRadius.vertical(top: Radius.circular(12))),
          child: Row(children: [
            cell(i18n.tr('هـ', 'AH'), style: head),
            cell(i18n.tr('م', 'AD'), style: head),
            for (final id in _ids) cell(_names(i18n, id), style: head, flex: 2),
          ]),
        ),
        for (final r in rows)
          Builder(builder: (_) {
            final isToday = today != null && today!.year == year && today!.month == month && today!.day == r.hijri;
            final friday = r.date.weekday == DateTime.friday;
            final st = TextStyle(
              color: isToday ? p.onAccent : p.textPrimary,
              fontSize: 12.5,
              fontWeight: isToday || friday ? FontWeight.w700 : FontWeight.w500,
              fontFeatures: const [FontFeature.tabularFigures()],
            );
            return Container(
              padding: const EdgeInsets.symmetric(vertical: 7),
              decoration: BoxDecoration(
                color: isToday ? p.accentPrimary : (r.hijri.isEven ? p.bgSurface : null),
                border: Border(bottom: BorderSide(color: p.borderSubtle, width: 0.5)),
              ),
              child: Row(children: [
                cell('${r.hijri}', style: st),
                cell('${r.date.day}/${r.date.month}', style: st.copyWith(color: isToday ? p.onAccent : p.textSecondary)),
                for (final id in _ids) cell(r.times[id] ?? '-', style: st, flex: 2),
              ]),
            );
          }),
        const SizedBox(height: 12),
        Text(
          i18n.tr('تقويم أم القرى مع تطبيق الإزاحات المحلية', 'Umm al-Qura calendar with local shifts applied'),
          textAlign: TextAlign.center,
          style: TextStyle(color: p.textSecondary, fontSize: 12),
        ),
      ]),
    );
  }
}

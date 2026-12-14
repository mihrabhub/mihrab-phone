import 'dart:async';

// The `.recitation-pilot` panel of recitation.js / recitation.css, docked in the reader's footer on phones:
//  * setup (data-configuring): «من» / play / «إلى» endpoints, then the extras (repeats, editor, downloads);
//  * playback: meta (surah, reciter), transport (previous chapter, −5 s, listen, +5 s, next chapter, LTR),
//    extras (downloads, repeats, stop, close, back to playback, editor, speed, volume) and the timeline;
//  * the range picker, the repeat dialog with its range / ayah tabs, the count picker and the download confirmation.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../screens/mushaf_reader_ui.dart';
import '../widgets/svg_canvas.dart';
import 'recitation_engine.dart';
import '../core/net_guard.dart';

const _play = '<path d="m8 5 12 7-12 7z" fill="currentColor"/>';
const _pause = '<path d="M9 5v14m6-14v14" stroke-width="3"/>';
const _replay = '<path d="M4 10a8 8 0 0 1 15 1M4 5v5h5"/>';
const _forward = '<path d="M20 10a8 8 0 0 0-15 1m15-6v5h-5"/>';
const _terminal = '<rect x="3" y="5" width="18" height="14" rx="2"/><path d="m7 9 3 3-3 3m6 0h4"/>';
const _repeat = '<path d="m17 2 4 4-4 4M3 11V9a3 3 0 0 1 3-3h15M7 22l-4-4 4-4m14-1v2a3 3 0 0 1-3 3H3"/>';
const _volume = '<path d="M4 9v6h4l5 4V5L8 9H4zm12 0a4 4 0 0 1 0 6m2-8a7 7 0 0 1 0 10"/>';
const _previous = '<path d="M6 5v14m13-14L8 12l11 7z" fill="currentColor"/>';
const _next = '<path d="M18 5v14M5 5l11 7-11 7z" fill="currentColor"/>';
const _stop = '<path d="M6 6h12v12H6z"/>';
const _close = '<path d="m6 6 12 12M18 6 6 18"/>';
const _cloud = '<path d="M7 17H6a4 4 0 0 1-1-8 7 7 0 0 1 13-1 4.5 4.5 0 0 1 0 9h-1m-5-5v9m-3-3 3 3 3-3"/>';
const _download = '<path d="M12 3v12m-4-4 4 4 4-4M4 16v4h16v-4"/>';

String _digits(int v) => toArabicDigits(v);
/// m:ss, or h:mm:ss from one hour (al-Baqara is about 2 h, never «119:23»).
String _time(double s) {
  final t = s.isFinite && s > 0 ? s.floor() : 0;
  final h = t ~/ 3600, m = (t % 3600) ~/ 60, sec = (t % 60).toString().padLeft(2, '0');
  return h > 0 ? '$h:${m.toString().padLeft(2, '0')}:$sec' : '$m:$sec';
}

class RecitationPanel extends StatelessWidget {
  const RecitationPanel({
    super.key,
    required this.controller,
    required this.paper,
    required this.scope,
    this.onEditor,
    this.onDownloads,
  });

  final RecitationController controller;
  final MushafPaperPalette paper;
  final RecitationScope? scope;
  final VoidCallback? onEditor;
  final VoidCallback? onDownloads;

  Widget _button(String svg, VoidCallback? onTap, {String? label, bool primary = false, double size = 32, double icon = 21, bool tooltip = true}) {
    final p = paper;
    return Tooltip(
      // A tooltip pops up after half a second of pressing: on a hold-to-open button it reads as «done», so the
      // finger is lifted before the hold completes.
      message: tooltip ? label ?? '' : '',
      child: Opacity(
        opacity: onTap == null ? .42 : 1,
        child: Material(
          color: primary ? p.accent : p.paper,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(
              width: size,
              height: size,
              child: Center(child: MihrabSvgIcon(innerSvg: svg, size: icon, color: primary ? p.paper : p.ink, strokeWidth: 1.7)),
            ),
          ),
        ),
      ),
    );
  }

  Widget _skip(bool forward, VoidCallback? onTap) => Opacity(
        opacity: onTap == null ? .42 : 1,
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 32,
            height: 32,
            child: Stack(alignment: Alignment.center, children: [
              MihrabSvgIcon(innerSvg: forward ? _forward : _replay, size: 21, color: paper.ink, strokeWidth: 1.7),
              Positioned(
                bottom: 6,
                child: Text('5', style: TextStyle(color: paper.ink, fontSize: 7, fontWeight: FontWeight.w700, fontFamily: 'sans-serif')),
              ),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final s = scope;
    if (s == null) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        if (c.dismissed) return const SizedBox.shrink();
        final i18n = MihrabI18n.of(context);
        final p = paper;
        final cleanTap = c.busy ? null : c.listen;
        // .recitation-pilot is direction: ltr (the cloud button comes first, on the left).
        Widget extras({required bool configuring}) => Directionality(
              textDirection: TextDirection.ltr,
              child: Wrap(
              spacing: configuring ? 16 : 3.5,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (onDownloads != null)
                  _button(_cloud, onDownloads, label: 'التلاوات والتنزيلات'),
                _button(_repeat, () => _openRepeats(context), label: i18n.t('recitation.repeats', 'التكرارات')),
                if (!configuring) _button(_stop, c.finishPlayback, label: i18n.t('recitation.stopPlayback', 'إيقاف التلاوة')),
                if (!configuring) _button(_close, c.dismiss, label: i18n.t('recitation.closePlayback', 'إغلاق المشغّل وإعادة ضبط التلاوة')),
                if (configuring && c.sequence.isNotEmpty)
                  _button(_play, () => c.update(() => c.configuring = false),
                      label: i18n.t('recitation.audioControls', 'العودة إلى أدوات التشغيل')),
                if (onEditor != null) _button(_terminal, onEditor, label: 'أوامر التكرار'),
                if (!configuring) _SpeedButton(controller: c, paper: p),
                if (!configuring) _VolumeButton(controller: c, paper: p),
              ],
            ),
            );

        final Widget body;
        if (c.configuring) {
          String endpointLabel(int? v) {
            final index = v ?? s.first;
            final ch = s.chapterAt(index);
            return i18n.tParams('recitation.rangeAyah', {'surah': ch?.name ?? '', 'ayah': _digits(s.verseNumber(index))},
                '{surah} · الآية {ayah}');
          }

          Widget endpoint(String side) => Flexible(
                child: Material(
                  color: Color.lerp(p.paper, p.accent, .08),
                  borderRadius: BorderRadius.circular(9.6),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9.6),
                    onTap: () => _openPicker(context, side),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 192),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(side == 'first' ? i18n.t('recitation.rangeFrom', 'من') : i18n.t('recitation.rangeTo', 'إلى'),
                                style: TextStyle(color: p.ink, fontSize: 10.9)),
                            Text(endpointLabel(side == 'first' ? c.first : c.last),
                                style: TextStyle(color: p.ink, fontSize: 11.7, fontWeight: FontWeight.w700)),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              );
          body = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  endpoint('first'),
                  const SizedBox(width: 6.4),
                  _button(_play, c.busy ? null : c.start, primary: true, size: 44, label: 'تشغيل'),
                  const SizedBox(width: 6.4),
                  endpoint('last'),
                ],
              ),
              const SizedBox(height: 7.2),
              extras(configuring: true),
            ],
          );
        } else {
          final playingNow = c.playing || c.waiting;
          final hasTrack = c.track != null && !c.waiting;
          final meta = Column(
            crossAxisAlignment: CrossAxisAlignment.end,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(c.track?.name ?? s.name,
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, height: 1.35)),
              Text(i18n.language.code == 'ar' || i18n.language.code == 'ur' ? 'محمود خليل الحصري' : 'Mahmoud Khalil Al-Husary',
                  maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 12.5, height: 1.35)),
            ],
          );
          final transport = Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                _button(_previous, c.chapterPosition('previous') >= 0 && !c.waiting ? () => c.jumpChapter('previous') : null,
                    label: i18n.t('action.previous', 'السابق')),
                _skip(false, hasTrack ? () => c.skip(-5) : null),
                const SizedBox(width: 3.5),
                _button(playingNow ? _pause : _play, cleanTap, primary: true, size: 41.6, label: playingNow ? 'إيقاف مؤقت' : 'تشغيل'),
                const SizedBox(width: 3.5),
                _skip(true, hasTrack ? () => c.skip(5) : null),
                _button(_next, c.chapterPosition('next') >= 0 && !c.waiting ? () => c.jumpChapter('next') : null,
                    label: i18n.t('action.next', 'التالي')),
              ],
            ),
          );
          final dur = c.duration;
          final timeline = Directionality(
            textDirection: TextDirection.ltr,
            child: Row(
              children: [
                Text(_time(c.position.clamp(0, dur)), style: TextStyle(color: p.muted, fontSize: 11.5, fontFeatures: const [FontFeature.tabularFigures()])),
                Expanded(
                  child: SliderTheme(
                    data: SliderTheme.of(context).copyWith(
                      trackHeight: 3,
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                      overlayShape: SliderComponentShape.noOverlay,
                      activeTrackColor: p.accent,
                      inactiveTrackColor: p.line,
                      thumbColor: p.accent,
                    ),
                    child: Slider(
                      value: c.position.clamp(0, dur <= 0 ? 0 : dur),
                      max: dur <= 0 ? 1 : dur,
                      onChanged: hasTrack ? (v) => c.seekTo(v) : null,
                    ),
                  ),
                ),
                Text(_time(dur), style: TextStyle(color: p.muted, fontSize: 11.5, fontFeatures: const [FontFeature.tabularFigures()])),
              ],
            ),
          );
          body = Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Row(
                  children: [
                    extras(configuring: false),
                    const SizedBox(width: 9.6),
                    Expanded(child: meta),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              transport,
              timeline,
            ],
          );
        }
        return Container(
          margin: const EdgeInsets.only(top: 6),
          padding: c.configuring ? const EdgeInsets.symmetric(horizontal: 8, vertical: 5.6) : const EdgeInsets.fromLTRB(10.4, 5.6, 10.4, 7.2),
          constraints: BoxConstraints(maxHeight: 336, maxWidth: c.configuring ? double.infinity : 672),
          decoration: BoxDecoration(
            color: p.paper,
            border: Border.all(color: p.line),
            borderRadius: BorderRadius.circular(c.configuring ? 16 : 11.2),
            boxShadow: const [BoxShadow(color: Color(0x2E000000), blurRadius: 24, offset: Offset(0, 8))],
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                body,
                if (c.notice.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text(c.notice, textAlign: TextAlign.center, style: TextStyle(color: p.accent, fontSize: 12.5)),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  // --- the range picker (.recitation-range-picker) ----------------------------------------------------------

  Future<void> _openPicker(BuildContext context, String side) async {
    final s = scope!;
    final picked = await showDialog<int>(
      context: context,
      barrierColor: const Color(0x88000000),
      builder: (_) => _RangePicker(paper: paper, scope: s, controller: controller, side: side),
    );
    if (picked != null) {
      controller.update(() {
        if (side == 'first') {
          controller.first = picked;
        } else {
          controller.last = picked;
        }
      });
    }
  }

  // --- the repeat dialog (.recitation-repeat-dialog) --------------------------------------------------------

  Future<void> _openRepeats(BuildContext context) => showDialog<void>(
        context: context,
        barrierColor: const Color(0x88000000),
        builder: (_) => _RepeatDialog(paper: paper, controller: controller),
      );
}

class _RangePicker extends StatefulWidget {
  const _RangePicker({required this.paper, required this.scope, required this.controller, required this.side});
  final MushafPaperPalette paper;
  final RecitationScope scope;
  final RecitationController controller;
  final String side;
  @override
  State<_RangePicker> createState() => _RangePickerState();
}

class _RangePickerState extends State<_RangePicker> {
  static const _unitOrder = ['juz', 'hizb', 'rub', 'page'];
  static const _unitNames = {'juz': 'الأجزاء', 'hizb': 'الأحزاب', 'rub': 'الأرباع', 'page': 'الصفحات', 'surah': 'السور'};
  static const _unitKeys = {'juz': 'Juz', 'hizb': 'Hizb', 'rub': 'Rub', 'page': 'Page', 'surah': 'Surah'};
  String _unit = 'surah';
  ({int start, int end, int number, String label})? _row;

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final s = widget.scope;
    final c = widget.controller;
    final i18n = MihrabI18n.of(context);
    String unitLabel(String u) => i18n.t('recitation.unit${_unitKeys[u]}', _unitNames[u]!);
    final idx = _unitOrder.indexOf(s.unit);
    final available = ['surah', ..._unitOrder.sublist(idx < 0 ? 3 : idx).reversed];
    final lower = widget.side == 'last' ? (c.first ?? s.first) : s.first;
    final upper = widget.side == 'first' ? (c.last ?? s.last) : s.last;
    final current = widget.side == 'first' ? (c.first ?? s.first) : (c.last ?? s.last);
    final title = '${widget.side == 'first' ? i18n.t('recitation.rangeFrom', 'من') : i18n.t('recitation.rangeTo', 'إلى')} · '
        '${_row?.label ?? unitLabel(_unit)}';
    final items = <Widget>[];
    final row = _row;
    if (row != null) {
      for (var i = row.start < lower ? lower : row.start; i <= (row.end > upper ? upper : row.end); i++) {
        final ch = s.chapterAt(i)!;
        items.add(_result(
          i18n.tParams('recitation.rangeAyah', {'surah': ch.name, 'ayah': _digits(s.verseNumber(i))}, '{surah} · الآية {ayah}'),
          sample: s.verseText(i),
          current: i == current,
          onTap: () => Navigator.pop(context, i),
        ));
      }
    } else {
      final units = s.rangeUnits(_unit);
      for (var r = 0; r < units.length; r++) {
        final e = units[r];
        if (e.start > upper || e.end < lower) continue;
        final number = _digits(_unit == 'rub' || _unit == 'page' ? r + 1 : e.number);
        final label = _unit == 'surah'
            ? i18n.tParams('recitation.rangeSurah', {'surah': s.chapterAt(e.start)?.name ?? '', 'number': number}, '{surah} · {number}')
            : i18n.tParams('recitation.rangeUnit', {'unit': unitLabel(_unit), 'number': number}, '{unit} {number}');
        items.add(_result(label, onTap: () => setState(() => _row = (start: e.start, end: e.end, number: e.number, label: label))));
      }
    }
    final media = MediaQuery.sizeOf(context);
    return Dialog(
      backgroundColor: p.paper,
      insetPadding: const EdgeInsets.all(9.6),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: BorderSide(color: p.line)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 624, maxHeight: media.height * .8),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                padding: const EdgeInsets.only(bottom: 11.2),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                child: Row(
                  children: [
                    if (_row != null)
                      SizedBox(
                        width: 44,
                        height: 44,
                        child: TextButton(
                          onPressed: () => setState(() => _row = null),
                          child: Text('‹', style: TextStyle(color: p.ink, fontSize: 22)),
                        ),
                      ),
                    Expanded(child: Text(title, style: TextStyle(color: p.ink, fontSize: 17.6, fontWeight: FontWeight.w700))),
                    SizedBox(
                      width: 44,
                      height: 44,
                      child: IconButton(
                        onPressed: () => Navigator.pop(context),
                        icon: MihrabSvgIcon(innerSvg: _close, size: 20, color: p.ink, strokeWidth: 1.8),
                      ),
                    ),
                  ],
                ),
              ),
              if (_row == null) ...[
                const SizedBox(height: 16),
                Container(
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: Color.lerp(p.paper, p.ink, .07),
                    borderRadius: BorderRadius.circular(14.4),
                  ),
                  child: Row(
                    children: [
                      for (final u in available)
                        Expanded(
                          child: Material(
                            color: u == _unit ? p.accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(11.2),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(11.2),
                              onTap: () => setState(() => _unit = u),
                              child: Container(
                                constraints: const BoxConstraints(minHeight: 44),
                                alignment: Alignment.center,
                                child: Text(unitLabel(u),
                                    style: TextStyle(color: u == _unit ? p.paper : p.ink, fontSize: 14.4, fontWeight: FontWeight.w500)),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Flexible(
                child: Container(
                  decoration: BoxDecoration(
                    color: Color.lerp(p.paper, p.ink, .03),
                    borderRadius: BorderRadius.circular(12.8),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3.2),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: items.length,
                    separatorBuilder: (_, _) => Divider(height: 1, color: p.line),
                    itemBuilder: (_, i) => items[i],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _result(String label, {String? sample, bool current = false, required VoidCallback onTap}) {
    final p = widget.paper;
    return Material(
      color: current ? Color.lerp(p.paper, p.accent, .14) : Colors.transparent,
      borderRadius: BorderRadius.circular(current ? 9.6 : 0),
      child: InkWell(
        onTap: onTap,
        child: Container(
          constraints: const BoxConstraints(minHeight: 54),
          padding: const EdgeInsets.symmetric(horizontal: 8.8, vertical: 13.6),
          alignment: AlignmentDirectional.centerStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label, style: TextStyle(color: p.ink)),
              if (sample != null) ...[
                const SizedBox(height: 8.8),
                Text(sample, textDirection: TextDirection.rtl,
                    style: TextStyle(color: p.ink, fontSize: 19.2, height: 2, fontFamily: 'Hafs')),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RepeatDialog extends StatefulWidget {
  const _RepeatDialog({required this.paper, required this.controller});
  final MushafPaperPalette paper;
  final RecitationController controller;
  @override
  State<_RepeatDialog> createState() => _RepeatDialogState();
}

class _RepeatDialogState extends State<_RepeatDialog> {
  String _tab = 'range';

  Future<void> _chooseCount(String name) async {
    final p = widget.paper;
    final c = widget.controller;
    final current = name == 'range' ? c.rangeCount : c.verseCount;
    final i18n = MihrabI18n.of(context);
    final picked = await showModalBottomSheet<int>(
      context: context,
      backgroundColor: p.paper,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) => Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 16 + MediaQuery.paddingOf(context).bottom),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(children: [
              Expanded(child: Text(i18n.t('recitation.chooseCount', 'اختر عدد التكرارات'),
                  style: TextStyle(color: p.ink, fontWeight: FontWeight.w700))),
              IconButton(onPressed: () => Navigator.pop(context), icon: MihrabSvgIcon(innerSvg: _close, size: 20, color: p.ink)),
            ]),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 5,
              shrinkWrap: true,
              mainAxisSpacing: 6.4,
              crossAxisSpacing: 6.4,
              childAspectRatio: 1.4,
              children: [
                for (var n = 1; n <= 10; n++)
                  Material(
                    color: n == current ? p.accent : p.paper,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6.7), side: BorderSide(color: p.line)),
                    child: InkWell(
                      onTap: () => Navigator.pop(context, n),
                      child: Center(child: Text(_digits(n), style: TextStyle(color: n == current ? p.paper : p.ink))),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
    if (picked == null) return;
    setState(() {
      if (name == 'range') {
        c.update(() => c.rangeCount = picked);
      } else {
        c.setVerseCount(picked);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final c = widget.controller;
    final i18n = MihrabI18n.of(context);
    String t(String key, String fallback) => i18n.t('recitation.$key', fallback);
    Widget count(String name) {
      final value = name == 'range' ? c.rangeCount : c.verseCount;
      return Row(
        children: [
          Expanded(child: Text(t('repeatCount', 'عدد التكرارات'), style: TextStyle(color: p.ink, fontSize: 15.2))),
          OutlinedButton(
            style: OutlinedButton.styleFrom(
                backgroundColor: p.paper, foregroundColor: p.ink, side: BorderSide(color: p.line), minimumSize: const Size(64, 40)),
            onPressed: () => _chooseCount(name),
            child: Text(_digits(value), style: TextStyle(color: p.ink)),
          ),
        ],
      );
    }

    Widget gap(String name) {
      final value = name == 'range' ? c.rangePause : c.versePause;
      return Row(
        children: [
          Expanded(child: Text(t('repeatGap', 'الفاصل بين الإعادات (ثوانٍ)'), style: TextStyle(color: p.ink, fontSize: 15.2))),
          SizedBox(
            width: 64,
            child: TextFormField(
              initialValue: value == value.roundToDouble() ? '${value.round()}' : '$value',
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              textAlign: TextAlign.center,
              style: TextStyle(color: p.ink),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: p.paper,
                enabledBorder: OutlineInputBorder(borderSide: BorderSide(color: p.line), borderRadius: BorderRadius.circular(6.7)),
                focusedBorder: OutlineInputBorder(borderSide: BorderSide(color: p.accent), borderRadius: BorderRadius.circular(6.7)),
              ),
              onChanged: (v) {
                final n = (double.tryParse(v) ?? 0).clamp(0, 3600).toDouble();
                c.update(() => name == 'range' ? c.rangePause = n : c.versePause = n);
              },
            ),
          ),
        ],
      );
    }

    return Dialog(
      backgroundColor: p.paper,
      insetPadding: const EdgeInsets.all(8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.line)),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 384),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(children: [
                Expanded(child: Text(t('repeats', 'التكرارات'), style: TextStyle(color: p.ink, fontWeight: FontWeight.w700))),
                IconButton(onPressed: () => Navigator.pop(context), icon: MihrabSvgIcon(innerSvg: _close, size: 20, color: p.ink)),
              ]),
              Container(
                margin: const EdgeInsets.symmetric(vertical: 12),
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(color: Color.lerp(p.paper, p.ink, .07), borderRadius: BorderRadius.circular(12)),
                child: Row(children: [
                  for (final tab in ['range', 'verse'])
                    Expanded(
                      child: Material(
                        color: tab == _tab ? p.accent : Colors.transparent,
                        borderRadius: BorderRadius.circular(9.6),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(9.6),
                          onTap: () => setState(() => _tab = tab),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: 9),
                            child: Text(t(tab == 'range' ? 'rangeTab' : 'ayahTab', tab == 'range' ? 'النطاق' : 'الآية'),
                                textAlign: TextAlign.center, style: TextStyle(color: tab == _tab ? p.paper : p.ink)),
                          ),
                        ),
                      ),
                    ),
                ]),
              ),
              count(_tab),
              const SizedBox(height: 12),
              gap(_tab),
              if (_tab == 'verse') ...[
                const SizedBox(height: 12),
                Opacity(
                  opacity: c.verseCount <= 1 ? .48 : 1,
                  child: Row(children: [
                    Expanded(child: Text(t('smartLabel', 'التكرار الذكي'), style: TextStyle(color: p.ink, fontSize: 15.2))),
                    Switch(
                      value: c.smart,
                      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.paper : p.muted),
                      trackColor: WidgetStateProperty.resolveWith(
                          (s) => s.contains(WidgetState.selected) ? p.accent : p.line.withValues(alpha: .45)),
                      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? p.accent : p.line),
                      onChanged: c.verseCount <= 1 ? null : (v) => setState(() => c.update(() => c.smart = v)),
                    ),
                  ]),
                ),
                Text(t('smartHint', 'يوزّع التكرارات بحسب طول الآية حتى العدد المختار. فعّله عند اختيار تكرارين أو أكثر.'),
                    style: TextStyle(color: p.muted, fontSize: 13.1, height: 1.7)),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _SpeedButton extends StatelessWidget {
  const _SpeedButton({required this.controller, required this.paper});
  final RecitationController controller;
  final MushafPaperPalette paper;
  @override
  Widget build(BuildContext context) {
    final p = paper;
    final rate = controller.speed;
    final custom = (rate - 1).abs() > .001;
    final angle = rate < 1 ? ((rate - 1) / .25 * 90).clamp(-90, 0) : ((rate - 1) / .5 * 90).clamp(0, 90);
    final color = custom ? p.accent : p.ink;
    return _FloatButton(
      paper: p,
      label: 'السرعة',
      icon: SizedBox(
        width: 32,
        height: 32,
        child: Stack(alignment: Alignment.center, children: [
          Positioned(
            top: 1,
            child: Text('${_numberLabel(rate)}×',
                style: TextStyle(color: custom ? p.accent : p.muted, fontSize: 9.9, fontWeight: FontWeight.w700)),
          ),
          Padding(
            padding: const EdgeInsets.only(top: 8.8),
            child: MihrabSvgIcon(
              innerSvg: '<path d="M3.5 17a8.5 8.5 0 0 1 17 0"/><path d="M12 8.5v1.3M5.99 10.99l.92.92M18.01 10.99l-.92.92" stroke-width="1.3"/>'
                  '<g transform="rotate(${angle.toStringAsFixed(1)} 12 17)"><path d="M12 17V10.5" stroke-width="2"/></g>'
                  '<circle cx="12" cy="17" r="1.6" fill="currentColor" stroke="none"/>',
              size: 21,
              color: color,
              strokeWidth: 1.7,
            ),
          ),
        ]),
      ),
      builder: (setLocal) => Row(children: [
        Expanded(
          child: Slider(
            value: controller.speed,
            min: .75,
            max: 1.5,
            divisions: 15,
            activeColor: p.accent,
            onChanged: (v) {
              controller.setSpeed(double.parse(v.toStringAsFixed(2)));
              setLocal();
            },
          ),
        ),
        Text('${controller.speed.toStringAsFixed(2)}×', style: TextStyle(color: p.ink)),
      ]),
    );
  }
}

String _numberLabel(double v) {
  final s = double.parse(v.toStringAsFixed(2)).toString();
  return s.endsWith('.0') ? s.substring(0, s.length - 2) : s;
}

class _VolumeButton extends StatelessWidget {
  const _VolumeButton({required this.controller, required this.paper});
  final RecitationController controller;
  final MushafPaperPalette paper;
  @override
  Widget build(BuildContext context) => _FloatButton(
        paper: paper,
        label: 'مستوى الصوت',
        icon: SizedBox(width: 32, height: 32, child: Center(child: MihrabSvgIcon(innerSvg: _volume, size: 21, color: paper.ink, strokeWidth: 1.7))),
        builder: (setLocal) => Row(children: [
          Expanded(
            child: Slider(
              value: controller.volume,
              activeColor: paper.accent,
              onChanged: (v) {
                controller.setVolume(v);
                setLocal();
              },
            ),
          ),
          Text('${(controller.volume * 100).round()}%', style: TextStyle(color: paper.ink)),
        ]),
      );
}

/// `.recitation-pop` + `.recitation-float`: a small popover above the button.
class _FloatButton extends StatelessWidget {
  const _FloatButton({required this.paper, required this.label, required this.icon, required this.builder});
  final MushafPaperPalette paper;
  final String label;
  final Widget icon;
  final Widget Function(VoidCallback refresh) builder;
  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: label,
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () {
          final box = context.findRenderObject() as RenderBox;
          final origin = box.localToGlobal(Offset.zero);
          showDialog<void>(
            context: context,
            barrierColor: Colors.transparent,
            builder: (dialogContext) {
              final screen = MediaQuery.sizeOf(dialogContext);
              final width = (screen.width - 16).clamp(0, 240).toDouble();
              return Stack(children: [
                Positioned(
                  left: origin.dx.clamp(8, screen.width - width - 8).toDouble(),
                  bottom: screen.height - origin.dy + 4.8,
                  width: width,
                  child: Material(
                    color: paper.paper,
                    elevation: 0,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11.2), side: BorderSide(color: paper.line)),
                    shadowColor: const Color(0x33000000),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 11.2, vertical: 7.2),
                      child: StatefulBuilder(builder: (context, setState) => builder(() => setState(() {}))),
                    ),
                  ),
                ),
              ]);
            },
          );
        },
        child: icon,
      ),
    );
  }
}

/// `.recitation-confirm`: the download window; it starts at once and shows the progress (retry after an error).
class RecitationDownloadDialog extends StatefulWidget {
  const RecitationDownloadDialog({
    super.key,
    required this.paper,
    required this.names,
    required this.bytes,
    required this.progress,
    required this.onDownload,
  });
  final MushafPaperPalette paper;
  final List<String> names;
  final int bytes;
  final RecitationDownloadProgress progress;
  final Future<bool> Function(bool cleanup) onDownload;
  @override
  State<RecitationDownloadDialog> createState() => _RecitationDownloadDialogState();
}

class _RecitationDownloadDialogState extends State<RecitationDownloadDialog> {
  bool _downloading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _start());
  }

  Future<void> _start() async {
    setState(() {
      _downloading = true;
      _error = null;
    });
    try {
      final ok = await widget.onDownload(true);
      if (mounted) Navigator.pop(context, (download: ok, cleanup: true));
    } catch (e) {
      if (mounted) {
        setState(() {
          _downloading = false;
          _error = 'تعذر تحميل التلاوة';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final sizeText = formatSize(MihrabI18n.of(context), widget.bytes);
    return PopScope(
      canPop: !_downloading,
      child: Dialog(
        backgroundColor: p.paper,
        insetPadding: const EdgeInsets.all(12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11.2), side: BorderSide(color: p.line)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Padding(
            padding: const EdgeInsets.all(19.2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: Container(
                    width: 38.4,
                    height: 38.4,
                    decoration: BoxDecoration(color: Color.lerp(p.paper, p.accent, .15), borderRadius: BorderRadius.circular(11.2)),
                    child: Center(child: MihrabSvgIcon(innerSvg: _download, size: 21, color: p.accent, strokeWidth: 1.7)),
                  ),
                ),
                const SizedBox(height: 13.6),
                Text(widget.names.join('، '), style: TextStyle(color: p.ink, fontSize: 19.2, fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text('محمود خليل الحصري · $sizeText', style: TextStyle(color: p.muted)),
                const SizedBox(height: 13.6),
                if (_downloading)
                  ListenableBuilder(
                    listenable: widget.progress,
                    builder: (context, _) {
                      final pr = widget.progress;
                      final pct = (pr.fraction * 100).round();
                      return Container(
                        margin: const EdgeInsets.only(top: 13.6),
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10.4),
                        decoration: BoxDecoration(
                          color: Color.lerp(p.paper, p.accent, .08),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: Color.lerp(p.line, p.accent, .26)!),
                        ),
                        child: Column(children: [
                          Row(children: [
                            Expanded(child: Text(pr.label, style: TextStyle(color: p.ink, fontSize: 13.1, fontWeight: FontWeight.w600))),
                            Text('${_digits(pct)}%', style: TextStyle(color: p.accent, fontWeight: FontWeight.w700)),
                          ]),
                          const SizedBox(height: 7.2),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(999),
                            child: LinearProgressIndicator(
                              value: pr.indeterminate ? null : pr.fraction.clamp(.0, 1.0),
                              minHeight: 7.7,
                              color: p.accent,
                              backgroundColor: Color.lerp(p.background, p.accent, .18),
                            ),
                          ),
                        ]),
                      );
                    },
                  ),
                if (_error != null)
                  Padding(padding: const EdgeInsets.only(top: 8), child: Text(_error!, style: TextStyle(color: p.accent))),
                const SizedBox(height: 13.6),
                Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        backgroundColor: p.paper,
                        foregroundColor: p.ink,
                        side: BorderSide(color: p.line),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11.2)),
                      ),
                      onPressed: () {
                        widget.progress.cancelled = true;
                        Navigator.pop(context, (download: false, cleanup: true));
                      },
                      child: Text(MihrabI18n.of(context).t('action.cancel', 'إلغاء'), style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 9.6),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        backgroundColor: p.accent,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(11.2)),
                      ),
                      onPressed: _downloading ? null : _start,
                      child: Text(MihrabI18n.of(context).tr('تحميل التلاوة', 'Download recitation'), style: TextStyle(color: p.paper, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]),
              ],
            ),
          ),
        ),
      ),
    );
  }
}




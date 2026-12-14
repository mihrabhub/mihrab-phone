// Adhkar reader: the dhikr in a frame sized to its text (the text shrinks to fit, never scrolls), the repeat count
// in words with its marks below, and a string of beads at the side, one per dhikr, that scrolls by hand and opens
// a dhikr on tap. Al-Ikhlas and the Mu'awwidhatayn read together are shown one surah per card.
// Dhikr text is split by `adhkarPassages(text)` (`lib/core/adhkar_text.dart`).
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/adhkar_text.dart';
import '../core/app_state.dart';
import '../i18n.dart';
import '../perf/mihrab_motion.dart';
import '../theme.dart';
import '../widgets/mihrab_chrome.dart';

/// Opens the Adhkar Reader in full-screen mode matching Capacitor `c-rd.jpg`. Completes with the breadcrumb
/// level the user tapped to go back to (0 = adhkar home, 1 = the group, 2 = the category), or null for "back".
Future<int?> openAdhkarFullScreenReader(
  BuildContext context, {
  required AppState state,
  required int chapterId,
  required List<String> trail,
  int startIndex = 0,
  List<Map<String, dynamic>>? initialEntries,
}) {
  return Navigator.of(context).push<int>(
    MaterialPageRoute<int>(
      builder: (ctx) => AdhkarFullScreenReader(
        state: state,
        chapterId: chapterId,
        trail: trail,
        startIndex: startIndex,
        initialEntries: initialEntries,
      ),
    ),
  );
}

/// Full-screen scaffold host for [AdhkarReaderPanel] (`c-rd.jpg`).
class AdhkarFullScreenReader extends StatelessWidget {
  const AdhkarFullScreenReader({
    super.key,
    required this.state,
    required this.chapterId,
    required this.trail,
    this.startIndex = 0,
    this.initialEntries,
  });

  final AppState state;
  final int chapterId;
  final List<String> trail;
  final int startIndex;
  final List<Map<String, dynamic>>? initialEntries;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Scaffold(
      backgroundColor: p.bgPrimary,
      // No ornament pattern while reading adhkar (it distracts); only a soft gradient of the theme's own colours.
      body: DecoratedBox(
        decoration: BoxDecoration(
          // Darker than the card at every point, so the dhikr card is what the eye rests on.
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [p.bgPrimary, Color.alphaBlend(const Color(0x14000000), p.bgPrimary)],
          ),
        ),
        child: SafeArea(
          child: AdhkarReaderPanel(
            state: state,
            chapterId: chapterId,
            trail: trail,
            startIndex: startIndex,
            initialEntries: initialEntries,
            fullScreen: true,
            onBack: () {
              if (Navigator.canPop(context)) Navigator.pop(context);
            },
            onCrumb: (level) => Navigator.pop(context, level),
          ),
        ),
      ),
    );
  }
}

/// Reusable Adhkar reader widget wired to `AppState.adhkarChapter` (or static [initialEntries]).
class AdhkarReaderPanel extends StatefulWidget {
  const AdhkarReaderPanel({
    super.key,
    required this.state,
    required this.chapterId,
    required this.trail,
    required this.onBack,
    this.onCrumb,
    this.startIndex = 0,
    this.initialEntries,
    this.fullScreen = true,
  });

  final AppState state;
  final int chapterId;
  final List<String> trail;
  final VoidCallback onBack;
  final ValueChanged<int>? onCrumb;
  final int startIndex;
  final List<Map<String, dynamic>>? initialEntries;
  final bool fullScreen;

  @override
  State<AdhkarReaderPanel> createState() => _AdhkarReaderPanelState();
}

class _AdhkarReaderPanelState extends State<AdhkarReaderPanel> {
  List<Map> _entries = const [];
  List<int> _counts = const [];
  int _index = 0;

  /// The surah shown inside a set of surahs read together (Al-Ikhlas and the Mu'awwidhatayn).
  int _part = 0;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    if (widget.initialEntries != null) {
      _setEntries(widget.initialEntries!);
      _loading = false;
    } else {
      _loadChapter();
    }
  }

  void _setEntries(List<Map> list) {
    _entries = [for (final e in list) _withParts(e)];
    _counts = List.filled(_entries.length, 0);
    _index = widget.startIndex.clamp(0, _entries.isEmpty ? 0 : _entries.length - 1);
    _part = 0;
  }

  /// A dhikr made of several surahs, each opened by the basmala, is shown one surah per card. The repeat count
  /// still belongs to the whole set: the count goes up after the last surah, and the reading starts again from the
  /// first. Words before the first surah stay on its card, words after the last stay on the last.
  static Map _withParts(Map e) {
    final text = '${e['text'] ?? ''}'.replaceAll('\r\n', '\n');
    final starts = RegExp(r'بِسْمِ[^{(]{0,48}[{(]').allMatches(text).toList();
    if (starts.length < 2) return e;
    final parts = <String>[];
    for (var i = 0; i < starts.length; i++) {
      final from = i == 0 ? 0 : starts[i].start;
      final to = i == starts.length - 1 ? text.length : starts[i + 1].start;
      parts.add(text.substring(from, to).trim());
    }
    return {...e, 'parts': parts};
  }

  Future<void> _loadChapter() async {
    try {
      final c = await widget.state.adhkarChapter(widget.chapterId);
      if (!mounted) return;
      setState(() {
        _setEntries(((c['entries'] as List?) ?? const []).cast<Map>());
        _loading = false;
      });
    } catch (_) {
      if (mounted) setState(() => _loading = false);
    }
  }

  int _targetAt(int i) => ((_entries[i]['count'] as num?)?.toInt() ?? 1).clamp(1, 999);
  int get _target => _entries.isEmpty ? 1 : _targetAt(_index);
  List<String>? get _parts => _entries.isEmpty ? null : (_entries[_index]['parts'] as List?)?.cast<String>();

  bool get _allCompleted =>
      _entries.isNotEmpty && List.generate(_entries.length, (i) => _counts[i] >= _targetAt(i)).every((v) => v);

  void _go(int to) {
    if (to < 0 || to >= _entries.length) return;
    setState(() {
      _index = to;
      _part = 0;
    });
  }

  void _count() {
    if (_entries.isEmpty || _counts[_index] >= _target) return;
    final parts = _parts;
    if (parts != null && _part < parts.length - 1) {
      setState(() => _part++);
      return;
    }
    setState(() {
      _counts[_index]++;
      _part = 0;
    });
    if (_counts[_index] >= _target && _index < _entries.length - 1) {
      Future<void>.delayed(const Duration(milliseconds: 360), () {
        if (mounted) _go(_index + 1);
      });
    }
  }

  void _restart() {
    if (_entries.isEmpty) return;
    setState(() {
      _counts = List.filled(_entries.length, 0);
      _index = 0;
      _part = 0;
    });
  }

  /// «مرة واحدة», «ثلاث مرات», «٣٣ مرة».
  String _timesLabel(MihrabI18n i18n, int n) => switch (n) {
        1 => i18n.tr('مرة واحدة', 'Once'),
        2 => i18n.tr('مرتان', 'Twice'),
        3 => i18n.tr('ثلاث مرات', 'Three times'),
        < 11 => i18n.tr('{n} مرات', '{n} times').replaceAll('{n}', '$n'),
        _ => i18n.tr('{n} مرة', '{n} times').replaceAll('{n}', '$n'),
      };
  Future<void> _showSourceDialog(BuildContext context, Map entry) async {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final raw = '${entry['reference'] ?? ''}'.trim();
    final refText = raw.isNotEmpty ? raw : i18n.tr('حصن المسلم', 'Hisn al-Muslim');

    await showDialog<void>(
      context: context,
      barrierDismissible: true,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 20, vertical: 24),
        child: MihrabModalPop(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
              decoration: BoxDecoration(
                color: p.bgSurfaceElevated,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: p.borderStrong),
                boxShadow: const [
                  BoxShadow(color: Color(0x55000000), blurRadius: 24, offset: Offset(0, 10)),
                ],
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          i18n.t('adhkar.source', i18n.tr('مصدر الذكر', 'Dhikr Source')),
                          style: mihrabDisplayStyle(ctx, fontSize: 17.5, color: p.accentPrimary),
                        ),
                      ),
                      MihrabSecondaryButton(
                        label: i18n.t('action.close', 'إغلاق'),
                        height: 34,
                        radius: 10,
                        onPressed: () => Navigator.pop(ctx),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Divider(height: 1, color: p.borderSubtle),
                  const SizedBox(height: 14),
                  Directionality(
                    textDirection: bidiDirectionFor(refText, Directionality.of(ctx)),
                    child: Text(
                      refText,
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 14.5,
                        height: 1.7,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }


  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    final occasion = (_entries.isNotEmpty && _index < _entries.length) ? ('${_entries[_index]['occasion'] ?? ''}').trim() : '';
    final effectiveTrail =
        occasion.isNotEmpty && (widget.trail.isEmpty || widget.trail.last != occasion) ? [...widget.trail, occasion] : widget.trail;

    final header = Padding(
      padding: EdgeInsets.fromLTRB(14, widget.fullScreen ? 10 : 0, 14, 10),
      child: Row(children: [
        Expanded(child: AdhkarBreadcrumb(trail: effectiveTrail, onTap: widget.onCrumb)),
        if (_entries.isNotEmpty) ...[
          const SizedBox(width: 8),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text('${_index + 1} / ${_entries.length}',
                style: TextStyle(
                    color: p.textSecondary, fontSize: 13.5, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
          ),
        ],
        const SizedBox(width: 10),
        MihrabSecondaryButton(label: i18n.t('action.back', 'رجوع'), height: 34, radius: 12, onPressed: widget.onBack),
      ]),
    );

    Widget body;
    if (_loading) {
      body = const Center(child: CircularProgressIndicator());
    } else if (_entries.isEmpty) {
      body = Center(
        child: Text(i18n.tr('لا توجد أذكار في هذا القسم حالياً.', 'No adhkar entries available in this chapter.'),
            style: TextStyle(color: p.textSecondary)),
      );
    } else {
      final entry = _entries[_index];
      final parts = _parts;
      final text = parts == null ? '${entry['text'] ?? ''}' : parts[_part];
      final target = _target, count = _counts[_index];
      body = Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // The frame takes the size of its dhikr; whatever the length, the lines below it never move.
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _count,
                onHorizontalDragEnd: (d) {
                  final v = d.primaryVelocity ?? 0;
                  final rtl = Directionality.of(context) == TextDirection.rtl;
                  if (v.abs() < 250) return;
                  _go(_index + ((v > 0) == rtl ? 1 : -1));
                },
                child: Center(
                  child: AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: _DhikrTextCard(
                      key: ValueKey('$_index-$_part'),
                      text: text,
                      number: _index + 1,
                      part: parts == null ? null : (_part + 1, parts.length),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Text(_timesLabel(i18n, target),
                textAlign: TextAlign.center, style: TextStyle(color: p.accentPrimary, fontSize: 21, fontWeight: FontWeight.w700)),
            const SizedBox(height: 10),
            SizedBox(height: 22, child: Center(child: _RepeatMarks(count: count, target: target))),
            const SizedBox(height: 14),
            Row(children: [
              TextButton(
                onPressed: () => _showSourceDialog(context, entry),
                style: TextButton.styleFrom(foregroundColor: p.accentPrimary, padding: const EdgeInsets.symmetric(horizontal: 6)),
                child: Text(i18n.t('action.viewSource', i18n.tr('عرض المصدر', 'Show source')),
                    style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700)),
              ),
              const SizedBox(width: 8),
              if (_allCompleted)
                MihrabSecondaryButton(
                  label: i18n.t('adhkar.resetProgress', i18n.tr('إعادة التقدم', 'Reset Progress')),
                  height: 34,
                  radius: 12,
                  onPressed: _restart,
                )
              else
                Expanded(
                  child: Text(
                    i18n.tr('اضغط على الذكر للعدّ', 'Tap to count'),
                    textAlign: TextAlign.end,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: p.textSecondary, fontSize: 12.5),
                  ),
                ),
            ]),
          ]),
        ),
        const SizedBox(width: 12),
        _BeadRail(
          count: _entries.length,
          index: _index,
          done: [for (var i = 0; i < _entries.length; i++) _counts[i] >= _targetAt(i)],
          onPick: _go,
        ),
      ]);
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      header,
      Divider(height: 1, color: p.borderSubtle),
      Expanded(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Padding(padding: const EdgeInsets.fromLTRB(16, 18, 10, 26), child: body),
          ),
        ),
      ),
    ]);
  }
}

/// The repeat marks under the frame: one bar per repeat (up to ten), filled as they are counted; beyond ten a
/// single bar fills with the count beside it.
class _RepeatMarks extends StatelessWidget {
  const _RepeatMarks({required this.count, required this.target});
  final int count, target;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final off = Color.alphaBlend(p.accentPrimary.withValues(alpha: .22), p.bgPrimary);
    if (target > 10) {
      return Row(mainAxisSize: MainAxisSize.min, children: [
        SizedBox(
          width: 170,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(4),
            child: LinearProgressIndicator(value: count / target, minHeight: 7, color: p.accentPrimary, backgroundColor: off),
          ),
        ),
        const SizedBox(width: 10),
        Directionality(
          textDirection: TextDirection.ltr,
          child: Text('$count / $target',
              style: TextStyle(color: p.textSecondary, fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ]);
    }
    return Row(mainAxisSize: MainAxisSize.min, children: [
      for (var i = 0; i < target; i++)
        AnimatedContainer(
          duration: const Duration(milliseconds: 200),
          width: target > 6 ? 18 : 34,
          height: 7,
          margin: const EdgeInsets.symmetric(horizontal: 4),
          decoration: BoxDecoration(color: i < count ? p.accentPrimary : off, borderRadius: BorderRadius.circular(4)),
        ),
    ]);
  }
}

/// The string of beads at the side: one bead per dhikr, filled once counted, the current one larger. It scrolls
/// by hand, and a tap on a bead opens that dhikr.
class _BeadRail extends StatefulWidget {
  const _BeadRail({required this.count, required this.index, required this.done, required this.onPick});
  final int count, index;
  final List<bool> done;
  final ValueChanged<int> onPick;

  @override
  State<_BeadRail> createState() => _BeadRailState();
}

class _BeadRailState extends State<_BeadRail> {
  static const _step = 34.0;
  final _scroll = ScrollController();

  @override
  void didUpdateWidget(covariant _BeadRail old) {
    super.didUpdateWidget(old);
    if (old.index != widget.index) _reveal();
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _reveal(jump: true));
  }

  /// Keeps the current bead in view (in the middle when the string is longer than the rail).
  void _reveal({bool jump = false}) {
    if (!_scroll.hasClients) return;
    final pos = _scroll.position;
    final target = (widget.index * _step - pos.viewportDimension / 2 + _step / 2).clamp(0.0, pos.maxScrollExtent);
    jump ? _scroll.jumpTo(target) : _scroll.animateTo(target, duration: const Duration(milliseconds: 260), curve: Curves.easeOutCubic);
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final thread = Color.alphaBlend(p.accentPrimary.withValues(alpha: .35), p.bgPrimary);
    return SizedBox(
      width: 34,
      child: ListView.builder(
        controller: _scroll,
        padding: const EdgeInsets.symmetric(vertical: 6),
        itemCount: widget.count,
        itemExtent: _step,
        itemBuilder: (context, i) {
          final now = i == widget.index, done = widget.done[i];
          final size = now ? 22.0 : 14.0;
          return GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: () => widget.onPick(i),
            child: Stack(alignment: Alignment.center, children: [
              // The thread runs through every bead.
              Positioned(
                top: i == 0 ? _step / 2 : 0,
                bottom: i == widget.count - 1 ? _step / 2 : 0,
                child: Container(width: 2, color: thread),
              ),
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: size,
                height: size,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: now
                      ? Color.alphaBlend(p.accentPrimary.withValues(alpha: .45), p.bgSurfaceElevated)
                      : done
                          ? p.accentPrimary
                          : p.bgPrimary,
                  border: Border.all(color: now || done ? p.accentPrimary : thread, width: 2),
                  boxShadow: now ? [BoxShadow(color: p.accentPrimary.withValues(alpha: .22), spreadRadius: 5)] : null,
                ),
              ),
            ]),
          );
        },
      ),
    );
  }
}

/// The dhikr's frame. It takes the height of its text, and the text shrinks until the whole dhikr fits the room
/// it has, so nothing is ever scrolled. A tab on the top edge carries the dhikr's number (or the surah's place in
/// a set of surahs).
class _DhikrTextCard extends StatelessWidget {
  const _DhikrTextCard({super.key, required this.text, required this.number, this.part});

  final String text;
  final int number;
  final (int, int)? part;

  static const _padH = 22.0, _padTop = 30.0, _padBottom = 24.0, _gap = 6.0, _lineHeight = 1.95;

  /// The largest size (from [base] down) at which every passage fits [width] x [height].
  static double _fit(List<AdhkarPassage> passages, double width, double height, double base, TextScaler scaler) {
    final hasQuran = passages.any((ps) => ps.quran);
    for (var size = base; size > 12; size -= 1) {
      var h = 0.0;
      for (final ps in passages) {
        final quran = ps.quran;
        final painter = TextPainter(
          text: TextSpan(
            text: quran ? ps.verses.join(' \u06DE ') : ps.text,
            style: TextStyle(
              fontFamily: quran ? kFontQuran : kFontDisplay,
              fontSize: quran || !hasQuran ? size : size * .8,
              height: quran ? 2.05 : _lineHeight,
            ),
          ),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
          textScaler: scaler,
        )..layout(maxWidth: quran ? width - size * 1.2 - 2 : width);
        h += painter.height + (quran ? size * .7 : 0) + _gap;
        painter.dispose();
      }
      // A little room to spare: the painter and the drawn text differ by a few pixels on long passages.
      if (h * 1.06 <= height) return size;
    }
    return 12;
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final passages = adhkarPassages(text);
    final hasQuran = passages.any((ps) => ps.quran);
    final tab = part == null
        ? i18n.tr('الذكر {n}', 'Dhikr {n}').replaceAll('{n}', '$number')
        : i18n.tr('السورة {a} من {b}', 'Surah {a} of {b}').replaceAll('{a}', '${part!.$1}').replaceAll('{b}', '${part!.$2}');
    return LayoutBuilder(builder: (context, box) {
      final width = box.maxWidth - _padH * 2;
      final room = box.maxHeight - _padTop - _padBottom - 14;
      final base = (MediaQuery.sizeOf(context).width * .066).clamp(22.0, 30.0);
      final size = _fit(passages, width, room, base, MediaQuery.textScalerOf(context));
      return Stack(clipBehavior: Clip.none, children: [
        Container(
          margin: const EdgeInsets.only(top: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(26),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [
                Color.alphaBlend(p.accentPrimary.withValues(alpha: .07), p.bgSurfaceElevated),
                p.bgSurfaceElevated,
              ],
            ),
            border: Border.all(color: Color.alphaBlend(p.accentPrimary.withValues(alpha: .45), p.borderStrong), width: 1.4),
            boxShadow: [
              BoxShadow(color: p.accentPrimary.withValues(alpha: .10), blurRadius: 30, offset: const Offset(0, 12)),
              const BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, 4)),
            ],
          ),
          child: Stack(children: [
            // A second, finer line inside the edge.
            Positioned.fill(
              child: IgnorePointer(
                child: Container(
                  margin: const EdgeInsets.all(6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(20),
                    border: Border.all(color: p.accentPrimary.withValues(alpha: .22)),
                  ),
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(_padH, _padTop - 12, _padH, _padBottom),
              child: Directionality(
                textDirection: TextDirection.rtl,
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  for (var i = 0; i < passages.length; i++) ...[
                    if (i > 0) const SizedBox(height: _gap),
                    if (passages[i].quran)
                      _QuranPassageBox(verses: passages[i].verses, fontSize: size)
                    else
                      Text(
                        passages[i].text,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontFamily: kFontDisplay,
                          color: hasQuran ? p.textSecondary : p.textPrimary,
                          fontSize: hasQuran ? size * .8 : size,
                          height: _lineHeight,
                        ),
                      ),
                  ],
                ]),
              ),
            ),
          ]),
        ),
        // The tab sits on the top edge.
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 3),
              decoration: BoxDecoration(
                color: p.bgPrimary,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: Color.alphaBlend(p.accentPrimary.withValues(alpha: .45), p.borderStrong), width: 1.4),
              ),
              child: Text(tab, style: TextStyle(color: p.accentPrimary, fontSize: 12.5, fontWeight: FontWeight.w700)),
            ),
          ),
        ),
      ]);
    });
  }
}

/// `.adhkar-quran`: Hafs font on a glass background with a 2 px strong line on the start edge; verses split by
/// an accent `۞` at .7em.
class _QuranPassageBox extends StatelessWidget {
  const _QuranPassageBox({required this.verses, required this.fontSize});
  final List<String> verses;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Container(
      padding: EdgeInsets.symmetric(horizontal: fontSize * .6, vertical: fontSize * .35),
      decoration: BoxDecoration(
        color: p.bgSurface.withValues(alpha: .45),
        borderRadius: BorderRadius.circular(8),
        border: BorderDirectional(start: BorderSide(color: p.borderStrong, width: 2)),
      ),
      child: RichText(
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
        text: TextSpan(
          style: TextStyle(fontFamily: kFontQuran, color: p.textPrimary, fontSize: fontSize, height: 2.05),
          children: [
            for (var i = 0; i < verses.length; i++) ...[
              if (i > 0)
                TextSpan(
                  text: '\u00A0\u06DE\u00A0',
                  style: TextStyle(color: p.accentPrimary, fontSize: fontSize * .7),
                ),
              TextSpan(text: verses[i]),
            ],
          ],
        ),
      ),
    );
  }
}

/// Legacy helper preserved for compatibility with external callers.
Future<void> openAdhkarGroup(BuildContext context, AppState state, int index) async {
  final groups = await state.adhkarGroups();
  if (!context.mounted || index >= groups.length) return;
  final group = (groups[index] as Map).cast<String, dynamic>();
  final categories = ((group['categories'] as List?) ?? const []).cast<Map>();
  if (categories.isEmpty) return;
  final firstChap = ((categories.first['chapters'] as List?) ?? const []).cast<Map>();
  if (firstChap.isEmpty) return;
  await openAdhkarFullScreenReader(
    context,
    state: state,
    chapterId: firstChap.first['id'] as int,
    trail: [MihrabI18n.of(context).t('nav.adhkar', 'الأذكار'), '${group['title']}'],
  );
}


/// `.adhkar-breadcrumb`: every level but the last is a link back to it; the current level is bold and
/// ellipsized; levels are split by a thin muted chevron. Like the Capacitor build (and Windows Explorer),
/// when the bar is too narrow the earliest levels fold into a leading «…» that drops them down in a
/// Mihrab-styled menu, so the last levels always stay visible.
class AdhkarBreadcrumb extends StatefulWidget {
  const AdhkarBreadcrumb({super.key, required this.trail, this.onTap});
  final List<String> trail;
  final ValueChanged<int>? onTap;

  @override
  State<AdhkarBreadcrumb> createState() => _AdhkarBreadcrumbState();
}

class _AdhkarBreadcrumbState extends State<AdhkarBreadcrumb> {
  final _link = LayerLink();
  OverlayEntry? _menu;

  @override
  void dispose() {
    _closeMenu();
    super.dispose();
  }

  @override
  void didUpdateWidget(covariant AdhkarBreadcrumb old) {
    super.didUpdateWidget(old);
    if (old.trail.join('\u0001') != widget.trail.join('\u0001')) _closeMenu();
  }

  void _closeMenu() {
    _menu?.remove();
    _menu = null;
  }

  void _openMenu(List<int> hidden, double size) {
    if (_menu != null) {
      _closeMenu();
      setState(() {});
      return;
    }
    final overlay = Overlay.maybeOf(context, rootOverlay: true);
    if (overlay == null) return;
    final p = MihrabPalette.of(context);
    final dir = Directionality.of(context);
    final rtl = dir == TextDirection.rtl;
    final startAnchor = rtl ? Alignment.bottomRight : Alignment.bottomLeft;
    final followStart = rtl ? Alignment.topRight : Alignment.topLeft;
    _menu = OverlayEntry(
      builder: (ctx) => Stack(children: [
        Positioned.fill(
          child: GestureDetector(
            behavior: HitTestBehavior.translucent,
            onTap: () => setState(_closeMenu),
          ),
        ),
        CompositedTransformFollower(
          link: _link,
          showWhenUnlinked: false,
          targetAnchor: startAnchor,
          followerAnchor: followStart,
          offset: const Offset(0, 6),
          child: Directionality(
            textDirection: dir,
            child: Material(
              type: MaterialType.transparency,
              child: Container(
                constraints: BoxConstraints(minWidth: 160, maxWidth: math.min(320.0, MediaQuery.sizeOf(ctx).width * .88)),
                padding: const EdgeInsets.all(6),
                decoration: BoxDecoration(
                  color: p.bgSecondary,
                  borderRadius: BorderRadius.circular(13),
                  border: Border.all(color: p.borderSubtle),
                  boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 12))],
                ),
                child: IntrinsicWidth(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      for (final i in hidden)
                        Material(
                          color: Colors.transparent,
                          borderRadius: BorderRadius.circular(8),
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () {
                              setState(_closeMenu);
                              widget.onTap?.call(i);
                            },
                            child: Padding(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              child: Text(
                                widget.trail[i],
                                style: TextStyle(fontFamily: kFontUi, color: p.textPrimary, fontSize: 13, fontWeight: FontWeight.w500),
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ]),
    );
    overlay.insert(_menu!);
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    // release101.css .adhkar-breadcrumb: font-size: clamp(.82rem, .7rem + .55vw, 1.12rem).
    final size = (11.2 + MediaQuery.sizeOf(context).width * .0055).clamp(13.12, 17.92);
    final style = DefaultTextStyle.of(context).style.merge(TextStyle(color: p.textPrimary, fontSize: size));
    final trail = widget.trail;
    final dir = Directionality.of(context);

    double textW(String t, {bool bold = false}) => (TextPainter(
          text: TextSpan(text: t, style: style.copyWith(fontWeight: bold ? FontWeight.w700 : null)),
          textDirection: dir,
          maxLines: 1,
        )..layout())
            .width;

    // release101.css `li:not(:last-child)::after`: a .35em box with 1px left+bottom borders in
    // --text-muted, rotated 45deg (rtl) / -135deg (ltr), margin-inline .45em.
    Widget chevron() => Padding(
          padding: EdgeInsets.symmetric(horizontal: size * .45),
          child: CustomPaint(
            size: Size.square(size * .35),
            painter: _CrumbChevronPainter(p.textMuted, rtl: dir == TextDirection.rtl),
          ),
        );
    final chevW = size * .35 + size * .9;
    Widget link(String label, VoidCallback? onTap, {bool open = false}) => Material(
          color: open ? p.bgSurface.withValues(alpha: .6) : Colors.transparent,
          borderRadius: BorderRadius.circular(size * .35),
          child: InkWell(
            borderRadius: BorderRadius.circular(size * .35),
            hoverColor: p.bgSurface.withValues(alpha: .6),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: size * .4, vertical: size * .25),
              child: Text(label, style: style, maxLines: 1),
            ),
          ),
        );

    return LayoutBuilder(builder: (context, box) {
      final available = box.maxWidth;
      final last = trail.length - 1;
      // Width of each ancestor link with the chevron after it.
      final widths = [for (var i = 0; i < last; i++) textW(trail[i]) + size * .8 + chevW];
      final currentW = last >= 0 ? textW(trail[last], bold: true) : 0.0;
      var total = widths.fold<double>(currentW, (a, w) => a + w);
      var omitted = 0;
      if (total > available && widths.isNotEmpty) {
        total += textW('…') + size * .8 + chevW;
        while (omitted < widths.length && total > available) {
          total -= widths[omitted++];
        }
      }
      if (omitted == 0 && _menu != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted) setState(_closeMenu);
        });
      }
      final hidden = [for (var i = 0; i < omitted; i++) i];
      return Row(children: [
        if (omitted > 0) ...[
          CompositedTransformTarget(
            link: _link,
            child: link('…', () => _openMenu(hidden, size), open: _menu != null),
          ),
          chevron(),
        ],
        for (var i = omitted; i < last; i++) ...[
          link(trail[i], widget.onTap == null ? null : () => widget.onTap!(i)),
          chevron(),
        ],
        if (last >= 0)
          Flexible(
            child: Text(trail[last], style: style.copyWith(fontWeight: FontWeight.w700), maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
      ]);
    });
  }
}


/// The CSS breadcrumb separator: left and bottom 1px borders of a square, rotated about its centre.
class _CrumbChevronPainter extends CustomPainter {
  _CrumbChevronPainter(this.color, {required this.rtl});

  final Color color;
  final bool rtl;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1
      ..style = PaintingStyle.stroke;
    canvas.save();
    canvas.translate(w / 2, w / 2);
    canvas.rotate((rtl ? 45 : -135) * math.pi / 180);
    canvas.translate(-w / 2, -w / 2);
    // CSS borders sit inside the box: the left edge at x=.5, the bottom edge at y=w-.5.
    final path = Path()
      ..moveTo(.5, 0)
      ..lineTo(.5, w - .5)
      ..lineTo(w, w - .5);
    canvas.drawPath(path, paint);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_CrumbChevronPainter old) => old.color != color || old.rtl != rtl;
}

/// Tasbih: the adhkar reader's counter without a dhikr text. The ring counts; − and + change the target at once,
/// the settings button sets it to a number.
class TasbihPage extends StatefulWidget {
  const TasbihPage({super.key, required this.state});
  final AppState state;

  static Future<void> open(BuildContext context, AppState state) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => TasbihPage(state: state)));

  @override
  State<TasbihPage> createState() => _TasbihPageState();
}

/// The tasbih: a tap anywhere counts. On the target a firm vibration, and the next tap opens a new round.
class _TasbihPageState extends State<TasbihPage> {
  int count = 0, rounds = 0;
  late int target = ((widget.state.uiPrefs['tasbihTarget'] as num?)?.toInt() ?? 33).clamp(1, 9999);

  void _setTarget(int t) {
    setState(() => target = t.clamp(1, 9999));
    widget.state.saveUiPrefs({'tasbihTarget': target});
  }

  void _tap() {
    setState(() {
      if (count >= target) {
        count = 0;
        rounds++;
      }
      count++;
    });
    if (count == target) {
      HapticFeedback.heavyImpact();
    } else {
      HapticFeedback.selectionClick();
    }
  }

  void _restart() => setState(() {
        count = 0;
        rounds = 0;
      });

  Future<void> _pickTarget() async {
    final i18n = MihrabI18n.of(context);
    final p = MihrabPalette.of(context);
    final c = TextEditingController();
    final v = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.bgSurfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (d) => Padding(
        padding: EdgeInsets.fromLTRB(20, 18, 20, 20 + MediaQuery.of(d).viewInsets.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(i18n.tr('عدد التسبيح', 'Tasbih count'), style: TextStyle(color: p.textPrimary, fontSize: 18, fontWeight: FontWeight.w700)),
          const SizedBox(height: 16),
          Row(children: [
            for (final n in const [33, 99, 100, 1000])
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  child: Material(
                    color: n == target ? p.accentPrimary : p.bgSurface,
                    borderRadius: BorderRadius.circular(16),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () => Navigator.pop(d, n),
                      child: SizedBox(
                        height: 56,
                        child: Center(
                          child: Text('$n',
                              style: TextStyle(color: n == target ? p.onAccent : p.textPrimary, fontSize: 18, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ]),
          const SizedBox(height: 14),
          Row(children: [
            Expanded(
              child: Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                  controller: c,
                  keyboardType: TextInputType.number,
                  textAlign: TextAlign.center,
                  decoration: InputDecoration(
                    hintText: i18n.tr('عدد آخر', 'Other'),
                    filled: true,
                    fillColor: p.bgSurface,
                    border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide.none),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: () => Navigator.pop(d, int.tryParse(c.text.trim())),
                style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
                child: Text(i18n.tr('اعتمد', 'Set')),
              ),
            ),
          ]),
        ]),
      ),
    );
    if (v != null && v > 0) _setTarget(v);
  }

  Widget _step(IconData icon, VoidCallback onTap) {
    final p = MihrabPalette.of(context);
    return IconButton(
      onPressed: onTap,
      style: IconButton.styleFrom(backgroundColor: p.bgSurface, side: BorderSide(color: p.borderSubtle)),
      icon: Icon(icon, color: p.accentPrimary),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final progress = (count / target).clamp(0.0, 1.0);
    final done = count >= target;
    return Scaffold(
      backgroundColor: p.bgPrimary,
      appBar: AppBar(
        backgroundColor: p.bgPrimary,
        foregroundColor: p.textPrimary,
        elevation: 0,
        title: Text(i18n.tr('التسبيح', 'Tasbih'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: [
          IconButton(tooltip: i18n.tr('من جديد', 'Restart'), onPressed: _restart, icon: const Icon(Icons.restart_alt_rounded)),
        ],
      ),
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: _tap,
        child: SizedBox.expand(
          child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
            TweenAnimationBuilder<double>(
              tween: Tween(end: progress),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOut,
              builder: (_, v, __) => SizedBox(
                width: 250,
                height: 250,
                child: CustomPaint(
                  painter: _TasbihRing(v, done ? const Color(0xFFE5B85B) : p.accentPrimary, p.borderSubtle.withValues(alpha: .5)),
                  child: Center(
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      Text('$count',
                          style: TextStyle(color: p.textPrimary, fontSize: 72, fontWeight: FontWeight.w300, fontFeatures: const [FontFeature.tabularFigures()])),
                      if (rounds > 0)
                        Text(i18n.tf('الدورة {n}', 'Round {n}', {'n': rounds + 1}), style: TextStyle(color: p.textSecondary, fontSize: 13)),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 36),
            // The target: − and + around it, a tap on it opens the choices.
            Directionality(
              textDirection: TextDirection.ltr,
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                _step(Icons.remove_rounded, () => _setTarget(target - 1)),
                const SizedBox(width: 12),
                InkWell(
                  onTap: _pickTarget,
                  borderRadius: BorderRadius.circular(20),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
                    decoration: BoxDecoration(color: p.bgSurface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.borderSubtle)),
                    child: Text('$target', style: TextStyle(color: p.textPrimary, fontSize: 18, fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(width: 12),
                _step(Icons.add_rounded, () => _setTarget(target + 1)),
              ]),
            ),
            const SizedBox(height: 28),
            Text(i18n.tr('اضغط في أي مكان للتسبيح', 'Tap anywhere to count'), style: TextStyle(color: p.textSecondary.withValues(alpha: .7), fontSize: 13)),
          ]),
        ),
      ),
    );
  }
}

class _TasbihRing extends CustomPainter {
  _TasbihRing(this.value, this.color, this.track);
  final double value;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(8);
    canvas.drawArc(r, 0, math.pi * 2, false, Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10);
    if (value <= 0) return;
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * value, false, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 10);
  }

  @override
  bool shouldRepaint(_TasbihRing old) => old.value != value || old.color != color;
}

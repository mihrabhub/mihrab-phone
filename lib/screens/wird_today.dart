// The wird's daily page head: today's portion with a progress ring, the week strip (days the wird was completed,
// from `wirdPlan.history`), the memorization map (30 juz: memorized, current) and today's review card.
import '../core/app_clock.dart';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hifz_plan.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/mihrab_chrome.dart';
import 'mushaf_engine.dart' show QuranCorpus;
import 'mushaf_screen.dart' show MushafScreen;


String _dayKey(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

class WirdTodayPanel extends StatelessWidget {
  const WirdTodayPanel({
    super.key,
    required this.state,
    required this.kind,
    required this.onRead,
    required this.onComplete,
    required this.onContinueFull,
    this.onRoll,
  });
  final AppState state;
  final String kind;
  final VoidCallback onRead, onComplete, onContinueFull;
  final VoidCallback? onRoll;

  Map get _plan => (state.config['wirdPlan'] as Map?) ?? const {};
  List<String> get _days => [for (final d in ((_plan['history'] as Map?)?[kind] as List?) ?? const []) '$d'];

  int get _streak {
    final set = _days.toSet();
    var d = appNow();
    if (!set.contains(_dayKey(d))) d = d.subtract(const Duration(days: 1));
    var n = 0;
    while (set.contains(_dayKey(d))) {
      n++;
      d = d.subtract(const Duration(days: 1));
    }
    return n;
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final summary = state.wird?['${kind}Summary'] as Map?;
    final pct = kind == 'hifz' && state.taahud ? 1.0 : state.wirdProgress(kind) / 100;
    final bounds = summary?['boundaries'] as Map?;
    final start = bounds?['start'] as Map?, end = bounds?['end'] as Map?;
    final doneToday = _days.contains(_dayKey(appNow()));
    final hifz = kind == 'hifz';
    final keep = hifz && state.taahud;
    final (kA, kB) = state.taahudJuz(appNow());
    final sameSurah = end == null || start?['surahName'] == end['surahName'];
    final sStart = start == null ? '' : i18n.surahNameByArabic('${start['surahName'] ?? ''}');
    final sEnd = end == null ? '' : i18n.surahNameByArabic('${end['surahName'] ?? ''}');
    final title = start == null ? '' : sStart;
    final detail = start == null
        ? ''
        : sameSurah
            ? i18n.tf('الآيات {n}–{n2}', 'Verses {n}–{n2}', {'n': start['ayah'], 'n2': end?['ayah'] ?? start['ayah']})
            : i18n.tf('{n} {n2} ← {n3} {n4}', '{n} {n2} → {n3} {n4}', {'n': sStart, 'n2': start['ayah'], 'n3': sEnd, 'n4': end['ayah']});
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      MihrabCardPanel(
        padding: const EdgeInsets.fromLTRB(20, 20, 20, 14),
        radius: 24,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(keep ? i18n.tr('مراجعة اليوم', "Today's review") : hifz ? i18n.tr('حفظ اليوم', "Today's memorization") : i18n.tr('ورد اليوم', "Today's wird"),
                    style: TextStyle(color: p.textSecondary, fontSize: 13)),
                const SizedBox(height: 6),
                Text(keep ? (kA == 1 && kB == 30 ? i18n.tr('المصحف كاملًا', 'The whole Quran') : i18n.tf('الأجزاء {kA}–{kB}', 'Juz {kA}–{kB}', {'kA': kA, 'kB': kB})) : title,
                    style: TextStyle(fontFamily: kFontDisplay, fontFamilyFallback: kFontFallback, fontSize: 26, height: 1.3, color: p.textPrimary)),
                const SizedBox(height: 2),
                keep
                    ? Text(i18n.tr('خطة التعاهد', 'Keeping plan'), style: TextStyle(color: p.textSecondary, fontSize: 13.5))
                    : hifz
                    ? _HifzDetail(state: state, plan: _plan, summary: summary, fallback: detail)
                    : Text(detail, style: TextStyle(color: p.textSecondary, fontSize: 13.5)),
              ]),
            ),
            const SizedBox(width: 14),
            SizedBox(
              width: 76,
              height: 76,
              child: CustomPaint(
                painter: _RingPainter(pct.toDouble(), p.accentPrimary, p.borderSubtle.withValues(alpha: .6)),
                child: Center(
                  child: Text('${(pct * 100).round()}${i18n.language.code == 'ar' ? '٪' : '%'}', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: p.textPrimary)),
                ),
              ),
            ),
          ]),
          const SizedBox(height: 18),
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 48,
                child: FilledButton(
                  onPressed: keep ? () => MushafScreen.open(context, state, 'review', review: {'unit': 'juz', 'startNumber': kA, 'endNumber': kB}) : onRead,
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accentPrimary,
                    foregroundColor: p.onAccent,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                  ),
                  child: Text(keep ? i18n.tr('ابدأ المراجعة', 'Start review') : hifz ? i18n.tr('ابدأ الحفظ', 'Start') : i18n.tr('اقرأ الورد', 'Read'),
                      style: const TextStyle(fontSize: 15.5, fontWeight: FontWeight.w700)),
                ),
              ),
            ),
            const SizedBox(width: 10),
            SizedBox(
              height: 48,
              child: OutlinedButton.icon(
                onPressed: keep ? state.completeTaahudDay : onComplete,
                icon: Icon(Icons.check_rounded, size: 19, color: p.accentPrimary),
                label: Text(i18n.tr('أتممته', 'Done'), style: TextStyle(color: p.accentPrimary, fontWeight: FontWeight.w600)),
                style: OutlinedButton.styleFrom(
                  side: BorderSide(color: p.borderSubtle),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                ),
              ),
            ),
          ]),
          if (onRoll != null)
            Center(
              child: TextButton.icon(
                onPressed: onRoll,
                icon: Icon(Icons.shuffle_rounded, size: 17, color: p.textSecondary),
                label: Text(i18n.tr('ورد عشوائي آخر', 'Another portion'), style: TextStyle(color: p.textSecondary, fontSize: 13)),
              ),
            ),
          Divider(height: 20, color: p.borderSubtle.withValues(alpha: .5)),
          _WeekStrip(days: _days.toSet(), streak: _streak, doneToday: doneToday),
        ]),
      ),
      if (keep) ...[
        const SizedBox(height: 12),
        _TaahudWeek(state: state),
      ] else if (hifz) ...[
        const SizedBox(height: 12),
        _HifzMap(state: state, plan: _plan, summary: summary),
      ] else if (summary != null) ...[
        const SizedBox(height: 12),
        _KhatmaMap(state: state, summary: summary),
      ],
    ]);
  }
}

class _RingPainter extends CustomPainter {
  _RingPainter(this.value, this.color, this.track);
  final double value;
  final Color color, track;
  @override
  void paint(Canvas canvas, Size size) {
    final r = (Offset.zero & size).deflate(6);
    canvas.drawArc(r, 0, math.pi * 2, false, Paint()
      ..color = track
      ..style = PaintingStyle.stroke
      ..strokeWidth = 6);
    canvas.drawArc(r, -math.pi / 2, math.pi * 2 * value.clamp(.005, 1), false, Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 6);
  }

  @override
  bool shouldRepaint(_RingPainter old) => old.value != value || old.color != color;
}

class _WeekStrip extends StatelessWidget {
  const _WeekStrip({required this.days, required this.streak, required this.doneToday});
  final Set<String> days;
  final int streak;
  final bool doneToday;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final today = appNow();
    const ar = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    final isAr = i18n.language.code == 'ar';
    return Column(children: [
      Row(children: [
        for (var k = 0; k < 7; k++)
          Expanded(
            child: Builder(builder: (context) {
              final monday = DateTime(today.year, today.month, today.day - (today.weekday - 1));
              final d = DateTime(monday.year, monday.month, monday.day + k);
              final done = days.contains(_dayKey(d));
              final isToday = d.weekday == today.weekday;
              final future = d.weekday > today.weekday;
              const gold = Color(0xFFE5B85B);
              return Column(children: [
                FittedBox(fit: BoxFit.scaleDown, child: Text(isAr ? ar[d.weekday - 1] : i18n.weekdayShort(d.weekday),
                    maxLines: 1,
                    style: TextStyle(color: isToday ? gold : p.textSecondary, fontSize: 11, fontWeight: isToday ? FontWeight.w700 : FontWeight.w400))),
                const SizedBox(height: 5),
                Container(
                  width: 26,
                  height: 26,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done ? p.accentPrimary : Colors.transparent,
                    border: Border.all(
                        color: isToday ? gold : p.borderSubtle.withValues(alpha: future ? .3 : .6), width: isToday ? 2.4 : 1),
                    boxShadow: isToday ? [BoxShadow(color: gold.withValues(alpha: .25), blurRadius: 0, spreadRadius: 3)] : null,
                  ),
                  child: done ? Icon(Icons.check_rounded, size: 15, color: p.onAccent) : null,
                ),
              ]);
            }),
          ),
      ]),
      const SizedBox(height: 10),
      // The streak counts from 1 and holds until the day ends; only a whole missed day breaks it.
      Builder(builder: (_) {
        final n = math.max(1, streak);
        return Row(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.end, children: [
          StreakFlame(days: n),
          const SizedBox(width: 6),
          Text((n == 1 ? i18n.tr('يوم واحد', '1-day streak') : n == 2 ? i18n.tr('يومان متتاليان', '2-day streak') : n <= 10 ? i18n.tf('{n} أيام متتالية', '{n}-day streak', {'n': n}) : i18n.tf('{n} يومًا متتاليًا', '{n}-day streak', {'n': n})),
              style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600)),
        ]);
      }),
    ]);
  }
}

/// 30 juz: memorized, the one being memorized now, the rest. Plus today's review suggestion.
bool _fixedOnce = false;

class _HifzMap extends StatelessWidget {
  const _HifzMap({required this.state, required this.plan, required this.summary});
  final AppState state;
  final Map plan;
  final Map? summary;

  @override
  Widget build(BuildContext context) {
    final riwaya = '${(state.config['quranWird'] as Map?)?['riwaya'] ?? 'hafs'}';
    return FutureBuilder<QuranCorpus>(
      future: QuranCorpus.load(riwaya),
      builder: (context, snap) {
        final c = snap.data;
        if (c == null) return const SizedBox(height: 120);
        final p = MihrabPalette.of(context);
        final i18n = MihrabI18n.of(context);
        final order = '${plan['hifzOrder'] ?? 'forward'}';
        // Today's portion is numbered in its own unit (page, hizb, juz…): turned into pages here, or a juz-sized
        // portion read as page numbers puts the journey in the wrong juz.
        final unitK = '${summary?['unit'] ?? 'page'}';
        final sn = (summary?['startNumber'] as num?)?.toInt() ?? 1;
        final en = (summary?['endNumber'] as num?)?.toInt() ?? sn;
        final hv = hifzVerses(c, plan, summary) ?? (c.units[unitK]![sn - 1][0], c.units[unitK]![en - 1][1]);
        final (pa, _) = unitPages(c, unitK, sn);
        final (_, pb) = unitPages(c, unitK, en);
        final page = pa;
        final amountPages = math.max(1, pb - pa + 1);
        // A position saved before the shared-page fix (from An-Nas, the page holding the end of the juz before the
        // memorized run was skipped): moved once to the right page.
        if (order == 'reverse' && unitK == 'page' && !_fixedOnce) {
          final unit = '${plan['memorizedUnit'] ?? 'juz'}';
          final mem = {for (final n in (plan['memorizedUnits'] as List?) ?? const []) (n as num).toInt()};
          final count = c.units[unit]!.length;
          final u = reverseTarget(mem, count);
          if (u != null && u < count) {
            // Earlier rules started just above the memorized run (by page, then on its shared page).
            final first = unitPages(c, unit, u + 1).$1;
            final shared = c.units['page']![first - 1][0] != c.units[unit]![u][0];
            final olds = {(first - amountPages).clamp(1, 604), ((shared ? first : first - 1) - amountPages + 1).clamp(1, 604)};
            final now = unitPages(c, unit, u).$1;
            if (olds.contains(sn) && sn != now) {
              _fixedOnce = true;
              WidgetsBinding.instance.addPostFrameCallback((_) => state.setWirdUnitPosition('hifz', now));
            }
          }
        }
        // Memorized juz: from the marked units / surahs (a juz counts once all its pages are known).
        final known = <int>{};
        final pagesKnown = <int>{};
        void addUnit(String kind, int n) {
          final (a, b) = unitPages(c, kind, n);
          for (var x = a; x <= b; x++) {
            pagesKnown.add(x);
          }
        }
        if (order == 'random') {
          for (final n in (plan['memorizedSurahs'] as List?) ?? const []) {
            addUnit('surah', (n as num).toInt());
          }
        } else {
          final unit = '${plan['memorizedUnit'] ?? 'juz'}';
          for (final n in (plan['memorizedUnits'] as List?) ?? const []) {
            addUnit(unit, (n as num).toInt());
          }
          // Pages already passed in the memorization direction since the plan began.
          final startPage = orderedStartPage(c, unit, {for (final n in (plan['memorizedUnits'] as List?) ?? const []) (n as num).toInt()},
              order == 'reverse', amountPages);
          if (order == 'reverse') {
            // Inside the unit being memorized, from its head down to today's portion.
            for (var x = startPage; x < page; x++) {
              pagesKnown.add(x);
            }
          } else {
            for (var x = startPage; x < page; x++) {
              pagesKnown.add(x);
            }
          }
        }
        var currentJuz = 1;
        for (var j = 1; j <= 30; j++) {
          final (a, b) = unitPages(c, 'juz', j);
          final jv = c.units['juz']![j - 1];
          if (hv.$1 >= jv[0] && hv.$1 <= jv[1]) currentJuz = j;
          var all = true;
          for (var x = a; x <= b && all; x++) {
            all = pagesKnown.contains(x);
          }
          if (all) known.add(j);
        }
        // Review: the last pages memorized just before today's portion.
        // From An-Nas at a unit's head: the head of the memorized run above it; otherwise the pages just before.
        final mUnit = '${plan['memorizedUnit'] ?? 'juz'}';
        final memSet = {for (final n in (plan['memorizedUnits'] as List?) ?? const []) (n as num).toInt()};
        final target = order == 'reverse' ? reverseTarget(memSet, c.units[mUnit]!.length) : null;
        final atHead = order == 'reverse' && (target == null || page <= unitPages(c, mUnit, target).$1);
        final runPage = target != null && target < c.units[mUnit]!.length ? unitPages(c, mUnit, target + 1).$1 : page;
        final reviewFrom = atHead ? runPage : math.max(1, page - 5);
        final reviewTo = atHead ? math.min(604, runPage + 4) : page - 1;
        final hasReview = order != 'random' && reviewTo >= reviewFrom && (pagesKnown.contains(reviewFrom) || atHead && memSet.isNotEmpty);
        // The review's verses: right after today's portion (from An-Nas) or right before it, ending on page edges.
        final tStart = hv.$1, tEnd = hv.$2;
        final vCount = c.units['page']!.last[1];
        final rvFrom = atHead
            ? (target != null && target < c.units[mUnit]!.length ? c.units[mUnit]![target][0] : tEnd + 1)
            : c.units['page']![reviewFrom - 1][0];
        final rvTo = atHead ? c.units['page']![math.min(reviewTo, c.units['page']!.length) - 1][1] : tStart - 1;
        String vref(int v) {
          final s = c.surahs.firstWhere((x) => (x['start'] as int) <= v && v <= (x['end'] as int), orElse: () => c.surahs.last);
          return '${s['name']} ${v - (s['start'] as int) + 1}';
        }
        final lastSurah = order == 'random' && (plan['memorizedSurahs'] as List?)?.isNotEmpty == true
            ? '${c.surah(((plan['memorizedSurahs'] as List).last as num).toInt())['name']}'
            : null;
        // Where the journey stands: the juz and hizb being memorized, today's verses, the way to the juz's end.
        var currentHizb = 1;
        for (var h = 1; h <= 60; h++) {
          final hz = c.units['hizb']![h - 1];
          if (hv.$1 >= hz[0] && hv.$1 <= hz[1]) currentHizb = h;
        }
        final (ja, jb) = unitPages(c, 'juz', currentJuz);
        final juzPages = jb - ja + 1;
        var juzDone = 0;
        for (var x = ja; x <= jb; x++) {
          if (pagesKnown.contains(x)) juzDone++;
        }
        final left = juzPages - juzDone;
        final journeySurahs = <String>[
          for (final s in c.surahs)
            if ((s['start'] as int) <= c.units['juz']![currentJuz - 1][1] && (s['end'] as int) >= c.units['juz']![currentJuz - 1][0])
              i18n.surahName((s['number'] as num).toInt(), '${s['name']}')
        ];
        return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (hasReview || lastSurah != null) ...[
            GestureDetector(
              onTap: () {
                final n = lastSurah != null ? ((plan['memorizedSurahs'] as List).last as num).toInt() : 0;
                final from = lastSurah != null ? c.surah(n)['start'] as int : rvFrom;
                final to = lastSurah != null ? c.surah(n)['end'] as int : math.min(rvTo, vCount);
                if (to < from) return;
                MushafScreen.open(context, state, 'review', review: {'unit': 'verse', 'startNumber': from, 'endNumber': to});
              },
              child: Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: p.bgSurface.withValues(alpha: .6),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: p.borderSubtle.withValues(alpha: .6)),
              ),
              child: Row(children: [
                Icon(Icons.replay_rounded, color: p.accentPrimary),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i18n.tr('مراجعة اليوم', "Today's review"),
                        style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text(
                      lastSurah != null
                          ? i18n.tf('راجع سورة {lastSurah} قبل حفظ الجديد.', 'Review {lastSurah} before the new portion.', {'lastSurah': lastSurah})
                          : i18n.tf('{n} ← {n2}', '{n} → {n2}', {'n': vref(rvFrom), 'n2': vref(rvTo)}),
                      style: TextStyle(color: p.textSecondary, fontSize: 13),
                    ),
                  ]),
                ),
                Icon(Icons.chevron_right_rounded, color: p.textSecondary),
              ]),
            ),
            ),
            const SizedBox(height: 12),
          ],
          MihrabCardPanel(
            padding: const EdgeInsets.all(18),
            radius: 22,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(i18n.tr('رحلة الحفظ', 'Memorization journey'), style: TextStyle(color: p.textSecondary, fontSize: 13)),
              const SizedBox(height: 8),
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                Text(i18n.tf('الجزء {currentJuz}', 'Juz {currentJuz}', {'currentJuz': currentJuz}),
                    style: TextStyle(fontFamily: kFontDisplay, fontSize: 30, height: 1.2, color: p.textPrimary)),
                const SizedBox(width: 10),
                Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Text(i18n.tf('الحزب {currentHizb}', 'Hizb {currentHizb}', {'currentHizb': currentHizb}), style: TextStyle(color: p.textSecondary, fontSize: 14)),
                ),
              ]),
              const SizedBox(height: 4),
              Text(journeySurahs.length <= 4 ? journeySurahs.join(' · ') : '${journeySurahs.first} … ${journeySurahs.last}',
                  style: TextStyle(color: p.textSecondary, fontSize: 13)),
              const SizedBox(height: 14),
              ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: juzPages == 0 ? 0 : juzDone / juzPages,
                  minHeight: 8,
                  color: p.accentPrimary,
                  backgroundColor: p.borderSubtle.withValues(alpha: .5),
                ),
              ),
              const SizedBox(height: 8),
              Text(
                left <= 0
                    ? i18n.tr('أتممت هذا الجزء، بارك الله فيك', 'This juz is done')
                    : _pagesLeft(i18n, left, currentJuz),
                style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600),
              ),
              const SizedBox(height: 14),
              Directionality(
                textDirection: TextDirection.ltr,
                child: GridView.count(
                  crossAxisCount: 10,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  mainAxisSpacing: 4,
                  crossAxisSpacing: 4,
                  childAspectRatio: 1.5,
                  children: [
                    for (var j = 1; j <= 30; j++)
                      Container(
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: known.contains(j)
                              ? p.accentPrimary
                              : j == currentJuz
                                  ? const Color(0xFFE5B85B)
                                  : p.borderSubtle.withValues(alpha: .35),
                          borderRadius: BorderRadius.circular(5),
                        ),
                        child: Text('$j',
                            style: TextStyle(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w600,
                                color: known.contains(j) || j == currentJuz ? p.onAccent : p.textSecondary)),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 6),
              Text(i18n.tf('{length} من 30 جزءًا محفوظة', '{length} of 30 juz memorized', {'length': known.length}),
                  style: TextStyle(color: p.textSecondary, fontSize: 12)),
            ]),
          ),
        ]);
      },
    );
  }
}

/// The reading journey (khatma), shaped like the memorization one: the juz being read, the way to its end and
/// the 30 juz, read in order from Al-Fatiha.
class _KhatmaMap extends StatelessWidget {
  const _KhatmaMap({required this.state, required this.summary});
  final AppState state;
  final Map summary;

  @override
  Widget build(BuildContext context) {
    final riwaya = '${(state.config['quranWird'] as Map?)?['riwaya'] ?? 'hafs'}';
    return FutureBuilder<QuranCorpus>(
      future: QuranCorpus.load(riwaya),
      builder: (context, snap) {
        final c = snap.data;
        if (c == null) return const SizedBox(height: 120);
        final p = MihrabPalette.of(context);
        final i18n = MihrabI18n.of(context);
        final unit = '${summary['unit'] ?? 'page'}';
        final page = unitPages(c, unit, (summary['startNumber'] as num?)?.toInt() ?? 1).$1;
        var juz = 1, hizb = 1;
        for (var j = 1; j <= 30; j++) {
          final (a, b) = unitPages(c, 'juz', j);
          if (page >= a && page <= b) juz = j;
        }
        for (var h = 1; h <= 60; h++) {
          final (a, b) = unitPages(c, 'hizb', h);
          if (page >= a && page <= b) hizb = h;
        }
        final (ja, jb) = unitPages(c, 'juz', juz);
        final juzPages = jb - ja + 1, done = page - ja, left = juzPages - done;
        final surahs = <String>[
          for (final s in c.surahs)
            if ((s['start'] as int) <= c.units['juz']![juz - 1][1] && (s['end'] as int) >= c.units['juz']![juz - 1][0])
              i18n.surahName((s['number'] as num).toInt(), '${s['name']}')
        ];
        return MihrabCardPanel(
          padding: const EdgeInsets.all(18),
          radius: 22,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(i18n.tr('رحلة الختمة', 'Khatma journey'), style: TextStyle(color: p.textSecondary, fontSize: 13)),
            const SizedBox(height: 8),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Text(i18n.tf('الجزء {juz}', 'Juz {juz}', {'juz': juz}), style: TextStyle(fontFamily: kFontDisplay, fontFamilyFallback: kFontFallback, fontSize: 30, height: 1.2, color: p.textPrimary)),
              const SizedBox(width: 10),
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Text(i18n.tf('الحزب {hizb}', 'Hizb {hizb}', {'hizb': hizb}), style: TextStyle(color: p.textSecondary, fontSize: 14)),
              ),
            ]),
            const SizedBox(height: 4),
            Text(surahs.length <= 4 ? surahs.join(' · ') : '${surahs.first} … ${surahs.last}', style: TextStyle(color: p.textSecondary, fontSize: 13)),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: LinearProgressIndicator(
                value: juzPages == 0 ? 0 : done / juzPages,
                minHeight: 8,
                color: p.accentPrimary,
                backgroundColor: p.borderSubtle.withValues(alpha: .5),
              ),
            ),
            const SizedBox(height: 8),
            Text(
              _pagesLeft(i18n, left, juz),
              style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 14),
            Directionality(
              textDirection: TextDirection.ltr,
              child: GridView.count(
                crossAxisCount: 10,
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                childAspectRatio: 1.5,
                children: [
                  for (var j = 1; j <= 30; j++)
                    Container(
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: j < juz ? p.accentPrimary : j == juz ? const Color(0xFFE5B85B) : p.borderSubtle.withValues(alpha: .35),
                        borderRadius: BorderRadius.circular(5),
                      ),
                      child: Text('$j',
                          style: TextStyle(fontSize: 10.5, fontWeight: FontWeight.w600, color: j <= juz ? p.onAccent : p.textSecondary)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Text(i18n.tf('{n} من 30 جزءًا مقروءة في هذه الختمة', '{n} of 30 juz read in this khatma', {'n': juz - 1}),
                style: TextStyle(color: p.textSecondary, fontSize: 12)),
          ]),
        );
      },
    );
  }
}

/// Today's hifz verses as the mushaf will open them (a page shared with the memorized run cut at the run).
class _HifzDetail extends StatelessWidget {
  const _HifzDetail({required this.state, required this.plan, required this.summary, required this.fallback});
  final AppState state;
  final Map plan;
  final Map? summary;
  final String fallback;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final style = TextStyle(color: p.textSecondary, fontSize: 13.5);
    return FutureBuilder<QuranCorpus>(
      future: QuranCorpus.load('${(state.config['quranWird'] as Map?)?['riwaya'] ?? 'hafs'}'),
      builder: (context, snap) {
        final c = snap.data;
        final hv = c == null ? null : hifzVerses(c, plan, summary);
        if (c == null || hv == null) return Text(fallback, style: style);
        Map<String, dynamic> sOf(int v) => c.surahs.firstWhere((x) => (x['start'] as int) <= v && v <= (x['end'] as int), orElse: () => c.surahs.last);
        final a = sOf(hv.$1), b = sOf(hv.$2);
        final ay = hv.$1 - (a['start'] as int) + 1, by = hv.$2 - (b['start'] as int) + 1;
        return Text(
          a['name'] == b['name']
              ? i18n.tf('{n} {ay}–{by}', '{n} {ay}–{by}', {'n': a['name'], 'ay': ay, 'by': by})
              : i18n.tf('{n} {ay} ← {n2} {by}', '{n} {ay} → {n2} {by}', {'n': a['name'], 'ay': ay, 'n2': b['name'], 'by': by}),
          style: style,
        );
      },
    );
  }
}

/// The streak's flame: it sways, grows and warms with the days; a glow on 7, 30 and 100.
class StreakFlame extends StatefulWidget {
  const StreakFlame({super.key, required this.days});
  final int days;
  @override
  State<StreakFlame> createState() => _StreakFlameState();
}

class _StreakFlameState extends State<StreakFlame> with SingleTickerProviderStateMixin {
  late final AnimationController _c = AnimationController(vsync: this, duration: const Duration(milliseconds: 1400))..repeat(reverse: true);

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final k = (math.log(widget.days) / math.log(120)).clamp(0.0, 1.0);
    final size = 18 + k * 18;
    final milestone = const {7, 30, 100}.contains(widget.days);
    final outer = Color.lerp(const Color(0xFFEF9F27), const Color(0xFFD85A30), (k - .5).clamp(0, .5) * 2)!;
    return AnimatedBuilder(
      animation: _c,
      builder: (_, child) => Transform(
        alignment: Alignment.bottomCenter,
        transform: Matrix4.diagonal3Values(1, 1 + .08 * _c.value, 1),
        child: child,
      ),
      child: Container(
        decoration: BoxDecoration(shape: BoxShape.circle, boxShadow: [
          BoxShadow(color: const Color(0xFFFAC775).withValues(alpha: milestone ? .6 : .25 * k), blurRadius: milestone ? 18 : 10 * k),
        ]),
        child: ShaderMask(
          shaderCallback: (r) => RadialGradient(
            center: const Alignment(0, .5),
            radius: .9,
            colors: [const Color(0xFFFFE7A8), const Color(0xFFFAC775), outer],
            stops: const [0, .5, 1],
          ).createShader(r),
          child: Icon(Icons.local_fire_department_rounded, size: size, color: Colors.white),
        ),
      ),
    );
  }
}

/// The keeping plan's week: what each day reviews, today lit.
class _TaahudWeek extends StatelessWidget {
  const _TaahudWeek({required this.state});
  final AppState state;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final now = appNow();
    final monday = DateTime(now.year, now.month, now.day - (now.weekday - 1));
    const ar = ['الإثنين', 'الثلاثاء', 'الأربعاء', 'الخميس', 'الجمعة', 'السبت', 'الأحد'];
    return MihrabCardPanel(
      padding: const EdgeInsets.all(18),
      radius: 22,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(i18n.tr('خطة التعاهد', 'Keeping plan'), style: TextStyle(color: p.textSecondary, fontSize: 13)),
        const SizedBox(height: 4),
        Text(i18n.tr('المصحف كاملًا في ستة أيام، ويوم الأحد ختمة مراجعة', 'The whole Quran in six days, and a full review on Sunday'),
            style: TextStyle(color: p.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w600)),
        const SizedBox(height: 12),
        for (var k = 0; k < 7; k++)
          Builder(builder: (_) {
            final d = DateTime(monday.year, monday.month, monday.day + k);
            final (a, b) = state.taahudJuz(d);
            final today = d.weekday == now.weekday;
            return Container(
              margin: const EdgeInsets.only(bottom: 6),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
              decoration: BoxDecoration(
                color: today ? p.accentPrimary : p.bgSurface.withValues(alpha: .6),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(children: [
                Expanded(
                  child: Text(i18n.language.code == 'ar' ? ar[k] : i18n.weekdayShort(d.weekday),
                      style: TextStyle(color: today ? p.onAccent : p.textPrimary, fontWeight: today ? FontWeight.w700 : FontWeight.w500)),
                ),
                Text(a == 1 && b == 30 ? i18n.tr('المصحف كاملًا', 'Whole Quran') : i18n.tf('الأجزاء {a}–{b}', 'Juz {a}–{b}', {'a': a, 'b': b}),
                    style: TextStyle(color: today ? p.onAccent : p.textSecondary)),
              ]),
            );
          }),
      ]),
    );
  }
}

/// "N pages left to finish juz J", with the Arabic count forms.
String _pagesLeft(MihrabI18n i18n, int left, int juz) => switch (left) {
      1 => i18n.tf('بقيت صفحة لتختم الجزء {juz}', '1 page to finish juz {juz}', {'juz': juz}),
      2 => i18n.tf('بقيت صفحتان لتختم الجزء {juz}', '2 pages to finish juz {juz}', {'juz': juz}),
      <= 10 => i18n.tf('بقي {n} صفحات لتختم الجزء {juz}', '{n} pages to finish juz {juz}', {'n': left, 'juz': juz}),
      _ => i18n.tf('بقي {n} صفحة لتختم الجزء {juz}', '{n} pages to finish juz {juz}', {'n': left, 'juz': juz}),
    };

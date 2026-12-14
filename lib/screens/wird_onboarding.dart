import 'dart:math' as math;

// Wird onboarding: full-screen questions shown the first time the Quran page opens (and again from the wird
// settings or developer options). Each answer is a card (an icon, a calligraphic word or a number, with one
// line explaining it). The answers are written into the existing wird model (quranWird: unit/amount/riwaya)
// plus a phone-only `wirdPlan` (mode, durations, hifz order, times), and the times become custom reminders.
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hifz_plan.dart';
import '../core/ramadan.dart';
import '../core/notification_rules.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/svg_canvas.dart';
import 'mushaf_engine.dart' show QuranCorpus;
import 'prayer_screen.dart' show prayerIconSvg;

const _gold = Color(0xFFD9B977);
const _totalRubs = 240;

// Icons (24×24 line art, same stroke as the prayer icons).
const _iconOpenMushaf = '<path d="M12 6C9.5 4 6 3.6 3 4.5v12c3-.9 6.5-.5 9 1.5 2.5-2 6-2.4 9-1.5v-12C18 3.6 14.5 4 12 6Zm0 0v12"/>'
    '<path d="M5 21.5l7-3 7 3"/>';
const _iconClock = '<circle cx="12" cy="12" r="8.5"/><path d="M12 7.5V12l3 2"/>';
const _iconNone = '<path d="M6 9a6 6 0 0 1 12 0c0 4 1.5 6 2 7H4c.5-1 2-3 2-7Z"/><path d="M10 20a2 2 0 0 0 4 0M3 3l18 18"/>';

/// Rub' al-hizb per day for a khatma in [days] days (at least one).
int rubsPerDay(int days) => (_totalRubs / days.clamp(1, 3650)).round().clamp(1, _totalRubs);

/// "جزء وحزب", "نصف حزب"… for a number of rub's.
String rubsLabel(MihrabI18n i18n, int rubs) {
  final j = rubs ~/ 8, h = (rubs % 8) ~/ 4, r = rubs % 4;
  final parts = <String>[
    if (j == 1) i18n.tr('جزء', '1 juz'),
    if (j == 2) i18n.tr('جزءان', '2 juz'),
    if (j >= 3 && j <= 10) i18n.tf('{j} أجزاء', '{j} juz', {'j': j}),
    if (j > 10) i18n.tf('{j} جزءًا', '{j} juz', {'j': j}),
    if (h == 1) i18n.tr('حزب', '1 hizb'),
    if (r == 1) i18n.tr('ربع حزب', 'a quarter hizb'),
    if (r == 2) i18n.tr('نصف حزب', 'half a hizb'),
    if (r == 3) i18n.tr('ثلاثة أرباع حزب', 'three quarters of a hizb'),
  ];
  return parts.join(i18n.tr(' و', ' and '));
}

/// The wird unit and amount for [rubs] per day: whole juz, else whole hizb, else rub'.
(String, int) _unitFor(int rubs) {
  if (rubs % 8 == 0) return ('juz', rubs ~/ 8);
  if (rubs % 4 == 0) return ('hizb', rubs ~/ 4);
  return ('rub', rubs);
}

/// Opens the questions over the current screen. [prefill] uses the saved plan and wird settings.
Future<void> showWirdOnboarding(BuildContext context, AppState state) {
  return Navigator.of(context).push(PageRouteBuilder<void>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, __, ___) => _WirdOnboarding(state: state),
    transitionsBuilder: (_, a, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  ));
}

/// Whether the questions should open by themselves (never answered yet).
bool wirdOnboardingDue(AppState state) => (state.config['wirdPlan'] as Map?)?['onboarded'] != true;

class _WirdOnboarding extends StatefulWidget {
  const _WirdOnboarding({required this.state});
  final AppState state;
  @override
  State<_WirdOnboarding> createState() => _WirdOnboardingState();
}

class _WirdOnboardingState extends State<_WirdOnboarding> {
  late String mode; // reading | hifz | both
  late String riwaya;
  late int readingDays;
  bool manualDays = false;
  bool manualInMonths = false;
  int manualValue = 30;
  late String hifzOrder; // forward | reverse | random
  late int hifzPages;
  bool hifzManual = false;
  late String memUnit; // juz | hizb
  late Set<int> memUnits, memSurahs;
  QuranCorpus? corpus;
  RamadanInfo? ramadan;
  int ramadanKhatmas = 0; // 0: not a Ramadan khatma
  String surahQuery = '';
  late String readingTime, hifzTime; // fajr | asr | isha | fixed | none
  late String readingClock, hifzClock;
  int step = 0;
  bool saving = false;
  String? error;

  AppState get s => widget.state;

  @override
  void initState() {
    super.initState();
    final plan = (s.config['wirdPlan'] as Map?) ?? const {};
    final qw = (s.config['quranWird'] as Map?) ?? const {};
    final nm = '${qw['notificationMode'] ?? 'both'}';
    mode = '${plan['mode'] ?? (nm == 'reading_only' ? 'reading' : nm == 'hifz_only' ? 'hifz' : 'reading')}';
    riwaya = '${qw['riwaya'] ?? 'hafs'}';
    final reading = (qw['reading'] as Map?) ?? const {};
    final unit = '${reading['unit'] ?? 'juz'}';
    final amount = (reading['amount'] as num?)?.toInt() ?? 1;
    final rubs = amount * (unit == 'juz' ? 8 : unit == 'hizb' ? 4 : unit == 'rub' ? 1 : 1);
    readingDays = (plan['readingDays'] as num?)?.toInt() ?? (_totalRubs / rubs).round().clamp(1, 3650);
    if (![14, 30, 60].contains(readingDays)) {
      manualDays = true;
      manualValue = readingDays;
    }
    hifzOrder = '${plan['hifzOrder'] ?? 'forward'}';
    final hifz = (qw['hifz'] as Map?) ?? const {};
    hifzPages = hifz['unit'] == 'page' ? ((hifz['amount'] as num?)?.toInt() ?? 1).clamp(1, 20) : 1;
    hifzManual = hifzPages > 3;
    memUnit = '${plan['memorizedUnit'] ?? 'juz'}';
    memUnits = {for (final n in (plan['memorizedUnits'] as List?) ?? const []) (n as num).toInt()};
    memSurahs = {for (final n in (plan['memorizedSurahs'] as List?) ?? const []) (n as num).toInt()};
    _loadCorpus();
    // The Ramadan khatma is prepared from the daily page, not here.
    ramadan = null;
    readingTime = '${plan['readingTime'] ?? 'isha'}';
    hifzTime = '${plan['hifzTime'] ?? 'fajr'}';
    readingClock = '${plan['readingClock'] ?? '21:00'}';
    hifzClock = '${plan['hifzClock'] ?? '06:30'}';
  }

  void _loadCorpus() {
    final r = riwaya;
    corpus = null;
    QuranCorpus.load(r).then((c) {
      if (mounted && riwaya == r) setState(() => corpus = c);
    });
  }

  void _setRiwaya(String r) {
    if (r == riwaya) return;
    setState(() => riwaya = r);
    _loadCorpus();
  }

  bool get _reading => mode != 'hifz';
  bool get _hifz => mode != 'reading';

  List<String> get _steps => [
        'mode',
        'riwaya',
        if (_reading) 'duration',
        if (_hifz) 'order',
        if (_hifz) 'memorized',
        if (_hifz) 'amount',
        if (_reading) 'readingTime',
        if (_hifz) 'hifzTime',
        'summary',
      ];

  int get _days => ramadanKhatmas > 0 && ramadan != null
      ? (ramadan!.daysLeft / ramadanKhatmas).ceil().clamp(1, 30)
      : manualDays
          ? (manualInMonths ? manualValue * 30 : manualValue).clamp(1, 3650)
          : readingDays;

  /// Rub's a day: for a Ramadan khatma, enough to finish before Eid.
  int get _rubs => ramadanKhatmas > 0 && ramadan != null
      ? (240 * ramadanKhatmas / ramadan!.daysLeft).ceil().clamp(1, 240)
      : rubsPerDay(_days);

  void _next() {
    if (step < _steps.length - 1) {
      setState(() => step++);
    } else {
      _finish();
    }
  }

  void _back() {
    if (step > 0) {
      setState(() => step--);
    } else {
      Navigator.pop(context);
    }
  }

  Future<void> _later() async {
    await s.save({'wirdPlan': {...?(s.config['wirdPlan'] as Map?)?.cast<String, Object?>(), 'onboarded': true}});
    if (mounted) Navigator.pop(context);
  }

  Map<String, Object?> _reminder(String id, String time, String clock) => {
        'id': id,
        'type': 'quran',
        'start': DateTime.now().millisecondsSinceEpoch,
        if (time == 'fixed') ...{'mode': 'fixed', 'clock': clock} else ...{'mode': 'prayer', 'prayer': time, 'offset': afterAdhanMinutes(time) + 5},
      };

  Future<void> _finish() async {
    setState(() {
      saving = true;
      error = null;
    });
    try {
      final previous = (s.config['wirdPlan'] as Map?) ?? const {};
      final (unit, amount) = _unitFor(_rubs);
      await s.saveWirdSettings({
        'riwaya': riwaya,
        'notificationMode': mode == 'both' ? 'both' : mode == 'reading' ? 'reading_only' : 'hifz_only',
        if (_reading) 'reading': {'unit': unit, 'amount': amount},
        if (_hifz) 'hifz': {'unit': 'page', 'amount': hifzPages},
      });
      // The hifz portion starts after what is already memorized (only when the answers changed).
      int? hifzSurah = (previous['hifzSurah'] as num?)?.toInt();
      var hifzReset = false;
      if (_hifz) {
        bool same(Object? a, Set<int> b) => {for (final n in (a as List?) ?? const []) (n as num).toInt()}.length == b.length &&
            b.every({for (final n in (a as List?) ?? const []) (n as num).toInt()}.contains);
        final changed = (previous['hifzOrder'] ?? 'forward') != hifzOrder ||
            (previous['memorizedUnit'] ?? 'juz') != memUnit ||
            !same(previous['memorizedUnits'], memUnits) ||
            !same(previous['memorizedSurahs'], memSurahs) ||
            '${previous['riwaya'] ?? ''}' != riwaya;
        hifzReset = changed;
        final c = await QuranCorpus.load(riwaya);
        if (hifzOrder == 'random') {
          if (changed || hifzSurah == null) {
            hifzSurah = pickRandomSurah(memSurahs);
            if (hifzSurah != null) await s.setWirdUnitPosition('hifz', unitPages(c, 'surah', hifzSurah).$1);
          }
        } else if (changed) {
          await s.setWirdUnitPosition('hifz', orderedStartPage(c, memUnit, memUnits, hifzOrder == 'reverse', hifzPages));
        }
      }
      // Times → custom «ورد القرآن» reminders (replacing the earlier wird ones).
      final n = (s.config['notifications'] as Map?) ?? const {};
      final rows = [
        for (final r in (n['customReminders'] as List?) ?? const [])
          if (r is Map && r['id'] != 'wird-reading-1' && r['id'] != 'wird-hifz-0001') r.cast<String, Object?>()
      ];
      if (_reading && readingTime != 'none') rows.add(_reminder('wird-reading-1', readingTime, readingClock));
      if (_hifz && hifzTime != 'none') rows.add(_reminder('wird-hifz-0001', hifzTime, hifzClock));
      await s.saveCustomReminders(rows.take(maxCustomReminders).toList());
      await s.save({
        'wirdPlan': {
          'onboarded': true,
          'mode': mode,
          'readingDays': _days,
          'ramadan': previous['ramadan'],
          'hifzOrder': hifzOrder,
          'memorizedUnit': memUnit,
          'memorizedUnits': memUnits.toList()..sort(),
          'memorizedSurahs': memSurahs.toList()..sort(),
          if (hifzSurah != null) 'hifzSurah': hifzSurah,
          // Progress starts at zero for a new khatma, and at the memorized share for memorization.
          'progress': {
            'reading': (previous['readingDays'] == _days && previous['riwaya'] == riwaya)
                ? ((previous['progress'] as Map?)?['reading'] ?? 0)
                : 0,
            'hifz': hifzReset || (previous['progress'] as Map?)?['hifz'] == null
                ? (corpus == null ? 0 : (100 * (1 - _pagesLeft / corpus!.units['page']!.length)).clamp(0, 100))
                : (previous['progress'] as Map?)?['hifz'],
          },
          'history': previous['history'],
          'riwaya': riwaya,
          'readingTime': readingTime,
          'hifzTime': hifzTime,
          'readingClock': readingClock,
          'hifzClock': hifzClock,
        },
      });
      await s.refreshWird();
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        setState(() {
          saving = false;
          error = '$e';
        });
      }
    }
  }

  // ---- UI ----------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final id = _steps[step.clamp(0, _steps.length - 1)];
    final (title, subtitle, body) = _page(context, id);
    return Scaffold(
      backgroundColor: p.bgPrimary,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Row(children: [
              IconButton(onPressed: _back, icon: Icon(Icons.arrow_back_rounded, color: p.textSecondary)),
              const Spacer(),
              for (var i = 0; i < _steps.length; i++)
                AnimatedContainer(
                  duration: const Duration(milliseconds: 200),
                  margin: const EdgeInsets.symmetric(horizontal: 3),
                  width: i == step ? 18 : 6,
                  height: 6,
                  decoration: BoxDecoration(
                    color: i <= step ? _gold : p.borderSubtle,
                    borderRadius: BorderRadius.circular(3),
                  ),
                ),
              const Spacer(),
              TextButton(onPressed: saving ? null : _later, child: Text(i18n.tr('لاحقًا', 'Later'), style: TextStyle(color: p.textSecondary))),
            ]),
          ),
          Expanded(
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 260),
              transitionBuilder: (child, a) => FadeTransition(
                opacity: a,
                child: SlideTransition(position: Tween(begin: const Offset(.06, 0), end: Offset.zero).animate(a), child: child),
              ),
              child: SingleChildScrollView(
                key: ValueKey(id),
                padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text(title,
                      textAlign: TextAlign.center,
                      style: TextStyle(fontFamily: kFontDisplay, fontSize: 34, height: 1.5, fontWeight: FontWeight.w700, color: p.accentPrimary)),
                  const SizedBox(height: 6),
                  Text(subtitle, textAlign: TextAlign.center, style: TextStyle(color: _gold.withValues(alpha: .9), fontSize: 14.5, height: 1.5)),
                  const SizedBox(height: 28),
                  body,
                  if (error != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 14),
                      child: Text(error!, textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFFE57373))),
                    ),
                ]),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
            child: SizedBox(
              height: 56,
              child: FilledButton(
                onPressed: saving ? null : _next,
                style: FilledButton.styleFrom(
                  backgroundColor: p.accentPrimary,
                  foregroundColor: p.onAccent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                ),
                child: saving
                    ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.onAccent))
                    : Text(id == 'summary' ? i18n.tr('ابدأ', 'Start') : i18n.tr('متابعة', 'Continue'),
                        style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ]),
      ),
    );
  }

  (String, String, Widget) _page(BuildContext context, String id) {
    final i18n = MihrabI18n.of(context);
    switch (id) {
      case 'mode':
        return (
          i18n.tr('اختر وضعك مع القرآن', 'Choose your path with the Quran'),
          i18n.tr('يبقى المصحف الكامل متاحًا دائمًا.', 'The full mushaf is always available.'),
          _grid([
            _Choice(selected: mode == 'reading', onTap: () => setState(() => mode = 'reading'),
                visual: _svg(_iconOpenMushaf), title: i18n.tr('ختم القراءة', 'Recitation khatma'),
                desc: i18n.tr('تختم القرآن في مدة تحددها، بورد يومي.', 'Finish the Quran in a period you choose.')),
            _Choice(selected: mode == 'hifz', onTap: () => setState(() => mode = 'hifz'),
                visual: const HifzBookIcon(), title: i18n.tr('الحفظ', 'Memorization'),
                desc: i18n.tr('تحفظ مقدارًا يوميًا مع مراجعة منتظمة.', 'Memorize a daily portion with review.')),
            _Choice(selected: mode == 'both', onTap: () => setState(() => mode = 'both'),
                visual: _word(i18n.tr('كلاهما', 'Both')),
                desc: i18n.tr('ورد للقراءة وآخر للحفظ معًا.', 'A reading wird and a memorization wird.')),
          ]),
        );
      case 'riwaya':
        return (
          i18n.tr('اختر الرواية', 'Choose the riwaya'),
          i18n.tr('يُعرض المصحف ويُحسب الورد بها.', 'The mushaf and the wird follow it.'),
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          _grid([
            _Choice(selected: riwaya == 'hafs', onTap: () => _setRiwaya('hafs'),
                visual: _word('حفص', font: 'Hafs', size: 46), title: i18n.tr('حفص عن عاصم', 'Hafs from Asim'),
                desc: i18n.tr('الأكثر انتشارًا في العالم الإسلامي.', 'The most widespread.')),
            _Choice(selected: riwaya == 'warsh', onTap: () => _setRiwaya('warsh'),
                visual: _word('ورش', font: 'Warsh', size: 46), title: i18n.tr('ورش عن نافع', 'Warsh from Nafi'),
                desc: i18n.tr('المغرب العربي وغرب أفريقيا.', 'The Maghreb and West Africa.')),
          ]),
          const SizedBox(height: 22),
          AnimatedSwitcher(
            duration: const Duration(milliseconds: 260),
            child: corpus == null
                ? const SizedBox(height: 160, key: ValueKey('loading'))
                : _KursiSnippet(key: ValueKey(corpus!.riwaya), corpus: corpus!),
          ),
          ]),
        );
      case 'duration':
        Widget preset(int days, String number, String unit) => _Choice(
              selected: ramadanKhatmas == 0 && !manualDays && readingDays == days,
              onTap: () => setState(() {
                ramadanKhatmas = 0;
                manualDays = false;
                readingDays = days;
              }),
              visual: _number(number, unit),
              title: rubsLabel(i18n, rubsPerDay(days)) + i18n.tr(' يوميًا', ' a day'),
              desc: i18n.tf('نحو {n} صفحة', 'about {n} pages', {'n': (604 / days).round()}),
            );
        final r = ramadan;
        Widget ramadanCard(int k) => _Choice(
              selected: ramadanKhatmas == k,
              onTap: () => setState(() {
                ramadanKhatmas = k;
                manualDays = false;
              }),
              visual: _number('$k', k == 1 ? i18n.tr('ختمة', 'khatma') : i18n.tr('ختمتان', 'khatmas')),
              title: rubsLabel(i18n, (240 * k / r!.daysLeft).ceil()) + i18n.tr(' يوميًا', ' a day'),
              desc: i18n.tf('قبل العيد، بقي {daysLeft} يومًا', 'before Eid, {daysLeft} days left', {'daysLeft': r.daysLeft}),
            );
        return (
          i18n.tr('في كم تختم؟', 'Finish in how long?'),
          i18n.tr('يُحسب الورد اليومي تلقائيًا.', 'The daily portion is computed for you.'),
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (r != null) ...[
              Row(children: [
                Builder(builder: (context) => MihrabSvgIcon(innerSvg: prayerIconSvg('isha'), size: 20, color: _gold)),
                const SizedBox(width: 8),
                Text(i18n.tf('ختمة رمضان · اليوم {day} من {total}', 'Ramadan khatma · day {day} of {total}', {'day': r.day, 'total': r.total}),
                    style: const TextStyle(color: _gold, fontSize: 14.5, fontWeight: FontWeight.w700)),
              ]),
              const SizedBox(height: 12),
              _grid([ramadanCard(1), ramadanCard(2)]),
              const SizedBox(height: 22),
              Builder(builder: (context) => Text(i18n.tr('أو مدة أخرى', 'Or another period'),
                  style: TextStyle(color: MihrabPalette.of(context).textSecondary, fontSize: 13.5))),
              const SizedBox(height: 12),
            ],
            _grid([
              preset(14, '14', i18n.tr('يومًا', 'days')),
              preset(30, '30', i18n.tr('يومًا', 'days')),
              preset(60, '60', i18n.tr('يومًا', 'days')),
              _Choice(
                selected: ramadanKhatmas == 0 && manualDays,
                onTap: () => setState(() {
                  ramadanKhatmas = 0;
                  manualDays = true;
                }),
                visual: _word(i18n.tr('يدويًا', 'Custom'), size: 30),
                title: i18n.tr('تحديد يدوي', 'Custom'),
                desc: i18n.tr('عدد أيام أو أشهر تختاره.', 'Days or months you choose.'),
              ),
            ]),
            if (manualDays) ...[const SizedBox(height: 18), _manual(context)],
          ]),
        );
      case 'order':
        return (
          i18n.tr('من أين تبدأ الحفظ؟', 'Where do you start?'),
          i18n.tr('يمكن تغييره لاحقًا من إعدادات الورد.', 'You can change it later.'),
          _grid([
            _Choice(selected: hifzOrder == 'reverse', onTap: () => setState(() => hifzOrder = 'reverse'),
                visual: const _OrderVisual(from: 'الناس', to: 'البقرة'), title: i18n.tr('من الناس صعودًا', 'From An-Nas up'),
                desc: i18n.tr('تبدأ بقصار السور ثم تصعد.', 'Short surahs first, then upward.')),
            _Choice(selected: hifzOrder == 'forward', onTap: () => setState(() => hifzOrder = 'forward'),
                visual: const _OrderVisual(from: 'البقرة', to: 'الناس'), title: i18n.tr('من البقرة', 'From Al-Baqara'),
                desc: i18n.tr('تحفظ بترتيب المصحف.', 'In the mushaf order.')),
            _Choice(selected: hifzOrder == 'random', onTap: () => setState(() => hifzOrder = 'random'),
                title: i18n.tr('سورة عشوائية', 'A random surah'),
                desc: i18n.tr('يختار لك التطبيق سورة متوسطة، ثم الطوال بعد إتمامها.', 'The app picks a medium surah, then the long ones.')),
          ]),
        );
      case 'amount':
        Widget pages(int n, String label) => _Choice(
              selected: !hifzManual && hifzPages == n,
              onTap: () => setState(() {
                hifzManual = false;
                hifzPages = n;
              }),
              visual: _number('$n', n == 1 ? i18n.tr('صفحة', 'page') : i18n.tr('صفحات', 'pages')),
              title: label,
              desc: i18n.tr('ختم الحفظ في ', 'Done in ') + _hifzDuration(i18n, n),
            );
        return (
          i18n.tr('كم تحفظ يوميًا؟', 'How much a day?'),
          i18n.tr('المقدار القليل الدائم خير من الكثير المنقطع.', 'A little, kept up, is best.'),
          _grid([
            pages(1, i18n.tr('صفحة يوميًا', 'A page a day')),
            pages(2, i18n.tr('صفحتان يوميًا', 'Two pages a day')),
            pages(3, i18n.tr('ثلاث صفحات يوميًا', 'Three pages a day')),
            _Choice(
              selected: hifzManual,
              onTap: () => setState(() {
                hifzManual = true;
                if (hifzPages < 4) hifzPages = 4;
              }),
              visual: _word(i18n.tr('يدويًا', 'Custom'), size: 30),
              title: i18n.tr('تحديد يدوي', 'Custom'),
              desc: i18n.tr('عدد الصفحات الذي تريده.', 'The pages you want.'),
            ),
          ]).withExtra(hifzManual ? _pagesStepper(context) : null),
        );
      case 'memorized':
        return (
          i18n.tr('ماذا تحفظ؟', 'What do you know?'),
          hifzOrder == 'random'
              ? i18n.tr('حدد السور التي تحفظها، فلا تُختار لك.', 'Mark the surahs you know; they are skipped.')
              : i18n.tr('حدد ما تحفظه، ويبدأ وردك بعده. اتركه فارغًا إن كنت تبدأ.', 'Mark what you know; your wird starts after it.'),
          corpus == null
              ? const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator()))
              : hifzOrder == 'random'
                  ? _surahPicker(context)
                  : _unitPicker(context),
        );
      case 'readingTime':
      case 'hifzTime':
        final reading = id == 'readingTime';
        final value = reading ? readingTime : hifzTime;
        void pick(String v) => setState(() => reading ? readingTime = v : hifzTime = v);
        Widget prayer(String key) => _Choice(
              selected: value == key,
              onTap: () => pick(key),
              visual: _svg(prayerIconSvg(key)),
              title: i18n.tr('بعد ', 'After ') + i18n.prayerName(key),
              desc: i18n.tr('تذكير بعد الصلاة بقليل.', 'A reminder shortly after.'),
            );
        final clock = reading ? readingClock : hifzClock;
        return (
          reading ? i18n.tr('متى تقرأ وردك؟', 'When do you read?') : i18n.tr('متى تحفظ؟', 'When do you memorize?'),
          i18n.tr('نذكّرك في هذا الوقت كل يوم.', 'We remind you every day at this time.'),
          _grid([
            prayer('fajr'),
            prayer('asr'),
            prayer('isha'),
            _Choice(
              selected: value == 'fixed',
              onTap: () async {
                final t = await _pickTime(context, clock);
                if (t == null) return;
                setState(() {
                  if (reading) {
                    readingClock = t;
                  } else {
                    hifzClock = t;
                  }
                  pick('fixed');
                });
              },
              visual: value == 'fixed' ? _word(clock, size: 30) : _svg(_iconClock),
              title: i18n.tr('ساعة أختارها', 'A time I choose'),
              desc: i18n.tr('اضغط لاختيار الساعة.', 'Tap to pick the time.'),
            ),
            _Choice(
              selected: value == 'none',
              onTap: () => pick('none'),
              visual: _svg(_iconNone),
              title: i18n.tr('بلا تذكير', 'No reminder'),
              desc: i18n.tr('أقرأ دون إشعار.', 'No notification.'),
            ),
          ]),
        );
      default:
        return (
          i18n.tr('وردك جاهز', 'Your wird is ready'),
          i18n.tr('راجع اختياراتك ثم ابدأ.', 'Review, then start.'),
          _summary(context),
        );
    }
  }

  String _timeText(MihrabI18n i18n, String time, String clock) => switch (time) {
        'none' => i18n.tr('بلا تذكير', 'No reminder'),
        'fixed' => i18n.tf('الساعة {clock}', 'At {clock}', {'clock': clock}),
        _ => i18n.tr('بعد ', 'After ') + i18n.prayerName(time),
      };

  Widget _summary(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    Widget row(String label, String value) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Row(children: [
            Expanded(child: Text(label, style: TextStyle(color: p.textSecondary, fontSize: 14))),
            Flexible(child: Text(value, textAlign: TextAlign.end, style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w700))),
          ]),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 8),
      decoration: BoxDecoration(
        color: p.bgSurface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: _gold.withValues(alpha: .7), width: 1.6),
      ),
      child: Column(children: [
        row(i18n.tr('الرواية', 'Riwaya'), riwaya == 'warsh' ? i18n.tr('ورش عن نافع', 'Warsh') : i18n.tr('حفص عن عاصم', 'Hafs')),
        if (_reading) ...[
          Divider(color: p.borderSubtle, height: 1),
          row(i18n.tr('الختمة', 'Khatma'),
              ramadanKhatmas > 0
                  ? (ramadanKhatmas == 1 ? i18n.tr('ختمة قبل العيد', 'One khatma before Eid') : i18n.tr('ختمتان قبل العيد', 'Two khatmas before Eid'))
                  : i18n.tf('في {days} يومًا', 'in {days} days', {'days': _days})),
          Divider(color: p.borderSubtle, height: 1),
          row(i18n.tr('ورد القراءة', 'Reading'), rubsLabel(i18n, _rubs) + i18n.tr(' يوميًا', ' a day')),
          Divider(color: p.borderSubtle, height: 1),
          row(i18n.tr('تذكير القراءة', 'Reading reminder'), _timeText(i18n, readingTime, readingClock)),
        ],
        if (_hifz) ...[
          Divider(color: p.borderSubtle, height: 1),
          row(i18n.tr('الحفظ', 'Memorization'),
              (hifzOrder == 'reverse'
                      ? i18n.tr('من الناس', 'From An-Nas')
                      : hifzOrder == 'random'
                          ? i18n.tr('سور عشوائية', 'Random surahs')
                          : i18n.tr('من البقرة', 'From Al-Baqara')) +
                  i18n.tf(' · {hifzPages} ص يوميًا', ' · {hifzPages} p/day', {'hifzPages': hifzPages})),
          Divider(color: p.borderSubtle, height: 1),
          row(i18n.tr('تذكير الحفظ', 'Memorization reminder'), _timeText(i18n, hifzTime, hifzClock)),
        ],
      ]),
    );
  }

  /// Pages still to memorize after the marked units / surahs.
  int get _pagesLeft {
    final c = corpus;
    if (c == null) return 604;
    if (hifzOrder == 'random') return pagesLeft(c, 'surah', memSurahs);
    return pagesLeft(c, memUnit, memUnits);
  }

  /// «نحو سنة و4 أشهر» for the whole memorization at [pages] a day.
  String _hifzDuration(MihrabI18n i18n, int pages) {
    final days = (_pagesLeft / pages).ceil();
    if (days < 45) return i18n.tf('نحو {days} يومًا', 'about {days} days', {'days': days});
    final months = (days / 30).round();
    String m(int n) => switch (n) {
          1 => i18n.tr('شهر', '1 month'),
          2 => i18n.tr('شهرين', '2 months'),
          <= 10 => i18n.tf('{n} أشهر', '{n} months', {'n': n}),
          _ => i18n.tf('{n} شهرًا', '{n} months', {'n': n}),
        };
    if (months <= 12) return i18n.tr('نحو ', 'about ') + m(months);
    final y = months ~/ 12, r = months % 12;
    final years = switch (y) {
      1 => i18n.tr('سنة', '1 year'),
      2 => i18n.tr('سنتين', '2 years'),
      <= 10 => i18n.tf('{y} سنوات', '{y} years', {'y': y}),
      _ => i18n.tf('{y} سنة', '{y} years', {'y': y}),
    };
    return i18n.tr('نحو ', 'about ') + years + (r == 0 ? '' : i18n.tr(' و', ' and ') + m(r));
  }

  Widget _pagesStepper(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    Widget btn(IconData icon, int d) => Material(
          color: p.accentPrimary.withValues(alpha: .16),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => setState(() => hifzPages = (hifzPages + d).clamp(1, 20)),
            child: SizedBox(width: 48, height: 48, child: Icon(icon, color: p.accentPrimary)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.bgSurface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.borderSubtle)),
      child: Column(children: [
        Row(children: [
          btn(Icons.remove_rounded, -1),
          Expanded(
            child: Column(children: [
              Text('$hifzPages',
                  style: TextStyle(fontFamily: kFontDisplay, fontSize: 40, fontWeight: FontWeight.w700, color: p.textPrimary)),
              Text(hifzPages == 1 ? i18n.tr('صفحة يوميًا', 'page a day') : i18n.tr('صفحات يوميًا', 'pages a day'),
                  style: TextStyle(color: p.textSecondary, fontSize: 13)),
            ]),
          ),
          btn(Icons.add_rounded, 1),
        ]),
        const SizedBox(height: 8),
        Text(i18n.tr('ختم الحفظ في ', 'Done in ') + _hifzDuration(i18n, hifzPages),
            style: const TextStyle(color: _gold, fontSize: 14.5, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _chip(BuildContext context, String label, bool on, VoidCallback tap) {
    final p = MihrabPalette.of(context);
    return GestureDetector(
      onTap: tap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        decoration: BoxDecoration(
          color: on ? p.accentPrimary.withValues(alpha: .2) : p.bgSurface.withValues(alpha: .55),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: on ? _gold : p.borderSubtle.withValues(alpha: .6), width: on ? 1.6 : 1),
        ),
        child: Text(label, style: TextStyle(color: on ? p.accentPrimary : p.textSecondary, fontSize: 14, fontWeight: FontWeight.w600)),
      ),
    );
  }

  Widget _unitPicker(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final count = memUnit == 'juz' ? 30 : 60;
    final order = hifzOrder == 'reverse' ? [for (var n = count; n >= 1; n--) n] : [for (var n = 1; n <= count; n++) n];
    Widget seg(String label, String unit) => Expanded(
          child: GestureDetector(
            onTap: () => setState(() {
              if (memUnit == unit) return;
              memUnit = unit;
              memUnits = {};
            }),
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(color: memUnit == unit ? p.accentPrimary : Colors.transparent, borderRadius: BorderRadius.circular(12)),
              alignment: Alignment.center,
              child: Text(label, style: TextStyle(color: memUnit == unit ? p.onAccent : p.textSecondary, fontWeight: FontWeight.w700)),
            ),
          ),
        );
    final start = orderedStartPage(corpus!, memUnit, memUnits, hifzOrder == 'reverse', hifzPages);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: p.bgSurface, borderRadius: BorderRadius.circular(14)),
        child: Row(children: [seg(i18n.tr('أجزاء', 'Juz'), 'juz'), seg(i18n.tr('أحزاب', 'Hizb'), 'hizb')]),
      ),
      const SizedBox(height: 16),
      Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
        for (final n in order)
          _chip(context, '$n', memUnits.contains(n), () => setState(() => memUnits.contains(n) ? memUnits.remove(n) : memUnits.add(n))),
      ]),
      const SizedBox(height: 16),
      Text(i18n.tf('يبدأ وردك من الصفحة {start}', 'Your wird starts at page {start}', {'start': start}),
          textAlign: TextAlign.center, style: const TextStyle(color: _gold, fontSize: 14.5, fontWeight: FontWeight.w600)),
    ]);
  }

  /// Surah numbers matching the search: a name, «جزء 29» / «حزب 29» (surahs touching it), or a number.
  List<int> _surahMatches() {
    final c = corpus!;
    var q = surahQuery.trim();
    const ar = '٠١٢٣٤٥٦٧٨٩';
    for (var i = 0; i < 10; i++) {
      q = q.replaceAll(ar[i], '$i');
    }
    final all = [for (var n = 1; n <= 114; n++) n];
    if (q.isEmpty) return all;
    final unit = RegExp(r'^(جزء|الجزء|juz|حزب|الحزب|hizb)\s*(\d+)$', caseSensitive: false).firstMatch(q);
    if (unit != null) {
      final kind = unit.group(1)!.contains('جزء') || unit.group(1)!.toLowerCase() == 'juz' ? 'juz' : 'hizb';
      final k = int.parse(unit.group(2)!);
      final list = c.units[kind]!;
      if (k < 1 || k > list.length) return const [];
      final (lo, hi) = (list[k - 1][0], list[k - 1][1]);
      return [for (final n in all) if ((c.surah(n)['start'] as int) <= hi && (c.surah(n)['end'] as int) >= lo) n];
    }
    final num = int.tryParse(q);
    if (num != null) return [if (num >= 1 && num <= 114) num];
    String norm(String t) => t.replaceAll(RegExp('[أإآٱ]'), 'ا').replaceAll('ة', 'ه').replaceAll('ى', 'ي').replaceAll(RegExp(r'^ال'), '');
    final nq = norm(q);
    return [for (final n in all) if (norm('${c.surah(n)['name']}').contains(nq)) n];
  }

  Widget _surahPicker(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final list = _surahMatches();
    final all = list.isNotEmpty && list.every(memSurahs.contains);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        onChanged: (v) => setState(() => surahQuery = v),
        style: TextStyle(color: p.textPrimary, fontSize: 15),
        decoration: InputDecoration(
          hintText: i18n.tr('ابحث: اسم السورة أو جزء 29 أو حزب 57', 'Search: surah, juz 29 or hizb 57'),
          hintStyle: TextStyle(color: p.textSecondary.withValues(alpha: .7), fontSize: 14),
          prefixIcon: Icon(Icons.search_rounded, color: p.textSecondary),
          filled: true,
          fillColor: p.bgSurface,
          contentPadding: const EdgeInsets.symmetric(vertical: 12),
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: p.borderSubtle)),
          enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: BorderSide(color: p.borderSubtle)),
          focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(16), borderSide: const BorderSide(color: _gold)),
        ),
      ),
      const SizedBox(height: 8),
      Row(children: [
        Expanded(
          child: Text(i18n.tf('{length} سورة · المحفوظ {length2}', '{length} surahs · {length2} known', {'length': list.length, 'length2': memSurahs.length}),
              style: TextStyle(color: p.textSecondary, fontSize: 13)),
        ),
        TextButton(
          onPressed: list.isEmpty ? null : () => setState(() => all ? memSurahs.removeAll(list) : memSurahs.addAll(list)),
          child: Text(all ? i18n.tr('إلغاء تحديد الكل', 'Clear all') : i18n.tr('تحديد الكل', 'Select all'),
              style: const TextStyle(color: _gold, fontWeight: FontWeight.w700)),
        ),
      ]),
      Container(
        decoration: BoxDecoration(color: p.bgSurface.withValues(alpha: .55), borderRadius: BorderRadius.circular(18), border: Border.all(color: p.borderSubtle.withValues(alpha: .6))),
        clipBehavior: Clip.antiAlias,
        child: Column(children: [
          for (var i = 0; i < list.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.borderSubtle.withValues(alpha: .5)),
            InkWell(
              onTap: () => setState(() => memSurahs.contains(list[i]) ? memSurahs.remove(list[i]) : memSurahs.add(list[i])),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(children: [
                  SizedBox(width: 34, child: Text('${list[i]}', style: TextStyle(color: p.textSecondary, fontSize: 13))),
                  Expanded(
                    child: Text('${corpus!.surah(list[i])['name']}',
                        style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w600)),
                  ),
                  Icon(memSurahs.contains(list[i]) ? Icons.check_circle_rounded : Icons.circle_outlined,
                      color: memSurahs.contains(list[i]) ? _gold : p.textSecondary.withValues(alpha: .5)),
                ]),
              ),
            ),
          ],
        ]),
      ),
    ]);
  }

  Widget _manual(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    Widget seg(String label, bool on, VoidCallback tap) => Expanded(
          child: GestureDetector(
            onTap: tap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(vertical: 10),
              decoration: BoxDecoration(color: on ? p.accentPrimary : Colors.transparent, borderRadius: BorderRadius.circular(12)),
              alignment: Alignment.center,
              child: Text(label, style: TextStyle(color: on ? p.onAccent : p.textSecondary, fontWeight: FontWeight.w700)),
            ),
          ),
        );
    Widget btn(IconData icon, int d) => Material(
          color: p.accentPrimary.withValues(alpha: .16),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => setState(() => manualValue = (manualValue + d).clamp(1, manualInMonths ? 24 : 365)),
            child: SizedBox(width: 48, height: 48, child: Icon(icon, color: p.accentPrimary)),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.bgSurface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.borderSubtle)),
      child: Column(children: [
        Container(
          padding: const EdgeInsets.all(3),
          decoration: BoxDecoration(color: p.bgPrimary, borderRadius: BorderRadius.circular(14)),
          child: Row(children: [
            seg(i18n.tr('أيام', 'Days'), !manualInMonths, () => setState(() {
                  manualInMonths = false;
                  manualValue = manualValue.clamp(1, 365);
                })),
            seg(i18n.tr('أشهر', 'Months'), manualInMonths, () => setState(() {
                  manualInMonths = true;
                  manualValue = manualValue.clamp(1, 24);
                })),
          ]),
        ),
        const SizedBox(height: 14),
        Row(children: [
          btn(Icons.remove_rounded, -1),
          Expanded(
            child: Text('$manualValue',
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: kFontDisplay, fontSize: 40, fontWeight: FontWeight.w700, color: p.textPrimary)),
          ),
          btn(Icons.add_rounded, 1),
        ]),
        const SizedBox(height: 8),
        Text(rubsLabel(i18n, _rubs) + i18n.tf(' يوميًا · نحو {n} صفحة', ' a day · about {n} pages', {'n': (604 / _days).round()}),
            style: TextStyle(color: _gold, fontSize: 14.5, fontWeight: FontWeight.w600)),
      ]),
    );
  }

  Widget _grid(List<Widget> cards) => LayoutBuilder(builder: (context, box) {
        final w = (box.maxWidth - 14) / 2;
        return Wrap(
          spacing: 14,
          runSpacing: 14,
          alignment: WrapAlignment.center,
          children: [for (final c in cards) SizedBox(width: w, child: c)],
        );
      });

  Widget _svg(String svg) => Builder(
        builder: (context) => MihrabSvgIcon(innerSvg: svg, size: 54, strokeWidth: 1.5, color: MihrabPalette.of(context).accentPrimary),
      );

  Widget _word(String text, {String font = kFontDisplay, double size = 36}) => Builder(
        builder: (context) => Text(text,
            maxLines: 1,
            style: TextStyle(fontFamily: font, fontSize: size, height: 1.3, fontWeight: FontWeight.w700, color: MihrabPalette.of(context).accentPrimary)),
      );

  Widget _number(String n, String unit) => Builder(builder: (context) {
        final p = MihrabPalette.of(context);
        return Column(mainAxisSize: MainAxisSize.min, children: [
          Text(n, style: TextStyle(fontFamily: kFontDisplay, fontSize: 42, height: 1.1, fontWeight: FontWeight.w700, color: p.accentPrimary)),
          Text(unit, style: TextStyle(color: p.textSecondary, fontSize: 13)),
        ]);
      });
}

Future<String?> _pickTime(BuildContext context, String value) async {
  final parts = value.split(':');
  final picked = await showTimePicker(
    context: context,
    initialTime: TimeOfDay(hour: int.tryParse(parts.first) ?? 21, minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0),
  );
  if (picked == null) return null;
  return '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
}

/// A choice card: the visual (icon, calligraphic word or number), its name and one line explaining it.
class _Choice extends StatelessWidget {
  const _Choice({required this.selected, required this.onTap, this.visual, this.title, required this.desc});
  final bool selected;
  final VoidCallback onTap;
  final Widget? visual;
  final String? title;
  final String desc;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 180),
        padding: const EdgeInsets.fromLTRB(12, 18, 12, 16),
        decoration: BoxDecoration(
          color: p.bgSurface.withValues(alpha: selected ? 1 : .55),
          borderRadius: BorderRadius.circular(22),
          border: Border.all(color: selected ? _gold : p.borderSubtle.withValues(alpha: .6), width: selected ? 2.4 : 1),
        ),
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 180),
          opacity: selected ? 1 : .62,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (visual != null) ...[
              SizedBox(height: 78, child: Center(child: FittedBox(fit: BoxFit.scaleDown, child: visual))),
              const SizedBox(height: 10),
            ],
            if (title != null) ...[
              Text(title!,
                  textAlign: TextAlign.center,
                  style: TextStyle(color: selected ? p.accentPrimary : p.textPrimary, fontSize: visual == null ? 19 : 15.5, fontWeight: FontWeight.w700)),
              const SizedBox(height: 5),
            ],
            Text(desc, textAlign: TextAlign.center, style: TextStyle(color: p.textSecondary, fontSize: 12.3, height: 1.45)),
          ]),
        ),
      ),
    );
  }
}

/// «الناس» large, a thin line rising to «البقرة» small (or the reverse): the memorization direction.
class _OrderVisual extends StatelessWidget {
  const _OrderVisual({required this.from, required this.to});
  final String from, to;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Text(to, style: TextStyle(fontFamily: kFontDisplay, fontSize: 15, color: p.textSecondary, height: 1.2)),
      Icon(Icons.arrow_upward_rounded, size: 18, color: _gold.withValues(alpha: .85)),
      Container(width: 1.4, height: 10, color: _gold.withValues(alpha: .6)),
      Text(from, style: TextStyle(fontFamily: kFontDisplay, fontSize: 30, fontWeight: FontWeight.w700, height: 1.25, color: p.accentPrimary)),
    ]);
  }
}

extension on Widget {
  /// The cards with an optional panel under them (the manual stepper).
  Widget withExtra(Widget? extra) => extra == null
      ? this
      : Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [this, const SizedBox(height: 18), extra]);
}

/// A closed mushaf: one solid shape in the theme accent (the user's drawing, 186×236), the pages' opening
/// and the cover ornament (double frame with concave corners, scalloped medallion with a heart, two small
/// ornaments) cut out of it.
class HifzBookIcon extends StatelessWidget {
  const HifzBookIcon({super.key, this.size = 78, this.color});
  final double size;
  final Color? color;
  @override
  Widget build(BuildContext context) => CustomPaint(
        size: Size(size * 186 / 236, size),
        painter: _HifzBookPainter(color ?? MihrabPalette.of(context).accentPrimary),
      );
}

class _HifzBookPainter extends CustomPainter {
  _HifzBookPainter(this.ink);
  final Color ink;

  static Path? _cached;

  static void _ring(Path p, double l, double t, double r, double b, double n, double d) {
    Radius rad(double v) => Radius.circular(v);
    p
      ..moveTo(l + n, t)
      ..lineTo(r - n, t)
      ..arcToPoint(Offset(r, t + n), radius: rad(n), clockwise: false)
      ..lineTo(r, b - n)
      ..arcToPoint(Offset(r - n, b), radius: rad(n), clockwise: false)
      ..lineTo(l + n, b)
      ..arcToPoint(Offset(l, b - n), radius: rad(n), clockwise: false)
      ..lineTo(l, t + n)
      ..arcToPoint(Offset(l + n, t), radius: rad(n), clockwise: false)
      ..close();
    final big = n + d, k = math.sqrt(big * big - d * d);
    p
      ..moveTo(l + k, t + d)
      ..lineTo(r - k, t + d)
      ..arcToPoint(Offset(r - d, t + k), radius: rad(big), clockwise: false)
      ..lineTo(r - d, b - k)
      ..arcToPoint(Offset(r - k, b - d), radius: rad(big), clockwise: false)
      ..lineTo(l + k, b - d)
      ..arcToPoint(Offset(l + d, b - k), radius: rad(big), clockwise: false)
      ..lineTo(l + d, t + k)
      ..arcToPoint(Offset(l + k, t + d), radius: rad(big), clockwise: false)
      ..close();
  }

  static void _lens(Path p, double cx, double cy, double hh, double hw, int n, double amp) {
    const steps = 90;
    final right = <Offset>[], left = <Offset>[];
    for (var i = 0; i <= steps; i++) {
      final t = i / steps;
      final y = cy - hh + 2 * hh * t;
      final base = hw * math.pow(math.sin(math.pi * t), .8);
      final w = base + amp * (math.sin(n * math.pi * t)).abs() * math.min(1, base / 5);
      right.add(Offset(cx + w, y));
      left.add(Offset(cx - w, y));
    }
    p.addPolygon([...right, ...left.reversed], true);
  }

  static Path _shape() {
    final p = Path()..fillType = PathFillType.evenOdd;
    // Book body and the pages' opening (the user's drawing).
    p
      ..moveTo(36, 22)
      ..lineTo(161, 22)
      ..quadraticBezierTo(166, 22, 166, 27)
      ..lineTo(166, 194)
      ..quadraticBezierTo(166, 198, 162, 198)
      ..lineTo(156, 198)
      ..lineTo(156, 209)
      ..quadraticBezierTo(156, 214, 151, 214)
      ..lineTo(25, 214)
      ..quadraticBezierTo(20, 214, 20, 209)
      ..lineTo(20, 40)
      ..quadraticBezierTo(20, 37, 22, 35)
      ..lineTo(32, 24)
      ..quadraticBezierTo(34, 22, 36, 22)
      ..close()
      ..moveTo(45, 29)
      ..lineTo(156, 29)
      ..quadraticBezierTo(159, 29, 159, 32)
      ..lineTo(159, 194)
      ..quadraticBezierTo(159, 196, 157.5, 196)
      ..quadraticBezierTo(156, 196, 156, 194)
      ..lineTo(156, 38)
      ..lineTo(40, 38)
      ..quadraticBezierTo(37, 38, 39, 35)
      ..cubicTo(41, 31.5, 43, 29, 45, 29)
      ..close();
    // Cover ornament.
    _ring(p, 32, 48, 144, 204, 11, 4);
    _ring(p, 40, 56, 136, 196, 7, 1.6);
    const cx = 88.0, cy = 126.0;
    _lens(p, cx, cy, 38, 26, 5, 2.6);
    p
      ..moveTo(cx, cy - 4)
      ..cubicTo(cx, cy - 11, cx + 13, cy - 11, cx + 13, cy - 2)
      ..cubicTo(cx + 13, cy + 6, cx + 4, cy + 10, cx, cy + 15)
      ..cubicTo(cx - 4, cy + 10, cx - 13, cy + 6, cx - 13, cy - 2)
      ..cubicTo(cx - 13, cy - 11, cx, cy - 11, cx, cy - 4)
      ..close();
    _lens(p, cx, 74, 9, 6, 1, .8);
    _lens(p, cx, 178, 9, 6, 1, .8);
    return p;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final shape = _cached ??= _shape();
    canvas.save();
    canvas.scale(size.width / 186, size.height / 236);
    canvas.drawPath(shape, Paint()..color = ink);
    canvas.restore();
  }

  @override
  bool shouldRepaint(_HifzBookPainter old) => old.ink != ink;
}

/// Ayat al-Kursi as printed in the chosen riwaya, on ivory paper: one verse in Hafs, two in Warsh.
class _KursiSnippet extends StatelessWidget {
  const _KursiSnippet({super.key, required this.corpus});
  final QuranCorpus corpus;
  @override
  Widget build(BuildContext context) {
    final warsh = corpus.riwaya == 'warsh';
    final base = corpus.surah(2)['start'] as int;
    final kursi = warsh ? [base + 252, base + 253] : [base + 254];
    const ink = Color(0xFF3B2A14);
    final style = TextStyle(fontFamily: corpus.fontFamily, fontSize: 19, height: 2.05, color: ink);
    final shades = [const Color(0x66D9B977), const Color(0x2ED9B977)];
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFBF5E6),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: _gold.withValues(alpha: .7)),
      ),
      child: Text.rich(
        TextSpan(style: style, children: [
          for (var k = 0; k < kursi.length; k++)
            TextSpan(text: '${corpus.verses[kursi[k]]}${k < kursi.length - 1 ? ' ' : ''}', style: TextStyle(background: Paint()..color = shades[k % 2])),
        ]),
        textAlign: TextAlign.justify,
        textDirection: TextDirection.rtl,
      ),
    );
  }
}

/// «ختمة رمضان», first opening: how many khatmas this month, in the style of the wird questions.
/// Returns true once a count is saved.
Future<bool> showRamadanSetup(BuildContext context, AppState state, RamadanInfo info) async {
  final saved = await Navigator.of(context).push<bool>(PageRouteBuilder<bool>(
    opaque: true,
    transitionDuration: const Duration(milliseconds: 320),
    pageBuilder: (_, __, ___) => _RamadanSetup(state: state, info: info),
    transitionsBuilder: (_, a, __, child) => FadeTransition(
      opacity: CurvedAnimation(parent: a, curve: Curves.easeOut),
      child: SlideTransition(
        position: Tween(begin: const Offset(0, .04), end: Offset.zero).animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
        child: child,
      ),
    ),
  ));
  return saved == true;
}

class _RamadanSetup extends StatefulWidget {
  const _RamadanSetup({required this.state, required this.info});
  final AppState state;
  final RamadanInfo info;
  @override
  State<_RamadanSetup> createState() => _RamadanSetupState();
}

class _RamadanSetupState extends State<_RamadanSetup> {
  int khatmas = 1;
  bool custom = false;
  bool saving = false;

  int _daily(int k) => (240 * k / widget.info.daysLeft).ceil().clamp(1, 240 * k);

  String _count(MihrabI18n i18n, int k) => switch (k) {
        1 => i18n.tr('ختمة', 'One khatma'),
        2 => i18n.tr('ختمتان', 'Two khatmas'),
        <= 10 => i18n.tf('{k} ختمات', '{k} khatmas', {'k': k}),
        _ => i18n.tf('{k} ختمة', '{k} khatmas', {'k': k}),
      };

  String _perDay(MihrabI18n i18n, int k) {
    final rubs = _daily(k);
    return rubsLabel(i18n, rubs) + i18n.tf(' يوميًا · نحو {n} صفحة', ' a day · about {n} pages', {'n': (rubs * 604 / 240).round()});
  }

  Future<void> _save() async {
    setState(() => saving = true);
    await chooseRamadanKhatmas(widget.state, widget.info, khatmas);
    if (mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    Widget card(int k, String n, String unit) => _Choice(
          selected: !custom && khatmas == k,
          onTap: () => setState(() {
            custom = false;
            khatmas = k;
          }),
          visual: Builder(builder: (context) {
            return Column(mainAxisSize: MainAxisSize.min, children: [
              Text(n, style: TextStyle(fontFamily: kFontDisplay, fontSize: 42, height: 1.1, fontWeight: FontWeight.w700, color: p.accentPrimary)),
              Text(unit, style: TextStyle(color: p.textSecondary, fontSize: 13)),
            ]);
          }),
          desc: _perDay(i18n, k),
        );
    Widget btn(IconData icon, int d) => Material(
          color: p.accentPrimary.withValues(alpha: .16),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => setState(() => khatmas = (khatmas + d).clamp(1, 30)),
            child: SizedBox(width: 48, height: 48, child: Icon(icon, color: p.accentPrimary)),
          ),
        );
    final cards = [
      card(1, '١', i18n.tr('ختمة', 'khatma')),
      card(2, '٢', i18n.tr('ختمتان', 'khatmas')),
      card(3, '٣', i18n.tr('ختمات', 'khatmas')),
      _Choice(
        selected: custom,
        onTap: () => setState(() {
          custom = true;
          if (khatmas < 4) khatmas = 4;
        }),
        visual: Icon(Icons.tune_rounded, size: 46, color: p.accentPrimary),
        title: i18n.tr('عدد آخر', 'Another count'),
        desc: i18n.tr('حدّد العدد بنفسك.', 'Set it yourself.'),
      ),
    ];
    return Scaffold(
      backgroundColor: p.bgPrimary,
      body: SafeArea(
        child: Column(children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(8, 6, 8, 0),
            child: Row(children: [
              IconButton(onPressed: () => Navigator.of(context).pop(false), icon: Icon(Icons.arrow_back_rounded, color: p.textSecondary)),
              const Spacer(),
            ]),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(22, 18, 22, 24),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(i18n.tr('كم ختمة تريد أن تختم في هذا الشهر الكريم؟', 'How many khatmas this blessed month?'),
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: kFontDisplay, fontSize: 30, height: 1.5, fontWeight: FontWeight.w700, color: p.accentPrimary)),
                const SizedBox(height: 6),
                Text(
                    i18n.tf('يُقسَّم الورد على ما بقي من رمضان ({daysLeft} يومًا)، بموضع مستقل عن وردك.', 'Split over the {daysLeft} days left, with its own place apart from your wird.', {'daysLeft': widget.info.daysLeft}),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: _gold.withValues(alpha: .9), fontSize: 14.5, height: 1.5)),
                const SizedBox(height: 28),
                LayoutBuilder(builder: (context, box) {
                  final w = (box.maxWidth - 14) / 2;
                  return Wrap(spacing: 14, runSpacing: 14, children: [for (final c in cards) SizedBox(width: w, child: c)]);
                }),
                if (custom) ...[
                  const SizedBox(height: 18),
                  Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(color: p.bgSurface, borderRadius: BorderRadius.circular(20), border: Border.all(color: p.borderSubtle)),
                    child: Column(children: [
                      Row(children: [
                        btn(Icons.remove_rounded, -1),
                        Expanded(
                          child: Column(children: [
                            Text('$khatmas',
                                style: TextStyle(fontFamily: kFontDisplay, fontSize: 40, fontWeight: FontWeight.w700, color: p.textPrimary)),
                            Text(_count(i18n, khatmas), style: TextStyle(color: p.textSecondary, fontSize: 13)),
                          ]),
                        ),
                        btn(Icons.add_rounded, 1),
                      ]),
                      const SizedBox(height: 8),
                      Text(_perDay(i18n, khatmas), style: const TextStyle(color: _gold, fontSize: 14.5, fontWeight: FontWeight.w600)),
                    ]),
                  ),
                ],
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(22, 6, 22, 18),
            child: SizedBox(
              height: 56,
              width: double.infinity,
              child: FilledButton(
                onPressed: saving ? null : _save,
                style: FilledButton.styleFrom(
                  backgroundColor: p.accentPrimary,
                  foregroundColor: p.onAccent,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(28)),
                ),
                child: saving
                    ? SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.4, color: p.onAccent))
                    : Text(i18n.tr('ابدأ الختمة', 'Start the khatma'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

import 'dart:async';
// The money log page (approved preview): the hawl card, a bar per record against the nisab line, three quick
// actions, the fixed salary, and the records with their Hijri dates. Stored in ui-prefs `zakatLog`; its hawl
// start sets the zakat day (ui-prefs zakat.dm/dd) unless the user set that day by hand.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hijri.dart';
import '../core/hijri_sync.dart';
import '../i18n.dart';
import '../lessons/library_service.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import 'zakat_engine.dart';
import 'zakat_log_model.dart';
import 'zakat_money.dart';
import 'zakat_prices.dart';
import 'zakat_reminder.dart';
import 'zakat_settings.dart';
import 'zakat_share.dart';
import 'zakat_tour.dart';

MoneyLog loadMoneyLog(AppState s) => MoneyLog.fromJson(s.uiPrefs['zakatLog']);

/// Today's nisab in the user's currency, on the country's basis (gold, or the lower of gold and silver).
double currentNisab(AppState s) {
  final z = zakatPrefs(s);
  final cur = zakatCurrency(s);
  final gram = savedMetalPrices(s)?.perGram(cur);
  final manual = z['manual'] == true || gram == null;
  final g = manual ? (z['pg'] as num?)?.toDouble() ?? 0 : gram.gold;
  final sv = manual ? (z['ps'] as num?)?.toDouble() ?? 0 : gram.silver;
  final country = z['country'] as String? ?? s.countryCode;
  final gold = g * goldNisabGrams, silver = sv * silverNisabGrams;
  final basis = basisFromPref(z['basis']) ?? countryBasis[countryMadhhab.containsKey(country) ? country : 'SA'];
  if (basis == NisabBasis.silver && silver > 0) return silver;
  if (basis == NisabBasis.lowerOfTwo && silver > 0) return gold > 0 ? math.min(gold, silver) : silver;
  return gold;
}

/// The reference judges the nisab only at the two ends of the hawl (Hanafi; Kuwait; Selangor).
bool hawlEndsOnly(AppState s) {
  final z = zakatPrefs(s);
  final custom = Madhhab.values.where((m) => m.name == z['custom']).firstOrNull;
  if (custom != null) return custom == Madhhab.hanafi;
  final country = z['country'] as String? ?? s.countryCode;
  return countryMadhhab[country] == Madhhab.hanafi || country == 'KW' || country == 'MY';
}

HawlState hawlStateOf(AppState s, MoneyLog log) {
  final cal = hijriCalendarOf(s);
  return hawlOf(
    log,
    now: DateTime.now(),
    endsOnly: hawlEndsOnly(s),
    nisabNow: currentNisab(s),
    hawlEnd: (start) {
      final h = cal.of(start);
      if (h == null) return start.add(const Duration(days: 354));
      return nextZakatDay(s, h.month, h.day, from: start.add(const Duration(days: 330))) ?? start.add(const Duration(days: 354));
    },
  );
}

Future<void> saveMoneyLog(AppState s, MoneyLog log) async {
  await s.saveUiPrefs({'zakatLog': log.toJson()});
  // The hawl start becomes the zakat day unless the user chose the day by hand.
  final z = zakatPrefs(s);
  final st = hawlStateOf(s, log).start;
  if (st != null && z['dayManual'] != true) {
    final h = hijriCalendarOf(s).of(st);
    if (h != null && (z['dm'] != h.month || z['dd'] != h.day)) {
      await saveZakatPrefs(s, {'dm': h.month, 'dd': h.day}, reschedule: true);
    }
  }
}

/// The phone's lock before the log's numbers are reached: only when the log holds something, and not again within
/// a session (5 minutes, renewed by each touch in the log; 30 seconds away from the app ends it). True: go on.
Future<bool> unlockMoneyLog(BuildContext context, AppState s) async {
  final log = loadMoneyLog(s);
  if (log.entries.isEmpty && log.salary == null) return true;
  if (_unlockedAt != null && DateTime.now().difference(_unlockedAt!) <= _session) return true;
  final i18n = MihrabI18n.of(context);
  final r = await _platform.invokeMethod<String>('confirmDevice', {'title': i18n.tr('فتح سجلّ المال', 'Open the money log')});
  if (!context.mounted) return false;
  if (r == 'none') {
    showMihrabFeedback(context, i18n.tr('فعّل قفل الهاتف (بصمة أو رمز) ليحمي سجلّك.', 'Set a phone lock to protect your log.'));
  } else if (r != 'ok') {
    return false;
  }
  _unlockedAt = DateTime.now();
  return true;
}

Future<void> openMoneyLog(BuildContext context, AppState s) async {
  if (!await unlockMoneyLog(context, s) || !context.mounted) return;
  await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => MoneyLogPage(state: s)));
}

/// Example records for the tour, in memory only: a hawl running for eight months, above the nisab.
MoneyLog demoMoneyLog(AppState s) {
  final n = currentNisab(s) > 0 ? currentNisab(s) : 10000.0;
  final now = DateTime.now();
  DateTime ago(int days) => now.subtract(Duration(days: days));
  return MoneyLog(entries: [
    LogEntry(id: 1, kind: LogKind.balance, amount: (n * 1.4).roundToDouble(), date: ago(240)),
    LogEntry(id: 2, kind: LogKind.income, amount: (n * 0.35).roundToDouble(), date: ago(180)),
    LogEntry(id: 3, kind: LogKind.expense, amount: (n * 0.25).roundToDouble(), date: ago(120)),
    LogEntry(id: 4, kind: LogKind.balance, amount: (n * 1.8).roundToDouble(), date: ago(30)),
  ]);
}

class MoneyLogPage extends StatefulWidget {
  const MoneyLogPage({super.key, required this.state, this.demo});
  final AppState state;

  /// The tour's example log: shown instead of the real one, never saved, never locked.
  final MoneyLog? demo;
  @override
  State<MoneyLogPage> createState() => _MoneyLogPageState();
}

// Once the log holds anything it opens only after the phone's lock (unlockMoneyLog); inside, everything shows. Only
// the moment of unlocking is kept, in memory.
DateTime? _unlockedAt;
DateTime? _leftAt;
const _session = Duration(minutes: 5);
const _platform = MethodChannel('mihrab/platform');

class _MoneyLogPageState extends State<MoneyLogPage> with WidgetsBindingObserver {
  AppState get s => widget.state;
  late MoneyLog log = widget.demo ?? loadMoneyLog(s);
  Timer? _tick;

  bool get _guarded => widget.demo == null && (log.entries.isNotEmpty || log.salary != null);
  // Nothing is hidden inside: the lock is asked before entering.
  bool get _hidden => false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _tick = Timer.periodic(const Duration(seconds: 15), (_) {
      if (mounted) setState(() {});
    });
    _secure();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    _platform.invokeMethod('setSecure', {'on': false});
    super.dispose();
  }

  // Developer mode (the lessons page switch) allows screenshots, to report layout bugs.
  void _secure() => _platform.invokeMethod('setSecure', {'on': _guarded && !LibraryService.instance.devIncludeRestricted});

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      _leftAt ??= DateTime.now();
    } else if (state == AppLifecycleState.resumed) {
      final away = _leftAt != null && DateTime.now().difference(_leftAt!) > const Duration(seconds: 30);
      _leftAt = null;
      if (away && _guarded) {
        // Long enough away: the lock again, or the log closes.
        _unlockedAt = null;
        unlockMoneyLog(context, s).then((ok) {
          if (!ok && mounted) Navigator.of(context).maybePop();
        });
      }
      setState(() {});
    }
  }

  /// Asks the phone's lock; true when the numbers may show.
  Future<bool> _unlock() async {
    if (!_hidden) return true;
    final i18n = MihrabI18n.of(context);
    final r = await _platform.invokeMethod<String>('confirmDevice', {'title': i18n.tr('إظهار أرقام السجل', 'Show the log numbers')});
    if (!mounted) return false;
    if (r == 'none') {
      showMihrabFeedback(context, i18n.tr('فعّل قفل الهاتف (بصمة أو رمز) ليحمي أرقام سجلك.', 'Set a phone lock to protect your log numbers.'));
    } else if (r != 'ok') {
      return false;
    }
    setState(() => _unlockedAt = DateTime.now());
    return true;
  }

  /// A number, or a blurred bar in its place (the real value is never drawn while hidden).
  Widget _sec(Widget child, {double width = 70}) => !_hidden
      ? child
      : ImageFiltered(
          imageFilter: ui.ImageFilter.blur(sigmaX: 5, sigmaY: 5),
          child: Container(width: width, height: 14, decoration: BoxDecoration(color: MihrabPalette.of(context).textSecondary.withValues(alpha: 0.5), borderRadius: BorderRadius.circular(6))),
        );

  Future<void> _save() async {
    if (widget.demo != null) return setState(() {});
    final was = _guarded;
    await saveMoneyLog(s, log);
    // The first record starts the protection unlocked (the user is entering it); emptying the log ends it.
    if (!was && _guarded) _unlockedAt = DateTime.now();
    if (was != _guarded) _secure();
    if (mounted) setState(() {});
  }

  String _hijri(DateTime d) {
    final h = hijriCalendarOf(s).of(d);
    final i18n = MihrabI18n.of(context);
    return h == null ? '${d.day}/${d.month}/${d.year}' : '${h.day} ${i18n.hijriMonth(h.month)} ${h.year}';
  }

  String _accountLabel(MihrabI18n i18n, String raw) {
    if (raw != 'الحساب البنكي' || i18n.language.code == 'ar') return raw;
    const bankNames = {
      'en': 'Bank account',
      'fr': 'Compte bancaire',
      'tr': 'Banka hesabı',
      'id': 'Rekening bank',
      'ur': 'بینک اکاؤنٹ',
      'bn': 'ব্যাংক অ্যাকাউন্ট',
    };
    return bankNames[i18n.language.code] ?? 'Bank account';
  }

  String _fmt(double v) {
    final a = v.abs();
    if (a >= 1e4) {
      String t(double x) => (x * 10).round() % 10 == 0 ? x.round().toString() : x.toStringAsFixed(1);
      return '${v < 0 ? '−' : ''}${a >= 1e6 ? '${t(a / 1e6)}m' : '${t(a / 1e3)}k'}';
    }
    final neg = v < 0;
    final t = v.abs().round().toString().replaceAllMapped(RegExp(r'\B(?=(\d{3})+(?!\d))'), (_) => ',');
    return neg ? '−$t' : t;
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final code = zakatCurrency(s);
    final st = hawlStateOf(s, log);
    final nisab = currentNisab(s);
    final now = DateTime.now();
    const green = Color(0xFF3FA66B), red = Color(0xFFE0605A);
    final z = zakatPrefs(s);
    final custom = Madhhab.values.where((m) => m.name == z['custom']).firstOrNull;
    final country = z['country'] as String? ?? s.countryCode;
    final ref = custom != null ? madhhabName(i18n, custom) : (country == null ? '' : countryReferenceLabel(i18n, country));

    Widget card(List<Widget> c, {Color? color, Key? key}) => Container(
          key: key,
          margin: const EdgeInsets.only(bottom: 12),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: color ?? p.bgSurfaceElevated, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.borderSubtle)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: c),
        );

    // Hawl card.
    String status;
    double progress = 0;
    Color sc = p.textSecondary;
    if (st.start != null && st.end != null) {
      final total = st.end!.difference(st.start!).inDays, gone = now.difference(st.start!).inDays;
      progress = total <= 0 ? 0 : (gone / total).clamp(0, 1);
      status = i18n.tf('بدأ حولك {n}', 'Your hawl began {n}', {'n': _hijri(st.start!)});
      sc = green;
    } else if (log.entries.isEmpty && log.salary == null) {
      status = i18n.tr('سجّل رصيدك ليبدأ تتبّع الحول', 'Record your balance to start tracking the hawl');
    } else {
      status = i18n.tr('مالك دون النصاب، فلا حول جارٍ', 'Below the nisab: no hawl is running');
      sc = red;
    }

    // Bars: last 12 points.
    final pts = st.points.length > 12 ? st.points.sublist(st.points.length - 12) : st.points;
    final top = [for (final q in pts) q.total, nisab].fold<double>(1, math.max);

    final rows = [...log.entries]..sort((a, b) => b.date.compareTo(a.date));

    return PopScope(
      canPop: widget.demo == null,
      child: Scaffold(
      backgroundColor: p.bgPrimary,
      appBar: AppBar(
        backgroundColor: p.bgPrimary,
        foregroundColor: p.textPrimary,
        elevation: 0,
        leading: widget.demo != null ? BackButton(key: ZakatTourKeys.logBack) : null,
        automaticallyImplyLeading: widget.demo == null,
        title: Text(i18n.tr('سجلّ المال', 'Money log'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: widget.demo != null ? const [] : [
          IconButton(
          tooltip: i18n.tr('مشاركة', 'Share'),
          icon: const Icon(Icons.ios_share_rounded),
          onPressed: () async {
            if (!await _unlock() || !context.mounted) return;
            openLogShare(context, s, log, () {
              setState(() => log = loadMoneyLog(s));
              _secure();
            });
          },
        ), IconButton(icon: const Icon(Icons.settings_outlined), onPressed: () async {
          await openZakatSettings(context, s);
          if (mounted) setState(() {});
        })],
      ),
      body: Listener(
        onPointerDown: (_) {
          if (_guarded && !_hidden) _unlockedAt = DateTime.now();
        },
        child: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 28), children: [
        if (widget.demo != null)
          Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.symmetric(vertical: 5),
            decoration: BoxDecoration(color: const Color(0xFFD9B977), borderRadius: BorderRadius.circular(8)),
            child: Text(i18n.tr('مثال للشرح · لا يُحفظ شيء', 'Example for the tour · nothing is saved'), textAlign: TextAlign.center, style: const TextStyle(color: Color(0xFF3A2A08), fontSize: 12.5)),
          ),
        privacyLine(p, i18n),
        card(key: widget.demo != null ? ZakatTourKeys.logHawl : null, [
          Text(i18n.tr('مجموع ما تملك الآن', 'What you hold now'), style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
          const SizedBox(height: 2),
          Align(alignment: AlignmentDirectional.centerStart, child: _sec(Text(moneyText(st.total, code), style: TextStyle(color: p.textPrimary, fontSize: 24, fontWeight: FontWeight.w700)), width: 140)),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: Text(status, style: TextStyle(color: sc, fontSize: 13))),
            if (st.end != null)
              Text(i18n.tf('بقي {n} يومًا', '{n} days left', {'n': math.max(0, st.end!.difference(now).inDays)}),
                  style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
          ]),
          if (st.start != null) ...[
            const SizedBox(height: 6),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: progress, minHeight: 6, color: green, backgroundColor: p.borderSubtle),
            ),
          ],
          const SizedBox(height: 6),
          Text(
            '${i18n.tr('النصاب اليوم', 'Nisab today')} ${nisab > 0 ? moneyText(nisab, code) : '—'} · $ref',
            style: TextStyle(color: p.textSecondary, fontSize: 12),
          ),
        ]),
        if (pts.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(4, 2, 4, 6), child: Text(i18n.tr('الرصيد في تسجيلاتك', 'Balance in your records'), style: TextStyle(color: p.textSecondary, fontSize: 12.5))),
          // While hidden, the bars would tell the amounts (heights against the known nisab): a plain blurred
          // block stands in their place, the real bars are not drawn.
          if (_hidden)
            GestureDetector(
              onTap: _unlock,
              child: Container(
                height: 110,
                alignment: Alignment.center,
                decoration: BoxDecoration(color: p.bgSurfaceElevated, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.borderSubtle)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  Icon(Icons.lock_outline_rounded, size: 16, color: p.textSecondary),
                  const SizedBox(width: 6),
                  Text(i18n.tr('المبيان مخفي مع الأرقام', 'The chart is hidden with the numbers'), style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
                ]),
              ),
            )
          else
            KeyedSubtree(key: widget.demo != null ? ZakatTourKeys.logChart : null, child: Directionality(
            textDirection: TextDirection.ltr,
            child: SizedBox(
            height: 80,
            child: Stack(children: [
              Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                for (final q in pts)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2.5),
                      child: Container(
                        height: math.max(3, 76 * (q.total.clamp(0, top) / top)),
                        decoration: BoxDecoration(color: q.total >= q.nisab ? green : p.borderStrong, borderRadius: BorderRadius.circular(3)),
                      ),
                    ),
                  ),
              ]),
              if (nisab > 0)
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 76 * (nisab / top),
                  child: Container(
                    height: 2.5,
                    decoration: BoxDecoration(color: red, border: Border.symmetric(horizontal: BorderSide(color: p.bgPrimary, width: 0.8))),
                  ),
                ),
              if (nisab > 0)
                Positioned(
                  left: 2,
                  bottom: 76 * (nisab / top) + 2,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                    decoration: BoxDecoration(color: red, borderRadius: BorderRadius.circular(4)),
                    child: Text(i18n.tr('النصاب', 'Nisab'), style: const TextStyle(color: Colors.white, fontSize: 10.5, fontWeight: FontWeight.w600)),
                  ),
                ),
            ]),
          ),
          )),
          const SizedBox(height: 4),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Row(children: [
              Text(_hijri(pts.first.date), textDirection: TextDirection.rtl, style: TextStyle(color: p.textSecondary, fontSize: 11)),
              const Spacer(),
              if (pts.length > 1) Text(_hijri(pts.last.date), textDirection: TextDirection.rtl, style: TextStyle(color: p.textSecondary, fontSize: 11)),
            ]),
          ),
          const SizedBox(height: 6),
          Row(key: widget.demo != null ? ZakatTourKeys.logLegend : null, children: [
            Container(width: 10, height: 10, decoration: BoxDecoration(color: green, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 5),
            Text(i18n.tr('فوق النصاب', 'Above the nisab'), style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
            const SizedBox(width: 12),
            Container(width: 10, height: 10, decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(2))),
            const SizedBox(width: 5),
            Text(i18n.tr('دونه', 'Below'), style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
            const SizedBox(width: 12),
            Expanded(child: Text(i18n.tr('عمود لكل تسجيل', 'One bar per record'), textAlign: TextAlign.end, style: TextStyle(color: p.textSecondary, fontSize: 11.5))),
          ]),
          const SizedBox(height: 12),
        ],
        IntrinsicHeight(
          child: Row(
            key: widget.demo != null ? ZakatTourKeys.logButtons : null,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (kind, icon, label) in [
                (LogKind.balance, Icons.account_balance_outlined, i18n.tr('تحديث الرصيد', 'Balance')),
                (LogKind.income, Icons.add, i18n.tr('دخل', 'Income')),
                (LogKind.expense, Icons.remove, i18n.tr('مصروف كبير', 'Expense')),
              ])
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3),
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: p.textPrimary,
                        side: BorderSide(color: p.borderStrong),
                        padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () => _edit(kind),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(icon, size: 20),
                          const SizedBox(height: 4),
                          Text(label, textAlign: TextAlign.center, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12)),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        card(key: widget.demo != null ? ZakatTourKeys.logList : null, [
          InkWell(
            onTap: _editSalary,
            child: Row(children: [
              _badge(Icons.repeat, const Color(0xFF4F97E8)),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(i18n.tr('راتب شهري ثابت', 'Fixed monthly salary'), style: TextStyle(color: p.textPrimary, fontSize: 14)),
                  if (log.salary == null)
                    Text(i18n.tr('أضفه ليُحسب تلقائيًا كل شهر', 'Add it to count it every month'), style: TextStyle(color: p.textSecondary, fontSize: 12))
                  else
                    Row(children: [
                      _sec(Text(moneyText(log.salary!.amount, code), style: TextStyle(color: p.textSecondary, fontSize: 12)), width: 50),
                      Text(' · ${i18n.tf('يوم {day} من كل شهر', 'day {day} each month', {'day': log.salary!.day})}', style: TextStyle(color: p.textSecondary, fontSize: 12)),
                    ]),
                ]),
              ),
              Icon(Icons.chevron_right, color: p.textSecondary),
            ]),
          ),
          for (final e in rows) ...[
            Divider(height: 18, color: p.borderSubtle),
            Dismissible(
              key: ValueKey(e.id),
              direction: DismissDirection.endToStart,
              background: Container(alignment: AlignmentDirectional.centerEnd, child: const Icon(Icons.delete_outline, color: red)),
              onDismissed: (_) {
                log.entries.removeWhere((x) => x.id == e.id);
                _save();
              },
              child: InkWell(
                onTap: () => _edit(e.kind, old: e),
                child: Row(children: [
                  switch (e.kind) {
                    LogKind.balance => _badge(Icons.account_balance_outlined, p.textSecondary),
                    LogKind.income => _badge(Icons.south, green),
                    LogKind.expense => _badge(Icons.north, red),
                  },
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(
                        e.note.isNotEmpty
                            ? e.note
                            : switch (e.kind) {
                                LogKind.balance => _accountLabel(i18n, log.accounts[e.account.clamp(0, log.accounts.length - 1)]),
                                LogKind.income => i18n.tr('دخل', 'Income'),
                                LogKind.expense => i18n.tr('مصروف', 'Expense'),
                              },
                        style: TextStyle(color: p.textPrimary, fontSize: 14),
                      ),
                      Text(_hijri(e.date), style: TextStyle(color: p.textSecondary, fontSize: 12)),
                    ]),
                  ),
                  _sec(Text(
                    switch (e.kind) { LogKind.balance => _fmt(e.amount), LogKind.income => '+${_fmt(e.amount)}', LogKind.expense => '−${_fmt(e.amount)}' },
                    style: TextStyle(
                      color: switch (e.kind) { LogKind.balance => p.textPrimary, LogKind.income => green, LogKind.expense => red },
                      fontSize: 14,
                    ),
                  ), width: 56),
                ]),
              ),
            ),
          ],
        ]),
        Center(
          child: Text(i18n.tr('الحول محسوب من تسجيلاتك فقط · اسحب تسجيلًا لحذفه', 'The hawl follows your records only · swipe a record to delete it'),
              style: TextStyle(color: p.textSecondary, fontSize: 12)),
        ),
      ]),
      ),
    ),
    );
  }

  Widget _badge(IconData icon, Color c) => Container(
        width: 30,
        height: 30,
        decoration: BoxDecoration(color: c.withValues(alpha: 0.16), borderRadius: BorderRadius.circular(9)),
        child: Icon(icon, size: 17, color: c),
      );

  Widget _amountField(MihrabPalette p, TextEditingController c, String code, {VoidCallback? onChanged}) => Directionality(
      textDirection: TextDirection.ltr,
      child: TextField(
        textDirection: TextDirection.ltr,
        controller: c,
        onChanged: (_) => onChanged?.call(),
        autofocus: true,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
        style: TextStyle(color: p.textPrimary, fontSize: 20, fontWeight: FontWeight.w600),
        decoration: InputDecoration(
          hintText: '0',
          // The currency comes from the settings: shown inside the field, never typed.
          suffixText: code.toLowerCase(),
          suffixStyle: TextStyle(color: p.textSecondary, fontSize: 15),
          filled: true,
          fillColor: p.bgSurfaceElevated,
          border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.borderSubtle)),
        ),
      ),
    );

  Future<void> _sheet(Widget Function(BuildContext ctx, StateSetter set) body) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => StatefulBuilder(builder: (ctx, set) {
          final p = MihrabPalette.of(ctx);
          return Container(
            decoration: BoxDecoration(color: p.bgSurface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
            padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).padding.bottom),
            child: SingleChildScrollView(child: body(ctx, set)),
          );
        }),
      );

  Future<void> _edit(LogKind kind, {LogEntry? old}) async {
    final i18n = MihrabI18n.of(context);
    final amount = TextEditingController(text: old == null ? '' : old.amount.toStringAsFixed(old.amount % 1 == 0 ? 0 : 2));
    final note = TextEditingController(text: old?.note ?? '');
    var acc = old?.account ?? 0;
    var date = old?.date ?? DateTime.now();
    String? err;
    final nisab = currentNisab(s);
    final endsOnly = hawlEndsOnly(s);
    await _sheet((ctx, set) {
      final p = MihrabPalette.of(ctx);
      final title = switch (kind) {
        LogKind.balance => i18n.tr('تحديث الرصيد', 'Update balance'),
        LogKind.income => i18n.tr('دخل', 'Income'),
        LogKind.expense => i18n.tr('مصروف كبير', 'Large expense'),
      };
      // What the total would be after this record (balance replaces the account's).
      final v = double.tryParse(amount.text) ?? 0;
      final trial = MoneyLog(accounts: log.accounts, entries: [
        for (final e in log.entries)
          if (e.id != old?.id) e,
        LogEntry(id: 0, kind: kind, amount: v, date: date, account: acc),
      ], salary: log.salary);
      final after = hawlOf(trial, now: date, endsOnly: endsOnly, nisabNow: nisab, hawlEnd: (d) => d.add(const Duration(days: 354))).total;
      final above = after >= nisab && nisab > 0;
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(4)))),
        const SizedBox(height: 12),
        Text(title, style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 10),
        Text(kind == LogKind.balance ? i18n.tr('كم في هذا الحساب الآن؟', 'How much is in this account now?') : i18n.tr('المبلغ', 'Amount'),
            style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
        const SizedBox(height: 4),
        _amountField(p, amount, zakatCurrency(s), onChanged: () => set(() => err = null)),
        if (err != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(err!, style: const TextStyle(color: Color(0xFFE0605A), fontSize: 12.5))),
        const SizedBox(height: 10),
        Text(i18n.tr('الحساب', 'Account'), style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
        const SizedBox(height: 4),
        Wrap(spacing: 6, runSpacing: 6, children: [
          for (var i = 0; i < log.accounts.length; i++)
            ChoiceChip(
              label: Text(log.accounts[i]),
              selected: acc == i,
              showCheckmark: false,
              selectedColor: p.accentPrimary,
              backgroundColor: p.bgSurfaceElevated,
              labelStyle: TextStyle(color: acc == i ? p.onAccent : p.textPrimary, fontSize: 12.5),
              onSelected: (_) => set(() => acc = i),
            ),
          ActionChip(
            label: Text(i18n.tr('+ حساب', '+ Account')),
            backgroundColor: p.bgSurfaceElevated,
            labelStyle: TextStyle(color: p.textPrimary, fontSize: 12.5),
            onPressed: () async {
              final name = await _askName(ctx);
              if (name != null && name.trim().isNotEmpty) set(() {
                log.accounts.add(name.trim());
                acc = log.accounts.length - 1;
              });
            },
          ),
        ]),
        const SizedBox(height: 10),
        Text(i18n.tr('التاريخ', 'Date'), style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
        const SizedBox(height: 4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: ActionChip(
            avatar: Icon(Icons.event_outlined, size: 16, color: p.textSecondary),
            label: Text(_hijri(date)),
            backgroundColor: p.bgSurfaceElevated,
            labelStyle: TextStyle(color: p.textPrimary, fontSize: 12.5),
            onPressed: () async {
              final d = await showDatePicker(context: ctx, initialDate: date, firstDate: DateTime(2015), lastDate: DateTime.now());
              if (d != null) set(() => date = d);
            },
          ),
        ),
        if (kind != LogKind.balance) ...[
          const SizedBox(height: 10),
          TextField(
            controller: note,
            style: TextStyle(color: p.textPrimary),
            decoration: InputDecoration(
              hintText: i18n.tr('ملاحظة (اختياري)', 'Note (optional)'),
              isDense: true,
              filled: true,
              fillColor: p.bgSurfaceElevated,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
            ),
          ),
        ],
        const SizedBox(height: 12),
        if (v > 0 && nisab > 0)
          Container(
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(
              color: (above ? const Color(0xFF3FA66B) : const Color(0xFFBA7517)).withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Text(
              above
                  ? i18n.tf('مجموعك {n}: فوق النصاب.', 'Your total {n}: above the nisab.', {'n': _fmt(after)})
                  : endsOnly
                      ? i18n.tr('مجموعك دون النصاب. في مرجعك لا ينقطع الحول بهذا، والعبرة بآخره.',
                          'Below the nisab. In your reference this does not cut the hawl; its end decides.')
                      : i18n.tr('مجموعك دون النصاب، فينقطع الحول في مرجعك، ويبدأ حول جديد حين يكتمل.',
                          'Below the nisab: in your reference the hawl is cut and starts again when it is complete.'),
              style: TextStyle(color: above ? const Color(0xFF3FA66B) : const Color(0xFFBA7517), fontSize: 12.5, height: 1.5),
            ),
          ),
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent, minimumSize: const Size.fromHeight(46)),
          onPressed: () {
            if (v <= 0 && kind != LogKind.balance) return set(() => err = i18n.tr('أدخل المبلغ أولًا', 'Enter the amount first'));
            if (amount.text.trim().isEmpty) return set(() => err = i18n.tr('أدخل المبلغ أولًا', 'Enter the amount first'));
            log.entries.removeWhere((x) => x.id == old?.id);
            log.entries.add(LogEntry(
              id: old?.id ?? DateTime.now().microsecondsSinceEpoch,
              kind: kind,
              amount: v,
              date: date,
              account: acc,
              note: note.text.trim(),
              nisab: nisab > 0 ? nisab : null,
            ));
            Navigator.of(ctx).pop();
            _save();
          },
          child: Text(i18n.tr('حفظ', 'Save')),
        ),
      ]);
    });
  }

  Future<String?> _askName(BuildContext ctx) {
    final i18n = MihrabI18n.of(ctx);
    final c = TextEditingController();
    return showDialog<String>(
      context: ctx,
      builder: (d) => AlertDialog(
        title: Text(i18n.tr('اسم الحساب', 'Account name')),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(hintText: i18n.tr('نقد في البيت', 'Cash at home'))),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d), child: Text(i18n.tr('إلغاء', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(d, c.text), child: Text(i18n.tr('إضافة', 'Add'))),
        ],
      ),
    );
  }

  Future<void> _editSalary() async {
    final i18n = MihrabI18n.of(context);
    final amount = TextEditingController(text: log.salary == null ? '' : log.salary!.amount.toStringAsFixed(0));
    var day = log.salary?.day ?? 25;
    await _sheet((ctx, set) {
      final p = MihrabPalette.of(ctx);
      return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(4)))),
        const SizedBox(height: 12),
        Text(i18n.tr('راتب شهري ثابت', 'Fixed monthly salary'), style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(i18n.tr('يُضاف إلى حسابك الأول كل شهر. حدّث الرصيد متى شئت ليُصحَّح ما أنفقت.',
                'Added to your first account each month. Update the balance any time to account for spending.'),
            style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.5)),
        const SizedBox(height: 10),
        _amountField(p, amount, zakatCurrency(s)),
        const SizedBox(height: 10),
        Row(children: [
          Expanded(child: Text(i18n.tr('يوم الصرف من الشهر', 'Payday of the month'), style: TextStyle(color: p.textPrimary, fontSize: 13.5))),
          IconButton(onPressed: () => set(() => day = math.max(1, day - 1)), icon: const Icon(Icons.remove)),
          Text('$day', style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w600)),
          IconButton(onPressed: () => set(() => day = math.min(28, day + 1)), icon: const Icon(Icons.add)),
        ]),
        const SizedBox(height: 12),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent, minimumSize: const Size.fromHeight(46)),
          onPressed: () {
            final v = double.tryParse(amount.text) ?? 0;
            log.salary = v <= 0 ? null : Salary(amount: v, day: day, since: log.salary?.since ?? DateTime.now());
            Navigator.of(ctx).pop();
            _save();
          },
          child: Text(i18n.tr('حفظ', 'Save')),
        ),
        if (log.salary != null)
          TextButton(
            onPressed: () {
              log.salary = null;
              Navigator.of(ctx).pop();
              _save();
            },
            child: Text(i18n.tr('إيقاف الراتب', 'Stop the salary'), style: const TextStyle(color: Color(0xFFE0605A))),
          ),
      ]);
    });
  }
}

// The zakat calculator (approved preview): a tappable bar with the country and madhhab, a person / small business
// switch, folded section cards that each show their own total, and a result bar that updates on every entry.
// The user answers about their situation only; the rulings come from zakat_engine.dart.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hijri.dart';
import '../i18n.dart';
import '../theme.dart';
import 'zakat_engine.dart';
import 'zakat_help.dart';
import 'zakat_log.dart';
import 'zakat_money.dart';
import 'zakat_prices.dart';
import 'zakat_settings.dart';
import 'zakat_tour.dart';

Future<void> openZakatCalculator(BuildContext context, AppState state) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ZakatScreen(state: state)));

class ZakatScreen extends StatefulWidget {
  const ZakatScreen({super.key, required this.state});
  final AppState state;
  @override
  State<ZakatScreen> createState() => _ZakatScreenState();
}

class _MetalRow {
  bool gold = true;
  double weight = 0;
  double purity = 21;
  MetalUse use = MetalUse.saved;
  bool forMan = false;

  /// Only a worn gold piece asks who wears it; the answer stays on the device.
  bool get manGold => gold && use == MetalUse.worn && forMan;
  Map<String, Object?> toJson() => {'g': gold, 'w': weight, 'p': purity, 'u': use.index, if (forMan) 'm': true};
  static _MetalRow from(Map m) => _MetalRow()
    ..gold = m['g'] == true
    ..weight = (m['w'] as num?)?.toDouble() ?? 0
    ..purity = (m['p'] as num?)?.toDouble() ?? 21
    ..use = MetalUse.values[((m['u'] as num?)?.toInt() ?? 1).clamp(0, 3)]
    ..forMan = m['m'] == true;
}

/// Savings held in another currency; converted at today's reference rate from the prices file.
class _FxRow {
  String cur = 'USD';
  double amount = 0;
  Map<String, Object?> toJson() => {'c': cur, 'a': amount};
  static _FxRow from(Map m) => _FxRow()
    ..cur = '${m['c'] ?? 'USD'}'
    ..amount = (m['a'] as num?)?.toDouble() ?? 0;
}

class _DebtRow {
  double amount = 0;
  bool flag = true; // receivable: debtor is able; payable: due now
  bool received = false;
  int years = 1;
  Map<String, Object?> toJson() => {'a': amount, 'f': flag, 'r': received, 'y': years};
  static _DebtRow from(Map m) => _DebtRow()
    ..amount = (m['a'] as num?)?.toDouble() ?? 0
    ..flag = m['f'] != false
    ..received = m['r'] == true
    ..years = (m['y'] as num?)?.toInt() ?? 1;
}

class _ZakatScreenState extends State<ZakatScreen> {
  // Settings.
  String? country;
  Madhhab? custom;
  bool egypt21 = false;

  /// The user's own nisab basis for money ('gold' / 'lower'); null follows the country.
  String? basisPref;
  double goldPrice = 0, silverPrice = 0;
  int? dayMonth, dayDay;
  String currency = 'USD';
  int _logFill = 0;
  MetalPrices? prices;

  // Situation.
  bool business = false;
  final cash = <String, double>{'home': 0, 'bank': 0, 'wallet': 0};
  final metals = <_MetalRow>[];
  final fx = <_FxRow>[];
  final receivables = <_DebtRow>[];
  final payables = <_DebtRow>[];
  double stocksForTrade = 0, rentLeft = 0, withheld = 0;
  bool dropped = false;
  bool continuous = true;
  double stock = 0, bizCash = 0, bizRecv = 0, bizPay = 0;
  final open = <String>{'cash'};

  @override
  void initState() {
    super.initState();
    Object? m = widget.state.uiPrefs['zakat'];
    _loadSettings();
    final backup = widget.state.uiPrefs['zakatTourBackup'];
    if (backup is Map) {
      // A tour was cut short (the app closed): the user's own amounts come back.
      m = backup;
      WidgetsBinding.instance.addPostFrameCallback((_) => widget.state.saveUiPrefs({'zakat': backup, 'zakatTourBackup': null}));
    }
    if (zakatWelcomeDue(widget.state)) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (mounted && await showZakatWelcome(context, widget.state) && mounted) _startTour();
      });
    }
    syncMetalPrices(widget.state).then((_) {
      if (mounted) setState(_loadSettings);
    });
    // The zakat day follows the hawl start on the current calendar (a late announcement moves it).
    final log = loadMoneyLog(widget.state);
    if (log.entries.isNotEmpty || log.salary != null) {
      saveMoneyLog(widget.state, log).then((_) {
        if (mounted) setState(_loadSettings);
      });
    }
    _loadData(m);
  }

  void _loadData(Object? m) {
    cash.updateAll((_, _) => 0);
    fx.clear();
    metals.clear();
    receivables.clear();
    payables.clear();
    if (m is Map) {
      business = m['biz'] == true;
      final cs = m['cash'];
      if (cs is Map) cs.forEach((k, v) => cash['$k'] = (v as num).toDouble());
      for (final x in (m['fx'] as List? ?? const [])) {
        fx.add(_FxRow.from(x as Map));
      }
      for (final x in (m['metals'] as List? ?? const [])) {
        metals.add(_MetalRow.from(x as Map));
      }
      for (final x in (m['recv'] as List? ?? const [])) {
        receivables.add(_DebtRow.from(x as Map));
      }
      for (final x in (m['pay'] as List? ?? const [])) {
        payables.add(_DebtRow.from(x as Map));
      }
      stocksForTrade = (m['stocks'] as num?)?.toDouble() ?? 0;
      rentLeft = (m['rent'] as num?)?.toDouble() ?? 0;
      withheld = (m['withheld'] as num?)?.toDouble() ?? 0;
      continuous = m['cont'] != false;
      stock = (m['stock'] as num?)?.toDouble() ?? 0;
      bizCash = (m['bcash'] as num?)?.toDouble() ?? 0;
      bizRecv = (m['brecv'] as num?)?.toDouble() ?? 0;
      bizPay = (m['bpay'] as num?)?.toDouble() ?? 0;
    }
  }

  /// Settings belong to the settings page; the calculator only reads them.
  void _loadSettings() {
    final s = widget.state;
    final m = s.uiPrefs['zakat'];
    final z = m is Map ? m : const {};
    country = z['country'] as String? ?? s.countryCode;
    final c = z['custom'] as String?;
    custom = c == null ? null : Madhhab.values.where((x) => x.name == c).firstOrNull;
    egypt21 = z['eg21'] == true;
    basisPref = z['basis'] as String?;
    dayMonth = (z['dm'] as num?)?.toInt();
    dayDay = (z['dd'] as num?)?.toInt() ?? 1;
    currency = zakatCurrency(s);
    prices = savedMetalPrices(s);
    final gram = prices?.perGram(currency);
    if (z['manual'] == true || gram == null) {
      goldPrice = (z['pg'] as num?)?.toDouble() ?? 0;
      silverPrice = (z['ps'] as num?)?.toDouble() ?? 0;
    } else {
      goldPrice = gram.gold;
      silverPrice = gram.silver;
    }
  }

  Future<void> _openSettingsPage({bool currencyOnly = false}) async {
    if (currencyOnly) {
      await openCurrencyPicker(context, widget.state);
    } else {
      await openZakatSettings(context, widget.state);
    }
    if (mounted) setState(_loadSettings);
  }

  /// The guided tour. The bank field's value is kept aside (in ui-prefs too, in case the app is closed midway)
  /// and put back at the end.
  Future<void> _startTour() async {
    if (ZakatTour.running.value) return;
    final i18n = MihrabI18n.of(context);
    FocusManager.instance.primaryFocus?.unfocus();
    final wasOpen = {...open};
    // A tour opened again from «?» and skipped keeps the earlier answer (done / never): only a first, unfinished
    // tour brings the welcome back.
    final before = zakatTourState(widget.state);
    final nav = Navigator.of(context);
    final here = ModalRoute.of(context);
    // The tour runs on an empty calculator; the user's amounts are kept aside (in ui-prefs too) and come back.
    final backup = jsonDecode(jsonEncode(widget.state.uiPrefs['zakat'] ?? const {})) as Map;
    await widget.state.saveUiPrefs({'zakatTourBackup': backup});
    if (!mounted) return;
    _loadData(const {});
    _logFill++;
    _changed();
    await ZakatTour.run(context, [
      TourStep(
        intro: true,
        title: i18n.tr('حاسبة الزكاة', 'Zakat calculator'),
        text: i18n.tr('تكتب فيها ما تملك، فتحسب زكاتك على مذهب بلدك.', 'Write what you own and it computes your zakat on your country\'s school.'),
      ),
      TourStep(
        target: ZakatTourKeys.country,
        title: i18n.tr('بلدك ومذهبك', 'Your country and school'),
        text: i18n.tr('تُحسب زكاتك على مذهب بلدك. من هنا تغيّر البلد ويوم زكاتك.', 'Your zakat follows your country\'s school. Change the country and your zakat day here.'),
      ),
      TourStep(
        target: ZakatTourKeys.logCard,
        title: i18n.tr('سجلّ المال', 'The money log'),
        text: i18n.tr('سنفتح سجلّ المال، مكان توثيق رصيدك خلال السنة.', 'We will open the money log, where you record your balance over the year.'),
      ),
      TourStep(
        press: ZakatTourKeys.logCard,
        grow: true,
        before: () async {
          nav.push(tourRoute<void>((_) => MoneyLogPage(state: widget.state, demo: demoMoneyLog(widget.state))));
          await Future<void>.delayed(const Duration(milliseconds: 560));
        },
        intro: true,
        title: i18n.tr('أنت الآن في سجلّ المال', 'You are in the money log'),
        text: i18n.tr('هنا توثّق رصيدك ودخلك، فيعرف التطبيق متى بدأ حولك. الأرقام هنا مثال فقط.', 'Here you record your balance and income, so the app knows when your hawl began. These numbers are an example.'),
      ),
      TourStep(
        target: ZakatTourKeys.logHawl,
        title: i18n.tr('حولك', 'Your hawl'),
        text: i18n.tr('متى بدأ حولك، وكم بقي على يوم زكاتك.', 'When your hawl began, and how long until your zakat day.'),
      ),
      TourStep(
        target: ZakatTourKeys.logChart,
        extra: ZakatTourKeys.logLegend,
        title: i18n.tr('رصيدك عبر الوقت', 'Your balance over time'),
        text: i18n.tr('كل عمود رصيد سجّلته، والخط الأحمر حدّ النصاب. ما دمت فوقه فحولك مستمر.', 'Each bar is a balance you recorded; the red line is the nisab. Above it, your hawl goes on.'),
      ),
      TourStep(
        target: ZakatTourKeys.logButtons,
        title: i18n.tr('التسجيل بضغطة', 'Record in one tap'),
        text: i18n.tr('حدّث رصيدك، أو سجّل دخلًا أو مصروفًا كبيرًا. لا تحتاج إلى التسجيل كل يوم.', 'Update your balance, or record income or a large expense. No need to record every day.'),
      ),
      TourStep(
        target: ZakatTourKeys.logList,
        title: i18n.tr('قيودك', 'Your records'),
        text: i18n.tr('كل ما سجّلته يظهر هنا، واسحب أي قيد لحذفه.', 'Everything you recorded shows here; swipe one to delete it.'),
      ),
      TourStep(
        press: ZakatTourKeys.logBack,
        grow: true,
        before: () async {
          nav.pop();
          await Future<void>.delayed(const Duration(milliseconds: 460));
          if (mounted) setState(() => open.add('cash'));
          await Future<void>.delayed(const Duration(milliseconds: 200));
        },
        via: ZakatTourKeys.logCard,
        target: ZakatTourKeys.bankField,
        hover: ZakatTourKeys.bankInput,
        waitInput: true,
        title: i18n.tr('جرّب بنفسك', 'Try it yourself'),
        text: i18n.tr('عدنا إلى الحاسبة، إلى قسم النقود. هذا حقل رصيدك في البنك.', 'Back in the calculator, in the money section. This is your bank balance.'),
        doLine: i18n.tr('اكتب أي رقم، ثم اضغط ✓', 'Type any number, then press ✓'),
      ),
      TourStep(
        target: ZakatTourKeys.resultBar,
        title: i18n.tr('زكاتك', 'Your zakat'),
        text: i18n.tr('تظهر هنا فورًا مع كل رقم تكتبه، ومعها مجموع أموالك والنصاب.', 'It shows here at once with each number, with your total and the nisab.'),
      ),
      TourStep(
        press: ZakatTourKeys.why,
        calm: true,
        before: () async {
          _openWhy(context, _compute());
          await Future<void>.delayed(const Duration(milliseconds: 380));
        },
        target: ZakatTourKeys.whySheet,
        after: () async => nav.pop(),
        title: i18n.tr('كيف حُسبت؟', 'How was it computed?'),
        text: i18n.tr('هنا ترى خطوات الحساب على مذهبك.', 'Here you see the steps on your school.'),
      ),
      TourStep(
        title: i18n.tr('هذا كل شيء', 'That\'s all'),
        text: i18n.tr('افتح الأقسام التي تخصك فقط، واترك البقية فارغة.', 'Open only the sections that concern you and leave the rest empty.'),
      ),
    ]);
    // Skipped midway: the money log or the explanation sheet may still be open over the calculator.
    if (here != null) nav.popUntil((r) => r == here);
    FocusManager.instance.primaryFocus?.unfocus();
    await widget.state.saveUiPrefs({'zakatTour': !ZakatTour.skipped ? 'done' : (before == 'done' || before == 'never') ? before : 'later'});
    if (!mounted) return;
    _loadData(backup);
    open
      ..clear()
      ..addAll(wasOpen);
    _logFill++;
    _changed();
    await widget.state.saveUiPrefs({'zakatTourBackup': null});
  }

  void _changed() {
    ZakatTour.inputDone();
    setState(() {});
    widget.state.saveUiPrefs({
      'zakat': jsonDecode(jsonEncode({
        ...((widget.state.uiPrefs['zakat'] as Map?) ?? const {}),
        'biz': business,
        'cash': cash,
        'fx': [for (final x in fx) x.toJson()],
        'metals': [for (final x in metals) x.toJson()],
        'recv': [for (final x in receivables) x.toJson()],
        'pay': [for (final x in payables) x.toJson()],
        'stocks': stocksForTrade,
        'rent': rentLeft,
        'withheld': withheld,
        'cont': continuous,
        'stock': stock,
        'bcash': bizCash,
        'brecv': bizRecv,
        'bpay': bizPay,
      })),
    });
  }

  ZakatRules get _rules => rulesFor(
        country: country,
        custom: custom,
        egyptOfficial21: egypt21 && custom == null,
        basis: basisFromPref(basisPref),
      );

  ZakatResult _compute() => computeZakat(
        ZakatInput(
          cash: _cashTotal + rentLeft,
          metals: [
            for (final x in metals) MetalItem(isGold: x.gold, weight: x.weight, purity: x.purity, use: x.use, forMan: x.manGold),
          ],
          receivables: [
            for (final d in receivables)
              Receivable(amount: d.amount, strong: d.flag, receivedNow: d.received, yearsHeld: d.years),
          ],
          payables: [for (final d in payables) Payable(amount: d.amount, dueNow: d.flag)],
          stocksForTrade: stocksForTrade,
          business: business,
          businessContinuous: continuous,
          stock: stock,
          businessCash: bizCash,
          businessReceivables: bizRecv,
          businessPayables: bizPay,
          withheld: withheld,
          droppedBelowNisab: dropped,
        ),
        _rules,
        goldPrice: goldPrice,
        silverPrice: silverPrice,
      );

  /// Large numbers as 60.1k / 1.2m for reading; exact values stay in the fields and the zakat due.
  String _short(double v) {
    final a = v.abs(), sign = v < 0 ? '-' : '';
    String t(double x) => (x * 10).round() % 10 == 0 ? x.round().toString() : x.toStringAsFixed(1);
    if (a >= 1e6) return '$sign${t(a / 1e6)}m';
    if (a >= 1e4) return '$sign${t(a / 1e3)}k';
    return _fmt(v);
  }

  String _shortText(String text) => text.replaceAllMapped(RegExp(r'\d+(\.\d+)?'), (m) {
        final v = double.parse(m[0]!);
        return v >= 1e3 ? compactNumber(v) : m[0]!;
      });

  void _reset(String id) => setState(() {
        switch (id) {
          case 'cash':
            cash.updateAll((_, _) => 0);
            fx.clear();
            dropped = false;
          case 'metals':
            metals.clear();
          case 'recv':
            receivables.clear();
          case 'pay':
            payables.clear();
          case 'invest':
            stocksForTrade = 0;
            rentLeft = 0;
            withheld = 0;
          case 'stock':
            stock = 0;
          case 'bcash':
            bizCash = 0;
          case 'brecv':
            bizRecv = 0;
          case 'bpay':
            bizPay = 0;
        }
        _logFill++;
        _changed();
      });

  Future<void> _resetAll(MihrabI18n i18n) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(i18n.tr('تصفير كل الأقسام؟', 'Clear every section?')),
        content: Text(i18n.tr('تُمسح المبالغ التي أدخلتها في الحاسبة. لا يتأثر سجلّ المال ولا الإعدادات.',
            'The amounts you entered are cleared. The money log and settings stay.')),
        actions: [
          TextButton(onPressed: () => Navigator.pop(d, false), child: Text(i18n.tr('إلغاء', 'Cancel'))),
          TextButton(onPressed: () => Navigator.pop(d, true), child: Text(i18n.tr('تصفير', 'Clear'))),
        ],
      ),
    );
    if (ok != true) return;
    for (final id in ['cash', 'metals', 'recv', 'pay', 'invest', 'stock', 'bcash', 'brecv', 'bpay']) {
      _reset(id);
    }
  }

  String _fmt(double v) {
    final r = (v * 100).roundToDouble() / 100;
    return r == r.roundToDouble() ? r.toStringAsFixed(0) : r.toStringAsFixed(2);
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final r = _compute();
    final m = _rules.madhhab;
    final noPrices = goldPrice <= 0 || silverPrice <= 0;

    return ValueListenableBuilder<bool>(
      valueListenable: ZakatTour.running,
      builder: (context, touring, child) => PopScope(canPop: !touring, child: child!),
      child: Scaffold(
      backgroundColor: p.bgPrimary,
      appBar: AppBar(
        backgroundColor: p.bgPrimary,
        foregroundColor: p.textPrimary,
        elevation: 0,
        title: Text(i18n.tr('حاسبة الزكاة', 'Zakat calculator'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        actions: [
          IconButton(
            tooltip: i18n.tr('جولة في الحاسبة', 'Calculator tour'),
            icon: const Icon(Icons.help_outline_rounded),
            onPressed: _startTour,
          ),
          IconButton(
            tooltip: i18n.tr('تصفير كل الأقسام', 'Clear every section'),
            icon: const Icon(Icons.restart_alt),
            onPressed: () => _resetAll(i18n),
          ),
        ],
      ),
      body: Column(children: [
        Expanded(
          child: ListView(key: ValueKey('list$_logFill'), padding: const EdgeInsets.fromLTRB(14, 4, 14, 14), children: [
            KeyedSubtree(key: ZakatTourKeys.country, child: _settingsBar(p, i18n)),
            KeyedSubtree(key: ZakatTourKeys.logCard, child: _logCard(p, i18n)),
            privacyLine(p, i18n),
            const SizedBox(height: 10),
            _segment(p, i18n),
            const SizedBox(height: 10),
            if (noPrices) _priceHint(p, i18n),
            KeyedSubtree(key: ZakatTourKeys.cashSection, child: _section(p, 'cash', Icons.payments_outlined, i18n.tr('النقود', 'Money'),
                _fmt(_cashTotal), [
              _currencyLink(p, i18n),
              _logRow(p, i18n),
              KeyedSubtree(key: ValueKey('home$_logFill'), child: _num(p, i18n.tr('معك في البيت أو في جيبك', 'Cash at home or with you'), cash['home']!, (v) => cash['home'] = v)),
              KeyedSubtree(
                key: ValueKey('bank$_logFill'),
                child: KeyedSubtree(key: ZakatTourKeys.bankField, child: _num(p, i18n.tr('في حساباتك البنكية اليوم', 'In your bank accounts today'), cash['bank']!, (v) => cash['bank'] = v, fieldKey: ZakatTourKeys.bankInput)),
              ),
              KeyedSubtree(key: ValueKey('wallet$_logFill'), child: _num(p, i18n.tr('في محافظك الإلكترونية', 'In your e-wallets'), cash['wallet']!, (v) => cash['wallet'] = v)),
              for (final x in fx) _fxCard(p, i18n, x),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton.icon(
                  onPressed: () {
                    fx.add(_FxRow()..cur = currency == 'USD' ? 'EUR' : 'USD');
                    _changed();
                  },
                  style: TextButton.styleFrom(foregroundColor: const Color(0xFF4F97E8), visualDensity: VisualDensity.compact, padding: EdgeInsets.zero),
                  icon: const Icon(Icons.add, size: 16),
                  label: Text(i18n.tr('مبلغ بعملة أخرى', 'Amount in another currency'), style: const TextStyle(fontSize: 12.5)),
                ),
              ),
              if (fx.isNotEmpty) _note(p, i18n.tr('تُحوَّل بسعر الصرف المرجعي لليوم، وقد يختلف قليلًا عن سعر البنك أو الصرّاف.', "Converted at today's reference rate, which may differ a little from your bank's.")),
              if (m != Madhhab.hanafi)
                _switch(p, i18n.tr('هل نزل مجموع مالك خلال السنة عن النصاب؟', 'Did your money fall below the nisab this year?'),
                    dropped, (v) => dropped = v),
            ])),
            _section(p, 'metals', Icons.diamond_outlined, i18n.tr('الذهب والفضة', 'Gold and silver'),
                moneyText(metals.fold(0.0, (a, x) => a + MetalItem(isGold: x.gold, weight: x.weight, purity: x.purity, use: x.use, forMan: x.manGold).pureGrams), 'g'),
                [
                  for (final x in metals) _metalCard(p, i18n, x),
                  _addButton(p, i18n.tr('أضف قطعة أو مجموعة', 'Add a piece or a set'), () => metals.add(_MetalRow())),
                ]),
            _section(p, 'recv', Icons.call_received, i18n.tr('أموال لك عند الناس', 'Money people owe you'),
                _fmt(receivables.fold(0.0, (a, d) => a + d.amount)), [
              for (final d in receivables) _receivableCard(p, i18n, d),
              _addButton(p, i18n.tr('أضف دينًا لك', 'Add a debt owed to you'), () => receivables.add(_DebtRow())),
            ]),
            _section(p, 'pay', Icons.call_made, i18n.tr('ديون عليك', 'Your debts'),
                m == Madhhab.shafii || !_rules.deductDebts ? i18n.tr('لا تُخصم', 'Not deducted') : '− ${_fmt(payables.fold(0.0, (a, d) => a + d.amount))}',
                [
                  if (m == Madhhab.shafii || !_rules.deductDebts)
                    _note(p, i18n.tr('الدين الذي عليك لا يُخصم من مالك في المرجع المختار.', 'Your debts are not deducted under the chosen reference.'))
                  else ...[
                    for (final d in payables) _payableCard(p, i18n, d),
                    _addButton(p, i18n.tr('أضف دينًا عليك', 'Add a debt you owe'), () => payables.add(_DebtRow())),
                  ],
                ]),
            _section(p, 'invest', Icons.trending_up, i18n.tr('استثمارات بسيطة', 'Simple investments'),
                _fmt(stocksForTrade + rentLeft), [
              _num(p, i18n.tr('أسهم تبيعها وتشتريها للربح: قيمتها اليوم', 'Shares you trade: value today'), stocksForTrade, (v) => stocksForTrade = v),
              _num(p, i18n.tr('ما بقي معك من إيجار عقارك', 'Rent from your property still with you'), rentLeft, (v) => rentLeft = v),
              _num(p, i18n.tr('زكاة اقتطعتها منك جهة رسمية هذا العام', 'Zakat an official body took from you this year'), withheld, (v) => withheld = v),
            ]),
            if (business) ...[
              _section(p, 'stock', Icons.storefront_outlined, i18n.tr('البضاعة', 'Goods'), _fmt(stock), [
                // Only the Malikis tell the ongoing trader from the one who waits for a price (formulas 6).
                if (m == Madhhab.maliki)
                _choice<bool>(p, i18n.tr('نوع النشاط', 'Kind of trade'), continuous, {
                  true: i18n.tr('أبيع وأشتري باستمرار', 'I buy and sell all year'),
                  false: i18n.tr('أنتظر ارتفاع السعر لأبيع', 'I wait for a better price'),
                }, (v) => continuous = v),
                _num(p, i18n.tr('لو بعت كل بضاعتك اليوم بسعر السوق، كم تساوي؟', 'If you sold all your goods today, what would they fetch?'), stock, (v) => stock = v),
              ]),
              _section(p, 'bcash', Icons.account_balance_wallet_outlined, i18n.tr('نقود المشروع', 'Business money'), _fmt(bizCash), [
                _num(p, i18n.tr('نقد المشروع وحساباته', 'Business cash and accounts'), bizCash, (v) => bizCash = v),
              ]),
              _section(p, 'brecv', Icons.receipt_long_outlined, i18n.tr('ديون المشروع عند الزبائن', 'Customers owe the business'), _fmt(bizRecv), [
                _num(p, i18n.tr('ما ترجو تحصيله منها', 'What you expect to collect'), bizRecv, (v) => bizRecv = v),
              ]),
              _section(p, 'bpay', Icons.request_quote_outlined, i18n.tr('ديون على المشروع', 'Business debts'), '− ${_fmt(bizPay)}', [
                _num(p, i18n.tr('للمورّدين والأقساط والأجور المستحقة', 'Suppliers, installments and wages due'), bizPay, (v) => bizPay = v),
              ]),
            ],
          ]),
        ),
        KeyedSubtree(key: ZakatTourKeys.resultBar, child: _resultBar(p, i18n, r, noPrices)),
      ]),
    ),
    );
  }

  /// [x] in the user's currency, or null when the prices file has no rate for one of the two.
  double? _fxValue(_FxRow x) {
    final rates = prices?.rates;
    final from = rates?[x.cur], to = rates?[currency];
    if (from == null || to == null) return null;
    return x.amount / from * to;
  }

  double get _cashTotal => cash.values.fold(0.0, (a, b) => a + b) + fx.fold(0.0, (a, x) => a + (_fxValue(x) ?? 0));

  Widget _fxCard(MihrabPalette p, MihrabI18n i18n, _FxRow x) {
    final v = _fxValue(x);
    return Padding(
      key: ObjectKey(x),
      padding: const EdgeInsets.only(top: 8),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              height: 38,
              child: MoneyField(
                key: ValueKey('fx${x.cur}$_logFill'),
                value: x.amount,
                currency: x.cur,
                onChanged: (a) {
                  x.amount = a;
                  _changed();
                },
                trailing: InkWell(
                  onTap: () async {
                    final c = await pickCurrency(context, widget.state, x.cur);
                    if (c != null) {
                      x.cur = c;
                      _changed();
                    }
                  },
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Text(x.cur.toLowerCase(), style: TextStyle(color: p.accentPrimary, fontSize: 13, fontWeight: FontWeight.w600)),
                      Icon(Icons.arrow_drop_down, size: 18, color: p.accentPrimary),
                    ]),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 3),
            Text(
              v == null ? i18n.tr('لا يتوفر سعر الصرف بعد، فلا يُحسب', 'No exchange rate yet; not counted') : '≈ ${moneyText(v, currency)}',
              style: TextStyle(color: v == null ? const Color(0xFFBA7517) : p.textSecondary, fontSize: 12),
            ),
          ]),
        ),
        IconButton(
          visualDensity: VisualDensity.compact,
          tooltip: i18n.tr('حذف', 'Remove'),
          icon: Icon(Icons.close, size: 18, color: p.textSecondary),
          onPressed: () {
            fx.remove(x);
            _changed();
          },
        ),
      ]),
    );
  }

  /// Entry to the money log, under the country bar: the calculator stays a calculator for those who only count.
  Widget _logCard(MihrabPalette p, MihrabI18n i18n) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Material(
          color: p.bgSurfaceElevated,
          borderRadius: BorderRadius.circular(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () async {
              await openMoneyLog(context, widget.state);
              if (mounted) setState(_loadSettings);
            },
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: p.borderSubtle)),
              child: Row(children: [
                Icon(Icons.receipt_long_outlined, color: p.accentPrimary, size: 22),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(i18n.tr('سجلّ المال', 'Money log'), style: TextStyle(color: p.textPrimary, fontSize: 14, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 2),
                    Text(
                      i18n.tr('وثّق رصيدك ودخلك خلال السنة، فيتابع التطبيق حولك ويحدد يوم زكاتك.',
                          'Record your balance and income through the year; the app follows your hawl and sets your zakat day.'),
                      style: TextStyle(color: p.textSecondary, fontSize: 12, height: 1.45),
                    ),
                  ]),
                ),
                Icon(Icons.chevron_right, color: p.textSecondary),
              ]),
            ),
          ),
        ),
      );

  /// The money log's total, with a button that puts it in the bank field (the log holds every account).
  Widget _logRow(MihrabPalette p, MihrabI18n i18n) {
    final log = loadMoneyLog(widget.state);
    final has = log.entries.isNotEmpty || log.salary != null;
    final total = has ? hawlStateOf(widget.state, log).total : 0.0;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: BoxDecoration(color: p.bgSurface, borderRadius: BorderRadius.circular(10), border: Border.all(color: p.borderSubtle)),
      child: Row(children: [
        Icon(Icons.receipt_long_outlined, size: 18, color: p.textSecondary),
        const SizedBox(width: 8),
        Expanded(
          child: InkWell(
            onTap: () async {
              await openMoneyLog(context, widget.state);
              if (mounted) setState(_loadSettings);
            },
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(i18n.tr('سجلّ المال', 'Money log'), style: TextStyle(color: p.textPrimary, fontSize: 13)),
              // The total is not shown here: it shows after the phone's lock, inside the log or once used.
              Text(has ? i18n.tr('محمي ببصمتك', 'Protected by your lock') : i18n.tr('تابع رصيدك وحولك خلال السنة', 'Track your balance and hawl through the year'),
                  style: TextStyle(color: p.textSecondary, fontSize: 12)),
            ]),
          ),
        ),
        if (has && cash['bank'] == total && cash['home'] == 0 && cash['wallet'] == 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.check_circle, size: 18, color: p.accentPrimary),
              const SizedBox(width: 4),
              Text(i18n.tr('أُضيف', 'Added'), style: TextStyle(color: p.accentPrimary, fontSize: 12.5)),
            ]),
          )
        else if (has)
          TextButton(
            onPressed: () async {
              if (!await unlockMoneyLog(context, widget.state) || !mounted) return;
              setState(() {
              cash['bank'] = total;
              cash['home'] = 0;
              cash['wallet'] = 0;
              _logFill++;
              _changed();
              });
            },
            child: Text(i18n.tr('استخدمه', 'Use it'), style: TextStyle(color: p.accentPrimary, fontSize: 12.5)),
          )
        else
          Icon(Icons.chevron_right, color: p.textSecondary, size: 20),
      ]),
    );
  }

  /// Small blue underlined link that opens the currency list directly.
  Widget _currencyLink(MihrabPalette p, MihrabI18n i18n) {
    const blue = Color(0xFF4F97E8);
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Row(children: [
        Expanded(
          child: Text('${i18n.tr('العملة', 'Currency')}: ${currencyName(i18n, currency)}', style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
        ),
        InkWell(
          onTap: () => _openSettingsPage(currencyOnly: true),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 4),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text(i18n.tr('تغيير العملة', 'Change currency'),
                  style: const TextStyle(color: blue, fontSize: 12.5, decoration: TextDecoration.underline, decorationColor: blue)),
              // Forward chevron: chevron_right flips to point left in RTL.
              const Icon(Icons.chevron_right, color: blue, size: 16),
            ]),
          ),
        ),
      ]),
    );
  }

  Widget _settingsBar(MihrabPalette p, MihrabI18n i18n) {
    final m = _rules.madhhab;
    final place = country == null ? i18n.tr('اختر بلدك', 'Choose your country') : zakatCountryName(i18n, country!);
    final mode = custom == null ? i18n.tr('تلقائي', 'auto') : i18n.tr('مخصّص', 'custom');
    final day = dayMonth == null ? i18n.tr('حدّد يوم الزكاة', 'Set your zakat day') : '$dayDay ${i18n.hijriMonth(dayMonth!)}';
    return Material(
      color: p.bgSurfaceElevated,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.accentPrimary.withValues(alpha: 0.5))),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: _openSettingsPage,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(children: [
            Icon(Icons.place_outlined, size: 18, color: p.accentPrimary),
            const SizedBox(width: 6),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('$place · ${madhhabName(i18n, m)} ($mode)', style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600)),
                Text('${i18n.tr('يوم الزكاة', 'Zakat day')}: $day', style: TextStyle(color: p.textSecondary, fontSize: 12)),
              ]),
            ),
            Text(i18n.tr('تغيير', 'Change'), style: TextStyle(color: p.accentPrimary, fontSize: 12.5, fontWeight: FontWeight.w600)),
            Icon(Icons.chevron_right, color: p.accentPrimary, size: 20),
          ]),
        ),
      ),
    );
  }

  Widget _segment(MihrabPalette p, MihrabI18n i18n) {
    Widget b(bool v, String t) => Expanded(
          child: GestureDetector(
            onTap: () {
              business = v;
              _changed();
            },
            child: Container(
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(color: business == v ? p.accentPrimary : Colors.transparent, borderRadius: BorderRadius.circular(9)),
              child: Text(t, style: TextStyle(color: business == v ? p.onAccent : p.textSecondary, fontSize: 13.5, fontWeight: FontWeight.w600)),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: p.bgSecondary, borderRadius: BorderRadius.circular(11)),
      child: Row(children: [b(false, i18n.tr('فرد', 'Person')), b(true, i18n.tr('مشروع صغير', 'Small business'))]),
    );
  }

  Widget _priceHint(MihrabPalette p, MihrabI18n i18n) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Material(
          color: const Color(0x22BA7517),
          borderRadius: BorderRadius.circular(12),
          child: InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: _openSettingsPage,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Row(children: [
                const Icon(Icons.info_outline, color: Color(0xFFBA7517), size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(i18n.tr('أدخل سعر غرام الذهب والفضة اليوم ليُحسب النصاب.', 'Enter today\'s gold and silver price per gram to compute the nisab.'),
                      style: TextStyle(color: p.textPrimary, fontSize: 12.5)),
                ),
              ]),
            ),
          ),
        ),
      );

  Widget _section(MihrabPalette p, String id, IconData icon, String title, String sum, List<Widget> body) {
    final on = open.contains(id);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Container(
        decoration: BoxDecoration(color: p.bgSurfaceElevated, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.borderSubtle)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => setState(() => on ? open.remove(id) : open.add(id)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              child: Row(children: [
                Icon(icon, size: 20, color: p.accentPrimary),
                const SizedBox(width: 8),
                Expanded(
                  child: Row(children: [
                    Flexible(child: Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w600))),
                    // Shown in the header so the user sees it before entering anything.
                    if (hasZakatHelp(id)) ...[const SizedBox(width: 8), zakatHelpChip(context, p, id)],
                  ]),
                ),
                const SizedBox(width: 6),
                Text(_shortText(sum), style: TextStyle(color: p.textSecondary, fontSize: 13)),
                Icon(on ? Icons.expand_less : Icons.expand_more, color: p.textSecondary),
              ]),
            ),
          ),
          if (on)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 4),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                ...body,
                Align(
                  alignment: AlignmentDirectional.centerEnd,
                  child: TextButton.icon(
                    onPressed: () => _reset(id),
                    style: TextButton.styleFrom(foregroundColor: p.textSecondary, visualDensity: VisualDensity.compact),
                    icon: const Icon(Icons.restart_alt, size: 16),
                    label: Text(MihrabI18n.of(context).tr('تصفير القسم', 'Clear section'), style: const TextStyle(fontSize: 12)),
                  ),
                ),
              ]),
            ),
        ]),
      ),
    );
  }

  Widget _num(MihrabPalette p, String label, double value, void Function(double) set, {String? unit, Key? fieldKey}) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: p.textSecondary, fontSize: 13))),
          const SizedBox(width: 8),
          SizedBox(
            key: fieldKey,
            width: 120,
            height: 38,
            child: MoneyField(
              key: ValueKey('f$_logFill'),
              value: value,
              currency: unit ?? currency,
              onChanged: (v) {
                set(v);
                _changed();
              },
            ),
          ),
        ]),
      );

  Widget _switch(MihrabPalette p, String label, bool value, void Function(bool) set) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Row(children: [
          Expanded(child: Text(label, style: TextStyle(color: p.textSecondary, fontSize: 13))),
          Switch(
            value: value,
            activeThumbColor: p.accentPrimary,
            onChanged: (v) {
              set(v);
              _changed();
            },
          ),
        ]),
      );

  /// Options as one connected bar on a single line; long labels wrap inside their own cell.
  Widget _choice<T>(MihrabPalette p, String label, T value, Map<T, String> options, void Function(T) set, {Map<T, Widget>? icons}) => Padding(
        padding: const EdgeInsets.only(top: 10),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(label, style: TextStyle(color: p.textSecondary, fontSize: 13)),
          const SizedBox(height: 6),
          Container(
            padding: const EdgeInsets.all(3),
            decoration: BoxDecoration(color: p.bgSecondary, borderRadius: BorderRadius.circular(11), border: Border.all(color: p.borderSubtle)),
            child: IntrinsicHeight(
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                for (final e in options.entries)
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        set(e.key);
                        _changed();
                      },
                      child: AnimatedContainer(
                        duration: const Duration(milliseconds: 150),
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 8),
                        decoration: BoxDecoration(color: e.key == value ? p.accentPrimary : Colors.transparent, borderRadius: BorderRadius.circular(8)),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          if (icons?[e.key] != null) ...[icons![e.key]!, const SizedBox(width: 6)],
                          Flexible(
                            child: Text(e.value,
                                textAlign: TextAlign.center,
                                maxLines: 2,
                                style: TextStyle(fontSize: 12.5, height: 1.25, color: e.key == value ? p.onAccent : p.textPrimary)),
                          ),
                        ]),
                      ),
                    ),
                  ),
              ]),
            ),
          ),
        ]),
      );

  Widget _note(MihrabPalette p, String t) =>
      Padding(padding: const EdgeInsets.only(top: 8), child: Text(t, style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.5)));

  Widget _addButton(MihrabPalette p, String label, VoidCallback add) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: OutlinedButton.icon(
          onPressed: () {
            add();
            _changed();
          },
          icon: Icon(Icons.add, size: 18, color: p.accentPrimary),
          label: Text(label, style: TextStyle(color: p.accentPrimary, fontSize: 13)),
          style: OutlinedButton.styleFrom(side: BorderSide(color: p.borderSubtle), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
        ),
      );

  Widget _itemBox(MihrabPalette p, VoidCallback remove, List<Widget> children, Object owner) => Container(
        key: ObjectKey(owner),
        margin: const EdgeInsets.only(top: 8),
        padding: const EdgeInsets.fromLTRB(10, 0, 10, 10),
        decoration: BoxDecoration(color: p.bgSurface, borderRadius: BorderRadius.circular(12), border: Border.all(color: p.borderSubtle)),
        // The remove button has its own row on top; the fields below keep the full width.
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: MihrabI18n.of(context).tr('حذف', 'Remove'),
              icon: Icon(Icons.close, size: 18, color: p.textSecondary),
              onPressed: () {
                remove();
                _changed();
              },
            ),
          ),
          ...children,
        ]),
      );

  Widget _metalCard(MihrabPalette p, MihrabI18n i18n, _MetalRow x) => _itemBox(p, () => metals.remove(x), [
        _choice<bool>(p, i18n.tr('النوع', 'Metal'), x.gold, {true: i18n.tr('ذهب', 'Gold'), false: i18n.tr('فضة', 'Silver')}, (v) {
          x.gold = v;
          x.purity = v ? 21 : 925;
        }, icons: const {true: IngotIcon(gold: true), false: IngotIcon(gold: false)}),
        _num(p, i18n.tr('الوزن', 'Weight'), x.weight, (v) => x.weight = v, unit: 'g'),
        _choice<double>(
          p,
          i18n.tr('العيار المكتوب على القطعة (أو اسأل الصائغ)', 'Purity stamped on the piece (or ask the jeweller)'),
          x.purity,
          x.gold ? {24.0: '24', 22.0: '22', 21.0: '21', 18.0: '18'} : {999.0: '999', 925.0: '925', 900.0: '900'},
          (v) => x.purity = v,
        ),
        _choice<MetalUse>(p, i18n.tr('ماذا تفعل به؟', 'What do you do with it?'), x.use, {
          MetalUse.worn: i18n.tr('ألبسه أو أعيره', 'I wear or lend it'),
          MetalUse.saved: i18n.tr('أدّخره', 'I keep it as savings'),
          MetalUse.trade: i18n.tr('للتجارة', 'For trade'),
          MetalUse.rented: i18n.tr('أؤجّره', 'I rent it out'),
        }, (v) => x.use = v),
        if (x.gold && x.use == MetalUse.worn)
          _choice<bool>(p, i18n.tr('من يلبسه؟', 'Who wears it?'), x.forMan, {
            false: i18n.tr('امرأة', 'A woman'),
            true: i18n.tr('رجل', 'A man'),
          }, (v) => x.forMan = v),
      ], x);

  Widget _receivableCard(MihrabPalette p, MihrabI18n i18n, _DebtRow d) => _itemBox(p, () => receivables.remove(d), [
        _num(p, i18n.tr('المبلغ', 'Amount'), d.amount, (v) => d.amount = v),
        _choice<bool>(p, i18n.tr('حال المدين', 'The debtor'), d.flag, {
          true: i18n.tr('يعترف بالدين ويستطيع السداد', 'Admits it and can pay'),
          false: i18n.tr('معسر أو يماطل أو ينكر', 'Cannot pay, delays or denies'),
        }, (v) => d.flag = v),
        // Asked only where the answer changes the result under the chosen madhhab or country rules.
        if (_asksReceived(d.flag))
          _switch(p, i18n.tr('هل استرجعته هذه السنة؟', 'Did you get it back this year?'), d.received, (v) => d.received = v),
        if (d.received && _asksReceived(d.flag) && _asksYears(d.flag))
          _num(p, i18n.tr('كم سنة بقي عنده؟', 'How many years did they hold it?'), d.years.toDouble(), (v) => d.years = v.round().clamp(1, 50), unit: i18n.tr('سنة', 'yr')),
      ], d);

  /// Years held matter only where past years are counted one by one: a strong debt for Hanafis and Hanbalis,
  /// a weak one for Shafi'is and Hanbalis unless the country fixes the years (Saudi Arabia: none).
  bool _asksYears(bool strong) {
    final m = _rules.madhhab;
    if (strong) return m == Madhhab.hanafi || m == Madhhab.hanbali;
    return _rules.weakDebtYearsOnReceipt == null && (m == Madhhab.shafii || m == Madhhab.hanbali);
  }

  /// A weak debt with no past years to pay (Hanafi, Saudi Arabia) is just money in hand once received.
  bool _asksReceived(bool strong) {
    if (strong) return true;
    final years = _rules.weakDebtYearsOnReceipt ?? (_rules.madhhab == Madhhab.hanafi ? 0 : 1);
    return years > 0;
  }

  Widget _payableCard(MihrabPalette p, MihrabI18n i18n, _DebtRow d) => _itemBox(p, () => payables.remove(d), [
        _num(p, i18n.tr('المبلغ', 'Amount'), d.amount, (v) => d.amount = v),
        // Only countries that deduct the due debts alone (Kuwait) need the due date.
        if (_rules.deductDueDebtsOnly)
        _choice<bool>(p, i18n.tr('موعد السداد', 'When is it due?'), d.flag, {
          true: i18n.tr('مستحق الآن', 'Due now'),
          false: i18n.tr('مؤجل أو بالأقساط', 'Later or in installments'),
        }, (v) => d.flag = v),
      ], d);

  Widget _resultBar(MihrabPalette p, MihrabI18n i18n, ZakatResult r, bool noPrices) {
    final status = noPrices
        ? i18n.tr('أدخل الأسعار أولًا', 'Enter the prices first')
        : r.reached
            ? i18n.tr('بلغ مالك النصاب', 'Your wealth reached the nisab')
            : '${i18n.tr('لم يبلغ النصاب', 'Below the nisab')} (${(r.ratio * 100).round()}%)';
    return Container(
      decoration: BoxDecoration(color: p.accentPrimary, borderRadius: const BorderRadius.vertical(top: Radius.circular(20))),
      padding: EdgeInsets.fromLTRB(16, 12, 16, 12 + MediaQuery.of(context).padding.bottom),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Text(i18n.tr('المال الخاضع للزكاة', 'Zakatable wealth'), style: TextStyle(color: p.onAccent.withValues(alpha: 0.85), fontSize: 12)),
          const Spacer(),
          InkWell(
            onTap: () => _pickBasis(i18n),
            borderRadius: BorderRadius.circular(6),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Text('${i18n.tr('النصاب', 'Nisab')}: ${_nisabLabel(r)}', style: TextStyle(color: p.onAccent.withValues(alpha: 0.85), fontSize: 12)),
              Icon(Icons.expand_more_rounded, size: 16, color: p.onAccent.withValues(alpha: 0.85)),
            ]),
          ),
        ]),
        if (_shares(r) case final sh? when sh.length > 1 || sh.first.$1 != 'money')
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              '${[for (final x in sh) '${_shareName(i18n, x.$1)} ${(x.$2 * 100).round()}%'].join(' + ')}${sh.length > 1 ? ' = ${(r.ratio * 100).round()}%' : ''}',
              style: TextStyle(color: p.onAccent.withValues(alpha: 0.85), fontSize: 12),
            ),
          ),
        const SizedBox(height: 7),
        ClipRRect(
          borderRadius: BorderRadius.circular(3),
          child: LinearProgressIndicator(
            value: noPrices ? 0 : r.ratio.clamp(0, 1).toDouble(),
            minHeight: 6,
            backgroundColor: p.onAccent.withValues(alpha: 0.25),
            color: p.onAccent,
          ),
        ),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Text(status, style: TextStyle(color: p.onAccent, fontSize: 13.5))),
          Column(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Text(
              '${i18n.tr('مجموع أموالك', 'Your total')}: ${moneyText(r.moneyBase + r.goldGrams * goldPrice + r.silverGrams * silverPrice, currency)}',
              style: TextStyle(color: p.onAccent.withValues(alpha: 0.8), fontSize: 12),
            ),
            Text(
              r.zakat > 0 ? moneyText(r.zakat, currency, exact: r.zakat < 10000) : i18n.tr('لا زكاة', 'No zakat'),
              style: TextStyle(color: p.onAccent, fontSize: 22, fontWeight: FontWeight.w700),
            ),
          ]),
        ]),
        const SizedBox(height: 6),
        Row(children: [
          TextButton.icon(
            key: ZakatTourKeys.why,
            onPressed: () => _openWhy(context, r),
            icon: Icon(Icons.help_outline, size: 18, color: p.onAccent),
            label: Text(i18n.tr('لماذا؟', 'Why?'), style: TextStyle(color: p.onAccent, fontSize: 13)),
          ),
          const Spacer(),
          if (dayMonth != null)
            Text('${i18n.tr('يوم الزكاة', 'Zakat day')}: $dayDay ${i18n.hijriMonth(dayMonth!)}',
                style: TextStyle(color: p.onAccent.withValues(alpha: 0.85), fontSize: 12)),
        ]),
      ]),
    );
  }

  // ---- Sheets -------------------------------------------------------------------------------------------------

  /// The money nisab, open to everyone: gold, silver, or whichever is better for the poor (worked out from today's
  /// prices, never assumed). A note names the country's reference when the user leaves it.
  void _pickBasis(MihrabI18n i18n) {
    final known = countryMadhhab.containsKey(country);
    final own = countryBasis[known ? country : 'SA'];
    String name(NisabBasis b) => switch (b) {
          NisabBasis.gold => i18n.tr('الذهب', 'Gold'),
          NisabBasis.silver => i18n.tr('الفضة', 'Silver'),
          NisabBasis.lowerOfTwo => i18n.tr('الأحظ للفقراء', 'Better for the poor'),
        };
    _openSheet(context, (ctx, set) {
      final p = MihrabPalette.of(ctx);
      final chosen = _basisFromPref(basisPref);
      final shown = chosen ?? own ?? NisabBasis.gold;
      final goldV = goldNisabGrams * goldPrice, silverV = silverNisabGrams * silverPrice;
      final lowerNow = goldPrice > 0 && silverPrice > 0 ? (goldV <= silverV ? name(NisabBasis.gold) : name(NisabBasis.silver)) : null;
      Future<void> put(NisabBasis b) async {
        final v = b == own ? null : b.name;
        await widget.state.saveUiPrefs({'zakat': {...((widget.state.uiPrefs['zakat'] as Map?) ?? const {}), 'basis': v}});
        if (!mounted) return;
        setState(() => basisPref = v);
        set(() {});
      }
      Widget option(NisabBasis b) {
        final on = b == shown;
        return InkWell(
          onTap: () => put(b),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Row(children: [
              Icon(on ? Icons.radio_button_checked : Icons.radio_button_off, size: 20, color: on ? p.accentPrimary : p.textSecondary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  b == NisabBasis.lowerOfTwo && on && lowerNow != null ? '${name(b)} ($lowerNow ${i18n.tr('حاليًا', 'now')})' : name(b),
                  style: TextStyle(color: p.textPrimary, fontSize: 14.5),
                ),
              ),
            ]),
          ),
        );
      }
      final String? note = own == null
          ? (chosen == null ? null : i18n.tr('تنبيه: لم يحدد مرجع بلدك نصاب النقود، ويُعتمد الذهب إن لم تختر.', 'Note: your country\'s reference does not set the money nisab; gold is used unless you choose.'))
          : (shown == own
              ? null
              : '${i18n.tr('تنبيه: مرجع بلدك يعتمد', 'Note: your country\'s reference uses')} ${name(own)}'
                  '${own == NisabBasis.lowerOfTwo ? i18n.tr('، أي الأقل قيمة من نصابي الذهب والفضة', ', the lower in value of the gold and silver nisabs') : ''}.');
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Text(i18n.tr('نصاب النقود', 'Money nisab'), style: TextStyle(color: p.textPrimary, fontSize: 17, fontWeight: FontWeight.w700)),
        const SizedBox(height: 4),
        Text(
            i18n.tr('الذهب والفضة كلاهما معتبران في النصاب، لكن تختلف تقديرات الدول اليوم واعتباراتها لتغيّر الظروف والأحوال. يُرجى التحقق قبل تغييره يدويًا.',
                'Gold and silver are both valid measures of the nisab, but countries today weigh them differently as conditions change. Please check before changing it yourself.'),
            style: TextStyle(color: p.textSecondary, fontSize: 13, height: 1.5)),
        const SizedBox(height: 6),
        option(NisabBasis.gold),
        option(NisabBasis.silver),
        option(NisabBasis.lowerOfTwo),
        if (note != null)
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: const Color(0x22F2C230), borderRadius: BorderRadius.circular(10)),
            child: Text(note, style: TextStyle(color: p.textPrimary, fontSize: 13, height: 1.5)),
          ),
      ]);
    });
  }

  NisabBasis? _basisFromPref(String? v) => basisFromPref(v);

  Future<void> _openSheet(BuildContext context, Widget Function(BuildContext, StateSetter) build) => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        backgroundColor: Colors.transparent,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setSheet) {
            final p = MihrabPalette.of(ctx);
            return Container(
              decoration: BoxDecoration(color: p.bgSurface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
              padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + MediaQuery.of(ctx).viewInsets.bottom + MediaQuery.of(ctx).padding.bottom),
              child: SingleChildScrollView(child: build(ctx, setSheet)),
            );
          },
        ),
      );

  bool get _byWeight => _rules.madhhab == Madhhab.maliki || _rules.madhhab == Madhhab.hanbali;
  double get _goldNisab => goldNisabGrams * _rules.nisabGoldKarat / 24;

  /// Maliki and Hanbali: each kind's share of its own nisab (money by value, gold and silver by weight).
  List<(String, double)>? _shares(ZakatResult r) {
    if (!_byWeight || (r.goldGrams <= 0 && r.silverGrams <= 0)) return null;
    return [
      if (r.moneyBase > 0) ('money', r.nisabValue > 0 ? r.moneyBase / r.nisabValue : 0),
      if (r.goldGrams > 0) ('gold', r.goldGrams / _goldNisab),
      if (r.silverGrams > 0) ('silver', r.silverGrams / silverNisabGrams),
    ];
  }

  String _shareName(MihrabI18n i18n, String k) => switch (k) {
        'gold' => i18n.tr('ذهب', 'gold'),
        'silver' => i18n.tr('فضة', 'silver'),
        _ => i18n.tr('نقود', 'money'),
      };

  /// By weight when only one metal is held under a by-weight school; otherwise the money nisab.
  String _nisabLabel(ZakatResult r) {
    if (_byWeight && r.moneyBase <= 0) {
      if (r.goldGrams > 0 && r.silverGrams <= 0) return moneyText(_goldNisab, 'g');
      if (r.silverGrams > 0 && r.goldGrams <= 0) return moneyText(silverNisabGrams, 'g');
    }
    return moneyText(r.nisabValue, currency);
  }

  void _openWhy(BuildContext context, ZakatResult r) {
    final i18n = MihrabI18n.of(context);
    final m = _rules.madhhab;
    final lines = <String>[
      custom == null && country != null
          ? i18n.tf('طُبّق {madhhab} لأنه مذهب {country}، مع قواعد بلدك حيث خالفته.', 'The {madhhab} school applies as the school of {country}, with your country\'s rules where they differ.', {'madhhab': madhhabName(i18n, m), 'country': zakatCountryName(i18n, country!)})
          : i18n.tf('طُبّق المذهب {n} كاملًا كما اخترت.', 'The {n} school applies as you chose.', {'n': madhhabName(i18n, m)}),
      _rules.basis == NisabBasis.gold
          ? i18n.tr('نصاب النقود يُقاس بالذهب: 85 غرامًا من الذهب الخالص.', 'The money nisab is 85 g of pure gold.')
          : _rules.basis == NisabBasis.silver
          ? i18n.tr('نصاب النقود يُقاس بالفضة: 595 غرامًا من الفضة الخالصة.', 'The money nisab is 595 g of pure silver.')
          : i18n.tr('نصاب النقود أدنى النصابين: 85 غ ذهبًا أو 595 غ فضة، أيهما أقل قيمة.', 'The money nisab is the lower of 85 g gold or 595 g silver.'),
      i18n.tr('الذهب والفضة يُحسب ما فيهما من المعدن الخالص فقط، لا النحاس المخلوط بهما.', 'Gold and silver count by their pure content only.'),
      switch (m) {
        Madhhab.hanafi => i18n.tr('يُجمع المال كله بالقيمة لبلوغ النصاب، والحلي الملبوس فيه الزكاة.', 'All wealth is joined by value; worn jewelry is zakatable.'),
        Madhhab.maliki => i18n.tr('الذهب والفضة يُقاسان بالوزن لا بالقيمة: الذهب 85 غ والفضة 595 غ. والنقود تُقاس بقيمتها. وإن اجتمعت تُجمع نسبة كل منها من نصابه، فلا يُحوَّل الذهب إلى قيمة. والحلي الملبوس لا زكاة فيه.', 'Gold, silver and money join by their share of each nisab; worn jewelry is exempt.'),
        Madhhab.shafii => i18n.tr('الذهب والفضة لا يُجمعان، والدين الذي عليك لا يُخصم. والحلي الملبوس لا زكاة فيه.', 'Gold and silver are not joined and your debts are not deducted; worn jewelry is exempt.'),
        Madhhab.hanbali => i18n.tr('الذهب والفضة يُقاسان بالوزن لا بالقيمة، والنقود بقيمتها، وإن اجتمعت تُجمع نسبة كل منها من نصابه. والحلي الملبوس لا زكاة فيه، والمؤجَّر فيه الزكاة.', 'Gold, silver and money join by their share of each nisab; worn jewelry is exempt, rented jewelry is not.'),
      },
      for (final n in r.notes)
        switch (n) {
          'strong_debt_on_receipt' => i18n.tr('الدين الذي لك على قادر لا يدخل الآن، وتزكّيه عند قبضه.', 'A debt owed by an able debtor is zakated when you receive it.'),
          'past_years_today_nisab' => i18n.tr('زكاة السنوات الماضية تقديرية: حُسبت بنصاب اليوم، لا بنصاب كل سنة، فقد تزيد سنةً أو تنقص.', 'Past years are an estimate: they use today\'s nisab, not each year\'s, so a year may be added or missed.'),
          'muhtakir_on_sale' => i18n.tr('من ينتظر ارتفاع السعر يزكّي ثمن البضاعة عند بيعها لسنة واحدة.', 'Goods held for a rise are zakated on sale, for one year.'),
          'hawl_restarted' => i18n.tr('نزل مالك عن النصاب خلال السنة، فبدأ حول جديد من يوم عودته إليه، ولا زكاة هذا العام.', 'Your money fell below the nisab, so a new year starts; no zakat this year.'),
          'basis_pending' => i18n.tr('لم نجد لبلدك مرجعًا يحدد نصاب النقود، فقيس بالذهب مؤقتًا.', 'No reference for your country sets the money nisab; gold is used for now.'),
          'egypt_21k_warning' => i18n.tr('فعّلت عيار 21 قول دار الإفتاء، وهو دون النصاب عند المذاهب الأربعة.', 'You enabled 21 karat, below the nisab of the four madhhabs.'),
          'shafii_jewelry_value' => i18n.tr('في المذهب الشافعي تُخرج زكاة الحلي من قيمته مع الصياغة؛ الحساب هنا بالوزن تقريبًا.', 'Shafiis pay jewelry zakat on its crafted value; this estimate uses weight.'),
          _ => '',
        },
    ].where((l) => l.isNotEmpty).toList();
    _openSheet(context, (ctx, _) {
      final p = MihrabPalette.of(ctx);
      return Column(key: ZakatTourKeys.whySheet, crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(4)))),
        const SizedBox(height: 12),
        Text(i18n.tr('كيف حُسبت زكاتك', 'How your zakat was computed'), style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
        for (final l in lines)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Padding(padding: const EdgeInsets.only(top: 3), child: Icon(Icons.check_circle_outline, size: 16, color: p.accentPrimary)),
              const SizedBox(width: 8),
              Expanded(child: Text(l, style: TextStyle(color: p.textPrimary, fontSize: 13.5, height: 1.6))),
            ]),
          ),
      ]);
    });
  }
}

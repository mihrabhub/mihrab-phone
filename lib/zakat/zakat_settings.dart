// The zakat calculator's settings page (approved preview): grouped rows like the app's settings. Country and
// currency open searchable lists; the reference is automatic by country or one whole madhhab; prices come from
// the crawler unless the user types their own; the zakat day is a Hijri date with its reminder.
// Everything lives in ui-prefs `zakat` next to the calculator's entries.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hijri.dart';
import '../i18n.dart';
import '../theme.dart';
import 'zakat_countries.dart';
import 'zakat_engine.dart';
import 'zakat_prices.dart';
import 'zakat_reminder.dart';

String madhhabName(MihrabI18n i18n, Madhhab m) => switch (m) {
      Madhhab.hanafi => i18n.tr('الحنفي', 'Hanafi'),
      Madhhab.maliki => i18n.tr('المالكي', 'Maliki'),
      Madhhab.shafii => i18n.tr('الشافعي', 'Shafii'),
      Madhhab.hanbali => i18n.tr('الحنبلي', 'Hanbali'),
    };

String zakatCountryName(MihrabI18n i18n, String c) => switch (c) {
      'SA' => i18n.tr('السعودية', 'Saudi Arabia'),
      'KW' => i18n.tr('الكويت', 'Kuwait'),
      'AE' => i18n.tr('الإمارات', 'UAE'),
      'QA' => i18n.tr('قطر', 'Qatar'),
      'BH' => i18n.tr('البحرين', 'Bahrain'),
      'EG' => i18n.tr('مصر', 'Egypt'),
      'SD' => i18n.tr('السودان', 'Sudan'),
      'MA' => i18n.tr('المغرب', 'Morocco'),
      'DZ' => i18n.tr('الجزائر', 'Algeria'),
      'TN' => i18n.tr('تونس', 'Tunisia'),
      'LY' => i18n.tr('ليبيا', 'Libya'),
      'MR' => i18n.tr('موريتانيا', 'Mauritania'),
      'JO' => i18n.tr('الأردن', 'Jordan'),
      'PS' => i18n.tr('فلسطين', 'Palestine'),
      'LB' => i18n.tr('لبنان', 'Lebanon'),
      'SY' => i18n.tr('سوريا', 'Syria'),
      'YE' => i18n.tr('اليمن', 'Yemen'),
      'SO' => i18n.tr('الصومال', 'Somalia'),
      'TR' => i18n.tr('تركيا', 'Turkey'),
      'PK' => i18n.tr('باكستان', 'Pakistan'),
      'AF' => i18n.tr('أفغانستان', 'Afghanistan'),
      'IN' => i18n.tr('الهند', 'India'),
      'BD' => i18n.tr('بنغلاديش', 'Bangladesh'),
      'MY' => i18n.tr('ماليزيا', 'Malaysia'),
      'ID' => i18n.tr('إندونيسيا', 'Indonesia'),
      'BN' => i18n.tr('بروناي', 'Brunei'),
      _ => otherCountries[c] == null ? c : i18n.tr(otherCountries[c]!.$1, otherCountries[c]!.$2),
    };

/// The reference shown for a country in automatic mode.
String countryReferenceLabel(MihrabI18n i18n, String c) {
  if (!countryMadhhab.containsKey(c)) {
    return '${madhhabName(i18n, Madhhab.hanbali)} + ${i18n.tr('قواعد السعودية + مجمع الفقه', 'Saudi rules + Fiqh Academy')}';
  }
  final m = madhhabName(i18n, countryMadhhab[c]!);
  return switch (c) {
    'EG' => '$m + ${i18n.tr('دار الإفتاء', 'Dar al-Ifta')}',
    'SA' || 'KW' => '$m + ${i18n.tr('قواعد البلد', 'country rules')}',
    _ => m,
  };
}

Map<String, dynamic> _prefs(AppState s) => zakatPrefs(s);

Future<void> saveZakatPrefs(AppState s, Map<String, Object?> patch, {bool reschedule = false}) async {
  await s.saveUiPrefs({'zakat': {..._prefs(s), ...patch}});
  if (reschedule) await s.scheduleNotifications();
}

/// The currency in use: the user's choice, else the country's.
String zakatCurrency(AppState s) {
  final z = _prefs(s);
  final country = z['country'] as String? ?? s.countryCode;
  return z['cur'] as String? ?? countryCurrency[country] ?? otherCountries[country]?.$3 ?? 'USD';
}

Future<void> openZakatSettings(BuildContext context, AppState s) =>
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ZakatSettingsPage(state: s)));

Future<void> openCurrencyPicker(BuildContext context, AppState s) async {
  final picked = await pickCurrency(context, s, zakatCurrency(s));
  if (picked != null) await saveZakatPrefs(s, {'cur': picked});
}

/// The searchable currency list; returns the chosen code.
Future<String?> pickCurrency(BuildContext context, AppState s, String current) async {
  final prices = savedMetalPrices(s);
  final codes = {...countryCurrency.values, ...?prices?.currencies}.toList();
  return Navigator.of(context).push<String>(MaterialPageRoute(
    builder: (ctx) {
      final i18n = MihrabI18n.of(ctx);
      return _PickerPage(
        title: i18n.tr('اختر العملة', 'Choose a currency'),
        current: current,
        items: [
          for (final c in codes) (key: c, title: currencyName(i18n, c), subtitle: c),
        ]..sort((a, b) => a.title.compareTo(b.title)),
      );
    },
  ));
}

class ZakatSettingsPage extends StatefulWidget {
  const ZakatSettingsPage({super.key, required this.state});
  final AppState state;
  @override
  State<ZakatSettingsPage> createState() => _ZakatSettingsPageState();
}

class _ZakatSettingsPageState extends State<ZakatSettingsPage> {
  AppState get s => widget.state;
  Map<String, dynamic> get z => _prefs(s);

  Future<void> _put(Map<String, Object?> patch, {bool reschedule = false}) async {
    await saveZakatPrefs(s, patch, reschedule: reschedule);
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    syncMetalPrices(s).then((_) {
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final country = z['country'] as String? ?? s.countryCode;
    final customName = z['custom'] as String?;
    final custom = customName == null ? null : Madhhab.values.where((m) => m.name == customName).firstOrNull;
    final cur = zakatCurrency(s);
    final manual = z['manual'] == true;
    final prices = savedMetalPrices(s);
    final gram = prices?.perGram(cur);
    final dm = (z['dm'] as num?)?.toInt(), dd = (z['dd'] as num?)?.toInt() ?? 1;
    final remOn = zakatReminderOn(z);
    final before = zakatReminderBefore(z);
    String fmt(double v) => v >= 100 ? v.toStringAsFixed(1) : v.toStringAsFixed(2);
    final updated = prices?.updated?.toLocal();

    return Scaffold(
      backgroundColor: p.bgPrimary,
      appBar: AppBar(
        backgroundColor: p.bgPrimary,
        foregroundColor: p.textPrimary,
        elevation: 0,
        title: Text(i18n.tr('إعدادات الحاسبة', 'Calculator settings'), style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
        _label(p, i18n.tr('البلد والمرجع', 'Country and reference')),
        _group(p, [
          _row(p, Icons.place_outlined, const Color(0xFF35AEBF), i18n.tr('البلد', 'Country'),
              country == null ? i18n.tr('اختر', 'Choose') : zakatCountryName(i18n, country), onTap: () async {
            final picked = await Navigator.of(context).push<String>(MaterialPageRoute(
              builder: (ctx) => _PickerPage(
                title: i18n.tr('اختر بلدك', 'Choose your country'),
                current: country,
                itemsLabel: i18n.tr('دول لها مرجع زكاة موثّق', 'Countries with a documented zakat reference'),
                items: [
                  for (final c in countryMadhhab.keys) (key: c, title: zakatCountryName(i18n, c), subtitle: countryReferenceLabel(i18n, c)),
                ]..sort((a, b) => a.title.compareTo(b.title)),
                othersLabel: i18n.tr('باقي الدول · قواعد السعودية ومجمع الفقه الإسلامي', 'Other countries · Saudi rules and the Fiqh Academy'),
                others: [
                  for (final c in otherCountries.keys) (key: c, title: zakatCountryName(i18n, c), subtitle: ''),
                ]..sort((a, b) => a.title.compareTo(b.title)),
              ),
            ));
            if (picked != null) await _put({'country': picked, 'cur': null});
          }),
          _row(p, Icons.menu_book_outlined, const Color(0xFF7F7CE8), i18n.tr('المرجع', 'Reference'),
              custom == null
                  ? (country == null ? '' : countryReferenceLabel(i18n, country))
                  : '${i18n.tr('المذهب', 'School:')} ${madhhabName(i18n, custom)}'),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              _segment(p, [
                (i18n.tr('تلقائي حسب البلد', 'Automatic by country'), custom == null, () => _put({'custom': null})),
                (i18n.tr('أختار مذهبًا', 'I choose a school'), custom != null,
                    () => _put({'custom': (custom ?? countryMadhhab[country] ?? Madhhab.hanbali).name})),
              ]),
              if (custom != null) ...[
                const SizedBox(height: 8),
                _segment(p, [
                  for (final m in Madhhab.values) (madhhabName(i18n, m), custom == m, () => _put({'custom': m.name})),
                ]),
                const SizedBox(height: 6),
                Text(i18n.tr('يُطبَّق المذهب كاملًا، دون قواعد البلد.', 'The whole school applies, without country rules.'),
                    style: TextStyle(color: p.textSecondary, fontSize: 12)),
              ],
            ]),
          ),
          if (country == 'EG' && custom == null)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: Text(i18n.tr('اعتماد عيار 21 في النصاب (قول دار الإفتاء)', 'Use 21 karat for the nisab (Dar al-Ifta)'),
                        style: TextStyle(color: p.textPrimary, fontSize: 13.5)),
                  ),
                  Switch(value: z['eg21'] == true, activeThumbColor: p.accentPrimary, onChanged: (v) => _put({'eg21': v})),
                ]),
                Text(
                  i18n.tr(
                    'تنبيه: الهيئة الرسمية تعتمد عيار 21، وفيه نحو 74 غرامًا من الذهب الخالص فقط، أي دون النصاب عند المذاهب الأربعة. فهو محل شبهة واضحة، ولا يُفعَّل إلا باختيارك.',
                    'Warning: the official body uses 21 karat, about 74 g of pure gold, below the nisab of the four schools. It is clearly doubtful and stays off unless you choose it.',
                  ),
                  style: const TextStyle(color: Color(0xFFBA7517), fontSize: 12, height: 1.5),
                ),
              ]),
            ),
        ]),
        _label(p, i18n.tr('العملة والأسعار', 'Currency and prices')),
        _group(p, [
          _row(p, Icons.toll_outlined, const Color(0xFFE0A23A), i18n.tr('العملة', 'Currency'), currencyName(i18n, cur), onTap: () async {
            await openCurrencyPicker(context, s);
            if (mounted) setState(() {});
          }),
          if (!manual) ...[
            _row(p, Icons.diamond_outlined, const Color(0xFFE0A23A), i18n.tr('غرام الذهب الخالص', 'Gram of pure gold'),
                gram == null ? '—' : fmt(gram.gold)),
            _row(p, Icons.diamond_outlined, p.textSecondary, i18n.tr('غرام الفضة الخالصة', 'Gram of pure silver'),
                gram == null ? '—' : fmt(gram.silver)),
          ] else ...[
            _numRow(p, i18n.tr('غرام الذهب الخالص (عيار 24)', 'Gram of pure gold (24k)'), (z['pg'] as num?)?.toDouble() ?? 0, (v) => _put({'pg': v})),
            _numRow(p, i18n.tr('غرام الفضة الخالصة', 'Gram of pure silver'), (z['ps'] as num?)?.toDouble() ?? 0, (v) => _put({'ps': v})),
          ],
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: Row(children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(color: p.accentPrimary.withValues(alpha: 0.15), borderRadius: BorderRadius.circular(6)),
                child: Text(manual ? i18n.tr('يدوي', 'Manual') : i18n.tr('تلقائي', 'Automatic'),
                    style: TextStyle(color: p.accentPrimary, fontSize: 11.5)),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  manual
                      ? i18n.tr('من صائغك أو مصدر تثق به', 'From your jeweller or a source you trust')
                      : gram == null
                          ? i18n.tr('لا أسعار بعد: اتصل بالإنترنت أو أدخلها يدويًا', 'No prices yet: go online or enter them')
                          : '${i18n.tr('حُدّث', 'Updated')} ${updated == null ? '' : '${updated.day}/${updated.month} ${updated.hour.toString().padLeft(2, '0')}:${updated.minute.toString().padLeft(2, '0')}'}',
                  style: TextStyle(color: p.textSecondary, fontSize: 12),
                ),
              ),
              TextButton(
                onPressed: () => _put({'manual': !manual}),
                child: Text(manual ? i18n.tr('تلقائي', 'Automatic') : i18n.tr('إدخال يدوي', 'Enter manually'),
                    style: TextStyle(color: p.accentPrimary, fontSize: 12.5)),
              ),
            ]),
          ),
        ]),
        _label(p, i18n.tr('يوم الزكاة', 'Zakat day')),
        _group(p, [
          _row(p, Icons.event_outlined, const Color(0xFF4F97E8), i18n.tr('يوم الزكاة', 'Zakat day'),
              dm == null ? i18n.tr('حدّده', 'Set it') : '$dd ${hijriMonthNames[dm - 1]}', onTap: () => _pickDay(context, dm, dd)),
          if (dm != null) ...[
            _row(p, Icons.notifications_none_rounded, const Color(0xFFE8675A), i18n.tr('التذكير', 'Reminder'), '',
                trailing: Switch(value: remOn, activeThumbColor: p.accentPrimary, onChanged: (v) => _put({'rem': v}, reschedule: true))),
            if (remOn)
              Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                child: _segment(p, [
                  for (final n in [0, 1, 3, 7])
                    (n == 0 ? i18n.tr('في اليوم نفسه', 'On the day') : (n == 1 ? i18n.tr('قبل يوم', '1 day before') : i18n.tf('قبل {n} أيام', '{n} days before', {'n': n})),
                        before == n, () => _put({'remBefore': n}, reschedule: true)),
                ]),
              ),
          ],
        ]),
      ]),
    );
  }

  Future<void> _pickDay(BuildContext context, int? dm, int dd) async {
    var month = dm ?? 9, day = dd;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => StatefulBuilder(builder: (ctx, setSheet) {
        final p = MihrabPalette.of(ctx);
        final i18n = MihrabI18n.of(ctx);
        Widget cell(String t, bool on, VoidCallback tap, {double w = 0}) => GestureDetector(
              onTap: () => setSheet(tap),
              child: Container(
                width: w == 0 ? null : w,
                alignment: Alignment.center,
                padding: const EdgeInsets.symmetric(vertical: 9),
                decoration: BoxDecoration(
                  color: on ? p.accentPrimary : p.bgSurfaceElevated,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(t, style: TextStyle(color: on ? p.onAccent : p.textPrimary, fontSize: 13)),
              ),
            );
        return Container(
          decoration: BoxDecoration(color: p.bgSurface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
          padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + MediaQuery.of(ctx).padding.bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(4)))),
            const SizedBox(height: 12),
            Text(i18n.tr('يوم الزكاة (هجري)', 'Zakat day (Hijri)'), style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
            const SizedBox(height: 4),
            Text(i18n.tr('اليوم الذي تحسب فيه زكاتك كل عام.', 'The day you work out your zakat each year.'),
                style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 3,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 6,
              crossAxisSpacing: 6,
              childAspectRatio: 2.6,
              children: [for (var m = 1; m <= 12; m++) cell(hijriMonthNames[m - 1], month == m, () => month = m)],
            ),
            const SizedBox(height: 12),
            GridView.count(
              crossAxisCount: 7,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              mainAxisSpacing: 5,
              crossAxisSpacing: 5,
              childAspectRatio: 1.1,
              children: [for (var d = 1; d <= 30; d++) cell('$d', day == d, () => day = d)],
            ),
            const SizedBox(height: 14),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent, minimumSize: const Size.fromHeight(44)),
              onPressed: () {
                Navigator.of(ctx).pop();
                _put({'dm': month, 'dd': day, 'dayManual': true}, reschedule: true);
              },
              child: Text(i18n.tr('حفظ', 'Save')),
            ),
          ]),
        );
      }),
    );
  }

  Widget _label(MihrabPalette p, String t) =>
      Padding(padding: const EdgeInsets.fromLTRB(6, 16, 6, 6), child: Text(t, style: TextStyle(color: p.textSecondary, fontSize: 12.5)));

  Widget _group(MihrabPalette p, List<Widget> rows) => Container(
        decoration: BoxDecoration(color: p.bgSurfaceElevated, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.borderSubtle)),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
      );

  Widget _row(MihrabPalette p, IconData icon, Color badge, String title, String value, {VoidCallback? onTap, Widget? trailing}) => InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(children: [
            Container(
              width: 30,
              height: 30,
              decoration: BoxDecoration(color: badge.withValues(alpha: 0.18), borderRadius: BorderRadius.circular(9)),
              child: Icon(icon, size: 18, color: badge),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14))),
            if (value.isNotEmpty) Flexible(child: Text(value, textAlign: TextAlign.end, style: TextStyle(color: p.textSecondary, fontSize: 13))),
            if (trailing != null) trailing,
            // Forward chevron: chevron_right flips to point left in RTL.
            if (onTap != null) Icon(Icons.chevron_right, color: p.textSecondary, size: 20),
          ]),
        ),
      );

  Widget _numRow(MihrabPalette p, String title, double value, void Function(double) set) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        child: Row(children: [
          Expanded(child: Text(title, style: TextStyle(color: p.textPrimary, fontSize: 13.5))),
          SizedBox(
            width: 110,
            height: 38,
            child: TextFormField(
              initialValue: value == 0 ? '' : '$value',
              textDirection: TextDirection.ltr,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
              textAlign: TextAlign.center,
              style: TextStyle(color: p.textPrimary, fontSize: 14),
              decoration: InputDecoration(
                hintText: '0',
                isDense: true,
                filled: true,
                fillColor: p.bgSurface,
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: p.borderSubtle)),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9), borderSide: BorderSide(color: p.borderSubtle)),
              ),
              onChanged: (t) => set(double.tryParse(t) ?? 0),
            ),
          ),
        ]),
      );

  Widget _segment(MihrabPalette p, List<(String, bool, VoidCallback)> items) => Container(
        padding: const EdgeInsets.all(3),
        decoration: BoxDecoration(color: p.bgSecondary, borderRadius: BorderRadius.circular(10)),
        child: Row(children: [
          for (final (t, on, tap) in items)
            Expanded(
              child: GestureDetector(
                onTap: tap,
                child: Container(
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(vertical: 7),
                  decoration: BoxDecoration(color: on ? p.accentPrimary : Colors.transparent, borderRadius: BorderRadius.circular(8)),
                  child: Text(t, textAlign: TextAlign.center, style: TextStyle(color: on ? p.onAccent : p.textSecondary, fontSize: 12.5)),
                ),
              ),
            ),
        ]),
      );
}

/// A searchable single-choice list (country, currency), the current choice first.
class _PickerPage extends StatefulWidget {
  const _PickerPage({required this.title, required this.current, required this.items, this.itemsLabel, this.others = const [], this.othersLabel});
  final String title;
  final String? current;
  final List<({String key, String title, String subtitle})> items;
  final String? itemsLabel;

  /// A second group under its own heading (countries without a documented reference).
  final List<({String key, String title, String subtitle})> others;
  final String? othersLabel;
  @override
  State<_PickerPage> createState() => _PickerPageState();
}

class _PickerPageState extends State<_PickerPage> {
  String q = '';
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final ql = q.trim().toLowerCase();
    final shown = widget.items
        .where((e) => ql.isEmpty || e.title.toLowerCase().contains(ql) || e.subtitle.toLowerCase().contains(ql) || e.key.toLowerCase().contains(ql))
        .toList();
    bool match(({String key, String title, String subtitle}) e) =>
        ql.isEmpty || e.title.toLowerCase().contains(ql) || e.subtitle.toLowerCase().contains(ql) || e.key.toLowerCase().contains(ql);
    final rest = widget.others.where(match).toList();
    final cur = [...widget.items, ...widget.others].where((e) => e.key == widget.current).firstOrNull;
    Widget tile(({String key, String title, String subtitle}) e) => InkWell(
          onTap: () => Navigator.of(context).pop(e.key),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
            child: Row(children: [
              Expanded(child: Text(e.title, style: TextStyle(color: p.textPrimary, fontSize: 14))),
              Text(e.subtitle, style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
              if (e.key == widget.current) ...[const SizedBox(width: 8), Icon(Icons.check, size: 18, color: p.accentPrimary)],
            ]),
          ),
        );
    Widget group(List<Widget> rows) => Container(
          decoration: BoxDecoration(color: p.bgSurfaceElevated, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.borderSubtle)),
          clipBehavior: Clip.antiAlias,
          child: Column(children: [
            for (var i = 0; i < rows.length; i++) ...[if (i > 0) Divider(height: 1, color: p.borderSubtle), rows[i]],
          ]),
        );
    return Scaffold(
      backgroundColor: p.bgPrimary,
      appBar: AppBar(
        backgroundColor: p.bgPrimary,
        foregroundColor: p.textPrimary,
        elevation: 0,
        title: Text(widget.title, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(14, 0, 14, 24), children: [
        TextField(
          onChanged: (v) => setState(() => q = v),
          style: TextStyle(color: p.textPrimary),
          decoration: InputDecoration(
            hintText: i18n.tr('ابحث', 'Search'),
            prefixIcon: Icon(Icons.search, color: p.textSecondary),
            filled: true,
            fillColor: p.bgSurfaceElevated,
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide.none),
          ),
        ),
        if (cur != null && ql.isEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 6), child: Text(i18n.tr('الحالي', 'Current'), style: TextStyle(color: p.textSecondary, fontSize: 12.5))),
          group([tile(cur)]),
        ],
        if (shown.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 6), child: Text(widget.itemsLabel ?? i18n.tr('الكل', 'All'), style: TextStyle(color: p.textSecondary, fontSize: 12.5))),
          group([for (final e in shown) tile(e)]),
        ],
        if (rest.isNotEmpty) ...[
          Padding(padding: const EdgeInsets.fromLTRB(6, 14, 6, 6), child: Text(widget.othersLabel ?? '', style: TextStyle(color: p.textSecondary, fontSize: 12.5))),
          group([for (final e in rest) tile(e)]),
        ],
      ]),
    );
  }
}

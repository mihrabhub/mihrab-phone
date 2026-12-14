// The Hijri date sheet, opened from the date capsule on the prayer card: today's date, whose announcements the
// calendar follows (the device's country by default, or one country with its own method), and a manual shift of
// up to two days from Umm al-Qura, which turns the automatic corrections off.
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hijri.dart';
import '../core/hijri_sync.dart';
import '../i18n.dart';
import '../theme.dart';

String hijriDateLabel(HijriDate? h, [MihrabI18n? i18n]) =>
    h == null ? '' : '${h.day} ${i18n != null ? i18n.hijriMonth(h.month) : hijriMonthNames[h.month - 1]} ${h.year}';

String _referenceName(MihrabI18n i18n, String code) => switch (code) {
      'SA' => i18n.tr('السعودية', 'Saudi Arabia'),
      'TR' => i18n.tr('تركيا', 'Turkey'),
      'MA' => i18n.tr('المغرب', 'Morocco'),
      'EG' => i18n.tr('مصر', 'Egypt'),
      'JO' => i18n.tr('الأردن', 'Jordan'),
      'UQ' => i18n.tr('أم القرى', 'Umm al-Qura'),
      _ => code,
    };

String _referenceMethod(MihrabI18n i18n, String code) => switch (code) {
      'SA' => i18n.tr('أم القرى والرؤية', 'Umm al-Qura and sighting'),
      'TR' => i18n.tr('التقويم الموحّد', 'Unified calendar'),
      'MA' => i18n.tr('الرؤية المحلية', 'Local sighting'),
      'EG' => i18n.tr('دار الإفتاء', 'Dar al-Ifta'),
      _ => i18n.tr('دائرة الإفتاء', 'Iftaa Department'),
    };

Future<void> showHijriSettingsSheet(BuildContext context, AppState s) => showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _HijriSheet(state: s),
    );

class _HijriSheet extends StatefulWidget {
  const _HijriSheet({required this.state});
  final AppState state;
  @override
  State<_HijriSheet> createState() => _HijriSheetState();
}

class _HijriSheetState extends State<_HijriSheet> {
  AppState get s => widget.state;
  bool _countries = false;
  late bool _manualOpen = _offset != 0;

  String? get _reference => s.config['hijriReference'] as String?;
  int get _offset => (s.config['hijriOffset'] as num?)?.toInt() ?? 0;

  Future<void> _setReference(String? code) async {
    await s.save({'hijriReference': code, 'hijriOffset': 0});
    setState(() => _countries = false);
    await syncHijriMonths(s, force: true);
    if (mounted) setState(() {});
  }

  Future<void> _setOffset(int o) async {
    await s.save({'hijriOffset': o.clamp(-2, 2)});
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final cal = hijriCalendarOf(s);
    final now = DateTime.now();
    final h = cal.of(now);
    final manual = _offset != 0;
    const green = Color(0xFF1D9E75);
    const amber = Color(0xFFBA7517);
    final weekdays = i18n.tr('الاثنين الثلاثاء الأربعاء الخميس الجمعة السبت الأحد', 'Monday Tuesday Wednesday Thursday Friday Saturday Sunday').split(' ');
    final months = i18n
        .tr('يناير فبراير مارس أبريل مايو يونيو يوليو أغسطس سبتمبر أكتوبر نوفمبر ديسمبر', 'January February March April May June July August September October November December')
        .split(' ');

    Widget card({required Widget child, required bool on, Color color = green, VoidCallback? onTap}) => Material(
          color: p.bgSurfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: BorderSide(color: on ? color : p.borderSubtle, width: on ? 2 : 1),
          ),
          child: InkWell(borderRadius: BorderRadius.circular(14), onTap: onTap, child: Padding(padding: const EdgeInsets.all(12), child: child)),
        );
    Widget row(IconData icon, Color iconColor, String title, String sub, Widget? end) => Row(children: [
          Icon(icon, color: iconColor, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(sub, style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
            ]),
          ),
          if (end != null) end,
        ]);
    Widget stepBtn(IconData icon, bool enabled, VoidCallback tap) => IconButton(
          onPressed: enabled ? tap : null,
          icon: Icon(icon, size: 22),
          style: IconButton.styleFrom(backgroundColor: amber.withValues(alpha: 0.15), foregroundColor: amber),
        );

    final ref = _reference;
    final autoOn = !manual && ref == null;
    final followOn = !manual && ref != null && ref != 'UQ';
    final mine = s.countryCode;
    final n = _offset.abs();
    final offsetText = _offset == 0
        ? i18n.tr('دون إزاحة', 'No shift')
        : '${_offset > 0 ? '+' : '−'}$n ${i18n.tr(n == 1 ? 'يوم' : 'يومان', n == 1 ? 'day' : 'days')}';

    return Container(
      decoration: BoxDecoration(color: p.bgSurface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
      padding: EdgeInsets.fromLTRB(18, 10, 18, 18 + MediaQuery.of(context).padding.bottom),
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(4)))),
          const SizedBox(height: 14),
          const Icon(Icons.nightlight_round, color: amber, size: 24),
          if (h != null) ...[
            Text('${h.day}', textAlign: TextAlign.center, style: TextStyle(color: p.textPrimary, fontSize: 34, fontWeight: FontWeight.w700, fontFamily: kFontDisplay)),
            Text('${hijriMonthNames[h.month - 1]} ${h.year}', textAlign: TextAlign.center, style: TextStyle(color: p.textPrimary, fontSize: 18, fontWeight: FontWeight.w600)),
          ],
          const SizedBox(height: 4),
          Text(
            '${weekdays[now.weekday - 1]} ${now.day} ${months[now.month - 1]} ${now.year}',
            textAlign: TextAlign.center,
            style: TextStyle(color: p.textSecondary, fontSize: 12.5),
          ),
          Padding(padding: const EdgeInsets.symmetric(vertical: 14), child: Divider(color: p.borderSubtle, height: 1)),
          Text(i18n.tr('بداية الأشهر', 'Month starts'), style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
          const SizedBox(height: 8),
          Opacity(
            opacity: manual ? 0.45 : 1,
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              card(
                on: autoOn,
                onTap: manual ? null : () => _setReference(null),
                child: row(Icons.place_outlined, autoOn ? green : p.textSecondary, i18n.tr('تلقائي حسب بلدك', 'Automatic, by your country'),
                    '${mine == null ? '' : '${_referenceName(i18n, mine)} · '}${i18n.tr('لمن يقيم في بلده', 'For residents')}',
                    autoOn ? const Icon(Icons.check_rounded, color: green) : null),
              ),
              const SizedBox(height: 8),
              card(
                on: followOn,
                onTap: manual ? null : () => setState(() => _countries = !_countries),
                child: row(
                  Icons.public_rounded,
                  followOn ? green : p.textSecondary,
                  followOn ? i18n.tf('اتباع {n}', 'Following {n}', {'n': _referenceName(i18n, ref)}) : i18n.tr('اتباع دولة أخرى', 'Follow another country'),
                  followOn ? _referenceMethod(i18n, ref) : i18n.tr('للمغتربين: اتبع بلدك الأم', 'Living abroad? Follow your home country'),
                  Icon(_countries ? Icons.expand_more_rounded : Icons.chevron_right_rounded, color: p.textSecondary),
                ),
              ),
              if (_countries && !manual)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  decoration: BoxDecoration(color: p.bgSurfaceElevated, borderRadius: BorderRadius.circular(14), border: Border.all(color: p.borderSubtle)),
                  child: Column(children: [
                    for (final code in hijriReferences)
                      ListTile(
                        dense: true,
                        title: Text('${_referenceName(i18n, code)} · ${_referenceMethod(i18n, code)}', style: TextStyle(color: p.textPrimary, fontSize: 14)),
                        trailing: ref == code ? const Icon(Icons.check_rounded, color: green) : null,
                        onTap: () => _setReference(code),
                      ),
                  ]),
                ),
            ]),
          ),
          const SizedBox(height: 8),
          card(
            on: manual,
            color: amber,
            onTap: () => setState(() => _manualOpen = !_manualOpen),
            child: Column(children: [
              row(Icons.tune_rounded, manual ? amber : p.textSecondary, i18n.tr('إزاحة يدوية', 'Manual shift'), offsetText,
                  Icon(_manualOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, color: p.textSecondary)),
              if (_manualOpen) ...[
                const SizedBox(height: 10),
                Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                  stepBtn(Icons.remove_rounded, _offset > -2, () => _setOffset(_offset - 1)),
                  SizedBox(
                    width: 70,
                    child: Text('${_offset > 0 ? '+' : _offset < 0 ? '−' : ''}$n',
                        textAlign: TextAlign.center, style: TextStyle(color: p.textPrimary, fontSize: 26, fontWeight: FontWeight.w700)),
                  ),
                  stepBtn(Icons.add_rounded, _offset < 2, () => _setOffset(_offset + 1)),
                ]),
              ],
            ]),
          ),
          if (manual)
            Container(
              margin: const EdgeInsets.only(top: 8),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(color: amber.withValues(alpha: 0.12), borderRadius: BorderRadius.circular(12)),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                const Icon(Icons.warning_amber_rounded, color: amber, size: 18),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    i18n.tr('الإزاحة اليدوية تعطّل التصحيح التلقائي واتباع الدول، ويُحسب التاريخ من أم القرى مباشرة. أعدها إلى صفر لاستعادتهما.',
                        'A manual shift turns off automatic corrections and following, counting straight from Umm al-Qura. Set it back to zero to restore them.'),
                    style: TextStyle(color: p.textPrimary, fontSize: 12.5, height: 1.5),
                  ),
                ),
              ]),
            ),
          const SizedBox(height: 12),
          Text(i18n.tr('الحساب على جهازك، ولا يُرسَل موقعك لأي جهة', 'Computed on your device; your location is never sent'),
              textAlign: TextAlign.center, style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
        ]),
      ),
    );
  }
}

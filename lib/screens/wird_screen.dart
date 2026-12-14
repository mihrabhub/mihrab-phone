// Quran Wird screen.
// Preserves 100% of AppState wird bindings (`wird`, `wirdError`, `refreshWird`, `advanceWird`, `rollWird`).
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/ramadan.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/svg_canvas.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_select.dart';
import 'mushaf_screen.dart';
import 'prayer_screen.dart' show prayerIconSvg;
import 'wird_onboarding.dart';
import 'wird_today.dart';
import 'wird_rewards.dart';

class WirdScreen extends StatefulWidget {
  const WirdScreen({super.key, required this.state});
  final AppState state;

  @override
  State<WirdScreen> createState() => _WirdScreenState();
}

class _WirdScreenState extends State<WirdScreen> {
  String _kind = 'reading'; // 'reading' | 'hifz'

  @override
  void initState() {
    super.initState();
    widget.state.refreshWird();
  }

  void _openReader() => MushafScreen.open(context, widget.state, _kind);

  Future<void> _complete() async {
    final i18n = MihrabI18n.of(context);
    await widget.state.advanceWird(_kind);
    if (!mounted) return;
    if (widget.state.lastReward != null) await showWirdReward(context, widget.state);
    if (!mounted) return;
    showMihrabFeedback(
        context,
        widget.state.wirdError ??
            (_kind == 'hifz' ? i18n.tr('أُتمّ ورد الحفظ، وهذا التالي.', 'Done. Here is the next portion.') : i18n.tr('أُتمّ الورد، وهذا التالي.', 'Done. Here is the next wird.')));
  }

  /// The wird settings sheet (riwaya, units, positions) for the shown wird.
  void _openSettings() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (_) => _WirdSettingsSheet(state: widget.state, kind: _kind),
    );
  }

  /// The plan's mode: reading only, memorization only, or both.
  String get _mode {
    final plan = (widget.state.config['wirdPlan'] as Map?) ?? const {};
    final nm = '${(widget.state.config['quranWird'] as Map?)?['notificationMode'] ?? 'both'}';
    return '${plan['mode'] ?? (nm == 'reading_only' ? 'reading' : nm == 'hifz_only' ? 'hifz' : 'both')}';
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final wird = widget.state.wird;
        final error = widget.state.wirdError;
        if (wird == null) {
          return Center(
            child: Text(error ?? i18n.tr('جارٍ تحميل الورد…', 'Loading routine…'), style: TextStyle(color: p.textSecondary)),
          );
        }
        final mode = _mode;
        if (mode == 'reading') _kind = 'reading';
        if (mode == 'hifz') _kind = 'hifz';
        final riwaya = wird['riwaya'] == 'warsh' ? i18n.tr('رواية ورش', 'Warsh') : i18n.tr('رواية حفص', 'Hafs');
        final random = (wird['${_kind}Summary'] as Map?)?['mode'] == 'random';
        Widget pill(String label, String kind) => Expanded(
              child: GestureDetector(
                onTap: () => setState(() => _kind = kind),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: _kind == kind ? p.bgSurface : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(label,
                      style: TextStyle(
                          color: _kind == kind ? p.textPrimary : p.textSecondary,
                          fontSize: 14,
                          fontWeight: _kind == kind ? FontWeight.w700 : FontWeight.w500)),
                ),
              ),
            );
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: EdgeInsets.fromLTRB(14, 4, 14, 24 + MediaQuery.paddingOf(context).bottom),
              children: [
                Row(children: [
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(i18n.tr('وردك', 'Your wird'), style: mihrabDisplayStyle(context, fontSize: 24)),
                      Text(riwaya, style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
                    ]),
                  ),
                  IconButton(
                    tooltip: i18n.t('wird.settings', 'إعدادات الورد'),
                    onPressed: () => showWirdOnboarding(context, widget.state),
                    icon: Icon(Icons.route_rounded, color: p.textSecondary),
                  ),
                  IconButton(
                    tooltip: i18n.tr('إعدادات متقدمة', 'Advanced settings'),
                    onPressed: _openSettings,
                    icon: Icon(Icons.settings_outlined, color: p.textSecondary),
                  ),
                ]),
                const SizedBox(height: 10),
                if (mode == 'both') ...[
                  Container(
                    padding: const EdgeInsets.all(3),
                    decoration: BoxDecoration(color: p.bgSecondary.withValues(alpha: .7), borderRadius: BorderRadius.circular(14)),
                    child: Row(children: [pill(i18n.tr('القراءة', 'Reading'), 'reading'), pill(i18n.tr('الحفظ', 'Memorization'), 'hifz')]),
                  ),
                  const SizedBox(height: 12),
                ],
                if (error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Text(error, style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
                  ),
                WirdTodayPanel(
                  state: widget.state,
                  kind: _kind,
                  onRead: _openReader,
                  onComplete: _complete,
                  onContinueFull: () => MushafScreen.open(context, widget.state, 'full', from: _kind),
                  onRoll: random ? widget.state.rollWird : null,
                ),
                const SizedBox(height: 12),
                if (ramadanNow(widget.state) case final r?) ...[
                  _RamadanRow(state: widget.state, info: r),
                  const SizedBox(height: 10),
                ],
                Material(
                  color: p.bgSurface.withValues(alpha: .5),
                  borderRadius: BorderRadius.circular(18),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => MushafScreen.open(context, widget.state, 'full'),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                      child: Row(children: [
                        Icon(Icons.menu_book_outlined, color: p.accentPrimary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                            Text(i18n.tr('المصحف كاملًا', 'The full mushaf'),
                                style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w600)),
                            Text(i18n.tr('قراءة حرة بموضع مستقل عن الورد', 'Free reading, its own place'),
                                style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
                          ]),
                        ),
                        Icon(Icons.chevron_left_rounded, color: p.textSecondary),
                      ]),
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// The inline wird settings of the Capacitor app (`#quran-general-settings`): the riwaya, then the plan of the
/// shown wird. Every change is saved at once (renderer.js autoSaveQuranSettings), converting positions and
/// bookmarks when the riwaya or the unit changes.
class _WirdSettingsSheet extends StatefulWidget {
  const _WirdSettingsSheet({required this.state, required this.kind});
  final AppState state;
  final String kind;

  @override
  State<_WirdSettingsSheet> createState() => _WirdSettingsSheetState();
}

class _WirdSettingsSheetState extends State<_WirdSettingsSheet> {
  late final TextEditingController _amount;
  bool _busy = false;

  Map get _qw => (widget.state.config['quranWird'] as Map?) ?? const {};
  Map get _block => (_qw[widget.kind] as Map?) ?? const {};
  Map? get _summary => widget.state.wird?['${widget.kind}Summary'] as Map?;

  @override
  void initState() {
    super.initState();
    _amount = TextEditingController(text: '${_summary?['amount'] ?? _block['amount'] ?? 1}');
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  /// renderer.js wirdAmountLimit.
  int _limit(String unit) {
    final current = _summary;
    final progress = current?['progress'] as Map?;
    if (current?['unit'] == unit && progress != null) {
      return (progress['max'] as num).toInt() - (progress['min'] as num).toInt() + 1;
    }
    return {'juz': 30, 'hizb': 60, 'rub': 240, 'surah': 114}[unit] ?? (widget.state.wird?['totalPages'] as int? ?? 604);
  }

  Future<void> _save(Map<String, Object?> patch) async {
    if (_busy) return;
    final i18n = MihrabI18n.of(context);
    setState(() => _busy = true);
    try {
      await widget.state.saveWirdSettings(patch);
      final amount = _summary?['amount'];
      if (amount != null) _amount.text = '$amount';
    } catch (e) {
      if (mounted) showMihrabFeedback(context, '$e'.isEmpty ? i18n.tr('تعذر حفظ إعدادات القرآن.', 'Could not save.') : '$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _saveAmount(String unit) {
    final limit = _limit(unit);
    final value = int.tryParse(_amount.text.trim());
    if (value == null || value < 1) {
      _amount.text = '${_summary?['amount'] ?? 1}';
      showMihrabFeedback(context, 'أدخل مقدارًا صحيحًا بين 1 و$limit.');
      return;
    }
    if (value > limit) {
      _amount.text = '$limit';
      showMihrabFeedback(context, 'الحد الأعلى لمقدار الورد في النطاق المختار هو $limit.');
    }
    _save({widget.kind: {'amount': value.clamp(1, limit)}});
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final reading = widget.kind == 'reading';
    final unit = '${_block['unit'] ?? 'juz'}';
    final units = [
      MihrabSelectOption(value: 'juz', label: i18n.tr('جزء (Juz)', 'Juz')),
      MihrabSelectOption(value: 'hizb', label: i18n.tr('حزب (Hizb)', 'Hizb')),
      MihrabSelectOption(value: 'rub', label: i18n.tr("ربع حزب (Rub')", "Rub'")),
      MihrabSelectOption(value: 'surah', label: i18n.tr('سور (Surahs)', 'Surahs')),
      if (unit == 'page') MihrabSelectOption(value: 'page', label: i18n.tr('صفحة (إعداد سابق)', 'Page (legacy)')),
    ];
    Widget field(String label, Widget control) => Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(label, style: TextStyle(color: p.textSecondary, fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              control,
            ],
          ),
        );
    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) => Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Container(
          padding: EdgeInsets.fromLTRB(16, 14, 16, 16 + MediaQuery.paddingOf(context).bottom),
          decoration: BoxDecoration(
            color: p.bgSurfaceElevated,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
            border: Border(top: BorderSide(color: p.borderSubtle)),
          ),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(i18n.tr('إعدادات القرآن الكريم', 'Quran settings'),
                          style: mihrabDisplayStyle(context, fontSize: 18)),
                    ),
                    if (_busy) SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: p.accentPrimary)),
                  ],
                ),
                const SizedBox(height: 4),
                Text(i18n.tr('الرواية ومقدار الورد ونطاق الحفظ. تُحفظ التعديلات مباشرة.', 'Riwaya, amount and range. Changes are saved at once.'),
                    style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
                const SizedBox(height: 14),
                field(
                  i18n.t('reader.riwaya', 'الرواية'),
                  MihrabSelect<String>(
                    value: '${_qw['riwaya'] ?? 'hafs'}',
                    enabled: !_busy,
                    options: [
                      MihrabSelectOption(value: 'hafs', label: i18n.tr('حفص عن عاصم — العد الكوفي', 'Hafs — Kufan count')),
                      MihrabSelectOption(value: 'warsh', label: i18n.tr('ورش عن نافع — العد المدني الأخير', 'Warsh — Later Madinan count')),
                    ],
                    onChanged: (v) => _save({'riwaya': v}),
                  ),
                ),
                Text(reading ? i18n.t('wird.reading', 'ورد القراءة والتلاوة') : i18n.t('wird.memorization', 'ورد الحفظ والمراجعة'),
                    style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w700)),
                const SizedBox(height: 10),
                if (reading)
                  field(
                    i18n.tr('نمط ورد القراءة:', 'Reading mode:'),
                    MihrabSelect<String>(
                      value: '${_block['mode'] ?? 'sequential'}',
                      enabled: !_busy,
                      options: [
                        MihrabSelectOption(value: 'sequential', label: i18n.tr('تسلسلي (ختمة مستمرة)', 'Sequential')),
                        MihrabSelectOption(value: 'random', label: i18n.tr('عشوائي / تجديد يومي', 'Random / daily')),
                      ],
                      onChanged: (v) => _save({'reading': {'mode': v}}),
                    ),
                  ),
                field(
                  reading ? i18n.tr('وحدة ورد القراءة:', 'Reading unit:') : i18n.tr('وحدة الحفظ/المراجعة المستقلة:', 'Memorization unit:'),
                  MihrabSelect<String>(
                    value: unit,
                    enabled: !_busy,
                    options: units,
                    onChanged: (v) => _save({widget.kind: {'unit': v}}),
                  ),
                ),
                field(
                  reading ? i18n.tr('المقدار في كل ورد:', 'Amount per wird:') : i18n.tr('مقدار الحفظ/المراجعة:', 'Memorization amount:'),
                  TextField(
                    controller: _amount,
                    enabled: !_busy,
                    keyboardType: TextInputType.number,
                    textInputAction: TextInputAction.done,
                    style: TextStyle(color: p.textPrimary),
                    decoration: InputDecoration(
                      isDense: true,
                      filled: true,
                      fillColor: p.bgPrimary,
                      helperText: '1 – ${_limit(unit)}',
                      helperStyle: TextStyle(color: p.textMuted),
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.borderSubtle)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.accentPrimary)),
                    ),
                    onSubmitted: (_) => _saveAmount(unit),
                    onTapOutside: (_) {
                      FocusScope.of(context).unfocus();
                      if ('${_summary?['amount']}' != _amount.text.trim()) _saveAmount(unit);
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// «ختمة رمضان», above the full mushaf from the first day of Ramadan: the first tap asks how many khatmas,
/// then each tap opens today's portion in the mushaf.
class _RamadanRow extends StatelessWidget {
  const _RamadanRow({required this.state, required this.info});
  final AppState state;
  final RamadanInfo info;

  Future<void> _open(BuildContext context) async {
    if (ramadanKhatma(state, info) == null) {
      if (!await showRamadanSetup(context, state, info)) return;
      if (!context.mounted) return;
    }
    await MushafScreen.open(context, state, 'ramadan');
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final k = ramadanKhatma(state, info);
    final String subtitle;
    if (k == null) {
      subtitle = i18n.tf('اليوم {day} من رمضان · اختر عدد ختماتك', 'Ramadan day {day} · choose your khatmas', {'day': info.day});
    } else if (ramadanRubsLeft(k) == 0) {
      subtitle = i18n.tr('أتممت ختماتك، تقبّل الله منك', 'Khatmas complete, may Allah accept');
    } else {
      final total = (k['khatmas'] as num).toInt(), n = (k['done'] as num? ?? 0).toInt() + 1;
      subtitle = rubsLabel(i18n, ramadanRubsToday(k, info)) +
          i18n.tr(' اليوم', ' today') +
          (total > 1 ? i18n.tf(' · الختمة {n} من {total}', ' · khatma {n} of {total}', {'n': n, 'total': total}) : '');
    }
    return Material(
      color: p.accentPrimary.withValues(alpha: .12),
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: () => _open(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(children: [
            MihrabSvgIcon(innerSvg: prayerIconSvg('isha'), size: 26, color: p.accentPrimary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Text(i18n.tr('ختمة رمضان', 'Ramadan khatma'),
                      style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w700)),
                  if (info.preview) ...[
                    const SizedBox(width: 8),
                    Text(i18n.tr('معاينة', 'Preview'), style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
                  ],
                ]),
                Text(subtitle, style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
              ]),
            ),
            Icon(Icons.chevron_left_rounded, color: p.textSecondary),
          ]),
        ),
      ),
    );
  }
}

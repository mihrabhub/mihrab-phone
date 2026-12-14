// Notification settings (phone): three sections on one page, every change saved at once.
//  • المواقيت: one adhan row; its popup picks the prayers, the adhan sound, the reminder before the adhan
//    (5–30 min, below 5 = off) and Friday's own reminder (30–120 min).
//  • الأذكار: morning / evening / sleep, quiet, each with its timing only.
//  • تذكيراتي: up to 5 custom reminders with sound, added and edited in a popup.
// Nothing can be changed until notifications are allowed.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/notification_rules.dart';
import '../core/app_state.dart';
import '../i18n.dart';
import '../theme.dart';
import '../core/hijri.dart';
import '../zakat/zakat_reminder.dart';
import '../zakat/zakat_settings.dart';
import '../widgets/mihrab_select.dart';

const _five = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];

/// Kept for the settings save bar and the leave guard: changes are saved at once, so there is never a draft.
class NotificationsDraft extends ChangeNotifier {
  static final instance = NotificationsDraft();
  bool get dirty => false;
  Future<void> save() async {}
  void discard() {}
}

/// Leaving the notifications page never loses anything now.
Future<bool> confirmLeaveNotifications(BuildContext context) async => true;

class NotificationsPanel extends StatefulWidget {
  const NotificationsPanel({super.key, required this.state});
  final AppState state;
  @override
  State<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<NotificationsPanel> with WidgetsBindingObserver {
  bool? _allowed;
  /// Android no longer shows the dialog: the button opens notification settings instead.
  bool _notifBlocked = false;
  bool? _exact;

  AppState get s => widget.state;
  Map get _n => (s.config['notifications'] as Map?) ?? const {};
  bool _on(Object? v) => v != false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _refreshPermissions();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refreshPermissions();
  }

  Future<void> _refreshPermissions() async {
    final ok = await s.notificationsAllowed();
    final exact = await s.exactAlarmsAllowed();
    if (!mounted) return;
    final changed = ok != _allowed || exact != _exact;
    setState(() {
      _allowed = ok;
      _exact = exact;
    });
    if (changed) {
      final sysPerm = (s.config['systemPermissions'] as Map?) ?? const {};
      if (sysPerm['notifications'] != ok) {
        await s.save({'systemPermissions': {...sysPerm, 'notifications': ok}});
      }
      if (ok) await s.scheduleNotifications();
    }
  }

  Future<void> _requestPermission() async {
    final ok = await s.ensureNotificationPermission();
    final exact = await s.exactAlarmsAllowed();
    if (!mounted) return;
    setState(() {
      _allowed = ok;
      _exact = exact;
    });
    final sysPerm = (s.config['systemPermissions'] as Map?) ?? const {};
    if (sysPerm['notifications'] != ok) {
      await s.save({'systemPermissions': {...sysPerm, 'notifications': ok}});
    }
    if (ok) {
      _notifBlocked = false;
      await s.scheduleNotifications();
    } else {
      final blocked = await s.permissionBlocked('notifications');
      if (mounted) setState(() => _notifBlocked = blocked);
    }
  }

  /// Saves a notifications patch and reschedules at once.
  String _zakatSummary(MihrabI18n i18n) {
    final z = zakatPrefs(s);
    final dm = (z['dm'] as num?)?.toInt();
    if (dm == null) return i18n.tr('حدّد يوم زكاتك من إعدادات الحاسبة', 'Set your zakat day in the calculator settings');
    final n = zakatReminderBefore(z);
    final when = n == 0 ? i18n.tr('في اليوم نفسه', 'on the day') : (n == 1 ? i18n.tr('قبله بيوم', '1 day before') : i18n.tf('قبله بـ {n} أيام', '{n} days before', {'n': n}));
    return '${(z['dd'] as num?)?.toInt() ?? 1} ${hijriMonthNames[dm - 1]} · $when';
  }

  Future<void> _put(Map<String, Object?> patch) async {
    await s.save({'notifications': patch});
    await s.scheduleNotifications();
    if (mounted) setState(() {});
  }

  // ---- Values ------------------------------------------------------------------------------------------

  /// The reminder before the adhan: 0 when off, otherwise 5–30.
  int get _preMinutes {
    if (!_on(_n['prePrayerEnabled'])) return 0;
    return ((_n['prePrayerMinutes'] as num?)?.toInt() ?? 15).clamp(5, 30);
  }

  bool get _fridayOn => _on(_n['fridayPrePrayerEnabled']);
  int get _fridayMinutes => ((_n['fridayPrePrayerMinutes'] as num?)?.toInt() ?? 60).clamp(30, 120);

  Map<String, Object?> _preatch(int v) => v == 0
      ? {'prePrayerEnabled': false}
      : {
          'prePrayerEnabled': true,
          'prePrayerMinutes': v,
          // One duration for every prayer: per-prayer overrides of the desktop no longer apply here.
          'prePrayerOverrides': {for (final id in _five) id: {'enabled': true, 'minutes': null}},
        };

  String _adhanSummary(MihrabI18n i18n) {
    final prayers = (_n['prayers'] as Map?) ?? const {};
    if (!_on(_n['prayerEnabled'])) return i18n.tr('متوقف', 'Off');
    final count = _five.where((id) => _on(prayers[id])).length;
    final parts = [
      i18n.tf('{count} صلوات', '{count} prayers', {'count': count}),
      _preMinutes == 0 ? i18n.tr('بلا تذكير قبلها', 'no reminder before') : i18n.tf('قبلها {preMinutes} د', '{preMinutes} min before', {'preMinutes': _preMinutes}),
      if (_fridayOn) i18n.tf('الجمعة {fridayMinutes}', 'Friday {fridayMinutes}', {'fridayMinutes': _fridayMinutes}),
    ];
    return parts.join(' · ');
  }

  List<Map> get _rows => [for (final r in (_n['customReminders'] as List?) ?? const []) if (r is Map) r];

  // ---- Page --------------------------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final locked = _allowed != true;
    final a = adhkarSettings({'notifications': _n});
    final rows = _rows;

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(
          child: Text(i18n.tr('الإشعارات', 'Notifications'),
              style: TextStyle(color: p.textPrimary, fontSize: 17.5, fontWeight: FontWeight.w700)),
        ),
        if (_allowed == true) _AllowedBadge(label: i18n.tr('مفعّلة', 'Allowed')),
      ]),
      if (locked) ...[const SizedBox(height: 12), _permissionBanner(context)],
      const SizedBox(height: 14),
      IgnorePointer(
        ignoring: locked,
        child: AnimatedOpacity(
          duration: const Duration(milliseconds: 180),
          opacity: locked ? .42 : 1,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Section(title: i18n.tr('المواقيت', 'Prayer times'), children: [
              _Tile(
                icon: Icons.notifications_active_rounded,
                title: i18n.tr('الأذان', 'Adhan'),
                subtitle: _adhanSummary(i18n),
                value: _on(_n['prayerEnabled']),
                onChanged: (v) => _put({'prayerEnabled': v}),
                onTap: _openAdhan,
              ),
            ]),
            const SizedBox(height: 14),
            _Section(title: i18n.tr('الأذكار', 'Adhkar'), trailing: i18n.tr('صامتة', 'Silent'), children: [
              for (final (key, icon, title) in [
                ('morning', Icons.wb_sunny_rounded, i18n.tr('أذكار الصباح', 'Morning adhkar')),
                ('evening', Icons.wb_twilight_rounded, i18n.tr('أذكار المساء', 'Evening adhkar')),
                ('sleep', Icons.bedtime_rounded, i18n.tr('أذكار النوم', 'Sleep adhkar')),
              ])
                _Tile(
                  icon: icon,
                  title: title,
                  subtitle: _adhkarTiming(i18n, key, a[key]!),
                  value: a[key]!['enabled'] != false,
                  onChanged: (v) => _put({'adhkar': {key: {'enabled': v}}}),
                  onTap: () => _openAdhkar(key, title, a[key]!),
                ),
            ]),
            const SizedBox(height: 14),
            _Section(title: i18n.tr('الزكاة', 'Zakat'), trailing: i18n.tr('صامتة', 'Silent'), children: [
              _Tile(
                icon: Icons.volunteer_activism_outlined,
                title: i18n.tr('يوم الزكاة', 'Zakat day'),
                subtitle: _zakatSummary(i18n),
                value: zakatPrefs(s)['dm'] == null ? null : zakatReminderOn(zakatPrefs(s)),
                onChanged: zakatPrefs(s)['dm'] == null
                    ? null
                    : (v) async {
                        await saveZakatPrefs(s, {'rem': v}, reschedule: true);
                        if (mounted) setState(() {});
                      },
                onTap: _openZakat,
              ),
            ]),
            const SizedBox(height: 14),
            _Section(
              title: i18n.tr('تذكيراتي', 'My reminders'),
              trailing: i18n.tf('بصوت · {length} من {maxCustomReminders}', 'Sound · {length} of {maxCustomReminders}', {'length': rows.length, 'maxCustomReminders': maxCustomReminders}),
              children: [
                for (final r in rows)
                  _Tile(
                    icon: _kindIcon('${r['type']}'),
                    title: _kinds(i18n)['${r['type']}'] ?? '${r['type']}',
                    subtitle: _timing(i18n, r),
                    onTap: () => _openReminder(r),
                  ),
                if (rows.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                    child: Text(i18n.tr('لا توجد تذكيرات بعد.', 'No reminders yet.'),
                        style: TextStyle(color: p.textSecondary, fontSize: 13)),
                  ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 4, 10, 8),
                  child: TextButton.icon(
                    onPressed: rows.length >= maxCustomReminders ? null : () => _openReminder(null),
                    icon: const Icon(Icons.add_rounded, size: 19),
                    label: Text(rows.length >= maxCustomReminders
                        ? i18n.tr('بلغت الحد الأقصى (5)', 'Limit reached (5)')
                        : i18n.tr('إضافة تذكير', 'Add reminder')),
                  ),
                ),
              ],
            ),
          ]),
        ),
      ),
    ]);
  }

  Widget _permissionBanner(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.accentPrimary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.accentPrimary.withValues(alpha: 0.32)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Icon(Icons.notifications_off_rounded, size: 20, color: p.accentPrimary),
          const SizedBox(width: 9),
          Expanded(
            child: Text(i18n.tr('الإشعارات غير مفعّلة', 'Notifications are off'),
                style: TextStyle(color: p.textPrimary, fontSize: 14, fontWeight: FontWeight.w700)),
          ),
        ]),
        const SizedBox(height: 6),
        Text(
          _notifBlocked
              ? i18n.tr('فعّلها من الإعدادات.', 'Turn them on in settings.')
              : i18n.tr('اسمح بها لتصلك تنبيهات الأذان والأذكار.', 'Allow them to get adhan and adhkar alerts.'),
          style: TextStyle(color: p.textSecondary, fontSize: 12.6, height: 1.5),
        ),
        const SizedBox(height: 10),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            onPressed: _notifBlocked ? s.openNotificationSettings : _requestPermission,
            icon: Icon(_notifBlocked ? Icons.settings_rounded : Icons.notifications_active_rounded, size: 17),
            label: Text(_notifBlocked ? i18n.tr('فتح الإعدادات', 'Open settings') : i18n.tr('السماح بالإشعارات', 'Allow notifications')),
            style: FilledButton.styleFrom(
              backgroundColor: p.accentPrimary,
              foregroundColor: p.onAccent,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
            ),
          ),
        ),
      ]),
    );
  }

  // ---- Adhan popup -------------------------------------------------------------------------------------

  Future<void> _openAdhan() async {
    final i18n = MihrabI18n.of(context);
    int pre = _preMinutes, friday = _fridayMinutes;
    await _sheet(
      title: i18n.tr('الأذان', 'Adhan'),
      builder: (context, set) {
        final p = MihrabPalette.of(context);
        final n = _n;
        final prayers = (n['prayers'] as Map?) ?? const {};
        final on = _on(n['prayerEnabled']);
        Future<void> put(Map<String, Object?> patch) async {
          await _put(patch);
          set(() {});
        }

        return [
          _SwitchRow(i18n.tr('إشعار عند الأذان', 'Notify at adhan'), on, (v) => put({'prayerEnabled': v})),
          if (on) ...[
            const SizedBox(height: 8),
            _Label(i18n.tr('الصلوات', 'Prayers')),
            _PrayerToggles(
              selected: {for (final id in _five) if (_on(prayers[id])) id},
              label: i18n.prayerName,
              onToggle: (id, v) => put({
                'prayers': {...prayers, id: v, if (id == 'dhuhr') 'friday': v},
              }),
            ),
            const SizedBox(height: 6),
            _SwitchRow(i18n.tr('صوت الأذان', 'Adhan sound'), _on(n['playAdhanAudio']), (v) => put({'playAdhanAudio': v})),
            if (_exact == false) ...[
              Text(
                i18n.tr('قد يتأخر الأذان بضع دقائق دون إذن المنبّهات الدقيقة.',
                    'The adhan may be a few minutes late without exact alarms.'),
                style: TextStyle(color: p.accentPrimary, fontSize: 12.5, height: 1.5),
              ),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: TextButton(onPressed: s.requestExactAlarms, child: Text(i18n.tr('السماح', 'Allow'))),
              ),
            ],
          ],
          Divider(color: p.borderSubtle, height: 24),
          _SliderRow(
            title: i18n.tr('تذكير قبل الأذان', 'Reminder before adhan'),
            valueText: pre == 0 ? i18n.tr('بلا تذكير', 'None') : i18n.tf('{pre} دقيقة', '{pre} min', {'pre': pre}),
            value: pre.toDouble(),
            min: 0,
            max: 30,
            divisions: 30,
            onChanged: (v) => set(() => pre = v < 5 ? 0 : v.round()),
            onChangeEnd: (_) => put(_preatch(pre)),
          ),
          _Hint(i18n.tr('أقل من 5 دقائق يلغي التذكير.', 'Below 5 minutes turns the reminder off.')),
          const SizedBox(height: 10),
          _SwitchRow(i18n.tr('تذكير الجمعة', 'Friday reminder'), _fridayOn, (v) => put({'fridayPrePrayerEnabled': v})),
          if (_fridayOn)
            _SliderRow(
              title: i18n.tr('قبل صلاة الجمعة', 'Before Friday prayer'),
              valueText: i18n.tf('{friday} دقيقة', '{friday} min', {'friday': friday}),
              value: friday.toDouble(),
              min: 30,
              max: 120,
              divisions: 18,
              onChanged: (v) => set(() => friday = v.round()),
              onChangeEnd: (_) => put({'fridayPrePrayerMinutes': friday}),
            ),
        ];
      },
    );
  }

  // ---- Adhkar ------------------------------------------------------------------------------------------

  String _adhkarTiming(MihrabI18n i18n, String key, Map b) => switch (key) {
        'morning' => i18n.tf('بعد الفجر بـ{n} د', '{n} min after Fajr', {'n': b['minutes'] ?? 30}),
        'evening' => i18n.tf('بعد العصر بـ{n} د', '{n} min after Asr', {'n': b['minutes'] ?? 30}),
        _ => i18n.tf('الساعة {n}', 'At {n}', {'n': b['clock'] ?? '22:30'}),
      };

  Future<void> _openAdhkar(String key, String title, Map b) async {
    final i18n = MihrabI18n.of(context);
    if (key == 'sleep') {
      final clock = await _pickTime(context, '${b['clock'] ?? '22:30'}');
      if (clock != null) await _put({'adhkar': {key: {'clock': clock}}});
      return;
    }
    await _sheet(
      title: title,
      builder: (context, set) {
        final cur = adhkarSettings({'notifications': _n})[key]!;
        return [
          _Label(key == 'morning'
              ? i18n.tr('دقائق بعد الفجر', 'Minutes after Fajr')
              : i18n.tr('دقائق بعد العصر', 'Minutes after Asr')),
          _MinutesStepper(
            value: (cur['minutes'] as num?)?.toInt() ?? 30,
            min: 0,
            max: 180,
            unit: i18n.tr('دقيقة', 'min'),
            onChanged: (v) => set(() {}),
            onCommit: (v) => _put({'adhkar': {key: {'minutes': v}}}),
          ),
        ];
      },
    );
  }

  // ---- Zakat popup: only the reminder; the zakat day itself lives in the calculator settings ----------------

  Future<void> _openZakat() async {
    final i18n = MihrabI18n.of(context);
    if (zakatPrefs(s)['dm'] == null) {
      await openZakatSettings(context, s);
      if (mounted) setState(() {});
      return;
    }
    await _sheet(
      title: i18n.tr('تذكير يوم الزكاة', 'Zakat day reminder'),
      builder: (context, set) {
        final p = MihrabPalette.of(context);
        final z = zakatPrefs(s);
        final on = zakatReminderOn(z);
        final before = zakatReminderBefore(z);
        Future<void> put(Map<String, Object?> patch) async {
          await saveZakatPrefs(s, patch, reschedule: true);
          set(() {});
          if (mounted) setState(() {});
        }

        return [
          _SwitchRow(i18n.tr('تذكير يوم الزكاة', 'Zakat day reminder'), on, (v) => put({'rem': v})),
          _SwitchRow(i18n.tr('تذكير تحديث سجلّ المال', 'Money log update reminder'), logReminderOn(z), (v) => put({'logRem': v})),
          if (on) ...[
            const SizedBox(height: 8),
            _Label(i18n.tr('متى أذكّرك؟', 'When to remind you?')),
            Wrap(spacing: 8, runSpacing: 8, children: [
              for (final n in [0, 1, 3, 7])
                ChoiceChip(
                  label: Text(n == 0 ? i18n.tr('في اليوم نفسه', 'On the day') : (n == 1 ? i18n.tr('قبل يوم', '1 day before') : i18n.tf('قبل {n} أيام', '{n} days before', {'n': n}))),
                  selected: before == n,
                  selectedColor: p.accentPrimary,
                  labelStyle: TextStyle(color: before == n ? p.onAccent : p.textPrimary, fontSize: 13),
                  backgroundColor: p.bgSurfaceElevated,
                  showCheckmark: false,
                  onSelected: (_) => put({'remBefore': n}),
                ),
            ]),
          ],
          const SizedBox(height: 10),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: TextButton(
              onPressed: () async {
                Navigator.of(context).pop();
                await openZakatSettings(this.context, s);
                if (mounted) setState(() {});
              },
              child: Text(i18n.tr('تغيير يوم الزكاة', 'Change the zakat day'),
                  style: const TextStyle(color: Color(0xFF4F97E8), decoration: TextDecoration.underline, decorationColor: Color(0xFF4F97E8))),
            ),
          ),
        ];
      },
    );
  }

  // ---- Custom reminders --------------------------------------------------------------------------------

  String _timing(MihrabI18n i18n, Map row) => switch (row['mode']) {
        'interval' => i18n.tf('كل {n} ساعة', 'Every {n} h', {'n': row['hours']}),
        'fixed' => i18n.tf('يوميًا {n}', 'Daily {n}', {'n': row['clock']}),
        _ => i18n.tf('بعد {n} بـ{n2} د', '{n2} min after {n}', {'n': i18n.prayerName('${row['prayer']}'), 'n2': row['offset']}),
      };

  /// Saves [draft] as a new row or in place of [old]; returns an error message or null.
  Future<String?> _submit(_Draft draft, Map? old) async {
    final i18n = MihrabI18n.of(context);
    final rows = _rows;
    final row = draft.row(old);
    if (old != null && _signature(old) == _signature(row)) return null;
    if (rows.any((r) => r['id'] != row['id'] && _signature(r) == _signature(row))) {
      return i18n.tr('يوجد تذكير بهذه الإعدادات.', 'A reminder with these settings already exists.');
    }
    if (old == null && rows.length >= maxCustomReminders) {
      return i18n.tr('الحد الأقصى 5 تذكيرات.', 'The limit is 5 reminders.');
    }
    // Strict: never inside a prayer's window or next to another notification; suggest the nearest free time.
    final days = s.prayerDays();
    final conflict = reminderConflict(
      row,
      day: days[1],
      plan: s.notificationPlan(),
      config: s.config,
      otherRows: [for (final r in rows) if (r['id'] != row['id']) r],
    );
    if (conflict != null) {
      final what = conflict.isPrayer
          ? i18n.prayerName(conflict.owner)
          : conflict.owner == 'custom'
              ? i18n.tr('تذكير آخر', 'another reminder')
              : conflict.owner == 'adhkar'
                  ? i18n.tr('الأذكار', 'adhkar')
                  : conflict.owner;
      final t = conflict.suggestion;
      if (t == null) {
        return i18n.tf('يتعارض مع {what}، ولا يوجد وقت فارغ قريب.', 'Clashes with {what}; no free time nearby.', {'what': what});
      }
      final clock = '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
      // Fill the form with the suggestion: pressing save again accepts it.
      final prayerAt =
          draft.timing == 'prayer' ? reminderInstant({'mode': 'prayer', 'prayer': draft.prayer, 'offset': 0}, days[1]) : null;
      final offset = prayerAt == null ? null : t.difference(prayerAt).inMinutes;
      if (offset != null && offset >= 0 && offset <= 240) {
        draft.offset = offset;
      } else {
        draft
          ..timing = 'fixed'
          ..clock = clock;
      }
      return i18n.tf('يتعارض مع {what}. أقرب وقت متاح {clock}، اضغط حفظ لاعتماده.', 'Clashes with {what}. Nearest free time {clock}; press save to use it.', {'what': what, 'clock': clock});
    }
    final next = old == null ? [...rows, row] : [for (final r in rows) r['id'] == old['id'] ? row : r];
    try {
      await s.saveCustomReminders([for (final r in next) r.cast<String, Object?>()]);
      if (mounted) setState(() {});
      return null;
    } catch (e) {
      return '$e';
    }
  }

  Future<void> _openReminder(Map? old) async {
    final i18n = MihrabI18n.of(context);
    final draft = old == null ? _Draft() : _Draft.of(old);
    String? status;
    bool busy = false;
    await _sheet(
      title: old == null ? i18n.tr('تذكير جديد', 'New reminder') : i18n.tr('تعديل التذكير', 'Edit reminder'),
      builder: (context, set) {
        final p = MihrabPalette.of(context);
        return [
          _Label(i18n.tr('النوع', 'Type')),
          Wrap(spacing: 8, runSpacing: 8, children: [
            for (final e in _kinds(i18n).entries)
              ChoiceChip(
                avatar: Icon(_kindIcon(e.key), size: 16, color: draft.kind == e.key ? p.accentPrimary : p.textSecondary),
                label: Text(e.value),
                selected: draft.kind == e.key,
                showCheckmark: false,
                selectedColor: p.accentPrimary.withValues(alpha: .22),
                side: BorderSide(color: draft.kind == e.key ? p.accentPrimary : p.borderSubtle),
                labelStyle: TextStyle(color: draft.kind == e.key ? p.accentPrimary : p.textSecondary, fontWeight: FontWeight.w600),
                onSelected: (_) => set(() => draft.kind = e.key),
              ),
          ]),
          const SizedBox(height: 14),
          _InlineSegment(
            leftLabel: i18n.tr('بعد صلاة', 'After a prayer'),
            rightLabel: i18n.tr('ساعة ثابتة', 'Fixed time'),
            rightSelected: draft.timing == 'fixed',
            onSelectLeft: () => set(() => draft.timing = 'prayer'),
            onSelectRight: () => set(() => draft.timing = 'fixed'),
          ),
          const SizedBox(height: 12),
          if (draft.timing == 'fixed') ...[
            _Label(i18n.tr('الساعة', 'Time')),
            _TimeField(value: draft.clock, onChanged: (v) => set(() => draft.clock = v)),
          ] else ...[
            _Label(i18n.tr('الصلاة', 'Prayer')),
            _PrayerSelect(value: draft.prayer, onChanged: (v) => set(() => draft.prayer = v)),
            const SizedBox(height: 12),
            _Label(i18n.tr('الدقائق بعد الصلاة', 'Minutes after the prayer')),
            _MinutesStepper(
              key: ValueKey('offset-${draft.prayer}'),
              value: draft.offset,
              min: 0,
              max: 240,
              unit: i18n.tr('دقيقة', 'min'),
              onChanged: (v) => draft.offset = v,
              onCommit: (v) => set(() => draft.offset = v),
            ),
          ],
          if (status != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(status!, style: TextStyle(color: p.accentPrimary, height: 1.5)),
            ),
          const SizedBox(height: 16),
          Row(children: [
            if (old != null)
              TextButton(
                onPressed: busy
                    ? null
                    : () async {
                        set(() => busy = true);
                        try {
                          await s.saveCustomReminders(
                              [for (final r in _rows) if (r['id'] != old['id']) r.cast<String, Object?>()]);
                          if (mounted) setState(() {});
                          if (context.mounted) Navigator.pop(context);
                        } catch (e) {
                          set(() {
                            busy = false;
                            status = '$e';
                          });
                        }
                      },
                child: Text(i18n.tr('حذف', 'Delete'), style: const TextStyle(color: Color(0xFFE57373))),
              ),
            const Spacer(),
            FilledButton(
              onPressed: busy
                  ? null
                  : () async {
                      set(() => busy = true);
                      final error = await _submit(draft, old);
                      if (error == null) {
                        if (context.mounted) Navigator.pop(context);
                      } else {
                        set(() {
                          busy = false;
                          status = error;
                        });
                      }
                    },
              child: Text(i18n.tr('حفظ', 'Save')),
            ),
          ]),
        ];
      },
    );
  }

  // ---- Popup shell -------------------------------------------------------------------------------------

  Future<void> _sheet({
    required String title,
    required List<Widget> Function(BuildContext context, StateSetter set) builder,
  }) {
    return showDialog<void>(
      context: context,
      builder: (dialogContext) {
        final p = MihrabPalette.of(dialogContext);
        return Dialog(
          backgroundColor: p.bgSurfaceElevated,
          insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22), side: BorderSide(color: p.borderStrong)),
          child: StatefulBuilder(
            builder: (context, set) => SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
              child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Row(children: [
                  Expanded(
                    child: Text(title,
                        style: TextStyle(color: p.accentPrimary, fontSize: 17, fontWeight: FontWeight.w700)),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    icon: Icon(Icons.close_rounded, color: p.textSecondary),
                  ),
                ]),
                const SizedBox(height: 4),
                ...builder(context, set),
              ]),
            ),
          ),
        );
      },
    );
  }
}

Future<String?> _pickTime(BuildContext context, String value) async {
  final parts = value.split(':');
  final time = TimeOfDay(hour: int.tryParse(parts.first) ?? 22, minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
  final picked = await showTimePicker(context: context, initialTime: time);
  if (picked == null) return null;
  return '${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}';
}

// ---- Custom reminder draft --------------------------------------------------------------------------------

class _Draft {
  String kind = 'quran', timing = 'prayer', clock = '08:00', prayer = 'isha';
  int offset = 30;

  _Draft();
  _Draft.of(Map row) {
    kind = '${row['type'] ?? 'quran'}';
    if (!_kindKeys.contains(kind)) kind = 'quran';
    timing = row['mode'] == 'prayer' ? 'prayer' : 'fixed';
    clock = '${row['clock'] ?? '08:00'}';
    prayer = '${row['prayer'] ?? 'isha'}';
    offset = (row['offset'] as num?)?.toInt() ?? 30;
  }

  Map<String, Object?> row(Map? old) => {
        'id': old?['id'] ?? '${DateTime.now().microsecondsSinceEpoch}-${math.Random().nextInt(1 << 30)}',
        'type': kind,
        'mode': timing,
        'start': DateTime.now().millisecondsSinceEpoch,
        if (old?['durationSeconds'] != null) 'durationSeconds': old!['durationSeconds'],
        if (timing == 'fixed') 'clock': clock,
        if (timing == 'prayer') ...{'prayer': prayer, 'offset': offset},
      };
}

String _signature(Map row) => [
      row['type'],
      row['mode'],
      row['mode'] == 'interval' ? '${row['hours']}' : row['mode'] == 'fixed' ? row['clock'] : '${row['prayer']}|${row['offset']}',
    ].join('/');

const _kindKeys = ['quran', 'video', 'hadith'];

Map<String, String> _kinds(MihrabI18n i18n) => {
      'quran': i18n.tr('ورد القرآن', 'Quran wird'),
      'video': i18n.tr('درس صوتي', 'Audio lesson'),
      'hadith': i18n.tr('حديث', 'Hadith'),
    };

IconData _kindIcon(String kind) => switch (kind) {
      'quran' => Icons.menu_book_rounded,
      'video' => Icons.headphones_rounded,
      _ => Icons.format_quote_rounded,
    };

// ---- Page pieces -----------------------------------------------------------------------------------------

class _AllowedBadge extends StatelessWidget {
  const _AllowedBadge({required this.label});
  final String label;
  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF4FD18B);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: green.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: green.withValues(alpha: 0.30)),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        const Icon(Icons.check_circle_rounded, size: 13, color: green),
        const SizedBox(width: 5),
        Text(label, style: const TextStyle(color: green, fontSize: 11.5, fontWeight: FontWeight.w700)),
      ]),
    );
  }
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.children, this.trailing});
  final String title;
  final String? trailing;
  final List<Widget> children;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(6, 0, 6, 8),
        child: Row(children: [
          Expanded(
            child: Text(title, style: TextStyle(color: p.accentPrimary, fontSize: 14.5, fontWeight: FontWeight.w700)),
          ),
          if (trailing != null) Text(trailing!, style: TextStyle(color: p.textSecondary, fontSize: 12)),
        ]),
      ),
      Container(
        decoration: BoxDecoration(
          color: p.bgSurface.withValues(alpha: .5),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: p.borderSubtle),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          for (var i = 0; i < children.length; i++) ...[
            if (i > 0 && children[i] is _Tile) Divider(height: 1, color: p.borderSubtle, indent: 14, endIndent: 14),
            children[i],
          ],
        ]),
      ),
    ]);
  }
}

/// A settings row: icon, title, summary, an optional switch; tapping opens its settings.
class _Tile extends StatelessWidget {
  const _Tile({required this.icon, required this.title, required this.subtitle, this.value, this.onChanged, this.onTap});
  final IconData icon;
  final String title, subtitle;
  final bool? value;
  final ValueChanged<bool>? onChanged;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final off = value == false;
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsetsDirectional.fromSTEB(14, 10, 8, 10),
        child: Row(children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: p.accentPrimary.withValues(alpha: off ? .06 : .14),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 19, color: off ? p.textSecondary : p.accentPrimary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(subtitle, style: TextStyle(color: p.textSecondary, fontSize: 12.3)),
            ]),
          ),
          if (value != null)
            Transform.scale(
              scale: .78,
              child: Switch(value: value!, onChanged: onChanged, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
            )
          else
            Icon(Icons.chevron_left_rounded, color: p.textSecondary, textDirection: Directionality.of(context)),
        ]),
      ),
    );
  }
}

class _SliderRow extends StatelessWidget {
  const _SliderRow({
    required this.title,
    required this.valueText,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.onChanged,
    required this.onChangeEnd,
  });
  final String title, valueText;
  final double value, min, max;
  final int divisions;
  final ValueChanged<double> onChanged, onChangeEnd;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        Expanded(child: Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14.5))),
        Text(valueText, style: TextStyle(color: p.accentPrimary, fontWeight: FontWeight.w700)),
      ]),
      Slider(value: value.clamp(min, max), min: min, max: max, divisions: divisions, onChanged: onChanged, onChangeEnd: onChangeEnd),
    ]);
  }
}

class _InlineSegment extends StatelessWidget {
  const _InlineSegment({
    required this.leftLabel,
    required this.rightLabel,
    required this.rightSelected,
    required this.onSelectLeft,
    required this.onSelectRight,
  });

  final String leftLabel;
  final String rightLabel;
  final bool rightSelected;
  final VoidCallback onSelectLeft;
  final VoidCallback onSelectRight;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    Widget pill(String label, bool active, VoidCallback onTap) => Expanded(
          child: GestureDetector(
            onTap: active ? null : onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              decoration: BoxDecoration(
                color: active ? p.accentPrimary : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: active ? p.onAccent : p.textSecondary,
                  fontSize: 12.8,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
        );

    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: p.bgPrimary.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(13),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Row(
        children: [
          pill(leftLabel, !rightSelected, onSelectLeft),
          const SizedBox(width: 3),
          pill(rightLabel, rightSelected, onSelectRight),
        ],
      ),
    );
  }
}


class _SwitchRow extends StatelessWidget {
  const _SwitchRow(this.title, this.value, this.onChanged);
  final String title;
  final bool value;
  final ValueChanged<bool> onChanged;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return InkWell(
      onTap: () => onChanged(!value),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14.5))),
          Transform.scale(
            scale: .72,
            child: Switch(value: value, onChanged: onChanged, materialTapTargetSize: MaterialTapTargetSize.shrinkWrap),
          ),
        ]),
      ),
    );
  }
}

class _Label extends StatelessWidget {
  const _Label(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 6, top: 2),
        child: Text(text, style: TextStyle(color: MihrabPalette.of(context).textPrimary, fontSize: 13.5)),
      );
}

class _Hint extends StatelessWidget {
  const _Hint(this.text);
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 8),
        child: Text(text, style: TextStyle(color: MihrabPalette.of(context).textSecondary, fontSize: 12)),
      );
}


class _PrayerSelect extends StatelessWidget {
  const _PrayerSelect({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    return MihrabSelect<String>(
      value: _five.contains(value) ? value : 'isha',
      options: [for (final id in _five) MihrabSelectOption(value: id, label: i18n.prayerName(id))],
      onChanged: onChanged,
    );
  }
}

InputDecoration _fieldDecoration(BuildContext context, {String? hint}) {
  final p = MihrabPalette.of(context);
  final border = OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.borderSubtle));
  return InputDecoration(
    isDense: true,
    hintText: hint,
    hintStyle: TextStyle(color: p.textSecondary, fontSize: 13),
    filled: true,
    fillColor: p.bgPrimary.withValues(alpha: .6),
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    border: border,
    enabledBorder: border,
    focusedBorder: border.copyWith(borderSide: BorderSide(color: p.accentPrimary)),
  );
}

/// An "HH:mm" field that opens the system time picker.
class _TimeField extends StatelessWidget {
  const _TimeField({required this.value, required this.onChanged});
  final String value;
  final ValueChanged<String> onChanged;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final parts = value.split(':');
    final time = TimeOfDay(hour: int.tryParse(parts.first) ?? 8, minute: parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () async {
        final picked = await showTimePicker(context: context, initialTime: time);
        if (picked != null) {
          onChanged('${picked.hour.toString().padLeft(2, '0')}:${picked.minute.toString().padLeft(2, '0')}');
        }
      },
      child: InputDecorator(
        decoration: _fieldDecoration(context),
        child: Text(time.format(context), style: TextStyle(color: p.textPrimary, fontSize: 15)),
      ),
    );
  }
}

/// The five prayers as one row of equal toggles: filled when the adhan is on for that prayer.
class _PrayerToggles extends StatelessWidget {
  const _PrayerToggles({required this.selected, required this.label, required this.onToggle});
  final Set<String> selected;
  final String Function(String) label;
  final void Function(String id, bool on) onToggle;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.bgPrimary.withValues(alpha: .55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Row(children: [
        for (final id in _five)
          Expanded(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: GestureDetector(
                onTap: () => onToggle(id, !selected.contains(id)),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  padding: const EdgeInsets.symmetric(vertical: 9),
                  decoration: BoxDecoration(
                    color: selected.contains(id) ? p.accentPrimary : Colors.transparent,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    Icon(
                      selected.contains(id) ? Icons.notifications_active_rounded : Icons.notifications_off_outlined,
                      size: 16,
                      color: selected.contains(id) ? p.onAccent : p.textSecondary,
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(
                        label(id),
                        maxLines: 1,
                        style: TextStyle(
                          color: selected.contains(id) ? p.onAccent : p.textSecondary,
                          fontSize: 13,
                          fontWeight: selected.contains(id) ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
            ),
          ),
      ]),
    );
  }
}

/// Minutes with − / + buttons (steps of 5) and a slider under them; no keyboard needed.
class _MinutesStepper extends StatefulWidget {
  const _MinutesStepper({
    super.key,
    required this.value,
    required this.min,
    required this.max,
    required this.unit,
    required this.onChanged,
    required this.onCommit,
  });
  final int value, min, max;
  final String unit;
  final ValueChanged<int> onChanged, onCommit;
  @override
  State<_MinutesStepper> createState() => _MinutesStepperState();
}

class _MinutesStepperState extends State<_MinutesStepper> {
  late int _v = widget.value.clamp(widget.min, widget.max);

  @override
  void didUpdateWidget(_MinutesStepper old) {
    super.didUpdateWidget(old);
    if (old.value != widget.value) _v = widget.value.clamp(widget.min, widget.max);
  }

  void _step(int d) {
    final next = (((_v + d) / 5).round() * 5).clamp(widget.min, widget.max);
    if (next == _v) return;
    setState(() => _v = next);
    widget.onChanged(next);
    widget.onCommit(next);
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    Widget button(IconData icon, int d, bool enabled) => Material(
          color: p.accentPrimary.withValues(alpha: enabled ? .16 : .05),
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: enabled ? () => _step(d) : null,
            child: SizedBox(
              width: 46,
              height: 46,
              child: Icon(icon, color: enabled ? p.accentPrimary : p.textSecondary.withValues(alpha: .4)),
            ),
          ),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        button(Icons.remove_rounded, -5, _v > widget.min),
        Expanded(
          child: Text.rich(
            TextSpan(children: [
              TextSpan(text: '$_v', style: TextStyle(color: p.textPrimary, fontSize: 26, fontWeight: FontWeight.w700)),
              TextSpan(text: '  ${widget.unit}', style: TextStyle(color: p.textSecondary, fontSize: 13)),
            ]),
            textAlign: TextAlign.center,
          ),
        ),
        button(Icons.add_rounded, 5, _v < widget.max),
      ]),
      SliderTheme(
        data: SliderTheme.of(context).copyWith(
          inactiveTrackColor: p.accentPrimary.withValues(alpha: .22),
          tickMarkShape: SliderTickMarkShape.noTickMark,
        ),
        child: Slider(
        value: _v.toDouble(),
        min: widget.min.toDouble(),
        max: widget.max.toDouble(),
        divisions: (widget.max - widget.min) ~/ 5,
        onChanged: (x) {
          setState(() => _v = x.round());
          widget.onChanged(_v);
        },
        onChangeEnd: (_) => widget.onCommit(_v),
      ),
      ),
    ]);
  }
}

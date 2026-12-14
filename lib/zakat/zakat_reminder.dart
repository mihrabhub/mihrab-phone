// The zakat day reminder: the user's fixed Hijri day (ui-prefs `zakat.dm`/`zakat.dd`) turned into the next
// Gregorian date on the device's Hijri calendar, then a quiet notification some days before and one on the day.
// Added to the phone plan by AppState.scheduleNotifications; switched on and timed from the zakat settings and
// from the notifications page.
import '../core/app_state.dart';
import '../core/hijri_sync.dart';
import '../core/notification_rules.dart';
import 'zakat_log.dart';

Map<String, dynamic> zakatPrefs(AppState s) {
  final m = s.uiPrefs['zakat'];
  return m is Map ? m.cast<String, dynamic>() : <String, dynamic>{};
}

bool zakatReminderOn(Map z) => z['dm'] != null && z['rem'] != false;
int zakatReminderBefore(Map z) => (z['remBefore'] as num?)?.toInt() ?? 3;

/// The next Gregorian day (today included) whose Hijri date is [month]/[day]; a 30th missing that month falls on
/// the month's last day.
DateTime? nextZakatDay(AppState s, int month, int day, {DateTime? from}) {
  final cal = hijriCalendarOf(s);
  final start = from ?? DateTime.now();
  final d0 = DateTime(start.year, start.month, start.day);
  for (var i = 0; i < 400; i++) {
    final d = d0.add(Duration(days: i));
    final h = cal.of(d);
    if (h == null || h.month != month) continue;
    // Day 30 is never relied on: whether tomorrow is the 30th or the 1st is only known by the moon, so a hawl
    // that began on the 30th ends on the 29th (the careful side).
    if (h.day == (day >= 30 ? 29 : day)) return d;
  }
  return null;
}

List<Map<String, Object?>> zakatReminderItems(AppState s, DateTime now) {
  final z = zakatPrefs(s);
  final out = <Map<String, Object?>>[];
  void add(int id, DateTime at, String title, String body) {
    if (!at.isAfter(now)) return;
    out.add(_item(id, at, title, body));
  }

  out.addAll(_logItems(s, now));
  if (!zakatReminderOn(z)) return out;
  final day = nextZakatDay(s, (z['dm'] as num).toInt(), (z['dd'] as num?)?.toInt() ?? 1, from: now);
  if (day == null) return out;
  final before = zakatReminderBefore(z);

  // 10:00 local: far from Fajr and usually before Dhuhr.
  if (before > 0) {
    add(1999000001, DateTime(day.year, day.month, day.day - before, 10), 'يوم الزكاة يقترب',
        'بقي $before ${before == 1 ? 'يوم' : before == 2 ? 'يومان' : 'أيام'} على يوم زكاتك. افتح الحاسبة لتجهّز حسابك.');
  }
  add(1999000002, DateTime(day.year, day.month, day.day, 10), 'اليوم يوم زكاتك', 'افتح حاسبة الزكاة لتعرف مقدار زكاتك هذا العام.');
  return out;
}

Map<String, Object?> _item(int id, DateTime at, String title, String body) => {
      'id': id,
      'title': title,
      'body': body,
      'channelId': quietChannel,
      'schedule': {'at': at.toUtc().toIso8601String()},
      'isExactNotification': false,
      'extra': {'type': 'zakat'},
    };

bool logReminderOn(Map z) => z['logRem'] != false;

/// Reminders to update the money log, never with an amount in them (they show on the lock screen):
/// - only when the log holds something, and the switch is on;
/// - a month after the last record (two weeks when the balance sits within 15% above the nisab and a dip would cut
///   the hawl), at most twice in a row: whoever does not answer is left alone until they record again;
/// - ten days before the hawl ends, when the last record is over a week old then; it wins over the others;
/// - with a fixed salary, a short note on its day that it was added; never a reminder about it.
/// At most one update reminder in any seven days.
List<Map<String, Object?>> _logItems(AppState s, DateTime now) {
  final z = zakatPrefs(s);
  final log = loadMoneyLog(s);
  if (!logReminderOn(z) || (log.entries.isEmpty && log.salary == null)) return const [];
  final out = <Map<String, Object?>>[];
  DateTime at10(DateTime d) => DateTime(d.year, d.month, d.day, 10);

  final last = log.entries.isEmpty ? log.salary!.since : log.entries.map((e) => e.date).reduce((a, b) => a.isAfter(b) ? a : b);
  final st = hawlStateOf(s, log);
  final nisab = currentNisab(s);
  final close = !hawlEndsOnly(s) && nisab > 0 && st.total >= nisab && st.total < nisab * 1.15;
  final every = Duration(days: close ? 14 : 30);

  DateTime? beforeEnd;
  if (st.end != null) {
    final d = at10(st.end!.subtract(const Duration(days: 10)));
    if (d.isAfter(now) && d.difference(last).inDays > 7) beforeEnd = d;
  }
  if (beforeEnd != null) {
    out.add(_item(1999000004, beforeEnd, 'حدّث رصيدك قبل يوم زكاتك', 'يقترب تمام حولك. سجّل رصيدك الحالي ليُحسب على الرقم الصحيح.'));
  }
  for (var k = 1; k <= 2; k++) {
    final d = at10(last.add(every * k));
    if (!d.isAfter(now)) continue;
    if (beforeEnd == null || d.difference(beforeEnd).inDays.abs() >= 7) {
      out.add(_item(1999000003, d, 'حان وقت تحديث سجلّ مالك', 'سجّل رصيدك الحالي ليبقى حساب حولك دقيقًا.'));
    }
    break;
  }

  final sal = log.salary;
  if (sal != null) {
    var d = DateTime(now.year, now.month, sal.day, 10);
    if (!d.isAfter(now)) d = DateTime(now.year, now.month + 1, sal.day, 10);
    out.add(_item(1999000005, d, 'أُضيف راتبك إلى سجلّك', 'حُسب راتب هذا الشهر في مال الزكاة.'));
  }
  return out;
}

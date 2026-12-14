// Ramadan khatma, dated by the Hijri calendar of the user's country (hijri_sync.dart). Hidden all year;
// from the first day of Ramadan a «ختمة رمضان» row appears above the full mushaf. Its first opening asks how many
// khatmas, then it keeps its own place (`ramadanKhatma` in the config), apart from the wird: each day's portion is
// what is left divided by the days left, so a missed day spreads over the rest of the month.
// Developer preview (`devRamadanPreview` = 'day1'): today is the first of 30 days.
import 'app_state.dart';
import 'hijri_sync.dart';
import '../lessons/library_service.dart';

class RamadanInfo {
  const RamadanInfo({required this.day, required this.total, required this.key, required this.preview});
  final int day, total;
  final String key;
  final bool preview;
  int get daysLeft => total - day + 1;
}

RamadanInfo? ramadanNow(AppState state, [DateTime? now]) {
  // Not released yet: developer mode only (real Ramadan and the preview alike).
  if (!LibraryService.instance.devIncludeRestricted) return null;
  if (state.config['devRamadanPreview'] == 'day1') return const RamadanInfo(day: 1, total: 30, key: 'preview', preview: true);
  final cal = hijriCalendarOf(state);
  final h = cal.of(now ?? DateTime.now());
  if (h == null || h.month != 9) return null;
  return RamadanInfo(day: h.day, total: cal.monthLength(h.year, 9).clamp(h.day, 30), key: h.monthKey, preview: false);
}

/// This Ramadan's khatma: {key, khatmas, done, position (rub' 1..240), bookmark}; null until chosen.
Map<String, Object?>? ramadanKhatma(AppState s, RamadanInfo info) {
  final k = (s.config['ramadanKhatma'] as Map?)?.cast<String, Object?>();
  return k?['key'] == info.key ? k : null;
}

Future<void> chooseRamadanKhatmas(AppState s, RamadanInfo info, int khatmas) async {
  final current = ramadanKhatma(s, info);
  await s.save({
    'ramadanKhatma': {
      'key': info.key,
      'khatmas': khatmas,
      'done': current?['done'] ?? 0,
      'position': current?['position'] ?? 1,
      if (current?['bookmark'] != null) 'bookmark': current!['bookmark'],
    },
  });
}

int ramadanRubsLeft(Map k) {
  final total = 240 * ((k['khatmas'] as num?)?.toInt() ?? 1);
  final read = 240 * ((k['done'] as num?)?.toInt() ?? 0) + ((k['position'] as num?)?.toInt() ?? 1) - 1;
  return (total - read).clamp(0, total);
}

int ramadanRubsToday(Map k, RamadanInfo info) {
  final left = ramadanRubsLeft(k);
  return left == 0 ? 0 : (left / info.daysLeft).ceil().clamp(1, 240);
}

Map<String, Object?> ramadanAssignment(Map k, RamadanInfo info) {
  final start = ((k['position'] as num?)?.toInt() ?? 1).clamp(1, 240);
  final rubs = ramadanRubsToday(k, info).clamp(1, 240);
  return {'unit': 'rub', 'startNumber': start, 'endNumber': (start + rubs - 1).clamp(start, 240)};
}

Future<void> advanceRamadanKhatma(AppState s, RamadanInfo info) async {
  final k = ramadanKhatma(s, info);
  if (k == null) return;
  final a = ramadanAssignment(k, info);
  var position = (a['endNumber'] as int) + 1;
  var done = (k['done'] as num?)?.toInt() ?? 0;
  if (position > 240) {
    done++;
    position = 1;
  }
  await s.save({
    'ramadanKhatma': {...k, 'position': position, 'done': done, 'bookmark': null},
  });
}

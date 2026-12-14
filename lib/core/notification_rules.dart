// Phone-only notification rules on top of the core's plan (which stays identical to Capacitor's):
// - adhkar reminders (morning, evening, sleep) as quiet notifications;
// - the automatic wird category is gone (the wird is now a custom reminder);
// - custom reminders never land inside a prayer's window or next to another notification: they are skipped on
//   that day (never shifted), and refused when saved with a suggested free time.

/// Minutes kept free after each adhan: adhan → iqama + the prayer itself.
int afterAdhanMinutes(String prayerId) => switch (prayerId) {
      'fajr' => 30, // ≈20 to the iqama + ≈7–10 of prayer
      'maghrib' => 20, // ≈10 + ≈7–10
      _ => 25, // ≈15 + ≈10
    };

/// Minutes kept free around any other notification (adhkar, lesson, another custom reminder).
const int otherNotificationGapMinutes = 10;

/// Minutes kept free before the pre-prayer notice (or before the adhan when there is none).
const int beforeNoticeMinutes = 5;

/// At most this many custom reminders.
const int maxCustomReminders = 5;

const _prayerIds = ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha'];

const String quietChannel = 'mihrab-quiet-v1';

/// `notifications.adhkar` with defaults: morning after fajr, evening after asr, sleep at a fixed time.
Map<String, Map<String, Object?>> adhkarSettings(Map? config) {
  final raw = ((config?['notifications'] as Map?)?['adhkar'] as Map?) ?? const {};
  Map<String, Object?> block(String key, Map<String, Object?> defaults) =>
      {...defaults, ...((raw[key] as Map?)?.cast<String, Object?>() ?? const {})};
  return {
    'morning': block('morning', {'enabled': true, 'minutes': 30}),
    'evening': block('evening', {'enabled': true, 'minutes': 30}),
    'sleep': block('sleep', {'enabled': true, 'clock': '22:30'}),
  };
}

DateTime? _instant(Object? iso) => iso is String ? DateTime.tryParse(iso)?.toLocal() : null;

DateTime? _itemAt(Map item) => _instant((item['schedule'] as Map?)?['at']);

String? _itemType(Map item) => (item['extra'] as Map?)?['type'] as String?;

/// A custom reminder in the core's plan: no extra.type, or a video "lesson" without the daily lesson's fields.
bool isCustomItem(Map item) {
  final extra = item['extra'] as Map?;
  final type = extra?['type'];
  if (type == null) return true;
  return type == 'lesson' && extra?['channelId'] == null && extra?['seriesId'] == null && extra?['audioLesson'] == null;
}

/// Prayer instants of one `prayerDays` entry.
Map<String, DateTime> _prayersOf(Map day) {
  final out = <String, DateTime>{};
  for (final p in ((day['data'] as Map?)?['prayers'] as List?) ?? const []) {
    if (p is! Map) continue;
    final id = '${p['id']}';
    final at = _instant(p['time']);
    if (_prayerIds.contains(id) && at != null) out[id] = at;
  }
  return out;
}

DateTime? _clockOn(DateTime day, Object? clock) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})$').firstMatch('${clock ?? ''}');
  if (m == null) return null;
  return DateTime(day.year, day.month, day.day, int.parse(m[1]!), int.parse(m[2]!));
}

/// A blocked span on the timeline and what it belongs to (a prayer id, or a label).
class BlockedSpan {
  BlockedSpan(this.start, this.end, this.owner, {this.isPrayer = false});
  final DateTime start, end;
  final String owner;
  final bool isPrayer;
  bool contains(DateTime t) => !t.isBefore(start) && t.isBefore(end);
}

/// Prayer windows of a day: from a little before the pre-prayer notice (or the adhan) to the end of the prayer.
List<BlockedSpan> prayerWindows(Map day, List plan) {
  final out = <BlockedSpan>[];
  _prayersOf(day).forEach((id, adhan) {
    DateTime start = adhan;
    for (final item in plan) {
      if (item is! Map || _itemType(item) != 'pre_prayer' || (item['extra'] as Map?)?['prayerId'] != id) continue;
      final at = _itemAt(item);
      if (at != null && at.isBefore(adhan) && adhan.difference(at).inHours < 6) start = at;
    }
    out.add(BlockedSpan(
      start.subtract(const Duration(minutes: beforeNoticeMinutes)),
      adhan.add(Duration(minutes: afterAdhanMinutes(id))),
      id,
      isPrayer: true,
    ));
  });
  return out;
}

/// The adhkar notifications for the planned days (the same days as the core: the three after yesterday).
List<Map<String, Object?>> adhkarItems(List<Map> days, Map config, DateTime now) {
  final s = adhkarSettings(config);
  const titles = {
    'morning': ('أذكار الصباح', 'حان وقت أذكار الصباح.'),
    'evening': ('أذكار المساء', 'حان وقت أذكار المساء.'),
    'sleep': ('أذكار النوم', 'حان وقت أذكار النوم.'),
  };
  final out = <Map<String, Object?>>[];
  final chosen = days.length > 1 ? days.skip(1).take(3).toList() : days;
  for (var d = 0; d < chosen.length; d++) {
    final day = chosen[d];
    final noon = _instant(day['date']) ?? now;
    final prayers = _prayersOf(day);
    for (final key in ['morning', 'evening', 'sleep']) {
      final b = s[key]!;
      if (b['enabled'] == false) continue;
      final minutes = (b['minutes'] as num?)?.toInt() ?? 30;
      final at = switch (key) {
        'morning' => prayers['fajr']?.add(Duration(minutes: minutes)),
        'evening' => prayers['asr']?.add(Duration(minutes: minutes)),
        _ => _clockOn(noon, b['clock']),
      };
      if (at == null || !at.isAfter(now)) continue;
      final dayTag = noon.year * 10000 + noon.month * 100 + noon.day;
      out.add({
        // Stable per day and kind, far from the core's hashed ids.
        'id': 2000000000 - (dayTag % 100000) * 10 - ['morning', 'evening', 'sleep'].indexOf(key),
        'title': titles[key]!.$1,
        'body': titles[key]!.$2,
        'channelId': quietChannel,
        'schedule': {'at': at.toUtc().toIso8601String()},
        'isExactNotification': false,
        'extra': {'type': 'adhkar', 'section': key, 'tabId': 'tab-adhkar:$key'},
      });
    }
  }
  return out;
}

/// The core's plan made phone-ready: no wird category, adhkar added, conflicting custom reminders skipped.
List<Map<String, Object?>> refinePhonePlan(List plan, List<Map> days, Map config, DateTime now) {
  final base = [
    for (final item in plan)
      if (item is Map && _itemType(item) != 'quran_reading' && _itemType(item) != 'quran_hifz') item.cast<String, Object?>(),
  ];
  final adhkar = adhkarItems(days, config, now);
  final fixed = [for (final i in base) if (!isCustomItem(i)) i, ...adhkar];
  final windows = [for (final d in days) ...prayerWindows(d, plan)];
  const gap = Duration(minutes: otherNotificationGapMinutes);
  final others = <DateTime>[
    for (final i in fixed)
      if (_itemType(i) != 'prayer' && _itemType(i) != 'pre_prayer') ?_itemAt(i),
  ];
  final kept = <Map<String, Object?>>[];
  for (final item in base.where(isCustomItem)) {
    final at = _itemAt(item);
    if (at == null) continue;
    final clash = windows.any((w) => w.contains(at)) || others.any((o) => (o.difference(at)).abs() < gap);
    if (clash) continue; // skipped for this day only
    others.add(at);
    kept.add(item);
  }
  return [...fixed, ...kept];
}

// ----- Save-time check -------------------------------------------------------------------------------------

/// Today's instant of a custom reminder row (fixed clock, or minutes after a prayer); null for interval rows.
DateTime? reminderInstant(Map row, Map day) {
  final noon = _instant(day['date']) ?? DateTime.now();
  return switch (row['mode']) {
    'fixed' => _clockOn(noon, row['clock']),
    'prayer' => _prayersOf(day)['${row['prayer']}']?.add(Duration(minutes: (row['offset'] as num?)?.toInt() ?? 0)),
    _ => null,
  };
}

/// Why [row] cannot be saved on [day] (null when free), with the nearest free minute to suggest.
({String owner, bool isPrayer, DateTime? suggestion})? reminderConflict(
  Map row, {
  required Map day,
  required List plan,
  required Map config,
  required List<Map> otherRows,
}) {
  final at = reminderInstant(row, day);
  if (at == null) return null;
  final windows = prayerWindows(day, plan);
  const gap = Duration(minutes: otherNotificationGapMinutes);
  final adhkar = adhkarItems([day], config, DateTime(at.year, at.month, at.day));
  final busy = <(DateTime, String)>[
    for (final i in adhkar) if (_itemAt(i) != null) (_itemAt(i)!, '${i['title']}'),
    for (final i in plan)
      if (i is Map && _itemType(i) == 'lesson' && !isCustomItem(i) && _itemAt(i) != null) (_itemAt(i)!, 'lesson'),
    for (final r in otherRows)
      if (reminderInstant(r, day) != null) (reminderInstant(r, day)!, 'custom'),
  ];
  BlockedSpan? hit(DateTime t) {
    for (final w in windows) {
      if (w.contains(t)) return w;
    }
    for (final b in busy) {
      if (b.$1.difference(t).abs() < gap) return BlockedSpan(b.$1.subtract(gap), b.$1.add(gap), b.$2);
    }
    return null;
  }

  final first = hit(at);
  if (first == null) return null;
  // Nearest free minute within ±3 hours, on the same day, in 5-minute steps.
  DateTime? suggestion;
  for (var step = 5; step <= 180 && suggestion == null; step += 5) {
    for (final t in [at.add(Duration(minutes: step)), at.subtract(Duration(minutes: step))]) {
      if (t.day == at.day && hit(t) == null) {
        suggestion = t;
        break;
      }
    }
  }
  return (owner: first.owner, isPrayer: first.isPrayer, suggestion: suggestion);
}

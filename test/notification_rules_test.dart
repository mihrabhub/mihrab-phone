import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/notification_rules.dart';

Map<String, Object?> _day(DateTime d) {
  String t(int h, int m) => DateTime(d.year, d.month, d.day, h, m).toUtc().toIso8601String();
  return {
    'date': DateTime(d.year, d.month, d.day, 12).toUtc().toIso8601String(),
    'data': {
      'prayers': [
        {'id': 'fajr', 'time': t(6, 20)},
        {'id': 'sunrise', 'time': t(7, 50)},
        {'id': 'dhuhr', 'time': t(13, 15)},
        {'id': 'asr', 'time': t(15, 50)},
        {'id': 'maghrib', 'time': t(18, 13)},
        {'id': 'isha', 'time': t(19, 35)},
      ],
    },
  };
}

Map<String, Object?> _item(String? type, DateTime at, {String? prayerId, String title = 'x'}) => {
      'id': at.millisecondsSinceEpoch ~/ 1000,
      'title': title,
      'schedule': {'at': at.toUtc().toIso8601String()},
      'extra': {'type': ?type, 'prayerId': ?prayerId, 'tabId': 'tab-hadith'},
    };

void main() {
  final today = DateTime.now();
  final tomorrow = DateTime(today.year, today.month, today.day + 1);
  final days = [for (var i = -1; i <= 3; i++) _day(DateTime(today.year, today.month, today.day + i))];
  DateTime at(int h, int m) => DateTime(tomorrow.year, tomorrow.month, tomorrow.day, h, m);
  final now = DateTime(today.year, today.month, today.day, 0, 1);

  test('spacing after the adhan depends on the prayer', () {
    expect(afterAdhanMinutes('fajr'), 30);
    expect(afterAdhanMinutes('maghrib'), 20);
    expect(afterAdhanMinutes('dhuhr'), 25);
  });

  test('wird items are dropped, adhkar added quietly, clashing custom reminders skipped', () {
    final plan = [
      _item('prayer', at(13, 15), prayerId: 'dhuhr'),
      _item('pre_prayer', at(13, 0), prayerId: 'dhuhr'),
      _item('quran_reading', at(20, 5)),
      _item(null, at(13, 30), title: 'inside dhuhr window'), // 15 min after adhan < 25
      _item(null, at(13, 45), title: 'free after dhuhr'), // 30 min after adhan
      _item(null, at(12, 57), title: 'before pre notice'), // within 5 min before the pre notice
      _item(null, at(6, 45), title: 'inside fajr window'), // 25 min after fajr < 30
    ];
    final out = refinePhonePlan(plan, days, const {}, now);
    final titles = out.map((i) => i['title']).toList();
    expect(out.any((i) => (i['extra'] as Map)['type'] == 'quran_reading'), isFalse);
    expect(titles, contains('free after dhuhr'));
    expect(titles, isNot(contains('inside dhuhr window')));
    expect(titles, isNot(contains('before pre notice')));
    expect(titles, isNot(contains('inside fajr window')));
    final adhkar = out.where((i) => (i['extra'] as Map)['type'] == 'adhkar').toList();
    expect(adhkar, isNotEmpty);
    expect(adhkar.every((i) => i['channelId'] == quietChannel), isTrue);
    expect(adhkar.map((i) => (i['extra'] as Map)['tabId']).toSet(),
        containsAll(['tab-adhkar:morning', 'tab-adhkar:evening', 'tab-adhkar:sleep']));
  });

  test('saving refuses a time inside a prayer window and suggests a free one', () {
    final day = days[2];
    final conflict = reminderConflict(
      {'mode': 'prayer', 'prayer': 'maghrib', 'offset': 10},
      day: day,
      plan: const [],
      config: const {},
      otherRows: const [],
    );
    expect(conflict, isNotNull);
    expect(conflict!.owner, 'maghrib');
    expect(conflict.isPrayer, isTrue);
    expect(conflict.suggestion, isNotNull);
    final free = reminderConflict(
      {'mode': 'prayer', 'prayer': 'maghrib', 'offset': 20},
      day: day,
      plan: const [],
      config: const {},
      otherRows: const [],
    );
    expect(free, isNull);
  });
}

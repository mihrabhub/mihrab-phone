// Notification planning through the real FFI library (MIHRAB_NATIVE_LIB), shaped as AppState.notificationPlan
// builds it: prayer days from yesterday to three days on, each at noon, then `notify_plan`.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/mihrab_core.dart';

void main() {
  final core = MihrabCore.instance;

  test('adhan and pre-prayer notifications for the coming days', () {
    final config = (core.call({'action': 'config_get', 'platform': 'phone', 'saved': null}) as Map)['config'];
    core.call({'action': 'geo_init', 'countries': jsonDecode(File('assets/geography/countries.json').readAsStringSync())});
    core.call({'action': 'geo_add_cities', 'code': 'MA', 'cities': jsonDecode(File('assets/geography/MA.json').readAsStringSync())});
    final now = DateTime.utc(2026, 11, 30, 10);
    final days = [
      for (var i = -1; i <= 3; i++)
        () {
          final noon = DateTime.utc(2026, 11, 30 + i, 12);
          return {
            'date': noon.toIso8601String(),
            'data': core.call({
              'action': 'prayer_day',
              'config': config,
              'nowMs': noon.millisecondsSinceEpoch.toDouble(),
              'deviceZone': 'Africa/Casablanca',
            }),
          };
        }(),
    ];
    final plan = core.call({
      'action': 'notify_plan',
      'today': days[1]['data'],
      'config': config,
      'recommendation': null,
      'days': days,
      'appNow': now.millisecondsSinceEpoch.toDouble(),
      'now': now.millisecondsSinceEpoch.toDouble(),
      'exact': true,
      'fallbackZone': 'Africa/Casablanca',
    }) as List;
    final prayers = plan.cast<Map>().where((n) => n['extra']['type'] == 'prayer').toList();
    expect(prayers.length, greaterThanOrEqualTo(10), reason: 'five prayers on each of the planned days');
    expect(prayers.first['title'], startsWith('حان موعد صلاة'));
    expect(DateTime.parse(prayers.first['schedule']['at']).isAfter(now), isTrue);
    expect(plan.map((n) => n['id']).toSet().length, plan.length, reason: 'notification ids are unique');
  });
}

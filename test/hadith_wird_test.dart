// Hadith and wird through the real FFI library on the host (MIHRAB_NATIVE_LIB), with the same calls AppState
// makes: the library opened from the bundled seeds, the prayer hadith, the library and selection; the wird
// status, advancing a portion (settings written back into user-config) and the stale-range guard.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/mihrab_core.dart';

void main() {
  final core = MihrabCore.instance;
  Object? read(String name) => jsonDecode(File('assets/data/$name').readAsStringSync());

  test('hadith library from the bundled seeds', () {
    final open = core.call({
      'action': 'hadith_open',
      'stored': null,
      'seeds': read('seed-hadiths.json'),
      'sharh': read('local-hadith-sharh.json'),
      'now': DateTime.utc(2026, 11, 30, 12).toIso8601String(),
    }) as Map;
    expect(open['write'], isA<Map>(), reason: 'a fresh library is written once');

    final fajr = core.call({'action': 'hadith_for_prayer', 'prayerKey': 'fajr', 'random': 0.25}) as Map;
    final id = fajr['value']['hadith']['id'];
    expect(id, isA<String>());
    expect(fajr['value']['hadith']['sharh']['explanation'], isNotEmpty);

    // Same prayer, no rotation: the same hadith and nothing to write.
    final again = core.call({'action': 'hadith_for_prayer', 'prayerKey': 'fajr', 'random': 0.9}) as Map;
    expect(again['value']['hadith']['id'], id);
    expect(again['write'], isNull);

    final page = core.call({'action': 'hadith_library', 'query': '', 'offset': 0, 'limit': 5}) as Map;
    expect((page['items'] as List).length, 5);
    final other = (page['items'] as List).cast<Map>().firstWhere((h) => h['id'] != id)['id'];
    final selected = core.call({'action': 'hadith_select', 'key': other}) as Map;
    expect(selected['value']['hadith']['id'], other);
  });

  test('wird status and advancing', () {
    for (final r in ['hafs', 'warsh']) {
      core.call({'action': 'wird_load', 'riwaya': r, 'data': read('quran-meta-$r.json')});
    }
    final now = DateTime.utc(2026, 11, 30, 23, 30).millisecondsSinceEpoch;
    Map call(Map<String, Object?> req, Object? saved) => core.call({
          ...req,
          'platform': 'phone',
          'saved': saved,
          'now': now,
          'fallbackZone': 'Africa/Casablanca',
        }) as Map;

    final status = call({'action': 'wird_status'}, null)['value'] as Map;
    expect(status['readingSummary']['currentAssignment'], 'الجزء رقم 1');
    expect(status['hifzSummary']['startNumber'], 29);

    final expected = {for (final k in ['unit', 'startNumber', 'endNumber', 'riwaya']) k: status['readingSummary'][k]};
    final advanced = call({'action': 'wird_advance', 'kind': 'reading', 'expected': expected}, null);
    expect(advanced['value']['readingSummary']['currentAssignment'], 'الجزء رقم 2');
    final saved = advanced['write'] as Map;
    expect(saved['quranWird']['reading']['currentPosition']['juzNumber'], 2);

    // The stored settings carry the new position; advancing again with the old range is refused.
    final next = call({'action': 'wird_status'}, saved)['value'] as Map;
    expect(next['readingSummary']['startNumber'], 2);
    expect(() => call({'action': 'wird_advance', 'kind': 'reading', 'expected': expected}, saved), throwsA(anything));
  });
}

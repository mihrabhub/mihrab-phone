// The calls the screens make, through the real FFI library on the host (MIHRAB_NATIVE_LIB):
// settings -> geography -> prayer day -> method catalog -> a manual method saved -> recomputed day.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/mihrab_core.dart';

void main() {
  final core = MihrabCore.instance;
  final geo = Directory('assets/geography');

  test('settings, geography, prayer day and method wiring', () {
    final loaded = core.call({'action': 'config_get', 'platform': 'phone', 'saved': null}) as Map<String, dynamic>;
    var config = loaded['config'] as Map<String, dynamic>;
    expect(config['location'], isA<Map>());

    core.call({'action': 'geo_init', 'countries': jsonDecode(File('${geo.path}/countries.json').readAsStringSync())});
    final countries = core.call({'action': 'geo_countries'}) as List;
    expect(countries.length, greaterThan(200));
    expect(core.call({'action': 'geo_has_cities', 'code': 'MA'}), isFalse);
    core.call({'action': 'geo_add_cities', 'code': 'MA', 'cities': jsonDecode(File('${geo.path}/MA.json').readAsStringSync())});
    final rabat = (core.call({'action': 'geo_cities', 'code': 'MA'}) as List).cast<Map>().firstWhere((c) => c['id'] == 'rabat');

    Map<String, dynamic> save(Map<String, Object?> patch) => (core.call({
          'action': 'config_save',
          'platform': 'phone',
          'saved': config,
          'patch': patch,
          'now': DateTime.utc(2026, 11, 30, 9).millisecondsSinceEpoch,
        }) as Map<String, dynamic>)['config'] as Map<String, dynamic>;
    Map<String, dynamic> day() => core.call({
          'action': 'prayer_day',
          'config': config,
          'nowMs': DateTime.utc(2026, 11, 30, 3).millisecondsSinceEpoch.toDouble(),
          'deviceZone': 'Africa/Casablanca',
        }) as Map<String, dynamic>;
    List<String> times(Map d) => [for (final p in d['prayers'] as List) '${p['time24']}'];

    config = save({
      'location': {
        'autoDetect': false, 'city': rabat['city'], 'country': rabat['country'], 'countryCode': 'MA',
        'calculationMethod': rabat['method'], 'calculationMethodSelection': 'auto',
        'timeZone': rabat['timeZone'], 'lat': rabat['lat'], 'lng': rabat['lng'],
      },
    });
    final auto = day();
    expect(times(auto), ['05:40', '07:11', '12:21', '14:59', '17:21', '18:42']);
    expect(auto['nextPrayer']['id'], 'fajr');

    final catalog = core.call({'action': 'method_catalog', 'location': config['location'], 'config': config}) as Map;
    expect(catalog['mode'], 'auto');
    expect(catalog['auto']['fajr'], '19.5°');
    expect((catalog['manual'] as List).length, 9);

    config = save({'location': {...config['location'] as Map, 'calculationMethodSelection': 'manual', 'calculationMethod': 'Egyptian'}});
    expect(times(day()), ['05:37', '07:13', '12:16', '14:59', '17:18', '18:44']);

    config = save({'prayerAdjustments': {'fajr': 3}});
    expect(times(day()).first, '05:40');
  });
}

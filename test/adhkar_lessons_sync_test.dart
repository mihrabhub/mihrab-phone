// Adhkar and local sync through the real FFI library (MIHRAB_NATIVE_LIB), with the calls AppState
// makes: the adhkar groups, a chapter and search from the bundled data; the sync client loaded from fresh randomness and refusing a code that is not an invitation.
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/mihrab_core.dart';

void main() {
  final core = MihrabCore.instance;
  Object? read(String name) => jsonDecode(File('assets/data/$name').readAsStringSync());

  test('adhkar groups, chapter and search', () {
    core.call({'action': 'adhkar_load', 'data': read('adhkar.json')});
    final groups = core.call({'action': 'adhkar_groups'}) as List;
    expect(groups.length, 4);
    final morning = (groups[0]['categories'] as List).first['chapters'][0];
    final chapter = core.call({'action': 'adhkar_chapter', 'id': morning['id']}) as Map;
    expect((chapter['entries'] as List).length, morning['entries']);
    final hits = core.call({'action': 'adhkar_search', 'query': 'سبحان الله وبحمده', 'limit': 5}) as List;
    expect(hits, isNotEmpty);
    expect('${hits.first['text']}', contains('سُبْحَانَ'));
  });

  test('sync loads a phone id and rejects a code that is not an invitation', () {
    final loaded = core.call({'action': 'sync_run', 'op': 'load', 'random': 'ab' * 24, 'nowMs': 1.0}) as Map;
    expect(jsonDecode(loaded['state'] as String)['phoneId'], 'ab' * 24);
    final out = core.call({
      'action': 'sync_run',
      'op': 'pair',
      'raw': 'not a code',
      'direction': 'phone-to-desktop',
      'groups': ['settings'],
      'nowMs': 2.0,
      'random': '00' * 48,
    }) as Map;
    expect(out['error']['message'], 'هذا الرمز ليس دعوة ربط من محراب.');
  });
}

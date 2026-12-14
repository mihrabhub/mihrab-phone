import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/nabra/tajweed/tajweed_engine.dart';

void main() {
  final data = TajweedData.fromJson(
    jsonDecode(File('assets/nabra/tajweed-hafs.json').readAsStringSync()) as Map<String, dynamic>,
    (jsonDecode(File('assets/quran/hafs-verses.json').readAsStringSync()) as List).cast<String>(),
  );
  final engine = TajweedEngine(data);
  final cases = jsonDecode(File('test/nabra/fixtures/tajweed.json').readAsStringSync()) as List;
  for (final c in cases) {
    test('answer ${c['lang']}: ${c['q']}', () {
      expect(jsonDecode(jsonEncode(engine.answer(c['q'] as String, lang: c['lang'] as String))), c['answer']);
    });
  }
}

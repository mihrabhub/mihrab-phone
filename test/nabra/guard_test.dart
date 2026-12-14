import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/nabra/contracts.dart';
import 'package:mihrab_native/nabra/guard/guard.dart';

const double _eps = 1e-6;

Json _loadJson(String relativePath) {
  final file = File(relativePath);
  return jsonDecode(file.readAsStringSync()) as Json;
}

void _expectDeepClose(dynamic actual, dynamic expected, String path) {
  if (expected == null) {
    expect(actual, isNull, reason: path);
    return;
  }
  if (expected is num) {
    expect(actual, isA<num>(), reason: path);
    expect(
      ((actual as num).toDouble() - expected.toDouble()).abs(),
      lessThanOrEqualTo(_eps),
      reason: '$path: actual=$actual expected=$expected',
    );
    return;
  }
  if (expected is Map) {
    expect(actual, isA<Map>(), reason: path);
    final actMap = actual as Map;
    expect(
      actMap.keys.toSet(),
      equals(expected.keys.toSet()),
      reason: '$path keys mismatch: actual=${actMap.keys} expected=${expected.keys}',
    );
    for (final k in expected.keys) {
      _expectDeepClose(actMap[k], expected[k], '$path.$k');
    }
    return;
  }
  if (expected is List) {
    expect(actual, isA<List>(), reason: path);
    final actList = actual as List;
    expect(actList.length, equals(expected.length), reason: '$path length');
    for (var i = 0; i < expected.length; i++) {
      _expectDeepClose(actList[i], expected[i], '$path[$i]');
    }
    return;
  }
  expect(actual, equals(expected), reason: path);
}

void main() {
  late GuardModelImpl model;
  late NabraGatesImpl gates;
  late NabraGuardImpl guard;

  setUpAll(() {
    final guardData = _loadJson('assets/guard/guard-data.json');
    model = GuardModelImpl();
    expect(model.ready, isFalse);
    model.load(guardData);
    expect(model.ready, isTrue);

    gates = const NabraGatesImpl();
    guard = NabraGuardImpl(
      model: model,
      lexiconFeats: [
        for (final f in (guardData['lexicon'] as Map)['feats'] as List) '$f',
      ],
      gates: gates,
    );
  });

  group('guard_model.json parity', () {
    final fixture = _loadJson('test/nabra/fixtures/guard_model.json');
    final cases = fixture['cases'] as List;

    test('all ${cases.length} cases match normalize, fnv, windows, lex', () {
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i] as Json;
        final text = c['text'] as String;
        final tag = 'guard_model[$i] "$text"';

        final expNorm = c['normalize'] as List;
        final pair = model.normalizePair(text);
        expect(pair.text, equals(expNorm[0]), reason: '$tag normalize[0]');
        expect(pair.nExpr, equals(expNorm[1]), reason: '$tag normalize[1]');
        expect(model.normalize(text), equals(expNorm[0]), reason: '$tag normalize()');

        expect(model.fnv(text), equals(c['fnv']), reason: '$tag fnv');

        final expWins = c['windows'] as List;
        final actWins = model.windowsWithCount(text);
        expect(actWins.length, equals(expWins.length), reason: '$tag windows.length');
        for (var j = 0; j < expWins.length; j++) {
          final w = expWins[j] as Json;
          expect(actWins[j].text, equals(w['text']), reason: '$tag windows[$j].text');
          expect(actWins[j].wc, equals(w['wc']), reason: '$tag windows[$j].wc');
        }
        expect(
          model.windowsOf(text),
          equals([for (final w in expWins) (w as Json)['text']]),
          reason: '$tag windowsOf()',
        );

        final expLex = c['lex'] as List;
        final actLex = model.lexFeatures(text);
        expect(actLex.length, equals(expLex.length), reason: '$tag lex.length');
        for (var j = 0; j < expLex.length; j++) {
          // generate.cjs called lexFeatures(t) with 1 arg, so JS Math.min(undefined, 3)/3 => NaN => JSON null at index 3.
          if (j == 3 && expLex[j] == null) continue;
          _expectDeepClose(actLex[j], expLex[j], '$tag lex[$j]');
        }
      }
    });
  });

  group('helpers.json parity', () {
    final fixture = _loadJson('test/nabra/fixtures/helpers.json');
    final cases = fixture['cases'] as List;

    test('all ${cases.length} cases match plainArabic, religiousRequest, prayerLanguage, tajweed', () {
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i] as Json;
        final text = c['text'] as String;
        final tag = 'helpers[$i] "$text"';

        expect(gates.plainArabic(text), equals(c['plainArabic']), reason: '$tag plainArabic');
        expect(
          gates.religiousRequest(text),
          equals(c['religiousRequest']),
          reason: '$tag religiousRequest',
        );
        expect(
          gates.prayerQuestionLanguage(text),
          equals(c['prayerLanguage']),
          reason: '$tag prayerLanguage',
        );
        _expectDeepClose(
          TajweedDetector.detect(text),
          c['tajweed'],
          '$tag tajweed',
        );
      }
    });
  });

  group('guard.json parity', () {
    final fixture = _loadJson('test/nabra/fixtures/guard.json');
    final cases = fixture['cases'] as List;
    final sessions = fixture['sessions'] as List;

    test('thresholds and replies match 100%', () {
      _expectDeepClose(
        NabraGuardImpl.thresholds,
        fixture['thresholds'],
        'thresholds',
      );
      final replies = fixture['reply'] as Json;
      for (final entry in replies.entries) {
        final lang = entry.key;
        final pair = entry.value as Json;
        expect(guard.reply(lang, locked: false), equals(pair['normal']), reason: 'reply($lang, false)');
        expect(guard.reply(lang, locked: true), equals(pair['locked']), reason: 'reply($lang, true)');
      }
    });

    test('all ${cases.length} single-turn cases match classify, decide, sanitize, manipRule, checkOutput', () {
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i] as Json;
        final text = c['text'] as String;
        final tag = 'guard.cases[$i] "$text"';

        expect(gates.tajweedDetect(text), equals(c['tajweed']), reason: '$tag tajweed');
        expect(
          gates.prayerQuestionLanguage(text) != null,
          equals(c['prayer']),
          reason: '$tag prayer',
        );
        expect(
          gates.religiousRequest(text),
          equals(c['religiousRequest']),
          reason: '$tag religiousRequest',
        );
        _expectDeepClose(model.classify(text), c['classify'], '$tag classify');
        _expectDeepClose(guard.decide(text).raw, c['out'], '$tag decide');
        _expectDeepClose(
          guard.decide(text, sanitizeOfftopic: true).raw,
          c['sanitize'],
          '$tag sanitize',
        );
        expect(guard.manipRule(text), equals(c['manipRule']), reason: '$tag manipRule');
        _expectDeepClose(
          guard.checkOutput(text),
          c['checkOutput'],
          '$tag checkOutput',
        );
      }
    });

    test('all ${sessions.length} multi-turn sessions match session, chat, chatExternal', () {
      for (var i = 0; i < sessions.length; i++) {
        final sCase = sessions[i] as Json;
        final turns = [for (final t in sCase['turns'] as List) '$t'];
        final expSession = sCase['session'] as List;
        final expChat = sCase['chat'] as List;
        final expChatExt = sCase['chatExternal'] as List;

        final s = guard.session();
        final c = guard.chatSession();
        final e = guard.chatSession();

        for (var tIdx = 0; tIdx < turns.length; tIdx++) {
          final turn = turns[tIdx];
          _expectDeepClose(
            s.check(turn).raw,
            expSession[tIdx],
            'sessions[$i].session[$tIdx] "$turn"',
          );
          _expectDeepClose(
            c.check(turn).raw,
            expChat[tIdx],
            'sessions[$i].chat[$tIdx] "$turn"',
          );
          _expectDeepClose(
            e.check(turn, isExternal: true, sanitizeOfftopic: true).raw,
            expChatExt[tIdx],
            'sessions[$i].chatExternal[$tIdx] "$turn"',
          );
        }
      }
    });
  });
}

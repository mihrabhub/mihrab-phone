import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/nabra/contracts.dart';
import 'package:mihrab_native/nabra/intent/intent.dart';

Json _readJson(String relativePath) =>
    jsonDecode(File(relativePath).readAsStringSync()) as Json;

class _HafsCorpus {
  _HafsCorpus()
      : surahs = (jsonDecode(
          File('assets/quran/hafs-surahs.json').readAsStringSync(),
        ) as List)
            .cast<Map<String, dynamic>>(),
        units = (jsonDecode(
          File('assets/quran/hafs-units.json').readAsStringSync(),
        ) as Map<String, dynamic>)
            .map(
          (k, v) => MapEntry(
            k,
            [
              for (final row in v as List)
                [(row as List)[0] as int, row[1] as int],
            ],
          ),
        );

  final List<Map<String, dynamic>> surahs;
  final Map<String, List<List<int>>> units;

  NabraReaderState readerState(String unit, int start, int end) =>
      _HafsReaderState(this, unit, start, end);
}

class _HafsReaderState implements NabraReaderState {
  _HafsReaderState(this._corpus, this.unit, this.first, this.last)
      : _chapters = [
          for (final s in _corpus.surahs)
            if ((s['start'] as int) <= last && (s['end'] as int) >= first) s,
        ];

  final _HafsCorpus _corpus;
  @override
  final String edition = 'hafs';
  @override
  final String unit;
  @override
  final int first;
  @override
  final int last;

  final List<Map<String, dynamic>> _chapters;

  @override
  String get identity => '$edition:$unit:$first:$last';

  List<List<int>> _ranges(String u) {
    if (u == 'surah') {
      return [
        for (final r in _corpus.surahs) [r['start'] as int, r['end'] as int],
      ];
    }
    return _corpus.units[u] ?? const [];
  }

  @override
  List<int>? bounds(String u, int id, {bool global = false}) {
    final rows = _ranges(u);
    final filtered = global
        ? rows
        : [
            for (final r in rows)
              if (r[0] <= last && r[1] >= first) r,
          ];
    final idx = id - 1;
    if (idx < 0 || idx >= filtered.length) return null;
    return filtered[idx];
  }

  @override
  ({int number, String name, int start, int end}) chapterAt(int index) {
    final c = _chapters.firstWhere(
      (s) => (s['start'] as int) <= index && index <= (s['end'] as int),
    );
    return (
      number: c['number'] as int,
      name: c['name'] as String,
      start: c['start'] as int,
      end: c['end'] as int,
    );
  }

  @override
  List<({int start, int end, int number})> rangeUnits(String u) {
    final rows = _ranges(u);
    final out = <({int start, int end, int number})>[];
    for (var i = 0; i < rows.length; i++) {
      final s = math.max(rows[i][0], first);
      final e = math.min(rows[i][1], last);
      if (s <= e) {
        out.add((start: s, end: e, number: i + 1));
      }
    }
    return out;
  }

  @override
  String surahName(int number) {
    if (number < 1 || number > _corpus.surahs.length) return '';
    return _corpus.surahs[number - 1]['name'] as String;
  }

  @override
  int verseNumber(int index) => index - chapterAt(index).start + 1;
}

void main() {
  final corpus = _HafsCorpus();
  const contextApi = NabraContextImpl();
  final intentApi = NabraIntentImpl();
  final surahCheckApi = SurahCheckImpl(readNumber: intentApi.readNumber);

  group('context.json parity', () {
    final fixture = _readJson('test/nabra/fixtures/context.json');
    final wirds = fixture['wirds'] as Map<String, dynamic>;
    final expectedScopes = fixture['scopes'] as Map<String, dynamic>;

    test('noState matches fixture', () {
      expect(contextApi.build(null), equals(fixture['noState']));
    });

    for (final entry in wirds.entries) {
      test('build scope ${entry.key} matches fixture', () {
        final w = entry.value as Map<String, dynamic>;
        final st = corpus.readerState(
          w['unit'] as String,
          w['first'] as int,
          w['last'] as int,
        );
        final built = contextApi.build(
          st,
          options: {
            'listening': {'first': st.first, 'last': st.last},
          },
        );
        expect(built, equals(expectedScopes[entry.key]));
      });
    }

    final queries = (fixture['queries'] as List).cast<Map<String, dynamic>>();
    for (var i = 0; i < queries.length; i++) {
      final q = queries[i];
      test('query #$i (${q['wird']} ${q['args']}) matches fixture', () {
        final scope = expectedScopes[q['wird']] as Json;
        final args = q['args'] as Json;
        final expectedOut = q['out'] as Json;
        Json actualOut;
        try {
          actualOut = contextApi.query(scope, args);
        } on ArgumentError catch (e) {
          actualOut = {'error': '${e.message}'};
        }
        expect(actualOut, equals(expectedOut));
      });
    }
  });

  group('surah_check.json parity', () {
    final fixture = _readJson('test/nabra/fixtures/surah_check.json');

    test('version and limits match fixture', () {
      expect(SurahCheckImpl.version, equals(fixture['version']));
      expect(SurahCheckImpl.limitsJson, equals(fixture['limits']));
    });

    final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();
    test('all ${cases.length} surah_check cases match fixture', () {
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i];
        final actual = surahCheckApi.check(
          c['text'] as String,
          c['lang'] as String,
        );
        expect(
          actual,
          equals(c['out']),
          reason: 'case #$i: lang=${c['lang']} text=${c['text']}',
        );
      }
    });
  });

  group('dsl_guide.json parity', () {
    final fixture = _readJson('test/nabra/fixtures/dsl_guide.json');

    test('version, text, and examples match fixture', () {
      expect(NabraDslGuide.version, equals(fixture['version']));
      expect(NabraDslGuide.text, equals(fixture['text']));
      expect(NabraDslGuide.examples(), equals(fixture['examples']));
    });
  });

  group('intent_helpers.json parity', () {
    final contextFixture = _readJson('test/nabra/fixtures/context.json');
    final scopes = contextFixture['scopes'] as Map<String, dynamic>;
    final fixture = _readJson('test/nabra/fixtures/intent_helpers.json');
    final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

    test('all ${cases.length} intent_helpers cases match fixture', () {
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i];
        final fn = c['fn'] as String;
        final input = c['in'] as String;
        dynamic actual;
        switch (fn) {
          case 'normalize':
            actual = intentApi.normalize(input);
          case 'detectLanguage':
            actual = intentApi.detectLanguage(input);
          case 'durations':
            actual = intentApi.durations(input);
          case 'readNumber':
            actual = intentApi.readNumber(input);
          case 'resolveSurahName':
            actual = intentApi.resolveSurahName(
              input,
              scopes[c['wird']] as Json,
            );
          default:
            fail('Unknown helper fn: $fn');
        }
        expect(
          actual,
          equals(c['out']),
          reason: 'case #$i: fn=$fn in="$input"',
        );
      }
    });
  });

  group('intent.json parity', () {
    final contextFixture = _readJson('test/nabra/fixtures/context.json');
    final scopes = contextFixture['scopes'] as Map<String, dynamic>;
    final fixture = _readJson('test/nabra/fixtures/intent.json');
    final cases = (fixture['cases'] as List).cast<Map<String, dynamic>>();

    test('version and irSchema match fixture', () {
      expect(NabraIntentImpl.version, equals(fixture['version']));
      expect(NabraIntentImpl.irSchema, equals(fixture['irSchema']));
    });

    test('all ${cases.length} intent cases match fixture', () async {
      for (var i = 0; i < cases.length; i++) {
        final c = cases[i];
        final wird = c['wird'] as String;
        final text = c['text'] as String;
        final validity = c['validate'] as String;
        final scope = scopes[wird] as Json;

        Future<NabraValidation> validate(String code) async =>
            validity == 'valid'
                ? const NabraValidation(true)
                : NabraValidation(false, 'stub: rejected ${code.length}');

        final reply = await intentApi.respond(
          text,
          NabraIntentContext(
            scope: scope,
            validate: validate,
            pending: null,
            uiLanguage: 'ar',
          ),
        );
        expect(
          reply?.raw,
          equals(c['reply']),
          reason: 'reply mismatch case #$i ($wird, $validity): "$text"',
        );

        final expectedFollow = c['follow'] as Map<String, dynamic>?;
        if (reply != null &&
            reply.kind == 'clarify' &&
            reply.pending != null &&
            reply.suggestions.isNotEmpty) {
          final s = reply.suggestions.first;
          final t = s is String
              ? s
              : ((s as Map)['text'] ?? s['label'] ?? '$s').toString();
          final followReply = await intentApi.respond(
            t,
            NabraIntentContext(
              scope: scope,
              validate: validate,
              pending: reply.pending,
              uiLanguage: 'ar',
            ),
          );
          expect(
            {'text': t, 'reply': followReply?.raw},
            equals(expectedFollow),
            reason: 'follow mismatch case #$i ($wird, $validity): "$text" -> "$t"',
          );
        } else {
          expect(
            expectedFollow,
            isNull,
            reason: 'expected follow case #$i ($wird, $validity): "$text"',
          );
        }

        final actualIr = intentApi.toIR(text, scope);
        expect(
          actualIr,
          equals(c['ir']),
          reason: 'toIR mismatch case #$i ($wird): "$text"',
        );
      }
    });
  });
}

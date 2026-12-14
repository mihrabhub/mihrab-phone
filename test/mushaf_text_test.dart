// The Mushaf engine against the source data: every page, split into tajweed colour runs by the real Rust core,
// reproduces the source text letter for letter; the pages cover every verse once in both riwayat; a wird range
// is opened and clipped like QuranReaderModel.open.
// Run with MIHRAB_NATIVE_LIB pointing at mihrab_native.dll (cargo build output).
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/screens/mushaf_engine.dart';

QuranCorpus _corpus(String riwaya) {
  dynamic read(String part) => jsonDecode(File('assets/quran/$riwaya-$part.json').readAsStringSync());
  return QuranCorpus(
    riwaya,
    (read('verses') as List).cast<String>(),
    [for (final s in read('surahs') as List) (s as Map).cast<String, dynamic>()],
    {
      for (final e in (read('units') as Map).entries)
        e.key as String: [for (final u in e.value as List) (u as List).cast<int>()],
    },
    read('layout') as List,
  );
}

String _rowText(PageRow row) => (row[2] as List).map((r) => (r as List)[0] as String).join();

void main() {
  for (final riwaya in ['hafs', 'warsh']) {
    final corpus = _corpus(riwaya);
    final builder = MushafPageBuilder(corpus);
    final marks = riwaya == 'hafs' ? CoreMarks(corpus.verses) : null;
    final pageCount = corpus.units['page']!.length;
    ReaderPage whole(int n) {
      final src = corpus.sourcePage(n);
      return ReaderPage(n, src[0], src[1]);
    }

    test('$riwaya: verse lines reproduce the layout letter for letter, with tajweed marks', () {
      final failures = <int>[];
      for (var n = 1; n <= pageCount; n++) {
        final raw = corpus.layoutOf(n);
        if (raw == null) continue;
        final rows = builder.build(whole(n), marks == null ? (_) => const [] : marks.call);
        final lines = [for (final r in rows) if (r[0] == rowLine) _rowText(r)];
        final expected = [
          for (final item in raw)
            if (item is List)
              item.map((s) {
                final seg = (s as List).cast<int>();
                return corpus.verses[seg[0]].substring(seg[1], seg[2].clamp(seg[1], corpus.verses[seg[0]].length));
              }).join(' '),
        ];
        if (lines.join('\n') != expected.join('\n')) failures.add(n);
      }
      expect(failures, isEmpty);
    });

    test('$riwaya: the pages cover every verse', () {
      final covered = List<bool>.filled(corpus.verses.length, false);
      for (var n = 1; n <= pageCount; n++) {
        final p = whole(n);
        for (var v = p.start; v <= p.end; v++) {
          covered[v] = true;
        }
      }
      expect([for (var v = 0; v < covered.length; v++) if (!covered[v]) v], isEmpty);
    });

    test('$riwaya: page 1 opens Al-Fatiha with its title', () {
      final rows = builder.build(whole(1), (_) => const []);
      expect(_rowText(rows.first), 'سورة الفاتحة');
      final firstLine = rows.firstWhere((r) => r[0] == rowLine);
      expect(_rowText(firstLine), startsWith(corpus.verses[0].split(' ').first));
    });
  }

  test('a hizb range is clipped at its bounds and hides the verses outside it', () {
    final corpus = _corpus('hafs');
    final range = openRange(corpus, {'unit': 'hizb', 'startNumber': 2, 'endNumber': 2});
    expect(range.start, corpus.units['hizb']![1][0]);
    expect(range.end, corpus.units['hizb']![1][1]);
    expect(range.pages.first.start, range.start);
    expect(range.pages.last.end, range.end);
    final first = range.pages.first;
    final rows = MushafPageBuilder(corpus).build(first, (_) => const []);
    final hidden = [
      for (final r in rows)
        if (r[0] == rowLine)
          for (final run in r[2] as List)
            if ((run as List)[2] == -2) run,
    ];
    if (corpus.sourcePage(first.number)[0] < first.start) expect(hidden, isNotEmpty);
    expect(resumeIndex(range, {'surah': 2, 'ayah': 100}), isNotNull);
    expect(resumeIndex(range, {'surah': 1, 'ayah': 1}), isNull);
  });

  test('the basmala ornament is stretched with kashida like stretchBasmala', () {
    final basmala = stretchBasmala('بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ', false);
    expect(basmala, contains('ـــــــ'));
    expect(basmala.replaceAll('ـ', ''), 'بِسۡمِ ٱللَّهِ ٱلرَّحۡمَٰنِ ٱلرَّحِيمِ');
  });
}

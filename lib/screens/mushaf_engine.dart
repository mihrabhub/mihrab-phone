// The Mushaf engine, ported from mihrab-phone/src/ui/quran-reader-model.js and quran-reader.js:
//  * QuranCorpus: one riwaya (Hafs or Warsh) - verses, surahs, units, KFGQPC page layout.
//  * openRange / resumeIndex: the wird's range and its pages, clipped at the wird's bounds (QuranReaderModel).
//  * MushafPageBuilder: the rows of a page exactly like renderFixedPage / renderPage: verse lines from the
//    layout, surah titles and basmalas as ornaments, verses outside the wird kept in place but hidden.
//  * PageLayout: the fixed 15-row grid, each line fitted and justified like `.quran-reader-fixed-line`,
//    with verse hit-testing and selection boxes for the ayah bar.
// Tajweed marks come from the Rust core (tajweed_at) in a background isolate; each mark carries the colour slot
// of the three reader tones (bright, daylight, ivory) exactly as getTajweedColorMap maps the rules.
import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/mihrab_core.dart';
import '../theme.dart';
import 'mushaf_reader_ui.dart';

// ---------------------------------------------------------------------------------------------------------
// Corpus

class QuranCorpus {
  QuranCorpus(this.riwaya, this.verses, this.surahs, this.units, this.layout);
  final String riwaya;
  final List<String> verses;
  final List<Map<String, dynamic>> surahs; // {number, name, basmala, start, end}
  final Map<String, List<List<int>>> units; // page, juz, hizb, rub, surah -> [start, end]
  final List<dynamic> layout; // per page: rows, or null (pages 1 and 2)

  static final Map<String, Future<QuranCorpus>> _loads = {};

  static Future<QuranCorpus> load(String riwaya) => _loads.putIfAbsent(riwaya, () async {
        Future<dynamic> read(String part) async =>
            jsonDecode(await rootBundle.loadString('assets/quran/$riwaya-$part.json'));
        final r = await Future.wait([read('verses'), read('surahs'), read('units'), read('layout')]);
        return QuranCorpus(
          riwaya,
          (r[0] as List).cast<String>(),
          [for (final s in r[1] as List) (s as Map).cast<String, dynamic>()],
          {
            for (final e in (r[2] as Map).entries)
              e.key as String: [for (final u in e.value as List) (u as List).cast<int>()],
          },
          r[3] as List,
        );
      });

  String get fontFamily => riwaya == 'warsh' ? 'Warsh' : 'Hafs';

  Map<String, dynamic> surah(int number) => surahs[number - 1];

  Map<String, dynamic>? surahAt(int index) {
    var lo = 0, hi = surahs.length - 1;
    while (lo <= hi) {
      final mid = (lo + hi) >> 1;
      final s = surahs[mid];
      if (index < (s['start'] as int)) {
        hi = mid - 1;
      } else if (index > (s['end'] as int)) {
        lo = mid + 1;
      } else {
        return s;
      }
    }
    return null;
  }

  ({int surah, int ayah})? reference(int index) {
    final s = surahAt(index);
    return s == null ? null : (surah: s['number'] as int, ayah: index - (s['start'] as int) + 1);
  }

  List<dynamic>? layoutOf(int page) => page - 1 < layout.length ? layout[page - 1] as List? : null;

  /// The verses a page prints (QuranReaderModel.open sourcePages): from the layout when the page has one.
  List<int> sourcePage(int number) {
    final lines = layoutOf(number)?.whereType<List>().toList();
    if (lines != null && lines.isNotEmpty) {
      return [(lines.first.first as List)[0] as int, (lines.last.last as List)[0] as int];
    }
    return units['page']![number - 1];
  }
}

// ---------------------------------------------------------------------------------------------------------
// Model (quran-reader-model.js)

class ReaderPage {
  const ReaderPage(this.number, this.start, this.end);
  final int number, start, end;
}

class ReaderRange {
  ReaderRange(this.start, this.end, this.pages, this.surahs);
  final int start, end;
  final List<ReaderPage> pages;
  final List<Map<String, dynamic>> surahs;

  int pageIndexAt(int verse) {
    for (var i = 0; i < pages.length; i++) {
      if (pages[i].start <= verse && verse <= pages[i].end) return i;
    }
    return verse < start ? 0 : pages.length - 1;
  }
}

ReaderRange openRange(QuranCorpus c, Map assignment) {
  final pageCount = c.units['page']!.length;
  final sourcePages = [for (var i = 1; i <= pageCount; i++) c.sourcePage(i)];
  final unit = '${assignment['unit']}';
  // 'verse': startNumber / endNumber are verse indices themselves (today's review, to the verse).
  final ranges = unit == 'page' ? sourcePages : unit == 'verse' ? null : c.units[unit];
  final sn = (assignment['startNumber'] as num?)?.toInt() ?? 0;
  final en = (assignment['endNumber'] as num?)?.toInt() ?? 0;
  if (unit == 'verse') {
    if (sn > en) throw 'حدود الورد غير متاحة لهذه الرواية.';
  } else if (ranges == null || sn < 1 || en > ranges.length || sn > en || ranges[sn - 1][0] > ranges[en - 1][1]) {
    throw 'حدود الورد غير متاحة لهذه الرواية.';
  }
  final start = unit == 'verse' ? sn : ranges![sn - 1][0], end = unit == 'verse' ? en : ranges![en - 1][1];
  final pages = <ReaderPage>[
    for (var i = 0; i < sourcePages.length; i++)
      if (sourcePages[i][0] <= end &&
          sourcePages[i][1] >= start &&
          (unit != 'page' || (i + 1 >= sn && i + 1 <= en)))
        ReaderPage(i + 1, math.max(sourcePages[i][0], start), math.min(sourcePages[i][1], end)),
  ];
  final surahs = [for (final s in c.surahs) if ((s['start'] as int) <= end && (s['end'] as int) >= start) s];
  if (pages.isEmpty || pages.first.start != start || pages.last.end != end) {
    throw 'تعذر مطابقة صفحات المصحف مع حدود الورد.';
  }
  return ReaderRange(start, end, pages, surahs);
}

/// QuranReaderModel.resume: the verse a saved mark points to, when it lies inside the range.
int? resumeIndex(ReaderRange range, Map? mark) {
  if (mark == null) return null;
  final surahNo = (mark['surah'] as num?)?.toInt();
  final ayah = (mark['ayah'] as num?)?.toInt();
  if (surahNo == null || ayah == null || ayah < 1) return null;
  for (final s in range.surahs) {
    if (s['number'] != surahNo) continue;
    final index = (s['start'] as int) + ayah - 1;
    if (index <= (s['end'] as int) && index >= range.start && index <= range.end) return index;
  }
  return null;
}

/// quran-reader.js stretchBasmala: a calligraphic kashida in the basmala ornament.
String stretchBasmala(String raw, bool opening) {
  if (raw.isEmpty) return '';
  final k1 = opening ? 'ـــــ' : 'ـــــــ';
  final k2 = opening ? 'ــــ' : 'ـــــ';
  final k3 = opening ? 'ـــــ' : 'ـــــــ';
  return raw
      .replaceFirstMapped(RegExp('(س[ْۡ]?)(م)'), (m) => '${m[1]}$k1${m[2]}')
      .replaceFirstMapped(RegExp('(ح[ْۡ]?)(م)'), (m) => '${m[1]}$k2${m[2]}')
      .replaceFirstMapped(RegExp('(حِ?ي)(م)'), (m) => '${m[1]}$k3${m[2]}');
}

// ---------------------------------------------------------------------------------------------------------
// Tajweed tones (quran-reader.js getTajweedColorMap, quran-reader.css --tajweed-*)

enum TajweedTone { bright, daylight, ivory }

const tajweedColors = {
  TajweedTone.daylight: [
    Color(0xFF922442), Color(0xFF484F5B), Color(0xFF006923), Color(0xFF00616C),
    Color(0xFF70198B), Color(0xFFA02A00), Color(0xFF003FB0),
  ],
  TajweedTone.bright: [
    Color(0xFFFF8AAB), Color(0xFF69D9FF), Color(0xFF66E9A3), Color(0xFFC7A3FF),
    Color(0xFFFFB471), Color(0xFFFF78E3), Color(0xFF96B5FF),
  ],
  TajweedTone.ivory: [
    Color(0xFF922442), Color(0xFF9CA3AF), Color(0xFF009933), Color(0xFF7E22CE),
    Color(0xFFCC0000), Color(0xFFEA580C), Color(0xFF0066CC),
  ],
};

/// The legend of each tone (quran-reader.js syncLegend; '' = no entry).
const tajweedLegend = {
  TajweedTone.bright: ['التفخيم والترقيق', 'علاقات الحروف', 'النون والتنوين', 'الميم الساكنة', 'المشددتان', 'المد', 'القلقلة'],
  TajweedTone.daylight: ['', 'الإدغام والإخفاء', 'النون والتنوين', 'الميم الساكنة', 'المشددتان', 'المد المتصل والمنفصل واللازم', 'القلقلة'],
  TajweedTone.ivory: ['', 'الإدغام الكامل', 'الإدغام والإخفاء', 'الميم الساكنة', 'المد اللازم الكلمي المثقل', 'المد الجائز المنفصل', 'القلقلة'],
};

/// Which tone a reader palette uses: ivory paper, else bright ink on a dark page, else daylight
/// (updateTajweedPalette: ink luminance > 138).
TajweedTone toneOf(MushafPaperTheme theme, MushafPaperPalette paper) {
  if (theme == MushafPaperTheme.ivory) return TajweedTone.ivory;
  final c = paper.ink;
  final lum = (c.r * 255) * .213 + (c.g * 255) * .715 + (c.b * 255) * .072;
  return lum > 138 ? TajweedTone.bright : TajweedTone.daylight;
}

// Rule family -> topic (the reader's seven tajweed topics).
const _familyTopic = {
  'tafkhim': 0, 'ra': 0, 'lam': 0, 'letters': 1, 'hafs': 1, 'noon': 2, 'meem': 3,
  'ghunna': 4, 'madd': 5, 'qalqala': 6,
};

int _ivoryRule(String name) {
  const patterns = [
    (1, r'[إا]دغام.*الكامل'),
    (3, r'الميم الساكنة|[إا]خفاء الشفوي'),
    (2, r'[إا]دغام|[إا]خفاء|غنة|المشدد[ةت]'),
    (4, r'المد اللازم|المد المشبع'),
    (5, r'المد (الجائز|العارض)'),
    (6, r'القلقلة'),
  ];
  for (final (color, p) in patterns) {
    if (RegExp(p).hasMatch(name)) return color;
  }
  return -1;
}

bool _daylightRule(int topic, String name) {
  if (topic == 0 || RegExp(r'^الإظهار|^إظهار').hasMatch(name)) return false;
  return topic != 5 || RegExp(r'^المد (الواجب|الجائز|اللازم)').hasMatch(name);
}

/// Tajweed marks of a verse from the core: [start, end, brightSlot, daylightSlot, ivorySlot] (-1 = uncoloured).
class CoreMarks {
  CoreMarks(this.verses);
  final List<String> verses;
  final Map<int, List<List<int>>> _marks = {};
  final Map<String, List<int>> _slots = {};

  List<List<int>> call(int verse) => _marks.putIfAbsent(verse, () {
        final core = MihrabCore.instance;
        final ref = core.call({'action': 'quran_reference', 'edition': 'hafs', 'index': verse}) as Map;
        final result = core.call({
          'action': 'tajweed_at',
          'edition': 'hafs',
          'surah': ref['surah'],
          'ayah': ref['ayah'],
          'text': verses[verse],
        }) as Map;
        final marks = [
          for (final r in result['rules'] as List)
            if (r['startUtf16'] is int && r['endUtf16'] is int)
              [
                r['startUtf16'] as int,
                r['endUtf16'] as int,
                ..._slots.putIfAbsent(r['id'] as String, () {
                  final rule = core.call({'action': 'tajweed_rule', 'query': r['id']}) as Map;
                  final topic = _familyTopic[rule['family']] ?? 1;
                  final name = '${(rule['names'] as Map?)?['ar'] ?? ''}';
                  return [topic, _daylightRule(topic, name) ? topic : -1, _ivoryRule(name)];
                }),
              ],
        ]..sort((x, y) => x[0].compareTo(y[0]));
        return marks;
      });
}

// ---------------------------------------------------------------------------------------------------------
// Page rows

/// A run: [text, slots, verse]. slots = [bright, daylight, ivory] tajweed slots (-1 plain), verse = -1 for a
/// separator. A hidden run (verse outside the wird) keeps its place and paints nothing (verse = -2).
typedef Run = List<Object>;

const rowLine = 0, rowTitle = 1, rowBasmala = 2;
const _plain = [-1, -1, -1];

/// A row: [kind, flags, runs]. flags bit 0 = hidden ornament, bit 1 = surah's last line (centred).
typedef PageRow = List<Object>;

class MushafPageBuilder {
  MushafPageBuilder(this.corpus);
  final QuranCorpus corpus;

  static const _openingWordsPerLine = {1: 5, 2: 6};

  void _segmentRuns(List<Run> runs, int verse, int start, int end, List<List<int>> marks) {
    final text = corpus.verses[verse];
    end = end.clamp(0, text.length);
    var cursor = start;
    for (final m in marks) {
      if (m[1] <= cursor || m[0] >= end) continue;
      final a = m[0] < cursor ? cursor : m[0];
      final b = m[1] > end ? end : m[1];
      if (a > cursor) runs.add([text.substring(cursor, a), _plain, verse]);
      if (b > a) runs.add([text.substring(a, b), [m[2], m[3], m[4]], verse]);
      cursor = b;
    }
    if (cursor < end) runs.add([text.substring(cursor, end), _plain, verse]);
  }

  List<PageRow> build(ReaderPage page, List<List<int>> Function(int verse) marksFor) {
    final raw = corpus.layoutOf(page.number);
    return raw != null ? _fixed(page, raw, marksFor) : _opening(page, marksFor);
  }

  /// renderFixedPage: every source row in its slot.
  List<PageRow> _fixed(ReaderPage page, List<dynamic> raw, List<List<int>> Function(int) marksFor) {
    final out = <PageRow>[];
    for (final item in raw) {
      if (item is int) {
        final s = corpus.surah(item.abs());
        final hidden = (s['start'] as int) < page.start || (s['start'] as int) > page.end;
        out.add(item < 0
            ? [rowTitle, hidden ? 1 : 0, <Run>[['سورة ${s['name']}', _plain, -1]]]
            : [rowBasmala, hidden ? 1 : 0, <Run>[[stretchBasmala('${s['basmala']}', false), _plain, -1]]]);
        continue;
      }
      final segs = [for (final seg in item as List) (seg as List).cast<int>()];
      final runs = <Run>[];
      for (var i = 0; i < segs.length; i++) {
        final [v, from, to] = segs[i];
        if (i > 0) runs.add([' ', _plain, -1]);
        if (v < page.start || v > page.end) {
          runs.add([corpus.verses[v].substring(from, to.clamp(from, corpus.verses[v].length)), _plain, -2]);
        } else {
          _segmentRuns(runs, v, from, to, marksFor(v));
        }
      }
      final last = segs.last;
      final s = corpus.surahAt(last[0])!;
      final isLast = last[0] == s['end'] && last[2] == corpus.verses[last[0]].length;
      out.add([rowLine, isLast ? 2 : 0, runs]);
    }
    return out;
  }

  /// renderPage for the opening pages (Al-Fatiha, Al-Baqarah 1-5): title, basmala, then the verses flowed.
  List<PageRow> _opening(ReaderPage page, List<List<int>> Function(int) marksFor) {
    final out = <PageRow>[];
    final perLine = _openingWordsPerLine[page.number] ?? 6;
    for (final s in corpus.surahs) {
      final first = math.max(s['start'] as int, page.start), last = math.min(s['end'] as int, page.end);
      if (first > last) continue;
      if (first == s['start']) {
        out.add([rowTitle, 0, <Run>[['سورة ${s['name']}', _plain, -1]]]);
        if ('${s['basmala']}'.isNotEmpty) {
          out.add([rowBasmala, 0, <Run>[[stretchBasmala('${s['basmala']}', true), _plain, -1]]]);
        }
      }
      var line = <Run>[];
      var words = 0;
      for (var v = first; v <= last; v++) {
        final text = corpus.verses[v];
        var from = 0;
        while (from < text.length) {
          var to = text.indexOf(' ', from);
          if (to < 0) to = text.length;
          if (line.isNotEmpty) line.add([' ', _plain, -1]);
          _segmentRuns(line, v, from, to, marksFor(v));
          words++;
          from = to + 1;
          if (words == perLine) {
            out.add([rowLine, 0, line]);
            line = [];
            words = 0;
          }
        }
      }
      if (line.isNotEmpty) out.add([rowLine, 2, line]);
    }
    return out;
  }
}

// ---------------------------------------------------------------------------------------------------------
// Background preparation

void _workerMain(List<Object> args) {
  final reply = args[0] as SendPort;
  final corpus = QuranCorpus(
    args[1] as String,
    (args[2] as List).cast<String>(),
    [for (final s in args[3] as List) (s as Map).cast<String, dynamic>()],
    {for (final e in (args[4] as Map).entries) e.key as String: [for (final u in e.value as List) (u as List).cast<int>()]},
    args[5] as List,
  );
  final builder = MushafPageBuilder(corpus);
  final marks = corpus.riwaya == 'hafs' ? CoreMarks(corpus.verses) : null;
  final inbox = ReceivePort();
  reply.send(inbox.sendPort);
  inbox.listen((message) {
    final m = message as List;
    final page = ReaderPage(m[0] as int, m[1] as int, m[2] as int);
    try {
      reply.send([m[0], m[1], m[2], builder.build(page, marks == null ? (_) => const [] : marks.call)]);
    } catch (e) {
      reply.send([m[0], m[1], m[2], null]);
    }
  });
}

/// Prepares the rows of pages (with tajweed marks) off the UI thread; plain rows are available at once.
class MushafPages {
  MushafPages._(this.corpus, this._toWorker, this._isolate) : _plain = MushafPageBuilder(corpus);

  final QuranCorpus corpus;
  final SendPort _toWorker;
  final Isolate _isolate;
  final MushafPageBuilder _plain;
  final Map<String, List<PageRow>> _ready = {};
  final Set<String> _pending = {};
  final _changed = StreamController<int>.broadcast();

  Stream<int> get changes => _changed.stream;

  static String _key(ReaderPage p) => '${p.number}:${p.start}:${p.end}';

  static Future<MushafPages> start(QuranCorpus corpus) async {
    final port = ReceivePort();
    final isolate = await Isolate.spawn(_workerMain, [
      port.sendPort, corpus.riwaya, corpus.verses, corpus.surahs, corpus.units, corpus.layout,
    ]);
    final events = port.asBroadcastStream();
    final toWorker = await events.first as SendPort;
    final pages = MushafPages._(corpus, toWorker, isolate);
    events.listen((message) {
      final m = message as List;
      final key = '${m[0]}:${m[1]}:${m[2]}';
      pages._pending.remove(key);
      if (m[3] != null) {
        pages._ready[key] = (m[3] as List).cast<PageRow>();
        pages._changed.add(m[0] as int);
      }
    });
    return pages;
  }

  List<PageRow>? ready(ReaderPage p) => _ready[_key(p)];
  List<PageRow> plain(ReaderPage p) => _plain.build(p, (_) => const []);

  /// Drops prepared rows of pages outside [keep] (page numbers): the map no longer grows while reading.
  void trim(Set<int> keep) {
    _ready.removeWhere((k, _) => !keep.contains(int.parse(k.split(':').first)));
  }

  void prepare(ReaderPage p) {
    final key = _key(p);
    if (_ready.containsKey(key) || _pending.contains(key)) return;
    _pending.add(key);
    _toWorker.send([p.number, p.start, p.end]);
  }

  void dispose() {
    _isolate.kill(priority: Isolate.immediate);
    _changed.close();
  }
}

// ---------------------------------------------------------------------------------------------------------
// Layout, painting and hit-testing

class LayoutLine {
  LayoutLine(this.painter, this.offset, this.scale, this.verses);
  final TextPainter painter;
  final Offset offset;
  final double scale;
  final List<(int verse, int from, int to)> verses; // character ranges of each verse in the painter's text
}

class LayoutOrnament {
  LayoutOrnament(this.painter, this.rect, this.kind, this.scaleX);
  final TextPainter painter;
  final Rect rect;
  final int kind;
  final double scaleX;
}

/// One page laid out once (the 15-row grid of `.quran-reader-fixed-grid`).
class PageLayout {
  PageLayout._(this.size, this.lines, this.ornaments, this.paper);
  final Size size;
  final List<LayoutLine> lines;
  final List<LayoutOrnament> ornaments;
  final MushafPaperPalette paper;

  static TextStyle _base(String font, double size, Color ink, {double height = 1.45, double spacing = 0}) =>
      TextStyle(fontFamily: font, fontSize: size, color: ink, height: height, wordSpacing: spacing);

  static TextSpan _span(List<Run> runs, TextStyle base, Color hidden, List<Color>? colors, int tone) => TextSpan(
        style: base,
        children: [
          for (final r in runs)
            TextSpan(
              text: r[0] as String,
              style: r[2] == -2
                  ? TextStyle(color: hidden)
                  : colors != null && (r[1] as List)[tone] as int >= 0
                      ? TextStyle(color: colors[(r[1] as List)[tone] as int])
                      : null,
            ),
        ],
      );

  static List<(int, int, int)> _verseRanges(List<Run> runs) {
    final verses = <(int, int, int)>[];
    var at = 0;
    for (final r in runs) {
      final len = (r[0] as String).length;
      final v = r[2] as int;
      if (v >= 0) {
        if (verses.isNotEmpty && verses.last.$1 == v && verses.last.$3 == at) {
          verses[verses.length - 1] = (v, verses.last.$2, at + len);
        } else {
          verses.add((v, at, at + len));
        }
      }
      at += len;
    }
    return verses;
  }

  /// The opening pages (renderPage `.quran-reader-opening`): title and basmala, then the verses as one centred
  /// paragraph (`text-align: center`, line-height 1.55), its type size fitted to the circle like pageMetrics.
  static PageLayout _opening(List<PageRow> rows, Size size, String font, MushafPaperPalette paper,
      List<Color>? tajweed, TajweedTone tone) {
    final w = size.width, h = size.height;
    final runs = <Run>[];
    final heads = <PageRow>[];
    for (final row in rows) {
      if (row[0] != rowLine) {
        heads.add(row);
        continue;
      }
      if (runs.isNotEmpty) runs.add([' ', const [-1, -1, -1], -1]);
      runs.addAll((row[2] as List).cast<Run>());
    }
    TextPainter paragraph(double fontSize) => TextPainter(
          text: _span(runs, _base(font, fontSize, paper.ink, height: 1.55), const Color(0x00000000), tajweed, tone.index),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: w);
    TextPainter head(PageRow row, double fontSize) {
      final title = row[0] == rowTitle;
      return TextPainter(
        text: TextSpan(
          text: title ? '❖   ${(row[2] as List).first[0]}   ❖' : (row[2] as List).first[0] as String,
          style: title
              ? TextStyle(fontFamily: kFontDisplay, fontSize: fontSize, color: paper.accent, height: 1.35, fontWeight: FontWeight.w700)
              : _base(font, fontSize, paper.ink, height: 1.4),
        ),
        textDirection: TextDirection.rtl,
        maxLines: 1,
      )..layout();
    }

    // The largest type size whose block fits the page.
    var lo = 8.0, hi = 120.0; // no fixed cap: a tablet page fits a larger block
    for (var i = 0; i < 14; i++) {
      final mid = (lo + hi) / 2;
      final p = paragraph(mid);
      var total = p.height;
      var fits = p.width <= w + .5;
      p.dispose();
      for (final r in heads) {
        final hp = head(r, mid);
        total += hp.height * 1.12;
        if (hp.width * (r[0] == rowBasmala ? 1.12 : 1) > w) fits = false;
        hp.dispose();
      }
      if (fits && total <= h * .96) {
        lo = mid;
      } else {
        hi = mid;
      }
    }
    final fontSize = lo;
    final body = paragraph(fontSize);
    final headPainters = [for (final r in heads) (r, head(r, fontSize))];
    var total = body.height;
    for (final (_, p) in headPainters) {
      total += p.height * 1.12;
    }
    var y = (h - total) / 2;
    final ornaments = <LayoutOrnament>[];
    for (final (row, p) in headPainters) {
      final title = row[0] == rowTitle;
      final width = title ? p.width + fontSize * 1.3 : p.width * 1.12;
      ornaments.add(LayoutOrnament(p, Rect.fromLTWH((w - width) / 2, y, width, p.height), row[0] as int, title ? 1 : 1.12));
      y += p.height * 1.12;
    }
    final line = LayoutLine(body, Offset((w - body.width) / 2, y), 1, _verseRanges(runs));
    return PageLayout._(size, [line], ornaments, paper);
  }

  static PageLayout build(
    List<PageRow> rows,
    Size size,
    String font,
    MushafPaperPalette paper, {
    required bool opening,
    List<Color>? tajweed,
    TajweedTone tone = TajweedTone.daylight,
  }) {
    if (opening) return _opening(rows, size, font, paper, tajweed, tone);
    final w = size.width, h = size.height;
    final count = opening ? math.max(rows.length, 9) : math.max(rows.length, 15);
    final slot = h / count;
    final lines = <LayoutLine>[];
    final ornaments = <LayoutOrnament>[];
    const transparent = Color(0x00000000);
    // Opening pages flow with one size for every line (renderPage's fitted type size).
    double? common;
    if (opening) {
      var widest = 1.0;
      for (final row in rows) {
        if (row[0] != rowLine) continue;
        final probe = TextPainter(
          text: _span(row[2] as List<Run>, _base(font, 24, paper.ink), transparent, null, 0),
          textDirection: TextDirection.rtl,
          maxLines: 1,
        )..layout();
        widest = math.max(widest, probe.width);
        probe.dispose();
      }
      common = math.min(24 * w * .9 / widest, slot / 1.75);
    }
    // Every fixed page: one type size for the whole page, the largest at which its widest line fits,
    // capped by the line slot so the 15 lines keep their places and marks never touch.
    // The width, not the height, limits the size: the font's spaces are wide, so the page is measured with
    // spaces narrowed by [tight] em and every line is justified back to the full width.
    final tight = !opening ? .22 : 0.0;
    var lineWidth = w;
    if (!opening) {
      var widest = 1.0;
      for (final row in rows) {
        if (row[0] != rowLine) continue;
        final probe = TextPainter(
          text: _span(row[2] as List<Run>, _base(font, 24, paper.ink, spacing: -24 * tight), transparent, null, 0),
          textDirection: TextDirection.rtl,
          maxLines: 1,
        )..layout();
        widest = math.max(widest, probe.width);
        probe.dispose();
      }
      common = math.min(23.5 * w / widest, slot * .62);
      // A wide page (landscape) is capped by its height: the lines keep the width the widest one needs at
      // that size, centred, instead of stretching their spaces across the whole page (desktop G mode).
      lineWidth = math.min(w, widest * common / 23.5);
    }
    final y0 = opening ? (h - slot * rows.length) / 2 : 0.0;
    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final kind = row[0] as int, flags = row[1] as int;
      final runs = row[2] as List<Run>;
      final top = y0 + slot * i;
      if (kind != rowLine) {
        if (flags & 1 == 1) continue; // ornament of a surah outside the wird
        final title = kind == rowTitle;
        final fontSize = title ? math.min(w * .0435, h * .041) : math.min(w * .041, h * .041);
        final text = title ? '❖   ${runs.first[0]}   ❖' : runs.first[0] as String;
        final painter = TextPainter(
          text: TextSpan(
            text: text,
            style: title
                ? TextStyle(fontFamily: kFontDisplay, fontSize: fontSize * .92, color: paper.accent, height: 1.35, fontWeight: FontWeight.w700)
                : _base(font, fontSize, paper.ink, height: 1.55),
          ),
          textDirection: TextDirection.rtl,
          maxLines: 1,
        )..layout();
        final rect = title
            ? Rect.fromLTWH(0, top + (slot - painter.height - fontSize * .2) / 2, w, painter.height + fontSize * .2)
            : Rect.fromCenter(center: Offset(w / 2, top + slot / 2), width: painter.width * 1.12, height: painter.height);
        ornaments.add(LayoutOrnament(painter, rect, kind, title ? 1 : 1.12));
        continue;
      }
      // .quran-reader-fixed-line: min(5.4cqw, 4.4cqh, fit) and justified unless it closes a surah.
      final probe = TextPainter(
        text: _span(runs, _base(font, 24, paper.ink, spacing: -24 * tight), transparent, null, 0),
        textDirection: TextDirection.rtl,
        maxLines: 1,
      )..layout();
      final width24 = math.max(1.0, probe.width);
      probe.dispose();
      final fontSize = common ?? math.min(math.min(w * .054, h * .044), 23.5 * w / width24);
      final natural = width24 * fontSize / 24;
      final gaps = runs.fold<int>(0, (n, r) => n + ' '.allMatches(r[0] as String).length);
      final centred = flags & 2 == 2 || opening && i == rows.length - 1;
      final spacing = -fontSize * tight + (!centred && gaps > 0 && lineWidth - natural > .5 ? (lineWidth - natural) / gaps : 0.0);
      final painter = TextPainter(
        text: _span(runs, _base(font, fontSize, paper.ink, spacing: spacing), transparent, tajweed, tone.index),
        textDirection: TextDirection.rtl,
        maxLines: 1,
      )..layout();
      final scale = painter.width > w ? w / painter.width : 1.0;
      final verses = <(int, int, int)>[];
      var at = 0;
      for (final r in runs) {
        final len = (r[0] as String).length;
        final v = r[2] as int;
        if (v >= 0) {
          if (verses.isNotEmpty && verses.last.$1 == v && verses.last.$3 == at) {
            verses[verses.length - 1] = (v, verses.last.$2, at + len);
          } else {
            verses.add((v, at, at + len));
          }
        }
        at += len;
      }
      lines.add(LayoutLine(
        painter,
        Offset((w - painter.width * scale) / 2, top + (slot - painter.height * scale) / 2),
        scale,
        verses,
      ));
    }
    return PageLayout._(size, lines, ornaments, paper);
  }

  /// The verse under [point], or null.
  int? verseAt(Offset point) {
    for (final l in lines) {
      final local = (point - l.offset) / l.scale;
      if (local.dy < 0 || local.dy > l.painter.height) continue;
      if (local.dx < -8 || local.dx > l.painter.width + 8) continue;
      final pos = l.painter.getPositionForOffset(local).offset;
      for (final (v, a, b) in l.verses) {
        if (pos >= a && pos <= b) return v;
      }
    }
    return null;
  }

  /// The boxes of [verse] on the page (selection, bookmark, ayah bar position).
  List<Rect> boxesOf(int verse) {
    final out = <Rect>[];
    for (final l in lines) {
      // One continuous box per visual line, across all of the verse's runs (the opening pages flow as one
      // paragraph with a range per word): glyph boxes leave gaps between words and colour runs.
      final rows = <Rect>[];
      for (final (v, a, b) in l.verses) {
        if (v != verse) continue;
        for (final box in l.painter.getBoxesForSelection(TextSelection(baseOffset: a, extentOffset: b))) {
          final r = box.toRect();
          final i = rows.indexWhere((x) => (x.center.dy - r.center.dy).abs() < r.height / 2);
          if (i < 0) {
            rows.add(r);
          } else {
            rows[i] = rows[i].expandToInclude(r);
          }
        }
      }
      for (final r in rows) {
        out.add(Rect.fromLTRB(
          l.offset.dx + r.left * l.scale,
          l.offset.dy + r.top * l.scale,
          l.offset.dx + r.right * l.scale,
          l.offset.dy + r.bottom * l.scale,
        ));
      }
    }
    return out;
  }

  void paint(Canvas canvas) {
    for (final o in ornaments) {
      if (o.kind == rowTitle) {
        // .quran-reader-page h3: border, radius 1.1em .3em, accent wash, inner paper ring.
        final r = o.rect;
        final em = o.painter.height / 1.35;
        final shape = RRect.fromRectAndCorners(
          r,
          topLeft: Radius.circular(em * 1.1),
          bottomRight: Radius.circular(em * 1.1),
          topRight: Radius.circular(em * .3),
          bottomLeft: Radius.circular(em * .3),
        );
        canvas.drawRRect(shape, Paint()..color = Color.lerp(paper.paper, paper.accent, .07)!);
        canvas.drawRRect(shape.deflate(1.5), Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = paper.paper);
        canvas.drawRRect(shape, Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1
          ..color = paper.line);
        o.painter.paint(canvas, Offset(r.center.dx - o.painter.width / 2, r.center.dy - o.painter.height / 2));
      } else {
        canvas.save();
        canvas.translate(o.rect.center.dx, o.rect.center.dy);
        canvas.scale(o.scaleX, 1);
        o.painter.paint(canvas, Offset(-o.painter.width / 2, -o.painter.height / 2));
        canvas.restore();
      }
    }
    for (final l in lines) {
      canvas.save();
      canvas.translate(l.offset.dx, l.offset.dy);
      if (l.scale != 1) canvas.scale(l.scale);
      l.painter.paint(canvas, Offset.zero);
      canvas.restore();
    }
  }

  Future<ui.Image> toImage(double dpr) {
    final recorder = ui.PictureRecorder();
    paint(Canvas(recorder)..scale(dpr));
    final picture = recorder.endRecording();
    return picture.toImage((size.width * dpr).ceil(), (size.height * dpr).ceil()).whenComplete(picture.dispose);
  }

  void dispose() {
    for (final l in lines) {
      l.painter.dispose();
    }
    for (final o in ornaments) {
      o.painter.dispose();
    }
  }
}

class PageLayoutPainter extends CustomPainter {
  PageLayoutPainter(this.layout);
  final PageLayout layout;
  @override
  void paint(Canvas canvas, Size size) => layout.paint(canvas);
  @override
  bool shouldRepaint(PageLayoutPainter old) => !identical(old.layout, layout);
}

/// Paints the selected verse (reader selection colour) and the saved one (a faint accent wash) under the text.
class VerseMarksPainter extends CustomPainter {
  VerseMarksPainter(this.layout, this.selected, this.saved, this.paper, [this.reciting]);
  final PageLayout layout;
  final int? selected, saved;
  /// The ayah being recited ([data-reciting]: accent 22 %).
  final int? reciting;
  final MushafPaperPalette paper;

  @override
  void paint(Canvas canvas, Size size) {
    if (saved != null && saved != selected) {
      // quran-reader.css [data-bookmarked]: accent 11 % fill, an inset 2 px accent 38 % underline and a soft
      // accent 10 % glow, radius .28em; all from the paper's accent, so every reading theme keeps its colours.
      final fill = Paint()..color = paper.accent.withValues(alpha: .11);
      final glow = Paint()
        ..color = paper.accent.withValues(alpha: .10)
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 2);
      final line = Paint()..color = paper.accent.withValues(alpha: .38);
      for (final r in layout.boxesOf(saved!)) {
        final box = RRect.fromRectAndRadius(r, Radius.circular(r.height * .28 / 1.45));
        canvas.drawRRect(box.shift(const Offset(0, 1)), glow);
        canvas.drawRRect(box, fill);
        canvas.save();
        canvas.clipRRect(box);
        canvas.drawRect(Rect.fromLTRB(r.left, r.bottom - 2, r.right, r.bottom), line);
        canvas.restore();
      }
    }
    if (reciting != null) {
      final wash = Paint()..color = paper.accent.withValues(alpha: .22);
      for (final r in layout.boxesOf(reciting!)) {
        canvas.drawRRect(RRect.fromRectAndRadius(r, Radius.circular(r.height * .28 / 1.45)), wash);
      }
    }
    if (selected != null) {
      final fill = Paint()..color = paper.selection;
      for (final r in layout.boxesOf(selected!)) {
        canvas.drawRect(r, fill);
      }
    }
  }

  @override
  bool shouldRepaint(VerseMarksPainter old) =>
      !identical(old.layout, layout) || old.selected != selected || old.saved != saved || old.paper != paper ||
      old.reciting != reciting;
}

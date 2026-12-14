// Extra book sources merged into the library next to IslamHouse:
// (OpenITI was dropped: the classical books come from IslamHouse by the approved-author rules.)
// - Quranpedia (the agreed tafsir list; per-ayah API, free inside apps with attribution).
// The curated list is built offline by tools/build_books_extra.py into assets/data/books-extra.json.
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'books_service.dart';
import 'islamhouse_catalog.dart';

const String kSourceOpenIti = 'OpenITI';
const String kSourceQuranpedia = 'Quranpedia';

bool isOpenItiBook(ReadableBook b) => b.id.startsWith('oi_');
bool isTafsirBook(ReadableBook b) => b.id.startsWith('qp_');

class SurahInfo {
  const SurahInfo(this.number, this.name, this.ayahs);
  final int number;
  final String name;
  final int ayahs;
}

class ExtraSources {
  static List<SurahInfo> surahs = const [];

  static Future<List<ReadableBook>> load() async {
    try {
      final raw = await rootBundle.loadString('assets/data/books-extra.json');
      final metaRaw = await rootBundle.loadString('assets/data/quran-meta-hafs.json');
      final m = await Isolate.run(() => jsonDecode(raw) as Map);
      final meta = jsonDecode(metaRaw) as Map;
      surahs = [
        for (final s in (meta['surahs'] as List).cast<Map>())
          SurahInfo((s['number'] as num).toInt(), '${s['name']}', (s['ayahs'] as num).toInt()),
      ];
      final surahToc = [
        for (var i = 0; i < surahs.length; i++) BookTocEntry(title: 'سورة ${surahs[i].name}', pageIndex: i),
      ];
      return [
        for (final it in ((m['quranpedia'] as List?) ?? const []).cast<Map>()) _toBook(it, kSourceQuranpedia, surahToc),
      ];
    } catch (_) {
      return const [];
    }
  }

  static ReadableBook _toBook(Map it, String source, List<BookTocEntry> toc) {
    final field = '${it['field'] ?? 'general'}';
    final cat = kBookCategories.firstWhere((c) => c.id == field, orElse: () => kBookCategories.last);
    final author = '${it['author'] ?? ''}';
    final words = (it['words'] as num?)?.toInt() ?? 0;
    return ReadableBook(
      id: '${it['id']}',
      section: 'mutun',
      lang: 'ar',
      title: '${it['title'] ?? ''}',
      author: author,
      authorShort: author,
      field: cat.id,
      fieldLabelAr: cat.ar,
      fieldLabelEn: cat.en,
      hasAudio: false,
      audioKeywords: const [],
      descriptionAr: '',
      descriptionEn: '',
      pages: const [],
      toc: toc,
      editor: '${it['editor'] ?? ''}',
      edition: '${it['edition'] ?? ''}',
      publisher: source,
      pdfUrl: '${it['url'] ?? it['qpId'] ?? ''}',
      sizeLabel: words > 0 ? '${(words / 1000).round()} ألف كلمة' : '',
      // Quranpedia: visible once the library is open to users. OpenITI: hidden from users until its texts
      // are cleaned (unvocalized, stray markers); developer mode still shows them.
      hidden: !kBooksOpenToUsers || source == kSourceOpenIti,
    );
  }

  // ---------------------------------------------------------------- downloads

  static Future<String> _cacheDir() async {
    const ch = MethodChannel('mihrab/platform');
    String base;
    try {
      base = (await ch.invokeMethod<String>('filesDir')) ?? Directory.systemTemp.path;
    } catch (_) {
      base = Directory.systemTemp.path;
    }
    final d = Directory('$base/books_text');
    await d.create(recursive: true);
    return d.path;
  }

  static Future<File> _cacheFile(String name) async => File('${await _cacheDir()}/$name');

  /// Streams a URL into memory, reporting progress (0..1, or -1 when the size is unknown).
  static Stream<(Uint8List?, double)> _fetch(String url) async* {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    try {
      final req = await client.getUrl(Uri.parse(url));
      req.headers.set(HttpHeaders.userAgentHeader, 'Mihrab/1.0');
      final res = await req.close().timeout(const Duration(seconds: 60));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      final total = res.contentLength;
      final bytes = BytesBuilder(copy: false);
      var lastReport = 0;
      await for (final chunk in res) {
        bytes.add(chunk);
        if (bytes.length - lastReport > 64 * 1024) {
          lastReport = bytes.length;
          yield (null, total > 0 ? bytes.length / total : -1);
          // Partial snapshots only for the first part of the file (enough for the first pages).
          if (bytes.length < 400 * 1024) yield (bytes.toBytes(), -2);
        }
      }
      yield (bytes.takeBytes(), 1);
    } finally {
      client.close(force: true);
    }
  }

  // ---------------------------------------------------------------- OpenITI → formatted pages

  /// Opens an OpenITI text as formatted pages. From the cache: the whole book at once. While
  /// downloading: the first pages as soon as ~150 KB arrived, then the whole book.
  static Stream<GeneratedBook> openText(ReadableBook book, void Function(double) onProgress) async* {
    final f = await _cacheFile('${_safe(book.id)}.txt');
    final path = f.path;
    if (await f.exists() && await f.length() > 0) {
      yield await Isolate.run(() => openItiToPages(File(path).readAsStringSync(), true));
      return;
    }
    var shownPartial = false;
    await for (final (data, prog) in _fetch(book.pdfUrl)) {
      if (prog >= 0 && prog < 1) onProgress(prog);
      if (data == null) continue;
      if (prog == -2) {
        if (shownPartial || data.length < 150 * 1024) continue;
        shownPartial = true;
        yield await Isolate.run(() {
          final head = utf8.decode(data, allowMalformed: true);
          final cut = head.lastIndexOf('\n# ');
          return openItiToPages(cut > 0 ? head.substring(0, cut) : head, false);
        });
      } else if (prog == 1) {
        await File('$path.part').writeAsBytes(data);
        await File('$path.part').rename(path);
        yield await Isolate.run(() => openItiToPages(utf8.decode(data, allowMalformed: true), true));
      }
    }
  }

  // ---------------------------------------------------------------- Quranpedia → formatted pages

  /// Opens a whole tafsir (Quranpedia dump of the book) as formatted pages, one surah after another.
  /// The pages are cached after the first build, so later opens are immediate.
  static Future<GeneratedBook> openTafsir(ReadableBook book, void Function(double) onProgress) async {
    final id = int.tryParse(book.pdfUrl) ?? 0;
    final pagesFile = await _cacheFile('qp_${id}_pages_v4.json');
    final pagesPath = pagesFile.path;
    if (await pagesFile.exists() && await pagesFile.length() > 0) {
      return Isolate.run(() => GeneratedBook.fromJson(jsonDecode(File(pagesPath).readAsStringSync()) as Map));
    }
    Uint8List? gz;
    await for (final (data, prog) in _fetch('https://api.quranpedia.net/dumps/tafsir-book-$id.json.gz')) {
      if (prog >= 0 && prog < 1) onProgress(prog);
      if (prog == 1) gz = data;
    }
    if (gz == null) throw const HttpException('empty');
    final names = [for (final s in surahs) s.name];
    final bytes = gz;
    final built = await Isolate.run(() {
      final m = jsonDecode(utf8.decode(gzip.decode(bytes))) as Map;
      final b = tafsirToPages(((m['ayahs'] as List?) ?? const []).cast<Map>(), names);
      File(pagesPath).writeAsStringSync(jsonEncode(b.toJson()));
      return b;
    });
    return built;
  }

  static String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
}

class GeneratedBook {
  const GeneratedBook(this.pages, this.toc, this.complete);
  final List<BookPage> pages;
  final List<BookTocEntry> toc;
  final bool complete;

  Map<String, Object?> toJson() => {
        'pages': [
          for (final p in pages)
            {
              'n': p.number,
              'p': p.paragraphs,
              'h': p.headings.toList(),
              if (p.centered.difference(p.headings).isNotEmpty) 'c': p.centered.difference(p.headings).toList(),
              if (p.footnotes.isNotEmpty) 'f': p.footnotes,
              if (p.footnotes.isNotEmpty) 'fs': p.footnoteStart,
            }
        ],
        'toc': [for (final t in toc) t.toJson()],
      };

  factory GeneratedBook.fromJson(Map m) {
    final pages = <BookPage>[];
    for (final p in (m['pages'] as List).cast<Map>()) {
      final h = {for (final x in (p['h'] as List)) (x as num).toInt()};
      final c = {...h, for (final x in ((p['c'] as List?) ?? const [])) (x as num).toInt()};
      pages.add(BookPage(
        number: (p['n'] as num).toInt(),
        paragraphs: (p['p'] as List).cast<String>(),
        headings: h,
        centered: c,
        footnotes: ((p['f'] as List?) ?? const []).cast<String>(),
        footnoteStart: (p['fs'] as num?)?.toInt() ?? 1,
      ));
    }
    return GeneratedBook(pages, [
      for (final t in (m['toc'] as List).cast<Map>()) BookTocEntry(title: '${t['title']}', pageIndex: (t['pageIndex'] as num).toInt()),
    ], true);
  }
}

String htmlToText(String html) {
  var s = html
      .replaceAll('\r', '')
      .replaceAll(RegExp(r'<br\s*/?>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'</p>|</div>', caseSensitive: false), '\n')
      .replaceAll(RegExp(r'<[^>]+>'), '')
      .replaceAll('&nbsp;', ' ')
      .replaceAll('&quot;', '"')
      .replaceAll('&amp;', '&');
  s = s.replaceAll(RegExp(r'[ \t]+'), ' ').replaceAll(RegExp(r'\n\s*\n\s*\n+'), '\n\n');
  return s.trim();
}

/// Lays text blocks on fixed pages. The page budget counts letters only (diacritics take no width),
/// so a vocalized tafsir page holds the same amount of text as a plain one. The reader then fits
/// each page into its fixed frame — no scrolling, a stable page count.
class _PageBuilder {
  _PageBuilder();
  final int budget = 780;
  final pages = <BookPage>[];
  final toc = <BookTocEntry>[];
  var _paras = <String>[];
  var _heads = <int>{};
  var _used = 0;

  static final _marks = RegExp('[ً-ْٰـ]');
  static int weight(String s) => s.replaceAll(_marks, '').length;

  void _flush() {
    if (_paras.isEmpty) return;
    pages.add(BookPage(number: pages.length + 1, paragraphs: _paras, headings: _heads, centered: _heads));
    _paras = [];
    _heads = {};
    _used = 0;
  }

  void heading(String text, {bool newPage = false, bool inToc = true}) {
    final w = weight(text) + 60; // a heading takes a line or two of space
    if ((newPage && _paras.isNotEmpty) || _used + w + 120 > budget) _flush();
    if (inToc) toc.add(BookTocEntry(title: text, pageIndex: pages.length));
    _heads.add(_paras.length);
    _paras.add(text);
    _used += w;
  }

  void paragraph(String text) {
    var rest = text.trim();
    while (rest.isNotEmpty) {
      final room = budget - _used;
      if (weight(rest) + 25 <= room) {
        _paras.add(rest);
        _used += weight(rest) + 25;
        return;
      }
      if (room < 160) {
        _flush();
        continue;
      }
      // Split at the last space that fits the room left on this page.
      var cut = 0;
      var w = 0;
      for (var i = 0; i < rest.length; i++) {
        if (!_marks.hasMatch(rest[i])) w++;
        if (w > room - 25) break;
        if (rest[i] == ' ') cut = i;
      }
      if (cut <= 0) cut = rest.length;
      _paras.add(rest.substring(0, cut).trim());
      rest = rest.substring(cut).trim();
      _flush();
    }
  }

  GeneratedBook done(bool complete) {
    _flush();
    return GeneratedBook(pages, toc, complete);
  }
}

/// OpenITI mARkdown → formatted pages. `### |` headings (levels by the number of bars) become the
/// table of contents; page and manuscript markers are dropped.
GeneratedBook openItiToPages(String raw, bool complete) {
  final start = raw.indexOf('#META#Header#End#');
  final body = start >= 0 ? raw.substring(start + 17) : raw;
  final marker = RegExp(r'\s*(PageV\d+P\d+|ms\d+)\s*');
  final b = _PageBuilder();
  StringBuffer? para;
  void flush() {
    if (para == null) return;
    final t = para.toString().replaceAll(marker, ' ').replaceAll(RegExp(r'\s{2,}'), ' ').trim();
    if (t.isNotEmpty) b.paragraph(t);
    para = null;
  }

  for (final line in const LineSplitter().convert(body)) {
    if (line.startsWith('### ')) {
      flush();
      final m = RegExp(r'^###\s+(\|+)\s*(.*)$').firstMatch(line);
      if (m != null) {
        final t = m.group(2)!.replaceAll(marker, ' ').trim();
        final level = m.group(1)!.length;
        if (t.isNotEmpty) b.heading(t, newPage: level == 1, inToc: level <= 2);
      }
    } else if (line.startsWith('# ')) {
      flush();
      para = StringBuffer(line.substring(2).replaceFirst(RegExp(r'^\|\s*'), ''));
    } else if (line.startsWith('~~')) {
      (para ??= StringBuffer()).write(' ${line.substring(2)}');
    } else if (line.trim().isEmpty || line.startsWith('#')) {
      continue;
    } else {
      (para ??= StringBuffer()).write(' $line');
    }
  }
  flush();
  return b.done(complete);
}

/// Quranpedia tafsir dump → formatted pages that follow the printed edition.
///
/// - Quranpedia repeats a commentary under every ayah of its group (Sa'di explains ayahs 1–7 together,
///   the same text is stored seven times). Each passage is kept once (same printed page + same text).
/// - Pages are the edition's printed pages: the counter and the table of contents use them. A printed
///   page (≈3,800 letters in two columns) does not fit a phone screen at a readable size, so it is shown
///   on two or three faces that all carry the printed page number. Books without page data get
///   regular virtual pages.
/// - Ayah text keeps the Quran style, `<strong>` is bold, `<h3>`/`<h5>` are subheadings, poem tables
///   become centred verses, and footnotes go to the bottom of the face that cites them.
GeneratedBook tafsirToPages(List<Map> ayahs, List<String> surahNames) {
  int n(Object? v) => int.tryParse('$v') ?? 0;
  final sorted = [...ayahs]..sort((a, b) {
      final s = n(a['surah']).compareTo(n(b['surah']));
      return s != 0 ? s : n(a['ayah']).compareTo(n(b['ayah']));
    });

  // 1) Unique passages in reading order.
  final units = <_TUnit>[];
  final seen = <String>{};
  for (final a in sorted) {
    var content = a['content'];
    if (content is String) {
      try {
        content = jsonDecode(content);
      } catch (_) {
        content = [
          {'text': content},
        ];
      }
    }
    for (final c in (content is List ? content : [content])) {
      final html = c is Map ? '${c['text'] ?? ''}' : '$c';
      if (html.trim().isEmpty || html.contains('نص مكرر')) continue;
      final part = c is Map ? n(c['part']) : 0;
      final page = c is Map ? n(c['page']) : 0;
      final key = '$part|$page|${html.length}|${html.hashCode}';
      if (!seen.add(key)) continue;
      units.add(_TUnit(n(a['surah']), part, page, html));
    }
  }
  final hasPages = units.where((u) => u.page > 0).length > units.length * 0.3;
  final multiPart = units.map((u) => u.part).toSet().length > 1;

  // 2) Faces.
  final faces = <BookPage>[];
  final toc = <BookTocEntry>[];
  const budget = 1500;
  var paras = <String>[];
  var heads = <int>{};
  var centered = <int>{};
  var notes = <String>[];
  var used = 0;
  var printed = 0; // number shown on the faces
  var noteNo = 0; // running footnote number within the printed page
  var faceNoteStart = 1;

  void flushFace() {
    if (paras.isEmpty) return;
    faces.add(BookPage(
      number: faces.length + 1,
      paragraphs: paras,
      headings: heads,
      centered: centered,
      footnotes: notes,
      footnoteStart: faceNoteStart,
    ));
    faceNoteStart = 1;
    paras = [];
    heads = {};
    centered = {};
    notes = [];
    used = 0;
  }

  int notesWeight(List<String> f) => (f.fold<int>(0, (s, x) => s + _PageBuilder.weight(x)) * 0.7).round();

  void add(_TBlock b) {
    var text = b.text;
    var fns = b.notes;
    while (true) {
      final w = _PageBuilder.weight(text) + 30 + notesWeight(fns);
      if (used + w <= budget || (paras.isEmpty && (b.kind != 0 || w <= budget * 1.15))) {
        if (b.kind != 0) (b.kind == 1 ? heads : centered).add(paras.length);
        paras.add(text);
        notes.addAll(fns);
        used += w;
        return;
      }
      if (b.kind != 0 || budget - used < 220) {
        if (paras.isEmpty) {
          // A single huge block: force it onto its own face.
          paras.add(text);
          notes.addAll(fns);
          flushFace();
          return;
        }
        flushFace();
        continue;
      }
      // Split a long paragraph at a safe boundary (never inside open parens/brackets; prefer sentence end).
      final room = budget - used - 30;
      var cut = 0;
      var sentenceCut = 0;
      var wsum = 0;
      var depth = 0;
      for (var i = 0; i < text.length; i++) {
        final ch = text[i];
        if (ch == '(' || ch == '[' || ch == '﴿' || ch == '{') {
          depth++;
        } else if ((ch == ')' || ch == ']' || ch == '﴾' || ch == '}') && depth > 0) {
          depth--;
        }
        if (!_PageBuilder._marks.hasMatch(ch)) wsum++;
        if (wsum > room) break;
        if (ch == ' ' && depth == 0) {
          cut = i;
          if (i > 0 && wsum >= room * 0.68) {
            final prev = text[i - 1];
            if (prev == '.' || prev == '،' || prev == '؛' || prev == ':' || prev == '؟') {
              sentenceCut = i;
            }
          }
        }
      }
      if (sentenceCut > 0) cut = sentenceCut;
      if (cut <= 0) {
        if (paras.isNotEmpty) {
          flushFace();
          continue;
        }
        // No space inside the room on an empty face: cut by length so the loop always advances.
        cut = text.length < 600 ? text.length : 600;
      }
      final head = text.substring(0, cut).trim();
      final cited = RegExp(r'\((\d+)\)').allMatches(head).length;
      paras.add(head);
      notes.addAll(fns.take(cited));
      fns = fns.skip(cited).toList();
      text = text.substring(cut).trim();
      flushFace();
    }
  }

  var surah = 0;
  var curKey = '';
  for (final u in units) {
    if (hasPages && u.page > 0) {
      final key = '${u.part}|${u.page}';
      if (key != curKey) {
        // Only start a new face when the current face is nearly full (>= 88%) so ZERO half-empty pages appear.
        if (used >= budget * 0.88) {
          flushFace();
        }
        curKey = key;
        printed = multiPart ? printed + 1 : u.page;
        noteNo = 0;
      }
    }
    if (u.surah != surah) {
      surah = u.surah;
      final name = surah >= 1 && surah <= surahNames.length ? surahNames[surah - 1] : '$surah';
      if (!hasPages) flushFace();
      toc.add(BookTocEntry(title: 'سورة $name', pageIndex: faces.length));
      add(_TBlock('سورة $name', 1, const []));
    }
    final parsed = _parseTafsirHtml(u.html, noteNo);
    noteNo = parsed.$2;
    for (final b in parsed.$1) {
      add(b);
    }
  }
  flushFace();
  return GeneratedBook(faces, toc, true);
}

class _TUnit {
  _TUnit(this.surah, this.part, this.page, this.html);
  final int surah;
  final int part;
  final int page;
  final String html;
}

class _TBlock {
  const _TBlock(this.text, this.kind, this.notes);
  final String text;

  /// 0 paragraph, 1 heading, 2 centred (poetry).
  final int kind;
  final List<String> notes;
}

const _boldOn = '';
const _boldOff = '';
String _arDigits(String s) => s.replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x0660}');

/// One Quranpedia passage → blocks. Footnote markers are renumbered from [noteBase] so they stay in
/// order within a printed page; markers whose note text is missing are removed.
(List<_TBlock>, int) _parseTafsirHtml(String html, int noteBase) {
  var s = html.replaceAll('\r', '\n');

  // Footnote bodies: <span class='foot-note' ...>٧ - text</span>, usually inside a trailing <div>.
  final bodies = <String>[];
  s = s.replaceAllMapped(
    RegExp('<span class=[\'"]foot-note[\'"][^>]*>(.*?)</span>', dotAll: true),
    (m) {
      final t = htmlToText(m[1]!).replaceFirst(RegExp('^[\\s٠-٩0-9]+\\s*[-–:.]\\s*'), '').trim();
      if (t.isNotEmpty) bodies.add(t);
      return '';
    },
  );
  // Footnote block without spans (Sa'di): <div class="foot-notes">(١) text<br/>(٢) text</div>.
  s = s.replaceAllMapped(RegExp('<div class=[\'"]foot-notes[\'"][^>]*>(.*?)</div>', dotAll: true), (m) {
    for (final l in htmlToText(m[1]!).split(RegExp(r'\n+'))) {
      final mm = RegExp('^\\(([٠-٩0-9]{1,3})\\)\\s*(.*)\$').firstMatch(l.trim());
      if (mm == null) continue;
      final k = int.tryParse(_arDigits(mm[1]!)) ?? 0;
      while (bodies.length < k - 1) {
        bodies.add('');
      }
      if (k == bodies.length + 1) bodies.add(mm[2]!.trim());
    }
    return '';
  });
  s = s.replaceAll(RegExp(r'<hr\s*/?>', caseSensitive: false), '\n');
  // Inline citations: <a class="foot-note" ...>(١)</a> → plain marker.
  s = s.replaceAllMapped(RegExp(r'<a [^>]*>(.*?)</a>', dotAll: true), (m) => m[1]!);
  // Poetry.
  s = s.replaceAllMapped(RegExp(r'<table[^>]*>(.*?)</table>', dotAll: true), (m) {
    final rows = RegExp(r'<tr[^>]*>(.*?)</tr>', dotAll: true).allMatches(m[1]!).map((r) {
      final cells = RegExp(r'<td[^>]*>(.*?)</td>', dotAll: true)
          .allMatches(r[1]!)
          .map((c) => htmlToText(c[1]!))
          .where((c) => c.isNotEmpty);
      return cells.join('   ***   ');
    }).where((r) => r.isNotEmpty);
    return '\n\u0001${rows.join('\u0002')}\n';
  });
  // Subheadings (<h3>, <h٥> …).
  s = s.replaceAllMapped(
    RegExp('<h[0-9٠-٩][^>]*>(.*?)</h[0-9٠-٩]>', dotAll: true),
    (m) => '\n\u0003${htmlToText(m[1]!)}\n',
  );
  s = s
      .replaceAll(RegExp(r'<strong[^>]*>', caseSensitive: false), _boldOn)
      .replaceAll(RegExp(r'</strong>', caseSensitive: false), _boldOff);

  final text = htmlToText(s);
  var no = noteBase;
  final used = <String>[];
  String markers(String para) {
    // (١) style markers → running numbers when the note exists, otherwise removed.
    var out = para.replaceAllMapped(RegExp('\\s?\\(([٠-٩0-9]{1,3})\\)'), (m) {
      final k = int.tryParse(_arDigits(m[1]!)) ?? 0;
      if (k >= 1 && k <= bodies.length && bodies[k - 1].isNotEmpty) {
        no++;
        used.add(bodies[k - 1]);
        return '($no)';
      }
      return '';
    });
    // Digits glued to a word (الْحَمْدُ٣) are footnote calls without notes.
    out = out.replaceAll(RegExp('(?<=[ء-يً-ْ])[٠-٩]{1,2}(?![٠-٩])'), '');
    return out;
  }

  final blocks = <_TBlock>[];
  for (var line in text.split(RegExp(r'\n+'))) {
    line = line.trim();
    if (line.isEmpty) continue;
    if (line.startsWith('\u0001')) {
      for (final verse in line.substring(1).split('\u0002')) {
        if (verse.trim().isNotEmpty) blocks.add(_TBlock(verse.trim(), 2, const []));
      }
      continue;
    }
    if (line.startsWith('\u0003')) {
      final h = line.substring(1).trim();
      if (h.isNotEmpty) blocks.add(_TBlock(h, 1, const []));
      continue;
    }
    // Group header {١ - ٧} → bold "(١ - ٧)" at the start of the passage.
    line = line.replaceFirstMapped(RegExp(r'^\{([^}]{1,20})\}\s*'), (m) => '$_boldOn(${m[1]!.trim()})$_boldOff ');
    final before = used.length;
    final p = markers(line);
    if (p.trim().isEmpty) continue;
    blocks.add(_TBlock(p, 0, used.sublist(before)));
  }
  return (blocks, no);
}

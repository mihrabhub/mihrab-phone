// Unified "الفوائد" store for read books and audio series.
//
// A Faidah is tied to one target (a book or an audio series) and one scope:
// - book:  whole (the book), range (a page or pages), quote (selected text on a page)
// - audio: whole (the series), lesson (one lesson), time (a moment in a lesson)
// It holds an optional quote and a list of short points.
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../lessons/library_service.dart';

const kFaidahBook = 'book';
const kFaidahAudio = 'audio';

enum FaidahScope { whole, range, quote, lesson, time }

class Faidah {
  Faidah({
    required this.id,
    required this.kind,
    required this.targetId,
    required this.targetTitle,
    this.author = '',
    required this.scope,
    this.pageFrom = 0,
    this.pageTo = 0,
    this.pageFromLabel = '',
    this.pageToLabel = '',
    this.section = '',
    this.chapter = 0,
    this.chapterTitle = '',
    this.posMs = 0,
    this.quote = '',
    List<String>? points,
    int? createdMs,
  })  : points = points ?? [],
        createdMs = createdMs ?? DateTime.now().millisecondsSinceEpoch;

  final String id;
  final String kind;
  final String targetId;
  final String targetTitle;
  final String author;
  final FaidahScope scope;
  int pageFrom;
  int pageTo;
  String pageFromLabel;
  String pageToLabel;
  String section;
  final int chapter;
  final String chapterTitle;
  final int posMs;
  final String quote;
  List<String> points;
  final int createdMs;

  bool get isBook => kind == kFaidahBook;

  /// Identifies the place a note belongs to; one record per place.
  String get placeKey => [
        kind,
        targetId,
        scope.name,
        if (scope == FaidahScope.lesson || scope == FaidahScope.time) chapter,
        if (scope == FaidahScope.time) posMs ~/ 1000,
        if (scope == FaidahScope.range || scope == FaidahScope.quote) '$pageFrom-$pageTo',
        if (scope == FaidahScope.quote) quote,
      ].join('|');

  /// Short location label: «ص 42» / «ص 40–55» / «الدرس 3 · 08:23».
  String get locationLabel {
    switch (scope) {
      case FaidahScope.whole:
        return isBook ? 'فوائد عامة للكتاب' : 'فوائد عامة للشرح';
      case FaidahScope.range:
      case FaidahScope.quote:
        final a = pageFromLabel.isEmpty ? '${pageFrom + 1}' : pageFromLabel;
        final b = pageToLabel.isEmpty ? '${pageTo + 1}' : pageToLabel;
        return pageTo > pageFrom && a != b ? 'ص $a–$b' : 'ص $a';
      case FaidahScope.lesson:
        return 'الدرس ${chapter + 1}';
      case FaidahScope.time:
        return 'الدرس ${chapter + 1} · ${formatFaidahClock(posMs)}';
    }
  }

  /// Sort key inside one target: general notes first, then reading/listening order.
  int get order => switch (scope) {
        FaidahScope.whole => -1,
        FaidahScope.range || FaidahScope.quote => pageFrom * 10 + (scope == FaidahScope.quote ? 1 : 0),
        FaidahScope.lesson => chapter * 100000000,
        FaidahScope.time => chapter * 100000000 + 1 + posMs ~/ 1000,
      };

  Map<String, Object?> toJson() => {
        'id': id,
        'kind': kind,
        'targetId': targetId,
        'targetTitle': targetTitle,
        'author': author,
        'scope': scope.name,
        'pageFrom': pageFrom,
        'pageTo': pageTo,
        'pageFromLabel': pageFromLabel,
        'pageToLabel': pageToLabel,
        'section': section,
        'chapter': chapter,
        'chapterTitle': chapterTitle,
        'posMs': posMs,
        'quote': quote,
        'points': points,
        'createdMs': createdMs,
      };

  factory Faidah.fromJson(Map m) {
    int n(Object? v) => (v as num?)?.toInt() ?? int.tryParse('$v') ?? 0;
    return Faidah(
      id: '${m['id'] ?? ''}',
      kind: '${m['kind'] ?? kFaidahBook}',
      targetId: '${m['targetId'] ?? ''}',
      targetTitle: '${m['targetTitle'] ?? ''}',
      author: '${m['author'] ?? ''}',
      scope: FaidahScope.values.firstWhere((s) => s.name == m['scope'], orElse: () => FaidahScope.whole),
      pageFrom: n(m['pageFrom']),
      pageTo: n(m['pageTo']),
      pageFromLabel: '${m['pageFromLabel'] ?? ''}',
      pageToLabel: '${m['pageToLabel'] ?? ''}',
      section: '${m['section'] ?? ''}',
      chapter: n(m['chapter']),
      chapterTitle: '${m['chapterTitle'] ?? ''}',
      posMs: n(m['posMs']),
      quote: '${m['quote'] ?? ''}',
      points: [for (final p in (m['points'] as List?) ?? const []) '$p'],
      createdMs: n(m['createdMs']),
    );
  }
}

String formatFaidahClock(int ms) {
  final s = ms ~/ 1000;
  final h = s ~/ 3600, m = (s % 3600) ~/ 60, sec = s % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(sec)}' : '${two(m)}:${two(sec)}';
}

/// One book or series that has notes.
class FaidahTarget {
  FaidahTarget(this.kind, this.targetId, this.title, this.author, this.items);
  final String kind;
  final String targetId;
  final String title;
  final String author;
  final List<Faidah> items;
  int get pointsCount => items.fold(0, (s, f) => s + f.points.length + (f.quote.isNotEmpty && f.points.isEmpty ? 1 : 0));
  int get lastMs => items.fold(0, (s, f) => f.createdMs > s ? f.createdMs : s);
}

class FawaidService extends ChangeNotifier {
  FawaidService._();
  static final FawaidService instance = FawaidService._();
  static const _channel = MethodChannel('mihrab/platform');

  final List<Faidah> _items = [];
  bool _loaded = false;
  bool _bookMigrated = false;
  bool _audioMigrated = false;
  Future<void>? _loading;
  File? _file;

  List<Faidah> get all => List.unmodifiable(_items);

  Future<File> _getFile() async {
    if (_file != null) return _file!;
    String dir;
    try {
      dir = (await _channel.invokeMethod<String>('filesDir')) ?? Directory.systemTemp.path;
    } catch (_) {
      dir = Directory.systemTemp.path;
    }
    return _file = File('$dir/fawaid.json');
  }

  Future<void> ensureLoaded() {
    if (_loaded) {
      _migrateAudio();
      return Future.value();
    }
    return _loading ??= _load();
  }

  Future<void> _load() async {
    try {
      final f = await _getFile();
      if (await f.exists()) {
        final m = jsonDecode(await f.readAsString());
        if (m is Map) {
          _bookMigrated = m['bookMigrated'] == true;
          _audioMigrated = m['audioMigrated'] == true;
          _items
            ..clear()
            ..addAll([for (final x in ((m['items'] as List?) ?? const []).whereType<Map>()) Faidah.fromJson(x)]);
        }
      }
      if (!_bookMigrated) await _migrateBooks(f.parent.path);
      _dedupe();
    } catch (_) {}
    _loaded = true;
    _migrateAudio();
    notifyListeners();
  }

  /// Old page notes (books-progress.json → notes) become page notes with one point.
  Future<void> _migrateBooks(String dir) async {
    try {
      final old = File('$dir/books-progress.json');
      if (await old.exists()) {
        final m = jsonDecode(await old.readAsString());
        final notes = m is Map ? m['notes'] : null;
        if (notes is List) {
          for (final n in notes.whereType<Map>()) {
            final text = '${n['text'] ?? ''}'.trim();
            if (text.isEmpty) continue;
            final label = '${n['pageLabel'] ?? ''}';
            final pm = RegExp(r'^ص\s*(\S+)\s*•?\s*(.*)$').firstMatch(label);
            final idx = (n['pageIndex'] as num?)?.toInt() ?? 0;
            _items.add(Faidah(
              id: 'mig_${n['id']}',
              kind: kFaidahBook,
              targetId: '${n['bookId']}',
              targetTitle: '${n['bookTitle'] ?? ''}',
              scope: FaidahScope.range,
              pageFrom: idx,
              pageTo: idx,
              pageFromLabel: pm?.group(1) ?? '',
              pageToLabel: pm?.group(1) ?? '',
              section: pm?.group(2)?.trim() ?? '',
              points: [text],
              createdMs: (n['createdMs'] as num?)?.toInt(),
            ));
          }
        }
      }
    } catch (_) {}
    _bookMigrated = true;
    _save();
  }

  /// Old audio bookmarks (library progress) become timed notes; runs once the library has loaded.
  void _migrateAudio() {
    if (_audioMigrated) return;
    final lib = LibraryService.instance;
    final raw = lib.progress['bookmarks'];
    if (raw == null && lib.series.isEmpty) return; // library not ready yet
    if (raw is List) {
      for (final m in raw.whereType<Map>()) {
        final sid = int.tryParse('${m['seriesId'] ?? ''}') ?? 0;
        final s = lib.series[sid];
        final note = '${m['note'] ?? ''}'.trim();
        _items.add(Faidah(
          id: 'mig_a_${m['at']}',
          kind: kFaidahAudio,
          targetId: '$sid',
          targetTitle: '${m['seriesTitle'] ?? s?.displayTitle ?? ''}',
          author: s?.authorName ?? '',
          scope: FaidahScope.time,
          chapter: int.tryParse('${m['chapter'] ?? ''}') ?? 0,
          chapterTitle: '${m['chapterTitle'] ?? ''}',
          posMs: int.tryParse('${m['positionMs'] ?? ''}') ?? 0,
          points: note.isEmpty ? [] : [note],
          createdMs: int.tryParse('${m['at'] ?? ''}'),
        ));
      }
    }
    _audioMigrated = true;
    _save();
    notifyListeners();
  }

  Future<void> _save() async {
    try {
      final f = await _getFile();
      await f.writeAsString(jsonEncode({
        'bookMigrated': _bookMigrated,
        'audioMigrated': _audioMigrated,
        'items': [for (final x in _items) x.toJson()],
      }));
    } catch (_) {}
  }

  /// Merges records that point to the same place (older builds saved one record per tap).
  void _dedupe() {
    final byKey = <String, Faidah>{};
    final out = <Faidah>[];
    for (final f in _items) {
      final first = byKey[f.placeKey];
      if (first == null) {
        byKey[f.placeKey] = f;
        out.add(f);
      } else {
        first.points = [...first.points, ...f.points];
      }
    }
    if (out.length != _items.length) {
      _items
        ..clear()
        ..addAll(out);
      _save();
    }
  }

  /// The saved record for the same place as [f], if any.
  Faidah? findSame(Faidah f) {
    for (final x in _items) {
      if (x.placeKey == f.placeKey) return x;
    }
    return null;
  }

  String newId() => 'f_${DateTime.now().microsecondsSinceEpoch}';

  /// Saves (or replaces) a note. A note with no quote and no points is removed.
  void upsert(Faidah f) {
    f.points = [for (final p in f.points) if (p.trim().isNotEmpty) p.trim()];
    _items.removeWhere((x) => x.id == f.id || x.placeKey == f.placeKey);
    final empty = f.points.isEmpty && f.quote.trim().isEmpty && f.scope != FaidahScope.time;
    if (!empty) _items.add(f);
    notifyListeners();
    _save();
  }

  void delete(String id) {
    _items.removeWhere((x) => x.id == id);
    notifyListeners();
    _save();
  }

  List<Faidah> forTarget(String kind, String targetId) =>
      _items.where((f) => f.kind == kind && f.targetId == targetId).toList()..sort((a, b) => a.order.compareTo(b.order));

  int countFor(String kind, String targetId) => _items.where((f) => f.kind == kind && f.targetId == targetId).length;

  int countForLesson(String seriesId, int chapter) => _items
      .where((f) => f.kind == kFaidahAudio && f.targetId == seriesId && f.chapter == chapter && f.scope != FaidahScope.whole)
      .length;

  int countForPage(String bookId, int page) => _items
      .where((f) => f.kind == kFaidahBook && f.targetId == bookId && f.scope != FaidahScope.whole && page >= f.pageFrom && page <= f.pageTo)
      .length;

  int countKind(String kind) => _items.where((f) => f.kind == kind).length;

  /// Targets with notes, most recently noted first.
  List<FaidahTarget> targets(String kind) {
    final byId = <String, List<Faidah>>{};
    for (final f in _items.where((f) => f.kind == kind)) {
      byId.putIfAbsent(f.targetId, () => []).add(f);
    }
    final out = [
      for (final e in byId.entries)
        FaidahTarget(kind, e.key, e.value.first.targetTitle, e.value.first.author,
            e.value..sort((a, b) => a.order.compareTo(b.order))),
    ]..sort((a, b) => b.lastMs.compareTo(a.lastMs));
    return out;
  }

  /// Plain-text summary used for copying/sharing.
  String summaryText(FaidahTarget t) {
    final b = StringBuffer('${t.kind == kFaidahBook ? 'فوائد من كتاب' : 'فوائد من'} «${t.title}»');
    if (t.author.isNotEmpty) b.write(' — ${t.author}');
    b.writeln('\n');
    for (final f in t.items) {
      b.writeln('◆ ${f.locationLabel}${f.chapterTitle.isNotEmpty && f.scope != FaidahScope.whole ? ' · ${f.chapterTitle}' : ''}');
      if (f.quote.isNotEmpty) b.writeln('«${f.quote}»');
      for (final p in f.points) {
        b.writeln('• $p');
      }
      b.writeln();
    }
    b.write('— من تطبيق محراب');
    return b.toString();
  }
}

// The recitation player of the reader, ported from mihrab-phone/src/ui/recitation.js:
//  * the catalog (recitation-catalog.js) and the package cache (openWirdCache, readLocalAudio, storedAudio,
//    trimCache: 12-hour packages, 100 MB least-recently-used limit, oversized downloads kept),
//  * loadWird (timing check, missing packages, the download confirmation, verified downloads),
//  * the setup form plan (planParts without script rules: range repeats, verse repeats, both pauses, smart repeats),
//  * playback: seekPart, advance, tick, seekTo, chapter jumps, speed, volume, stop, finishPlayback, playSingleAyah.
//  * repeat commands (D3): the editor's code is compiled by mihrab-core (dsl_compile + includePlan) into
//    [{position, speed, afterMs}] and played instead of the setup-form plan while it is active.
// Audio and downloads run natively (MihrabRecitation.kt). Nothing is downloaded without the user's confirmation.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/mihrab_core.dart';
import '../core/net_guard.dart';

const _channel = MethodChannel('mihrab/platform');
const _husaryRelease = 'https://github.com/mihrabhub/mihrab-recitations/releases/download/husary-hafs-opus-v1/';
const _release = 'https://github.com/mihrabhub/mihrab-recitations/releases/download/recitations-opus-v1/';
// Temporary files are kept while a recitation uses them (a lease). After it ends, a file downloaded on an unmetered
// network is deleted 10 minutes later; one downloaded on a metered network is kept 24 hours, so it is not paid twice. Ceilings per riwaya for temporary files: 100 MiB of files up
// to 10 MiB, 150 MiB of larger ones.
const cacheLimit = 100 * 1024 * 1024;
const largeFile = 10 * 1024 * 1024;
const largeLimit = 150 * 1024 * 1024;
const tempGrace = Duration(minutes: 10);
const meteredGrace = Duration(hours: 24);
const playLease = Duration(hours: 24);

class RecitationItem {
  RecitationItem(this.map)
      : chapter = map['chapter'] as int,
        file = map['file'] as String,
        bytes = map['bytes'] as int,
        sha256 = map['sha256'] as String?,
        intro = (map['intro'] as num?)?.toDouble(),
        basmala = (map['basmala'] as num?)?.toDouble(),
        ayahs = [for (final a in map['ayahs'] as List) [(a[0] as num).toDouble(), (a[1] as num).toDouble()]];
  final Map map;
  final int chapter, bytes;
  final String file;
  final String? sha256;
  final double? intro, basmala;
  final List<List<double>> ayahs;
  String get base => file.startsWith('hafs-husary-') ? _husaryRelease : _release;
}

class RecitationCatalog {
  static Future<Map<String, Map<int, RecitationItem>>>? _load;
  static Future<Map<String, Map<int, RecitationItem>>> load() => _load ??= () async {
        final raw = jsonDecode(await rootBundle.loadString('assets/data/recitation-catalog.json')) as Map;
        return {
          for (final e in raw.entries)
            e.key as String: {
              for (final c in (e.value as Map).entries) int.parse(c.key as String): RecitationItem(c.value as Map),
            },
        };
      }();
}

/// The reader's side of the player (quran-reader.js passes the same object to createMihrabRecitation).
class RecitationScope {
  RecitationScope({
    required this.kind,
    required this.edition,
    required this.first,
    required this.last,
    required this.unit,
    required this.chapters,
    required this.verseText,
    required this.rangeUnits,
    this.unitRows,
    this.surahName,
  });
  final String kind, edition, unit;
  final int first, last;
  final List<({int number, String name, int start, int end})> chapters;
  final String Function(int index) verseText;
  final List<({int start, int end, int number})> Function(String unit) rangeUnits;
  /// Whole-mushaf [first,last] rows of a unit (surah/page/rub/hizb/juz), global verse indexes.
  final List<List<int>> Function(String unit)? unitRows;
  /// Name of any surah by number (the Wird may not contain it).
  final String Function(int number)? surahName;

  String get identity => '$edition:$unit:$first:$last';
  String get name => chapters.isEmpty ? '' : chapters.first.name;
  ({int number, String name, int start, int end})? chapterAt(int index) {
    for (final c in chapters) {
      if (c.start <= index && index <= c.end) return c;
    }
    return null;
  }

  int verseNumber(int index) => index - chapterAt(index)!.start + 1;
  int words(int index) => verseText(index).trim().split(RegExp(r'\s+')).length;

  /// The `scope` of mihrab-core dsl_compile for listening bounds [from, to] (same positions as the reader).
  Map<String, Object?> coreScope(int from, int to) => {
        'first': from,
        'last': to,
        'unit': unit,
        'units': {
          for (final u in const ['surah', 'page', 'rub', 'hizb', 'juz'])
            u: unitRows?.call(u) ?? [for (final r in rangeUnits(u)) [r.start, r.end]],
        },
        'verses': [for (var i = from; i <= to; i++) [i, chapterAt(i)!.number, verseNumber(i)]],
        'words': [for (var i = from; i <= to; i++) [i, words(i)]],
      };
}

/// One loaded chapter package.
class RecitationMedia {
  RecitationMedia(this.item, this.name, this.start, this.path, this.expiry);
  final RecitationItem item;
  final String name;
  final int start; // the chapter's first verse index
  String? path;
  int expiry;
  double get end => item.ayahs.last[1];
}

class RecitationPart {
  RecitationPart({required this.media, required this.start, required this.end, this.ayah, this.basmalaChapter, this.waitAfter = 0, this.rate});
  /// Speed set by the repeat code for this part; null = the player's speed.
  final double? rate;
  final RecitationMedia media;
  final double start, end;
  final int? ayah; // verse index, or null for the intro / basmala
  final int? basmalaChapter;
  int waitAfter; // ms
}

/// The package cache (the source keeps it in the Cache API with x-mihrab-* headers).
class RecitationCache {
  static Directory? _dir;
  static Future<Directory> dir() async {
    if (_dir != null) return _dir!;
    final files = await _channel.invokeMethod<String>('filesDir');
    return _dir = Directory('$files${Platform.pathSeparator}recitations')..createSync(recursive: true);
  }

  static Future<File> _metaFile() async => File('${(await dir()).path}${Platform.pathSeparator}cache-index.json');

  static Future<Map<String, dynamic>> meta() async {
    try {
      final f = await _metaFile();
      if (await f.exists()) return (jsonDecode(await f.readAsString()) as Map).cast<String, dynamic>();
    } catch (_) {}
    return {};
  }

  static Future<void> _saveMeta(Map<String, dynamic> m) async => (await _metaFile()).writeAsString(jsonEncode(m));

  /// readLocalAudio: the verified local package, unless it expired.
  static Future<({String? path, int expiry})> read(RecitationItem item, {bool touch = false}) async {
    final f = File('${(await dir()).path}${Platform.pathSeparator}${item.file}');
    final m = await meta();
    final entry = (m[item.file] as Map?) ?? const {};
    final expiry = (entry['expires'] as num?)?.toInt() ?? 0;
    if (!await f.exists() || await f.length() != item.bytes) return (path: null, expiry: 0);
    if (expiry != 0 && expiry <= DateTime.now().millisecondsSinceEpoch) {
      await remove(item.file);
      return (path: null, expiry: 0);
    }
    if (touch) {
      m[item.file] = {...entry, 'used': DateTime.now().millisecondsSinceEpoch};
      await _saveMeta(m);
    }
    return (path: f.path, expiry: expiry);
  }

  /// fetchAudio + storedAudio: download, verify (native), record expiry and use.
  static Future<String> download(RecitationItem item, {required int expiry, required bool oversized, bool metered = false}) async {
    final path = await _channel.invokeMethod<String>('recitationFetch', {
      'base': item.base,
      'name': item.file,
      'bytes': item.bytes,
      'sha256': item.sha256,
    });
    if (path == null) throw 'Recitation asset failed verification';
    final m = await meta();
    m[item.file] = {
      'expires': expiry,
      'used': DateTime.now().millisecondsSinceEpoch,
      'bytes': item.bytes,
      if (oversized) 'oversized': true,
      if (metered) 'metered': true,
    };
    await _saveMeta(m);
    return path;
  }

  static Future<void> remove(String file) async {
    await _channel.invokeMethod('recitationRemove', {'name': file});
    final m = await meta();
    if (m.remove(file) != null) await _saveMeta(m);
  }

  /// setExpiry: a temporary entry's expiry (saved entries are never touched).
  static Future<void> setExpiry(String file, int expiry) async {
    final m = await meta();
    final entry = m[file] as Map?;
    if (entry == null || entry['oversized'] == true || ((entry['expires'] as num?) ?? 0) == 0) return;
    m[file] = {...entry, 'expires': expiry, 'used': DateTime.now().millisecondsSinceEpoch};
    await _saveMeta(m);
  }

  /// trimCache: drop expired packages; with ceilings, also the least recently played temporary files over the
  /// limits (100 MiB of files up to 10 MiB, 150 MiB of larger ones). [keep] protects the range still playing.
  static Future<void> trim(String riwaya, {Set<String> keep = const {}, bool ceilings = true}) async {
    final m = await meta();
    final now = DateTime.now().millisecondsSinceEpoch;
    final entries = <(String, int, int, bool)>[];
    for (final e in m.entries.toList()) {
      if (!e.key.startsWith('$riwaya-')) continue;
      final v = e.value as Map;
      final expires = (v['expires'] as num?)?.toInt() ?? 0;
      if (expires != 0 && expires <= now) {
        await remove(e.key);
      } else if (expires != 0 && v['oversized'] != true) {
        entries.add((e.key, (v['bytes'] as num?)?.toInt() ?? 0, (v['used'] as num?)?.toInt() ?? 0, v['metered'] == true));
      }
    }
    if (!ceilings) return;
    for (final (large, limit) in [(false, cacheLimit), (true, largeLimit)]) {
      final pool = entries.where((e) => (e.$2 > largeFile) == large).toList()
        // Files paid for on a metered network go last; then the least recently used first.
        ..sort((a, b) => a.$4 != b.$4 ? (a.$4 ? 1 : -1) : a.$3.compareTo(b.$3));
      var total = pool.fold<int>(0, (s, e) => s + e.$2);
      for (final e in pool) {
        if (total <= limit) break;
        if (keep.contains(e.$1)) continue;
        await remove(e.$1);
        total -= e.$2;
      }
    }
  }
}

/// The download window: it only shows the progress (the metered question is asked before, by NetGuard).
typedef DownloadConfirm = Future<({bool download, bool cleanup})?> Function({
  required List<String> names,
  required int bytes,
  required RecitationDownloadProgress progress,
});

class RecitationDownloadProgress extends ChangeNotifier {
  String label = '';
  double fraction = 0;
  bool indeterminate = false;
  bool running = false;
  bool cancelled = false;
  void set(String l, double f, {bool busy = false}) {
    label = l;
    fraction = f;
    indeterminate = busy;
    notifyListeners();
  }
}

class RecitationController extends ChangeNotifier {
  RecitationController({required this.scope, required this.highlight, required this.confirmDownload});

  RecitationScope? Function() scope;
  final void Function(int? ayah, int? basmalaChapter) highlight;
  final DownloadConfirm confirmDownload;

  // Setup form (form.elements).
  bool configuring = true;
  bool dismissed = false;
  int? first, last;
  String? _formWird;
  int rangeCount = 1, verseCount = 1;
  double rangePause = 0, versePause = 0;
  bool smart = false;
  double speed = 1, volume = 1;

  // Repeat commands (editor code). While [code] is set, listen() plays its compiled plan.
  String? code;
  List<Map<String, dynamic>>? _codeSteps;
  String editorSource = '';

  // Playback.
  List<RecitationPart> sequence = [];
  int cursor = 0;
  double _end = 0;
  RecitationMedia? track;
  Map<int, RecitationMedia>? _loaded;
  String? _loadedSignature;
  Timer? _pauseTimer;
  Timer? _ticker;
  bool playing = false;
  bool busy = false;
  double position = 0, duration = 0;
  String notice = '';
  int _request = 0;

  bool get waiting => _pauseTimer != null;
  double get effectiveRate => speed;

  /// sync(): reset the form to the current wird when it changed.
  void syncScope() {
    final s = scope();
    if (s == null) return;
    if (_formWird != s.identity) {
      _formWird = s.identity;
      first = s.first;
      last = s.last;
      rangeCount = 1;
      verseCount = 1;
      smart = false;
      code = null;
      _codeSteps = null;
      editorSource = '';
    }
    if (_loadedSignature != null && !_loadedSignature!.startsWith('${s.identity}:')) stop();
  }

  void setVerseCount(int v) {
    verseCount = v;
    if (verseCount <= 1) smart = false;
    notifyListeners();
  }

  void update(VoidCallback change) {
    change();
    notifyListeners();
  }

  void openSetup() {
    dismissed = false;
    configuring = sequence.isEmpty;
    syncScope();
    notifyListeners();
  }

  // --- loading ---------------------------------------------------------------------------------------------

  Future<Map<int, RecitationMedia>?> _loadWird(RecitationScope s, int from, int to, int id) async {
    final catalog = (await RecitationCatalog.load())[s.edition];
    if (catalog == null) throw 'Recitation catalog unavailable';
    final chapters = s.chapters.where((c) => c.start <= to && c.end >= from).toList();
    for (final c in chapters) {
      if (catalog[c.number]?.ayahs.length != c.end - c.start + 1) {
        throw '[Timing Error] ${c.name} · توقيت الآيات غير متاح بعد';
      }
    }
    final active = <int, RecitationMedia>{};
    final missing = <RecitationMedia>[];
    for (final c in chapters) {
      final item = catalog[c.number]!;
      final local = await RecitationCache.read(item, touch: true);
      final media = RecitationMedia(item, c.name, c.start, local.path, local.expiry);
      active[c.number] = media;
      if (local.path == null) missing.add(media);
      if (id != _request) return null;
    }
    if (missing.isEmpty) return _leased(active);
    final total = missing.fold<int>(0, (n, m) => n + m.item.bytes);
    if (!await NetGuard.instance.allow(NetFeature.recitation, bytes: total) || id != _request) return null;
    _downloadMetered = await NetGuard.instance.tick();
    final progress = RecitationDownloadProgress();
    final decisionFuture = confirmDownload(
      names: [for (final m in missing) m.name],
      bytes: total,
      progress: progress,
    );
    // The confirmation drives the downloads itself through [progress]; see RecitationPanel.
    _pendingDownload = (missing: missing, total: total, progress: progress, id: id);
    final decision = await decisionFuture;
    _pendingDownload = null;
    if (decision == null || !decision.download || id != _request || progress.cancelled) return null;
    // Newly downloaded items have the newest activity timestamp and are evicted last.
    await RecitationCache.trim(s.edition, keep: {for (final m in active.values) m.item.file});
    return _leased(active);
  }

  /// leased(): while a recitation uses temporary files they do not expire; the countdown starts when it ends.
  Future<Map<int, RecitationMedia>> _leased(Map<int, RecitationMedia> active) async {
    final until = DateTime.now().add(playLease).millisecondsSinceEpoch;
    for (final media in active.values) {
      if (media.expiry == 0) continue;
      await RecitationCache.setExpiry(media.item.file, until);
      media.expiry = until;
    }
    return active;
  }

  Timer? _cleanupTimer;
  bool _downloadMetered = false;

  /// releaseTemporary: starts the countdown (10 minutes, or 24 hours if paid on a metered network) of the temporary files in use. Only a recitation that ends
  /// by itself also applies the ceilings (most recently played kept); pausing or going back keeps everything.
  Future<void> _releaseTemporary(bool natural) async {
    final media = [...?_loaded?.values.where((m) => m.expiry != 0)];
    if (media.isEmpty) return;
    final meta = await RecitationCache.meta();
    for (final m in media) {
      final metered = (meta[m.item.file] as Map?)?['metered'] == true;
      final until = DateTime.now().add(metered ? meteredGrace : tempGrace).millisecondsSinceEpoch;
      await RecitationCache.setExpiry(m.item.file, until);
      m.expiry = until;
    }
    final riwaya = scope()?.edition;
    if (natural && riwaya != null) await RecitationCache.trim(riwaya);
    _cleanupTimer?.cancel();
    _cleanupTimer = Timer(tempGrace + const Duration(seconds: 2), () async {
      for (final edition in const ['hafs', 'warsh']) {
        await RecitationCache.trim(edition, ceilings: false);
      }
    });
  }

  ({List<RecitationMedia> missing, int total, RecitationDownloadProgress progress, int id})? _pendingDownload;

  /// Called by the confirmation when the user chose to download: downloads each missing package in turn.
  Future<bool> runDownloads({required bool cleanup}) async {
    final pending = _pendingDownload;
    if (pending == null) return false;
    final p = pending.progress;
    p.running = true;
    final expiry = cleanup ? DateTime.now().add(playLease).millisecondsSinceEpoch : 0;
    var done = 0;
    try {
      for (var i = 0; i < pending.missing.length; i++) {
        if (p.cancelled || pending.id != _request) return false;
        final media = pending.missing[i];
        p.set('جارٍ تحميل ${media.name} (${i + 1} من ${pending.missing.length})…', done / math.max(1, pending.total), busy: true);
        final cached = await RecitationCache.read(media.item, touch: true);
        media.path = cached.path ??
            await RecitationCache.download(media.item, expiry: expiry, oversized: expiry == 0, metered: _downloadMetered);
        media.expiry = cached.path != null ? cached.expiry : expiry;
        done += media.item.bytes;
        p.set(p.label, done / math.max(1, pending.total));
      }
      return true;
    } finally {
      p.running = false;
    }
  }

  // --- planning (planParts, setup form only) ---------------------------------------------------------------

  List<RecitationPart> _plan(RecitationScope s, int from, int to) {
    final loaded = _loaded!;
    var longest = 1;
    for (var i = from; i <= to; i++) {
      longest = math.max(longest, s.words(i));
    }
    final parts = <RecitationPart>[];
    for (var loop = 0; loop < rangeCount; loop++) {
      for (var ayah = from; ayah <= to; ayah++) {
        final chapter = s.chapterAt(ayah)!;
        final media = loaded[chapter.number]!;
        final timing = media.item.ayahs[ayah - media.start];
        if (ayah == media.start) {
          final intro = media.item.intro, basmala = media.item.basmala;
          if (intro != null && intro < (basmala ?? timing[0])) {
            parts.add(RecitationPart(media: media, start: intro, end: basmala ?? timing[0]));
          }
          if (basmala != null && basmala < timing[0]) {
            parts.add(RecitationPart(media: media, start: basmala, end: timing[0], basmalaChapter: chapter.number));
          }
        }
        final rate = math.max(1, s.words(ayah)) / longest;
        final count = smart ? math.max(1, (verseCount * rate).ceil()) : verseCount;
        for (var repeat = 0; repeat < count; repeat++) {
          parts.add(RecitationPart(
            media: media,
            start: timing[0],
            end: timing[1],
            ayah: ayah,
            waitAfter: repeat < count - 1
                ? (versePause * 1000).round()
                : ayah == to && loop < rangeCount - 1
                    ? (rangePause * 1000).round()
                    : 0,
          ));
        }
      }
    }
    return parts;
  }

  /// The compiled code plan as parts: intro/basmala before a chapter's first ayah when playback enters it.
  List<RecitationPart> _codePlan(RecitationScope s, List<Map<String, dynamic>> steps) {
    final loaded = _loaded!;
    final parts = <RecitationPart>[];
    int? previous;
    for (final step in steps) {
      final ayah = (step['position'] as num).toInt();
      final chapter = s.chapterAt(ayah)!;
      final media = loaded[chapter.number]!;
      final timing = media.item.ayahs[ayah - media.start];
      if (ayah == media.start && previous != ayah) {
        final intro = media.item.intro, basmala = media.item.basmala;
        if (intro != null && intro < (basmala ?? timing[0])) {
          parts.add(RecitationPart(media: media, start: intro, end: basmala ?? timing[0]));
        }
        if (basmala != null && basmala < timing[0]) {
          parts.add(RecitationPart(media: media, start: basmala, end: timing[0], basmalaChapter: chapter.number));
        }
      }
      final speed = (step['speed'] as num?)?.toDouble() ?? 1;
      parts.add(RecitationPart(
        media: media,
        start: timing[0],
        end: timing[1],
        ayah: ayah,
        waitAfter: (step['afterMs'] as num?)?.toInt() ?? 0,
        // 1.0 is the core's default when the code sets no speed: keep the player's own speed then.
        rate: speed == 1 ? null : speed,
      ));
      previous = ayah;
    }
    return parts;
  }

  /// Compiles [source] for the current listening bounds. Valid → becomes the active plan (not started).
  /// Returns the core result as is (valid / errors / warnings / sequence).
  Map<String, dynamic> compileCode(String source) {
    final s = scope();
    if (s == null) return {'valid': false, 'errors': [{'line': 1, 'column': 1, 'code': 'NO_WIRD', 'message': 'No current Wird'}]};
    final from = first ?? s.first, to = last ?? s.last;
    final data = MihrabCore.instance.call({
      'action': 'dsl_compile',
      'request': {'source': source, 'scope': s.coreScope(from, to), 'includePlan': true, 'maxSteps': 100000},
    });
    return Map<String, dynamic>.from(data as Map);
  }

  /// «تشغيل» from the editor: compile, then play the code's plan from its first step.
  Future<Map<String, dynamic>> runCode(String source) async {
    Map<String, dynamic> result;
    try {
      result = compileCode(source);
    } on MihrabCoreException catch (e) {
      return {'valid': false, 'errors': [{'line': 1, 'column': 1, 'code': 'CORE', 'message': e.message}]};
    }
    if (result['valid'] != true || result['sequence'] is! List || (result['sequence'] as List).isEmpty) return result;
    final s = scope()!;
    resetPlan();
    code = source;
    editorSource = source;
    _codeSteps = [for (final r in result['sequence'] as List) Map<String, dynamic>.from(r as Map)];
    // the code's own bounds (bounds … -> …) narrow the listening range
    first = (result['first'] as num?)?.toInt() ?? first ?? s.first;
    last = (result['last'] as num?)?.toInt() ?? last ?? s.last;
    await listen();
    return result;
  }

  /// Back to the setup form's plan.
  void clearCode() {
    code = null;
    _codeSteps = null;
    resetPlan();
  }

  // --- playback --------------------------------------------------------------------------------------------

  Future<void> _seekPart() async {
    final part = sequence[cursor];
    if (part.media != track) {
      track = part.media;
      await _channel.invokeMethod('audioLoad', {'path': part.media.path});
      await _channel.invokeMethod('audioVolume', {'volume': volume});
      duration = part.media.end;
    }
    await _applyRate();
    await _channel.invokeMethod('audioSeek', {'ms': (part.start * 1000).round()});
    position = part.start;
    _end = part.end;
    highlight(part.ayah, part.basmalaChapter);
    notifyListeners();
  }

  Future<void> _applyRate() => _channel.invokeMethod('audioRate', {
        'rate': sequence.isNotEmpty && cursor < sequence.length ? (sequence[cursor].rate ?? speed) : speed,
      });

  Future<void> _play() async {
    await _channel.invokeMethod('audioPlay');
    playing = true;
    _ticker?.cancel();
    _ticker = Timer.periodic(const Duration(milliseconds: 40), (_) => _tick());
    notifyListeners();
  }

  Future<void> _pause() async {
    _ticker?.cancel();
    await _channel.invokeMethod('audioPause');
    playing = false;
    notifyListeners();
  }

  bool _ticking = false;
  Future<void> _tick() async {
    if (_ticking || !playing) return;
    _ticking = true;
    try {
      final st = await _channel.invokeMapMethod<String, dynamic>('audioState');
      if (st == null) return;
      position = ((st['position'] as num?) ?? 0) / 1000;
      if (st['completed'] == true || position >= _end) {
        await _advance();
      } else {
        notifyListeners();
      }
    } finally {
      _ticking = false;
    }
  }

  Future<void> _advance() async {
    if (sequence.isEmpty) return;
    final wait = sequence[cursor].waitAfter;
    cursor++;
    if (cursor >= sequence.length) {
      finishPlayback(natural: true);
      return;
    }
    if (wait > 0) {
      await _pause();
      highlight(null, null);
      _pauseTimer = Timer(Duration(milliseconds: wait), () async {
        _pauseTimer = null;
        await _seekPart();
        await _play();
      });
      notifyListeners();
      return;
    }
    final part = sequence[cursor];
    if (part.media == track && (part.start - _end).abs() < .001) {
      _end = part.end;
      if (part.rate != sequence[cursor - 1].rate) await _applyRate();
      highlight(part.ayah, part.basmalaChapter);
      notifyListeners();
    } else {
      final changed = part.media != track;
      await _seekPart();
      // A new chapter is a new player (audioLoad releases the old one): it must be started even though the
      // recitation itself is still playing.
      if (!playing || changed) await _play();
    }
  }

  /// The listen / pause button.
  Future<void> listen() async {
    if (_pauseTimer != null) {
      _pauseTimer!.cancel();
      _pauseTimer = null;
      await _seekPart();
      notifyListeners();
      return;
    }
    if (playing) {
      await _pause();
      return;
    }
    final s = scope();
    if (s == null) return;
    final id = ++_request;
    busy = true;
    notice = '';
    notifyListeners();
    try {
      final from = first ?? s.first, to = last ?? s.last;
      final signature = '${s.identity}:$from:$to';
      final now = DateTime.now().millisecondsSinceEpoch;
      if (_loadedSignature != signature || _loaded!.values.any((m) => m.expiry != 0 && m.expiry <= now)) {
        final media = await _loadWird(s, from, to, id);
        if (media == null || id != _request) {
          if (id == _request) finishPlayback();
          return;
        }
        _loaded = media;
        _loadedSignature = signature;
        sequence = [];
      }
      if (sequence.isEmpty) {
        sequence = _codeSteps != null ? _codePlan(s, _codeSteps!) : _plan(s, from, to);
        cursor = 0;
        await _seekPart();
      }
      configuring = false;
      await _play();
    } catch (e) {
      if (id == _request) {
        finishPlayback();
        final message = '$e';
        notice = RegExp(r'^\[[A-Za-z]+ Error\]').hasMatch(message) ? message : 'تعذر تحميل التلاوة';
      }
    } finally {
      if (id == _request) {
        busy = false;
        notifyListeners();
      }
    }
  }

  /// startButton: a fresh plan from the setup form.
  Future<void> start() async {
    code = null;
    _codeSteps = null;
    resetPlan();
    await listen();
  }

  /// seekTo: inside the parts of the current package only.
  Future<void> seekTo(double time) async {
    if (sequence.isEmpty) return;
    final active = sequence[cursor];
    final slice = [for (var i = 0; i < sequence.length; i++) if (sequence[i].media == active.media) i];
    final lo = slice.map((i) => sequence[i].start).reduce(math.min);
    final hi = slice.map((i) => sequence[i].end).reduce(math.max);
    final desired = math.max(lo, math.min(hi, time));
    if (desired < active.start || desired >= active.end) {
      final targets = desired >= active.end
          ? slice.where((i) => i > cursor).toList()
          : slice.where((i) => i < cursor).toList().reversed.toList();
      for (final i in targets) {
        if (sequence[i].start <= desired && desired < sequence[i].end) {
          cursor = i;
          break;
        }
      }
      _end = sequence[cursor].end;
      await _applyRate();
      highlight(sequence[cursor].ayah, sequence[cursor].basmalaChapter);
    }
    final at = math.max(sequence[cursor].start, math.min(_end - .01, desired));
    await _channel.invokeMethod('audioSeek', {'ms': (at * 1000).round()});
    position = at;
    notifyListeners();
  }

  Future<void> skip(int seconds) => seekTo(position + seconds);

  int chapterPosition(String direction) {
    if (sequence.isEmpty) return -1;
    final current = sequence[cursor].media.item.chapter;
    final target = direction == 'next' ? current + 1 : current - 1;
    return sequence.indexWhere((p) => p.media.item.chapter == target);
  }

  Future<void> jumpChapter(String direction) async {
    final index = chapterPosition(direction);
    if (index < 0) return;
    final wasPlaying = playing;
    cursor = index;
    await _seekPart();
    if (wasPlaying) await _play();
  }

  Future<void> setSpeed(double v) async {
    speed = v;
    await _applyRate();
    notifyListeners();
  }

  Future<void> setVolume(double v) async {
    volume = v;
    await _channel.invokeMethod('audioVolume', {'volume': v});
    notifyListeners();
  }

  void resetPlan() {
    ++_request;
    busy = false;
    _pauseTimer?.cancel();
    _pauseTimer = null;
    _ticker?.cancel();
    _channel.invokeMethod('audioPause');
    playing = false;
    sequence = [];
    highlight(null, null);
    notifyListeners();
  }

  /// Back to the setup form; the temporary files in use start their 10-minute countdown.
  void finishPlayback({bool natural = false}) {
    _releaseTemporary(natural);
    configuring = true;
    resetPlan();
  }

  /// stop(): everything back to the setup form.
  void stop() {
    _releaseTemporary(false);
    resetPlan();
    _channel.invokeMethod('audioRelease');
    track = null;
    _loaded = null;
    _loadedSignature = null;
    configuring = true;
    dismissed = false;
    notifyListeners();
  }

  void dismiss() {
    stop();
    _formWird = null;
    dismissed = true;
    notifyListeners();
  }

  /// playSingleAyah: the ayah bar's play button.
  Future<void> playSingleAyah(int verse) async {
    final s = scope();
    final chapter = s?.chapterAt(verse);
    if (s == null || chapter == null) return;
    dismissed = false;
    stop();
    final id = ++_request;
    notice = '';
    try {
      final media = await _loadWird(s, verse, verse, id);
      if (media == null || id != _request) {
        if (id == _request) finishPlayback();
        return;
      }
      _loaded = media;
      _loadedSignature = '${s.identity}:single:$verse';
      final item = media[chapter.number]!;
      final timing = item.item.ayahs[s.verseNumber(verse) - 1];
      sequence = [RecitationPart(media: item, start: timing[0], end: timing[1], ayah: verse)];
      cursor = 0;
      configuring = false;
      await _seekPart();
      await _play();
    } catch (_) {
      if (id == _request) {
        finishPlayback();
        notice = 'تعذر تحميل التلاوة';
      }
    } finally {
      if (id == _request) notifyListeners();
    }
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _cleanupTimer?.cancel();
    _pauseTimer?.cancel();
    _channel.invokeMethod('audioRelease');
    super.dispose();
  }
}

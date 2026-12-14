import 'dart:math' as math;
// Lessons library controller ("مكتبة السماع"): network + offline downloads + catalog disk cache +
// auto-resume + auto-retry + sleep timer + zero-jank position ValueNotifier around Rust `library_*`.
// Complies with IslamHouse license: user-initiated downloads only, unaltered MP3s, metadata & version
// preserved, attributed to IslamHouse.com and the scholar, with disk size displayed.
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../core/mihrab_core.dart';
import 'dev_auth_client.dart';
import '../core/net_guard.dart';

const _channel = MethodChannel('mihrab/platform');

class LibraryScholar {
  LibraryScholar(Map m)
      : id = (m['id'] as num).toInt(),
        name = m['name'] as String,
        short = m['short'] as String,
        field = m['field'] as String;
  final int id;
  final String name;
  final String short;
  final String field;
}

class LibraryField {
  LibraryField(Map m)
      : id = m['id'] as String,
        ar = m['ar'] as String,
        en = m['en'] as String;
  final String id;
  final String ar;
  final String en;
}

class LibraryChapter {
  LibraryChapter(Map m)
      : title = m['title'] as String,
        url = m['url'] as String,
        sizeMb = (m['sizeMb'] as num).toDouble(),
        minutes = (m['minutes'] as num).toInt();
  final String title;
  final String url;
  final double sizeMb;
  final int minutes;
}

class LibrarySeries {
  LibrarySeries(this.raw)
      : id = (raw['id'] as num).toInt(),
        title = raw['title'] as String,
        displayTitle = (raw['displayTitle'] as String?)?.trim().isNotEmpty == true
            ? raw['displayTitle'] as String
            : raw['title'] as String,
        editionNote = raw['editionNote'] as String?,
        description = raw['description'] as String? ?? '',
        field = raw['field'] as String,
        authorId = (raw['author']?['id'] as num?)?.toInt(),
        authorName = raw['author']?['name'] as String? ?? '',
        minutes = (raw['minutes'] as num).toInt(),
        totalMb = (raw['totalMb'] as num?)?.toDouble() ??
            ((raw['chapters'] as List?) ?? const []).fold<double>(0.0, (a, c) => a + (((c as Map)['sizeMb'] as num?)?.toDouble() ?? 0.0)),
        updated = (raw['updated'] as num?)?.toInt(),
        link = raw['link'] as String,
        chapters = [for (final c in raw['chapters'] as List) LibraryChapter(c as Map)];

  final Map<String, dynamic> raw;
  final int id;
  final String title;
  final String displayTitle;
  final String? editionNote;
  final String description;
  final String field;
  final int? authorId;
  final String authorName;
  final int minutes;
  final double totalMb;
  final int? updated;
  final String link;
  final List<LibraryChapter> chapters;
}

/// High-frequency playback position snapshot delivered via [LibraryService.positionNotifier]
/// so progress bars and timers animate smoothly WITHOUT rebuilding the whole library UI.
@immutable
class PlaybackPosition {
  const PlaybackPosition({
    this.positionMs = 0,
    this.durationMs = 0,
    this.preparing = false,
    this.isPlaying = false,
    this.retrying = false,
  });

  final int positionMs;
  final int durationMs;
  final bool preparing;
  final bool isPlaying;
  final bool retrying;

  double get fraction => durationMs > 0 ? (positionMs / durationMs).clamp(0.0, 1.0) : 0.0;

  @override
  bool operator ==(Object other) =>
      other is PlaybackPosition &&
      other.positionMs == positionMs &&
      other.durationMs == durationMs &&
      other.preparing == preparing &&
      other.isPlaying == isPlaying &&
      other.retrying == retrying;

  @override
  int get hashCode => Object.hash(positionMs, durationMs, preparing, isPlaying, retrying);
}

class DownloadedChapterMeta {
  const DownloadedChapterMeta({
    required this.seriesId,
    required this.chapter,
    required this.path,
    required this.bytes,
    required this.url,
    required this.seriesUpdated,
    required this.authorName,
    required this.seriesTitle,
    required this.chapterTitle,
  });

  factory DownloadedChapterMeta.fromJson(Map<String, dynamic> m) => DownloadedChapterMeta(
        seriesId: (m['seriesId'] as num).toInt(),
        chapter: (m['chapter'] as num).toInt(),
        path: m['path'] as String,
        bytes: (m['bytes'] as num).toInt(),
        url: m['url'] as String? ?? '',
        seriesUpdated: (m['seriesUpdated'] as num?)?.toInt(),
        authorName: m['authorName'] as String? ?? '',
        seriesTitle: m['seriesTitle'] as String? ?? '',
        chapterTitle: m['chapterTitle'] as String? ?? '',
      );

  final int seriesId;
  final int chapter;
  final String path;
  final int bytes;
  final String url;
  final int? seriesUpdated;
  final String authorName;
  final String seriesTitle;
  final String chapterTitle;

  Map<String, dynamic> toJson() => {
        'seriesId': seriesId,
        'chapter': chapter,
        'path': path,
        'bytes': bytes,
        'url': url,
        'seriesUpdated': seriesUpdated,
        'authorName': authorName,
        'seriesTitle': seriesTitle,
        'chapterTitle': chapterTitle,
        'source': 'IslamHouse.com',
      };
}

class LibraryPlaylistItem {
  LibraryPlaylistItem(Map m)
      : kind = (m['kind'] as String?) ?? 'series',
        seriesId = (m['seriesId'] as num).toInt(),
        chapter = (m['chapter'] as num?)?.toInt(),
        addedAt = (m['addedAt'] as num?)?.toInt() ?? 0;

  final String kind; // 'series' (full book) or 'chapter' (individual audio clip)
  final int seriesId;
  final int? chapter;
  final int addedAt;

  bool get isSeries => kind == 'series';
  bool get isChapter => kind == 'chapter' && chapter != null;
}

class LibraryPlaylist {
  LibraryPlaylist(Map m)
      : id = m['id'] as String,
        name = m['name'] as String,
        createdAt = (m['createdAt'] as num?)?.toInt() ?? 0,
        updatedAt = (m['updatedAt'] as num?)?.toInt() ?? 0,
        items = [for (final it in (m['items'] as List?) ?? const []) LibraryPlaylistItem(it as Map)];

  final String id;
  final String name;
  final int createdAt;
  final int updatedAt;
  final List<LibraryPlaylistItem> items;

  List<LibraryPlaylistItem> get bookItems => items.where((i) => i.isSeries).toList();
  List<LibraryPlaylistItem> get chapterItems => items.where((i) => i.isChapter).toList();

  bool containsSeries(int seriesId) => items.any((i) => i.isSeries && i.seriesId == seriesId);
  bool containsChapter(int seriesId, int ch) =>
      items.any((i) => i.isChapter && i.seriesId == seriesId && i.chapter == ch);
}

class _ScholarPages {
  final List<int> ids = [];
  int loaded = 0;
  int pages = 1;
  int total = 0;
  bool loading = false;
  bool get more => loaded < pages;
}

class LibraryService extends ChangeNotifier {
  LibraryService._() {
    _bindPlatformCommands();
  }
  static final LibraryService instance = LibraryService._();

  final _core = MihrabCore.instance;
  List<LibraryScholar> scholars = const [];
  List<LibraryField> fields = const [];
  bool _ready = false;

  // Regional filter context (for hiding scholar 583186 in Morocco unless cryptographically attested).
  String? _countryCode;
  double? _lat;
  double? _lng;
  bool devIncludeRestricted = false;
  bool devAuthInProgress = false;
  String? _deviceId;
  String? _lastDevHost;
  Map<String, dynamic>? _devAuthLease;
  bool regionFiltered = false;

  // Optional active playlist clip queue when playing individual chapters from a custom playlist
  List<(int seriesId, int chapter)> _clipQueue = const [];
  int _clipQueueIndex = -1;

  final Map<int, LibrarySeries> series = {};
  final Map<int, _ScholarPages> _byScholar = {};
  Map<String, dynamic> progress = {};
  Map<String, dynamic>? home;
  bool homeLoading = false;
  bool refreshingInBackground = false;
  String? homeError;

  String? _baseDir;
  File? _progressFileRef;
  File? _catalogCacheRef;
  File? _downloadsManifestRef;

  // Offline downloads: key = "$seriesId:$chapter"
  final Map<String, DownloadedChapterMeta> downloads = {};
  final Map<String, double> downloadProgress = {}; // 0.0..1.0 while actively downloading

  // High-frequency position notifier (isolates timer ticks from full screen rebuilds!)
  final ValueNotifier<PlaybackPosition> positionNotifier = ValueNotifier(const PlaybackPosition());
  // Structural presence notifier so main.dart ONLY updates bottom padding when mini-player appears/disappears!
  final ValueNotifier<bool> hasPlayingNotifier = ValueNotifier(false);

  // O(1) memoized caches (zero JSON/FFI work during build() or tab switches!)
  List<LibraryPlaylist> _cachedPlaylists = const [];
  Set<int> _playlistSeriesIds = const {};
  Set<String> _playlistChapterKeys = const {};
  Set<String> _favoriteSeriesIds = const {};
  Set<String> _favoriteChapterKeys = const {};
  final Map<int, List<Map<String, dynamic>>> _fitCache = {};
  final Map<String, Map<String, dynamic>> _searchCache = {};

  void _invalidateDerivedCaches() {
    _fitCache.clear();
    _searchCache.clear();
  }

  void _refreshProgressIndex() {
    _favoriteSeriesIds = {
      for (final x in (progress['favorites'] as List?) ?? const []) '$x',
    };
    _favoriteChapterKeys = {
      for (final x in (progress['favoriteChapters'] as List?) ?? const []) '$x',
    };
    final pls = <LibraryPlaylist>[];
    final pSeries = <int>{};
    final pChapters = <String>{};
    for (final raw in (progress['playlists'] as List?) ?? const []) {
      final pl = LibraryPlaylist(raw as Map);
      pls.add(pl);
      for (final it in pl.items) {
        if (it.isSeries) {
          pSeries.add(it.seriesId);
        } else if (it.isChapter) {
          pChapters.add('${it.seriesId}:${it.chapter}');
        }
      }
    }
    _cachedPlaylists = pls;
    _playlistSeriesIds = pSeries;
    _playlistChapterKeys = pChapters;
    _invalidateDerivedCaches();
  }

  void _setPlaying(LibrarySeries? next) {
    playing = next;
    final has = next != null;
    if (hasPlayingNotifier.value != has) {
      hasPlayingNotifier.value = has;
    }
  }

  // Player state (structural changes notify ChangeNotifier listeners).
  LibrarySeries? playing;
  int chapter = 0;
  int positionMs = 0;
  int durationMs = 0;
  bool isPlaying = false;
  bool preparing = false;
  bool retrying = false;
  bool _pendingResumeOnly = false;
  String? playError;
  double rate = 1.0;
  bool stopAtChapterEnd = false;
  DateTime? sleepUntil;
  Timer? _ticker;
  Timer? _retryTimer;
  Timer? _reconnectTimer;
  int _retryAttempt = 0;
  int _lastSaved = 0;
  bool _completing = false;
  bool _ecoMode = false;

  // Live connectivity & App Settings network policy
  bool appNetworkDisabled = false;
  bool deviceOffline = false;
  bool get isOffline => appNetworkDisabled || deviceOffline;

  /// Syncs the user's "Allow app internet access" switch from App Settings.
  void updateNetworkPolicy(bool allowInternet) {
    final disabled = !allowInternet;
    if (appNetworkDisabled == disabled) return;
    appNetworkDisabled = disabled;
    if (disabled) {
      _retryTimer?.cancel();
      retrying = false;
      if (preparing && playing != null && !isDownloaded(playing!.id, chapter)) {
        preparing = false;
        isPlaying = false;
        playError = 'app_offline';
        _ticker?.cancel();
        _emitPosition();
      }
    } else {
      unawaited(checkConnectivity(autoReloadIfEmpty: true));
    }
    notifyListeners();
  }

  /// Checks real internet reachability (fast 1.8s DNS lookup). Starts lightweight 4s
  /// reconnect watch ONLY while offline (0 polling when online).
  Future<bool> checkConnectivity({bool autoReloadIfEmpty = false}) async {
    if (appNetworkDisabled) {
      _reconnectTimer?.cancel();
      return false;
    }
    try {
      final res = await InternetAddress.lookup('api3.islamhouse.com')
          .timeout(const Duration(milliseconds: 1800));
      final online = res.isNotEmpty && res.first.rawAddress.isNotEmpty;
      if (online) {
        final wasOffline = deviceOffline;
        deviceOffline = false;
        _reconnectTimer?.cancel();
        if (wasOffline) {
          notifyListeners();
          if (autoReloadIfEmpty && series.isEmpty) {
            unawaited(loadHome(force: true));
          }
        }
        return true;
      }
    } catch (_) {}
    if (!deviceOffline) {
      deviceOffline = true;
      notifyListeners();
    }
    _startReconnectWatch();
    return false;
  }

  void _startReconnectWatch() {
    if (appNetworkDisabled || _reconnectTimer?.isActive == true) return;
    _reconnectTimer = Timer.periodic(const Duration(seconds: 4), (_) async {
      if (appNetworkDisabled) {
        _reconnectTimer?.cancel();
        return;
      }
      await checkConnectivity(autoReloadIfEmpty: true);
    });
  }

  void setPerformanceEco(bool eco) {
    if (_ecoMode == eco) return;
    _ecoMode = eco;
    if (_ticker?.isActive == true) {
      _startTicker();
    }
  }

  /// A tapped notification's target (`tab-prayers`, `tab-adhkar:morning`…); set by the app shell.
  static void Function(String tabId)? onOpenTab;

  void _bindPlatformCommands() {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'openTab') {
        onOpenTab?.call('${call.arguments}');
        return null;
      }
      if (call.method == 'streamCommand') {
        final cmd = call.arguments as String?;
        if (cmd == 'next') {
          final s = playing;
          if (s != null && chapter + 1 < s.chapters.length) {
            await open(s, chapter + 1, startMs: 0);
          }
        } else if (cmd == 'prev') {
          final s = playing;
          if (s != null) {
            if (positionMs > 4000) {
              await seek(0);
            } else if (chapter > 0) {
              await open(s, chapter - 1, startMs: 0);
            }
          }
        } else if (cmd == 'close') {
          await close();
        }
      }
    });
  }

  Map<String, Object?> _regionArgs() => {
        if (_countryCode != null) 'countryCode': _countryCode,
        if (_lat != null) 'lat': _lat,
        if (_lng != null) 'lng': _lng,
        'includeRestricted': devIncludeRestricted,
      };

  /// Syncs location from AppState so the Rust regional filter stays up-to-date automatically.
  void updateRegion({String? countryCode, double? lat, double? lng}) {
    final norm = countryCode?.trim().toUpperCase();
    _refreshProgressIndex();
    if (_countryCode == norm && _lat == lat && _lng == lng && _ready) return;
    _countryCode = norm;
    _lat = lat;
    _lng = lng;
    _reloadCatalog();
    _rebuildHome();
    notifyListeners();
  }

  String _ensureDeviceId() {
    if (_deviceId != null && _deviceId!.isNotEmpty) return _deviceId!;
    final saved = progress['deviceId'] as String?;
    if (saved != null && saved.trim().isNotEmpty) {
      _deviceId = saved.trim();
      return _deviceId!;
    }
    final rng = Random.secure();
    final sb = StringBuffer('mihrab_');
    for (var i = 0; i < 12; i++) {
      sb.write(rng.nextInt(256).toRadixString(16).padLeft(2, '0'));
    }
    _deviceId = sb.toString();
    progress['deviceId'] = _deviceId;
    return _deviceId!;
  }

  /// Cryptographically authenticates Developer Mode via Ed25519 challenge-response against
  /// the legitimate developer PC (or local loopback Guardian on Desktop).
  /// Never trusts an unverified boolean!
  Future<DevAuthResult> authenticateDeveloperMode({String? preferredHost}) async {
    if (devAuthInProgress) {
      return const DevAuthResult(verified: false, reason: 'busy');
    }
    devAuthInProgress = true;
    notifyListeners();
    try {
      final deviceId = _ensureDeviceId();
      final res = await DevAuthClient.authenticate(
        deviceId: deviceId,
        preferredHost: preferredHost ?? _lastDevHost,
      );
      if (res.verified) {
        devIncludeRestricted = true;
        _devAuthLease = res.lease;
        if (res.host != null) _lastDevHost = res.host;
        progress['devAuthLease'] = res.lease;
        if (_lastDevHost != null) progress['lastDevHost'] = _lastDevHost;
        progress['deviceId'] = deviceId;
        await _saveProgress();
        _reloadCatalog();
        for (final s in scholars) {
          if (!_byScholar.containsKey(s.id)) {
            loadScholar(s.id).catchError((_) {});
          }
        }
        _rebuildHome();
      }
      return res;
    } finally {
      devAuthInProgress = false;
      notifyListeners();
    }
  }

  /// Disables Developer Mode immediately and revokes the stored signed lease.
  Future<void> disableDeveloperMode() async {
    devIncludeRestricted = false;
    _devAuthLease = null;
    progress.remove('devAuthLease');
    await _saveProgress();
    _reloadCatalog();
    _rebuildHome();
    notifyListeners();
  }

  void _reloadCatalog() {
    final cat = _core.call({'action': 'library_catalog', ..._regionArgs()}) as Map;
    scholars = [for (final s in cat['scholars'] as List) LibraryScholar(s as Map)];
    fields = [for (final f in cat['fields'] as List) LibraryField(f as Map)];
    regionFiltered = cat['regionFiltered'] == true;
    _ready = true;
  }

  void _init() {
    if (_ready) return;
    _reloadCatalog();
  }

  LibraryScholar? scholar(int? id) => scholars.where((s) => s.id == id).firstOrNull;
  LibraryField field(String id) => fields.firstWhere((f) => f.id == id, orElse: () => fields.last);
  List<LibrarySeries> scholarSeries(int id) =>
      [for (final i in _byScholar[id]?.ids ?? const <int>[]) if (series[i] != null) series[i]!];
  bool scholarHasMore(int id) => _byScholar[id]?.more ?? true;
  bool scholarLoading(int id) => _byScholar[id]?.loading ?? false;
  int scholarTotal(int id) => _byScholar[id]?.total ?? 0;
  Map<String, dynamic>? entry(int id) => (progress['series'] as Map?)?['$id'] as Map<String, dynamic>?;
  List bookmarks() => (progress['bookmarks'] as List?) ?? const [];

  bool isSeriesFavorite(int seriesId) => _favoriteSeriesIds.contains('$seriesId');

  bool isChapterFavorite(int seriesId, int ch) => _favoriteChapterKeys.contains('$seriesId:$ch');

  int get favoritesCount => _favoriteSeriesIds.length;
  int get downloadsCount => downloads.length;
  int get totalDownloadedBytes => downloads.values.fold<int>(0, (sum, d) => sum + d.bytes);

  /// Builds the daily Audio Library notification payload for Rust `notify_plan`
  ///.
  Map<String, Object?> notificationRecommendation() {
    final h = home;
    if (h != null) {
      final cont = (h['continue'] as List?) ?? const [];
      if (cont.isNotEmpty) {
        final first = cont.first as Map;
        final sid = int.tryParse('${first['seriesId']}');
        final s = sid == null ? null : series[sid];
        if (s != null && s.chapters.isNotEmpty) {
          final ch = ((first['chapter'] as num?)?.toInt() ?? 0).clamp(0, s.chapters.length - 1);
          final sch = scholar(s.authorId)?.short ?? s.authorName;
          return {
            'audioLesson': true,
            'seriesId': s.id,
            'chapter': ch,
            'title': 'تابع سماع: ${s.displayTitle} · ${s.chapters[ch].title}${sch.isNotEmpty ? ' ($sch)' : ''}',
          };
        }
      }
      final daily = h['daily'] as Map?;
      if (daily != null) {
        final sid = int.tryParse('${daily['seriesId']}');
        final s = sid == null ? null : series[sid];
        if (s != null && s.chapters.isNotEmpty) {
          final ch = ((daily['chapter'] as num?)?.toInt() ?? 0).clamp(0, s.chapters.length - 1);
          final sch = scholar(s.authorId)?.short ?? s.authorName;
          return {
            'audioLesson': true,
            'seriesId': s.id,
            'chapter': ch,
            'title': 'درس اليوم: ${s.displayTitle}${sch.isNotEmpty ? ' · $sch' : ''}',
          };
        }
      }
    }
    return const {
      'audioLesson': true,
      'title': 'حان موعد سماع درس نافع في مكتبة السماع.',
    };
  }

  // ---- Custom Playlists ("قوائم السماع") — O(1) cached lookups ----
  List<LibraryPlaylist> get playlists => _cachedPlaylists;
  int get playlistsCount => _cachedPlaylists.length;
  LibraryPlaylist? playlistById(String id) => _cachedPlaylists.where((p) => p.id == id).firstOrNull;
  bool isSeriesInAnyPlaylist(int seriesId) => _playlistSeriesIds.contains(seriesId);
  bool isChapterInAnyPlaylist(int seriesId, int ch) => _playlistChapterKeys.contains('$seriesId:$ch');

  Future<String?> createPlaylist(String name) async {
    final clean = name.trim();
    if (clean.isEmpty) return null;
    final id = 'pl_${DateTime.now().millisecondsSinceEpoch}';
    await event({'type': 'playlist_create', 'id': id, 'name': clean});
    return id;
  }

  Future<void> renamePlaylist(String id, String name) =>
      event({'type': 'playlist_rename', 'id': id, 'name': name.trim()});

  Future<void> deletePlaylist(String id) => event({'type': 'playlist_delete', 'id': id});

  Future<void> togglePlaylistSeries(String playlistId, int seriesId) =>
      event({'type': 'playlist_toggle_item', 'id': playlistId, 'kind': 'series', 'seriesId': seriesId});

  Future<void> togglePlaylistChapter(String playlistId, int seriesId, int ch) => event({
        'type': 'playlist_toggle_item',
        'id': playlistId,
        'kind': 'chapter',
        'seriesId': seriesId,
        'chapter': ch,
      });

  /// Plays a sequence of individual clips from a custom playlist.
  Future<void> playPlaylistClips(List<(LibrarySeries, int)> clips, {int startIndex = 0}) async {
    if (clips.isEmpty) return;
    final idx = startIndex.clamp(0, clips.length - 1);
    _clipQueue = [for (final c in clips) (c.$1.id, c.$2)];
    _clipQueueIndex = idx;
    await open(clips[idx].$1, clips[idx].$2, startMs: 0, keepQueue: true);
  }

  static String _dlKey(int seriesId, int ch) => '$seriesId:$ch';
  bool isDownloaded(int seriesId, int ch) => downloads.containsKey(_dlKey(seriesId, ch));
  double? chapterDownloadProgress(int seriesId, int ch) => downloadProgress[_dlKey(seriesId, ch)];
  bool isSeriesDownloaded(LibrarySeries s) =>
      s.chapters.isNotEmpty && List.generate(s.chapters.length, (i) => isDownloaded(s.id, i)).every((v) => v);
  int seriesDownloadedCount(LibrarySeries s) =>
      List.generate(s.chapters.length, (i) => isDownloaded(s.id, i)).where((v) => v).length;

  /// Real recorded duration (in minutes) if the chapter was opened before, else IslamHouse estimate.
  int chapterDisplayMinutes(int seriesId, int ch, int fallbackMinutes) {
    final durs = entry(seriesId)?['durations'] as Map?;
    final ms = (durs?['$ch'] as num?)?.toInt();
    if (ms != null && ms > 0) return (ms / 60000).ceil().clamp(1, 9999);
    return fallbackMinutes;
  }

  Future<String> _dir() async {
    if (_baseDir != null) return _baseDir!;
    if (Platform.isAndroid) {
      _baseDir = await _channel.invokeMethod<String>('filesDir') ?? Directory.systemTemp.path;
    } else {
      _baseDir = '${Platform.environment['APPDATA'] ?? Directory.systemTemp.path}${Platform.pathSeparator}Mihrab-native';
    }
    await Directory(_baseDir!).create(recursive: true);
    return _baseDir!;
  }

  Future<File> _progressFile() async => _progressFileRef ??= File('${await _dir()}/lessons-library.json');
  Future<File> _catalogCacheFile() async => _catalogCacheRef ??= File('${await _dir()}/lessons-catalog-cache.json');
  Future<File> _downloadsManifestFile() async => _downloadsManifestRef ??= File('${await _dir()}/lessons-downloads.json');

  Future<void> _loadProgress() async {
    try {
      final f = await _progressFile();
      if (await f.exists()) {
        progress = Map<String, dynamic>.from(jsonDecode(await f.readAsString()) as Map);
        _deviceId = progress['deviceId'] as String?;
        _lastDevHost = progress['lastDevHost'] as String?;
        final rawLease = progress['devAuthLease'];
        if (rawLease is Map && _deviceId != null) {
          final lease = Map<String, dynamic>.from(rawLease);
          // Re-verify Ed25519 signature via Rust on startup — editing JSON manually CANNOT spoof dev mode!
          if (DevAuthClient.verifyStoredLease(lease, _deviceId!)) {
            _devAuthLease = lease;
            devIncludeRestricted = true;
          } else {
            _devAuthLease = null;
            devIncludeRestricted = false;
            progress.remove('devAuthLease');
          }
        } else {
          devIncludeRestricted = false;
        }
      }
    } catch (_) {
      progress = {};
    }
    _refreshProgressIndex();
    await _loadDownloadsManifest();
  }

  Future<void> _saveProgress() async {
    try {
      final f = await _progressFile();
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(jsonEncode(progress));
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<void> _loadDownloadsManifest() async {
    try {
      final f = await _downloadsManifestFile();
      if (!await f.exists()) return;
      final decoded = jsonDecode(await f.readAsString()) as Map;
      downloads.clear();
      for (final e in decoded.entries) {
        final meta = DownloadedChapterMeta.fromJson(Map<String, dynamic>.from(e.value as Map));
        if (await File(meta.path).exists()) {
          downloads[e.key as String] = meta;
        }
      }
    } catch (_) {}
  }

  Future<void> _saveDownloadsManifest() async {
    try {
      final f = await _downloadsManifestFile();
      final tmp = File('${f.path}.tmp');
      final map = {for (final e in downloads.entries) e.key: e.value.toJson()};
      await tmp.writeAsString(jsonEncode(map));
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<bool> _loadCatalogCache() async {
    try {
      final f = await _catalogCacheFile();
      if (!await f.exists()) return false;
      final decoded = jsonDecode(await f.readAsString()) as Map;
      final rawSeries = (decoded['series'] as List?) ?? const [];
      if (rawSeries.isEmpty) return false;
      for (final item in rawSeries) {
        final map = Map<String, dynamic>.from(item as Map);
        // Backfill displayTitle via Rust if cached from an older schema
        if (map['displayTitle'] == null) {
          final cleaned = _core.call({
            'action': 'library_clean_title',
            'title': map['title'] ?? '',
            'author': map['author']?['name'] ?? '',
          }) as Map;
          map['displayTitle'] = cleaned['displayTitle'];
          map['editionNote'] = cleaned['editionNote'];
        }
        final s = LibrarySeries(map);
        series[s.id] = s;
      }
      final bySch = (decoded['byScholar'] as Map?) ?? const {};
      for (final e in bySch.entries) {
        final id = int.tryParse('${e.key}');
        if (id == null) continue;
        final m = e.value as Map;
        final pages = _byScholar.putIfAbsent(id, _ScholarPages.new);
        pages.ids
          ..clear()
          ..addAll(((m['ids'] as List?) ?? const []).map((x) => (x as num).toInt()));
        pages.loaded = (m['loaded'] as num?)?.toInt() ?? 1;
        pages.pages = (m['pages'] as num?)?.toInt() ?? 1;
        pages.total = (m['total'] as num?)?.toInt() ?? pages.ids.length;
      }
      return series.isNotEmpty;
    } catch (_) {
      return false;
    }
  }

  Future<void> _saveCatalogCache() async {
    try {
      final f = await _catalogCacheFile();
      final doc = {
        'savedAt': DateTime.now().millisecondsSinceEpoch,
        'source': 'IslamHouse.com',
        'series': [for (final s in series.values) s.raw],
        'byScholar': {
          for (final e in _byScholar.entries)
            '${e.key}': {
              'ids': e.value.ids,
              'loaded': e.value.loaded,
              'pages': e.value.pages,
              'total': e.value.total,
            },
        },
      };
      // Offload multi-MB JSON serialization off the UI isolate so navigation never janks!
      final encoded = await Isolate.run(() => jsonEncode(doc));
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(encoded);
      await tmp.rename(f.path);
    } catch (_) {}
  }

  Future<void> event(Map<String, Object?> e, {bool save = true, bool rebuild = true}) async {
    progress = Map<String, dynamic>.from(_core.call({
      'action': 'library_apply',
      'progress': progress,
      'event': e,
      'nowMs': DateTime.now().millisecondsSinceEpoch,
    }) as Map);
    if (_deviceId != null) progress['deviceId'] = _deviceId;
    if (_lastDevHost != null) progress['lastDevHost'] = _lastDevHost;
    if (_devAuthLease != null && devIncludeRestricted) {
      progress['devAuthLease'] = _devAuthLease;
    } else {
      progress.remove('devAuthLease');
    }
    _refreshProgressIndex();
    if (save) await _saveProgress();
    if (rebuild) {
      _rebuildHome();
      notifyListeners();
    }
  }

  Future<Map<String, dynamic>> _get(String url) async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 20);
    client.userAgent = 'Mihrab/1.0';
    try {
      final req = await client.getUrl(Uri.parse(url));
      final res = await req.close().timeout(const Duration(seconds: 40));
      if (res.statusCode != 200) throw HttpException('HTTP ${res.statusCode}');
      return jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }

  /// Loads the next page of one scholar's audio series.
  Future<void> loadScholar(int id, {bool batch = false}) async {
    _init();
    final pages = _byScholar.putIfAbsent(id, _ScholarPages.new);
    if (pages.loading || !pages.more) return;
    pages.loading = true;
    if (!batch) notifyListeners();
    try {
      final url = _core.call({
        'action': 'library_url',
        'authorId': id,
        'page': pages.loaded + 1,
        ..._regionArgs(),
      }) as String;
      final parsed = _core.call({'action': 'library_parse', 'payload': await _get(url)}) as Map;
      for (final raw in parsed['series'] as List) {
        final s = LibrarySeries(Map<String, dynamic>.from(raw as Map));
        series[s.id] = s;
        if (!pages.ids.contains(s.id)) pages.ids.add(s.id);
      }
      pages.loaded = (parsed['page'] as num).toInt();
      pages.pages = (parsed['pages'] as num).toInt();
      pages.total = (parsed['total'] as num).toInt();
      _invalidateDerivedCaches();
      if (!batch) unawaited(_saveCatalogCache());
    } finally {
      pages.loading = false;
      if (!batch) notifyListeners();
    }
  }

  /// Restores last-played lesson into ready-to-resume mini-player automatically on app start.
  void _restoreLastPlayedIfNeeded() {
    if (playing != null) return;
    final lp = progress['lastPlayed'];
    if (lp is! Map) return;
    final sid = int.tryParse('${lp['seriesId']}');
    if (sid == null) return;
    final s = series[sid];
    if (s == null || s.chapters.isEmpty) return;
    final ch = ((lp['chapter'] as num?)?.toInt() ?? 0).clamp(0, s.chapters.length - 1);
    final pos = (lp['positionMs'] as num?)?.toInt() ?? 0;
    final savedDur = ((entry(sid)?['durations'] as Map?)?['$ch'] as num?)?.toInt() ?? 0;

    _setPlaying(s);
    chapter = ch;
    positionMs = pos;
    durationMs = savedDur;
    isPlaying = false;
    preparing = false;
    _pendingResumeOnly = true;
    _emitPosition();
  }

  /// Instant cache-first load: shows cached catalog in <50ms, restores last played lesson,
  /// then refreshes IslamHouse pages cleanly in the background.
  Future<void> loadHome({bool force = false}) async {
    if (progress.isEmpty) await _loadProgress();
    _reloadCatalog();

    if (homeLoading && !force) return;
    if (home != null && !force) return;

    final hadCache = !force && series.isEmpty && await _loadCatalogCache();
    if (hadCache || series.isNotEmpty) {
      _rebuildHome();
      _restoreLastPlayedIfNeeded();
      notifyListeners();
    }

    if (!force && hadCache) {
      // Check freshness — refresh quietly in background without blocking the UI
      if (appNetworkDisabled) return;
      refreshingInBackground = true;
      notifyListeners();
      unawaited(_fetchAllScholars(force: false).whenComplete(() {
        refreshingInBackground = false;
        notifyListeners();
      }));
      return;
    }

    if (appNetworkDisabled) {
      homeLoading = false;
      homeError = 'app_offline';
      notifyListeners();
      return;
    }

    homeLoading = true;
    homeError = null;
    notifyListeners();
    final anyOk = await _fetchAllScholars(force: force);
    if (!anyOk && series.isEmpty) {
      homeError = 'offline';
      deviceOffline = true;
      _startReconnectWatch();
    } else if (anyOk && deviceOffline) {
      deviceOffline = false;
      _reconnectTimer?.cancel();
    }
    homeLoading = false;
    _rebuildHome();
    _restoreLastPlayedIfNeeded();
    notifyListeners();
  }

  Future<bool> _fetchAllScholars({required bool force}) async {
    if (appNetworkDisabled) return false;
    final results = await Future.wait(scholars.map((s) async {
      try {
        if (force) _byScholar.remove(s.id);
        await loadScholar(s.id, batch: true);
        return true;
      } catch (_) {
        return false;
      }
    }));
    final ok = results.contains(true);
    if (ok) {
      if (deviceOffline) {
        deviceOffline = false;
        _reconnectTimer?.cancel();
      }
      _invalidateDerivedCaches();
      _rebuildHome();
      unawaited(_saveCatalogCache());
    } else {
      if (!deviceOffline) {
        deviceOffline = true;
        _startReconnectWatch();
      }
    }
    return ok;
  }

  bool _isSeriesHiddenByRegion(LibrarySeries s) =>
      regionFiltered && !devIncludeRestricted && s.authorId == 583186;

  void _rebuildHome() {
    if (!_ready || series.isEmpty) return;
    _invalidateDerivedCaches();
    final now = DateTime.now();
    // Pass slimmed series summaries (saves ~98% JSON/FFI payload — <1ms instead of ~200ms!)
    final slimSeries = [
      for (final s in series.values)
        {
          'id': s.id,
          'field': s.field,
          'author': {'id': s.authorId},
          'chapters': List<int>.filled(s.chapters.length, 0),
        },
    ];
    home = Map<String, dynamic>.from(_core.call({
      'action': 'library_home',
      'series': slimSeries,
      'progress': progress,
      'day': '${now.year}-${now.month}-${now.day}',
      ..._regionArgs(),
    }) as Map);
  }

  /// O(1) memoized "I have N minutes" matching computed directly over in-memory Dart series (<0.3ms, zero FFI stall!).
  List fit(int minutes) {
    if (series.isEmpty) return const [];
    final cached = _fitCache[minutes];
    if (cached != null) return cached;

    final limit = minutes.toDouble();
    final rows = <(int priority, double gap, Map<String, dynamic> item)>[];
    for (final s in series.values) {
      if (_isSeriesHiddenByRegion(s) || s.chapters.isEmpty) continue;
      final e = entry(s.id);
      int idx = 0;
      bool started = false;
      if (e != null) {
        final done = ((e['done'] as List?) ?? const []).cast<num>().map((n) => n.toInt()).toSet();
        if (done.length >= s.chapters.length) continue;
        final cur = (e['chapter'] as num?)?.toInt() ?? 0;
        if (!done.contains(cur) && cur >= 0 && cur < s.chapters.length) {
          idx = cur;
          started = ((e['positionMs'] as num?)?.toInt() ?? 0) > 0;
        } else {
          final firstUndone = List.generate(s.chapters.length, (i) => i).where((i) => !done.contains(i)).firstOrNull;
          if (firstUndone == null) continue;
          idx = firstUndone;
        }
      }
      final ch = s.chapters[idx];
      final realMs = ((e?['durations'] as Map?)?['$idx'] as num?)?.toDouble();
      var length = (realMs != null && realMs > 0) ? (realMs / 60000.0) : ch.minutes.toDouble();
      if (started) {
        length -= (((e?['positionMs'] as num?)?.toDouble() ?? 0.0) / 60000.0);
      }
      if (length <= 0 || length > limit) continue;
      rows.add((
        started ? 0 : 1,
        limit - length,
        {'seriesId': s.id, 'chapter': idx, 'minutes': length.ceil(), 'started': started},
      ));
    }
    rows.sort((a, b) {
      final p = a.$1.compareTo(b.$1);
      return p != 0 ? p : a.$2.compareTo(b.$2);
    });
    final out = [for (final r in rows.take(16)) r.$3];
    _fitCache[minutes] = out;
    return out;
  }

  static String _normAr(String input) {
    final sb = StringBuffer();
    for (final rune in input.trim().toLowerCase().runes) {
      // Strip Arabic diacritics & tatweel
      if ((rune >= 0x064B && rune <= 0x065F) || rune == 0x0670 || rune == 0x0640) continue;
      switch (rune) {
        case 0x0622: // آ
        case 0x0623: // أ
        case 0x0625: // إ
        case 0x0671: // ٱ
          sb.writeCharCode(0x0627); // ا
        case 0x0629: // ة
          sb.writeCharCode(0x0647); // ه
        case 0x0649: // ى
          sb.writeCharCode(0x064A); // ي
        default:
          sb.writeCharCode(rune);
      }
    }
    return sb.toString();
  }

  /// Instant (<0.5ms) memoized Arabic-normalized search & filter across books, scholars, fields, favorites, & lessons.
  Map<String, dynamic> search({
    String query = '',
    String? field,
    int? scholarId,
    bool onlyFavorites = false,
  }) {
    if (series.isEmpty) return const {'seriesIds': [], 'chapters': []};
    final cacheKey = '$query|${field ?? ''}|${scholarId ?? ''}|$onlyFavorites|$devIncludeRestricted';
    final cached = _searchCache[cacheKey];
    if (cached != null) return cached;

    final q = _normAr(query);
    final tokens = q.isEmpty ? const <String>[] : q.split(RegExp(r'\s+')).where((t) => t.isNotEmpty).toList();
    final matchedBooks = <(int score, int chapters, int id)>[];
    final matchedChapters = <Map<String, dynamic>>[];

    for (final s in series.values) {
      if (_isSeriesHiddenByRegion(s)) continue;
      if (field != null && field.isNotEmpty && field != 'all' && s.field != field) continue;
      if (scholarId != null && s.authorId != scholarId) continue;
      if (onlyFavorites && !isSeriesFavorite(s.id)) continue;

      if (tokens.isEmpty) {
        matchedBooks.add((10, s.chapters.length, s.id));
        continue;
      }

      final hayTitle = _normAr('${s.displayTitle} ${s.title}');
      final hayAuthor = _normAr(s.authorName);
      final hayDesc = _normAr(s.description);

      if (tokens.every((t) => hayTitle.contains(t))) {
        matchedBooks.add((0, s.chapters.length, s.id));
      } else if (tokens.every((t) => hayAuthor.contains(t))) {
        matchedBooks.add((1, s.chapters.length, s.id));
      } else if (tokens.every((t) => hayTitle.contains(t) || hayAuthor.contains(t) || hayDesc.contains(t))) {
        matchedBooks.add((2, s.chapters.length, s.id));
      }

      if (matchedChapters.length < 30) {
        for (var i = 0; i < s.chapters.length; i++) {
          final chNorm = _normAr(s.chapters[i].title);
          if (tokens.every((t) => chNorm.contains(t))) {
            matchedChapters.add({'seriesId': s.id, 'chapter': i, 'title': s.chapters[i].title});
            if (matchedChapters.length >= 30) break;
          }
        }
      }
    }

    matchedBooks.sort((a, b) {
      final c = a.$1.compareTo(b.$1);
      return c != 0 ? c : b.$2.compareTo(a.$2);
    });

    final result = <String, dynamic>{
      'seriesIds': [for (final m in matchedBooks) m.$3],
      'chapters': matchedChapters,
    };
    if (_searchCache.length > 32) _searchCache.clear();
    _searchCache[cacheKey] = result;
    return result;
  }

  Future<void> toggleSeriesFavorite(int seriesId) =>
      event({'type': 'favorite', 'seriesId': seriesId});

  Future<void> toggleChapterFavorite(int seriesId, int ch) =>
      event({'type': 'favorite_chapter', 'seriesId': seriesId, 'chapter': ch});

  // ---- User-initiated Offline Downloads (IslamHouse License Compliant) ----

  /// Downloads one chapter unaltered to local app storage, recording IslamHouse metadata & version.
  Future<void> downloadChapter(LibrarySeries s, int chIndex) async {
    if (chIndex < 0 || chIndex >= s.chapters.length) return;
    final key = _dlKey(s.id, chIndex);
    if (downloadProgress.containsKey(key)) return;
    if (!await NetGuard.instance.allow(NetFeature.lessons)) return;
    final ch = s.chapters[chIndex];

    downloadProgress[key] = 0.01;
    notifyListeners();

    // Saved through the audio cache: whatever was already heard is copied, only missing parts are fetched.
    Timer? poll;
    try {
      final dir = Directory('${await _dir()}/lessons-downloads/${s.id}');
      await dir.create(recursive: true);
      final target = File('${dir.path}/$chIndex.mp3');
      poll = Timer.periodic(const Duration(milliseconds: 200), (_) async {
        try {
          final v = await _channel.invokeMethod<double>('audioCacheProgress', {'url': ch.url}) ?? -1;
          if (v >= 0 && downloadProgress.containsKey(key)) {
            downloadProgress[key] = v.clamp(0.02, 0.99);
            notifyListeners();
          }
        } catch (_) {}
      });
      final received = (await _channel.invokeMethod<num>('audioCacheExport', {'url': ch.url, 'path': target.path}))?.toInt() ?? 0;
      downloads[key] = DownloadedChapterMeta(
        seriesId: s.id,
        chapter: chIndex,
        path: target.path,
        bytes: received,
        url: ch.url,
        seriesUpdated: s.updated,
        authorName: s.authorName,
        seriesTitle: s.displayTitle,
        chapterTitle: ch.title,
      );
      await _saveDownloadsManifest();
    } finally {
      poll?.cancel();
      downloadProgress.remove(key);
      notifyListeners();
    }
  }

  Future<void> removeDownload(int seriesId, int chIndex) async {
    final key = _dlKey(seriesId, chIndex);
    final meta = downloads.remove(key);
    if (meta != null) {
      try {
        final f = File(meta.path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
      await _saveDownloadsManifest();
      notifyListeners();
    }
  }

  Future<void> clearAllDownloads() async {
    for (final meta in downloads.values) {
      try {
        final f = File(meta.path);
        if (await f.exists()) await f.delete();
      } catch (_) {}
    }
    downloads.clear();
    await _saveDownloadsManifest();
    notifyListeners();
  }

  // ---- Player (with MediaSession metadata, auto-resume, auto-retry, sleep timer) ----

  void _emitPosition() {
    positionNotifier.value = PlaybackPosition(
      positionMs: positionMs,
      durationMs: durationMs,
      preparing: preparing,
      isPlaying: isPlaying,
      retrying: retrying,
    );
  }

  void _startTicker() {
    _ticker?.cancel();
    final interval = _ecoMode ? const Duration(milliseconds: 500) : const Duration(milliseconds: 250);
    _ticker = Timer.periodic(interval, (_) => _tick());
  }

  Future<void> open(
    LibrarySeries s,
    int index, {
    int? startMs,
    bool play = true,
    bool keepQueue = false,
    bool isRetry = false,
  }) async {
    if (index < 0 || index >= s.chapters.length) return;
    if (!keepQueue) {
      _clipQueue = const [];
      _clipQueueIndex = -1;
    }
    _retryTimer?.cancel();
    if (!isRetry) _retryAttempt = 0;
    retrying = false;
    _pendingResumeOnly = false;
    if (playing != null && playing!.id != s.id) await _savePosition();
    _setPlaying(s);
    chapter = index;
    final e = entry(s.id);
    final resume = startMs ??
        ((e?['chapter'] as num?)?.toInt() == index ? (e?['positionMs'] as num?)?.toInt() ?? 0 : 0);
    positionMs = resume;
    durationMs = ((e?['durations'] as Map?)?['$index'] as num?)?.toInt() ?? 0;

    // Prefer local offline MP3 if downloaded and still on disk!
    final dl = downloads[_dlKey(s.id, index)];
    final localExists = dl != null && await File(dl.path).exists();

    if (!localExists && !await NetGuard.instance.allow(NetFeature.lessons)) {
      preparing = false;
      isPlaying = false;
      _ticker?.cancel();
      _emitPosition();
      notifyListeners();
      return;
    }
    if (!localExists) {
      if (appNetworkDisabled) {
        preparing = false;
        isPlaying = false;
        playError = 'app_offline';
        _ticker?.cancel();
        _emitPosition();
        notifyListeners();
        return;
      }
      final online = await checkConnectivity();
      if (!online) {
        preparing = false;
        isPlaying = false;
        playError = 'offline';
        _ticker?.cancel();
        _emitPosition();
        notifyListeners();
        return;
      }
    }

    preparing = true;
    playError = null;
    isPlaying = false;
    _emitPosition();
    notifyListeners();

    await event({'type': 'open', 'series': s.raw, 'chapter': index, 'positionMs': resume});

    final source = localExists ? dl.path : s.chapters[index].url;

    await _channel.invokeMethod('streamRate', {'rate': rate});
    await _channel.invokeMethod('streamLoad', {
      'url': source,
      'startMs': resume,
      'play': play,
      'title': s.chapters[index].title,
      'series': s.displayTitle,
      'author': scholar(s.authorId)?.short ?? s.authorName,
    });
    _startTicker();
  }

  /// Pauses the lesson if it is playing (opening the mushaf, whose reciter would play over it).
  /// A lesson was left unfinished (the prayer page's shortcut then resumes it).
  bool get hasUnfinished => ((home?['continue'] as List?) ?? const []).isNotEmpty;

  /// The prayer page's shortcut: resumes the unfinished lesson, else plays a random audio lesson.
  Future<void> playQuick() async {
    if (home == null) await loadHome();
    final cont = (home?['continue'] as List?) ?? const [];
    if (cont.isNotEmpty) {
      final first = cont.first as Map;
      final s = series[int.tryParse('${first['seriesId']}') ?? -1];
      if (s != null && s.chapters.isNotEmpty) {
        final ch = ((first['chapter'] as num?)?.toInt() ?? 0).clamp(0, s.chapters.length - 1);
        await open(s, ch, startMs: (first['positionMs'] as num?)?.toInt());
        return;
      }
    }
    final all = [for (final s in series.values) if (s.chapters.isNotEmpty) s];
    if (all.isEmpty) throw StateError('no lessons');
    final r = math.Random();
    final s = all[r.nextInt(all.length)];
    await open(s, r.nextInt(s.chapters.length));
  }

  Future<void> pauseIfPlaying() async {
    if (playing != null && isPlaying) await toggle();
  }

  Future<void> toggle() async {
    if (playing == null) return;
    if (_pendingResumeOnly || playError != null) {
      return open(playing!, chapter, startMs: positionMs, play: true);
    }
    if (_ticker?.isActive != true) {
      return open(playing!, chapter, startMs: positionMs, play: true);
    }
    if (isPlaying) {
      await _channel.invokeMethod('streamPause');
      isPlaying = false;
      _ticker?.cancel(); // Zero polling overhead while paused!
      await _savePosition();
    } else {
      await _channel.invokeMethod('streamPlay');
      isPlaying = true;
      _startTicker();
    }
    _emitPosition();
    notifyListeners();
  }

  Future<void> seek(int ms) async {
    positionMs = ms.clamp(0, durationMs > 0 ? durationMs : ms);
    _emitPosition();
    if (!_pendingResumeOnly) {
      await _channel.invokeMethod('streamSeek', {'ms': positionMs});
    }
  }

  Future<void> skip(int seconds) => seek(positionMs + seconds * 1000);

  Future<void> setRate(double r) async {
    rate = r;
    notifyListeners();
    if (!_pendingResumeOnly) {
      await _channel.invokeMethod('streamRate', {'rate': r});
    }
  }

  void toggleStopAtEnd() {
    stopAtChapterEnd = !stopAtChapterEnd;
    if (stopAtChapterEnd) sleepUntil = null;
    notifyListeners();
  }

  void setSleepTimerMinutes(int? minutes) {
    if (minutes == null) {
      sleepUntil = null;
    } else {
      stopAtChapterEnd = false;
      sleepUntil = DateTime.now().add(Duration(minutes: minutes));
    }
    notifyListeners();
  }

  Future<void> close() async {
    _retryTimer?.cancel();
    retrying = false;
    sleepUntil = null;
    await _savePosition();
    _ticker?.cancel();
    if (!_pendingResumeOnly) {
      await _channel.invokeMethod('streamRelease');
    }
    _pendingResumeOnly = false;
    _setPlaying(null);
    isPlaying = false;
    preparing = false;
    playError = null;
    await event({'type': 'clear_last'});
    _emitPosition();
    notifyListeners();
  }

  Future<void> addBookmark(String note, {LibrarySeries? targetSeries, int? targetChapter, int? targetPosMs}) async {
    final s = targetSeries ?? playing;
    if (s == null) return;
    final ch = targetChapter ?? chapter;
    final pos = targetPosMs ?? positionMs;
    await event({
      'type': 'bookmark',
      'seriesId': s.id,
      'seriesTitle': s.displayTitle,
      'chapter': ch,
      'chapterTitle': s.chapters[ch].title,
      'positionMs': pos,
      'note': note,
    });
  }

  Future<void> removeBookmark(int at) => event({'type': 'unbookmark', 'at': at});

  Future<void> _savePosition() async {
    final s = playing;
    if (s == null || preparing || _pendingResumeOnly) return;
    _lastSaved = DateTime.now().millisecondsSinceEpoch;
    // Save silently without triggering a full-tree rebuild!
    await event(
      {'type': 'position', 'seriesId': s.id, 'chapter': chapter, 'positionMs': positionMs, 'durationMs': durationMs},
      rebuild: false,
    );
  }

  void _scheduleAutoRetry(LibrarySeries s) {
    if (appNetworkDisabled || _retryAttempt >= 2 || retrying) {
      retrying = false;
      preparing = false;
      isPlaying = false;
      playError = appNetworkDisabled ? 'app_offline' : 'offline';
      _emitPosition();
      notifyListeners();
      return;
    }
    _retryAttempt++;
    retrying = true;
    final delaySec = const [2, 5][(_retryAttempt - 1).clamp(0, 1)];
    _emitPosition();
    notifyListeners();
    _retryTimer?.cancel();
    _retryTimer = Timer(Duration(seconds: delaySec), () async {
      if (playing?.id != s.id) {
        retrying = false;
        return;
      }
      final online = await checkConnectivity();
      if (!online) {
        retrying = false;
        preparing = false;
        isPlaying = false;
        playError = appNetworkDisabled ? 'app_offline' : 'offline';
        _emitPosition();
        notifyListeners();
        return;
      }
      retrying = false;
      await open(s, chapter, startMs: positionMs, play: true, isRetry: true);
    });
  }

  Future<void> _tick() async {
    final s = playing;
    if (s == null || _pendingResumeOnly) return;

    // Sleep timer check
    if (sleepUntil != null && DateTime.now().isAfter(sleepUntil!)) {
      sleepUntil = null;
      if (isPlaying) {
        await toggle();
      } else {
        notifyListeners();
      }
      return;
    }

    final st = await _channel.invokeMapMethod<String, dynamic>('streamState');
    if (st == null || playing != s) return;

    final prevPreparing = preparing;
    final prevPlaying = isPlaying;
    final prevError = playError;

    preparing = st['preparing'] == true;
    playError = st['error'] as String?;
    if (!preparing) {
      positionMs = (st['position'] as num?)?.toInt() ?? positionMs;
      durationMs = (st['duration'] as num?)?.toInt() ?? durationMs;
    }
    isPlaying = st['playing'] == true;

    if (isPlaying && _retryAttempt > 0) {
      _retryAttempt = 0;
      retrying = false;
    }

    // Automatic network retry when streaming drops mid-lesson!
    if (playError != null && playError != prevError && !isDownloaded(s.id, chapter)) {
      _ticker?.cancel();
      _scheduleAutoRetry(s);
      return;
    }

    _emitPosition();
    // Only notify full listeners when structural state changes (play/pause/prepare/error)
    if (prevPreparing != preparing || prevPlaying != isPlaying || prevError != playError) {
      notifyListeners();
    }

    if (st['completed'] == true && !_completing) {
      _completing = true;
      try {
        await event({'type': 'complete', 'seriesId': s.id, 'chapter': chapter});
        // If playing a custom playlist's clip queue, advance to next clip in playlist!
        if (_clipQueue.isNotEmpty && _clipQueueIndex >= 0 && !stopAtChapterEnd) {
          final nextQ = _clipQueueIndex + 1;
          if (nextQ < _clipQueue.length) {
            final item = _clipQueue[nextQ];
            final nextSeries = series[item.$1];
            if (nextSeries != null) {
              _clipQueueIndex = nextQ;
              await open(nextSeries, item.$2, startMs: 0, keepQueue: true);
              return;
            }
          }
          _clipQueue = const [];
          _clipQueueIndex = -1;
        }
        final next = chapter + 1;
        if (stopAtChapterEnd || next >= s.chapters.length) {
          stopAtChapterEnd = false;
          isPlaying = false;
          _ticker?.cancel();
          if (next < s.chapters.length) {
            await open(s, next, startMs: 0, play: false);
          } else {
            await _channel.invokeMethod('streamRelease');
            positionMs = durationMs;
          }
          _emitPosition();
          notifyListeners();
        } else {
          await open(s, next, startMs: 0);
        }
      } finally {
        _completing = false;
      }
      return;
    }
    if (isPlaying && DateTime.now().millisecondsSinceEpoch - _lastSaved > 5000) {
      await _savePosition();
    }
  }
}

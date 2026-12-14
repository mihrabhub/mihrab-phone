// The app's state on the Rust core: settings (read and written by the core's settings engine, stored by
// Flutter in the app's private folder), the world geography, and today's prayer day.
import 'app_clock.dart';
import 'notification_rules.dart';
import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:math';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../books/books_service.dart';
import '../lessons/library_service.dart';
import '../screens/bug_report_panel.dart';
import '../screens/mushaf_engine.dart' show QuranCorpus;
import 'bug_report.dart';
import 'net_guard.dart';
import 'hifz_plan.dart';
import 'hijri.dart' show hijriMonthNames;
import 'hijri_sync.dart';
import 'mihrab_core.dart';
import '../zakat/zakat_reminder.dart';

class AppState extends ChangeNotifier {
  AppState._(this._file, this.deviceZone);

  File _sibling(String name) => File('${_file.parent.path}${Platform.pathSeparator}$name');

  /// The reader's own preferences (tajweed, theme, pageFrame, verticalTextSize, ...), kept apart from the
  /// synced config like quran-reader.js keeps them in localStorage.
  Map<String, dynamic> get readerPrefs {
    try {
      final f = _sibling('quran-reader.json');
      if (f.existsSync()) return Map<String, dynamic>.from(jsonDecode(f.readAsStringSync()) as Map);
    } catch (_) {}
    return {};
  }

  Future<void> saveReaderPrefs(Map<String, Object?> patch) async {
    await _sibling('quran-reader.json').writeAsString(jsonEncode({...readerPrefs, ...patch}));
  }

  /// Small device-only UI choices (e.g. the hadith image aspect ratio), not synced. Kept in memory and written in
  /// order: reading the file while an earlier write was still under way gave a half file, read as empty, and the
  /// next save then wiped every choice (the zakat tour's answer among them).
  Map<String, dynamic>? _ui;
  Future<void> _uiWrite = Future.value();
  Map<String, dynamic> get uiPrefs {
    if (_ui == null) {
      _ui = {};
      try {
        final f = _sibling('ui-prefs.json');
        if (f.existsSync()) _ui = Map<String, dynamic>.from(jsonDecode(f.readAsStringSync()) as Map);
      } catch (_) {}
    }
    return Map<String, dynamic>.from(_ui!);
  }

  Future<void> saveUiPrefs(Map<String, Object?> patch) {
    final next = {...uiPrefs, ...patch}..removeWhere((_, v) => v == null);
    _ui = next;
    final text = jsonEncode(next);
    return _uiWrite = _uiWrite.then((_) async {
      final f = _sibling('ui-prefs.json');
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      await tmp.rename(f.path);
    }).catchError((_) {});
  }

  static const _channel = MethodChannel('mihrab/platform');
  static const platform = 'phone';

  final File _file;
  final String deviceZone;
  final _core = MihrabCore.instance;

  Map<String, dynamic> config = {};
  List<dynamic> countries = const [];
  Map<String, dynamic>? day;
  String? error;

  /// The hadith shown with the current prayer (`hadith_for_prayer` state), and the wird summary (`wird_status`).
  Map<String, dynamic>? hadith;
  Map<String, dynamic>? wird;
  String? hadithError;
  String? wirdError;
  bool _hadithOpen = false;
  bool _wirdLoaded = false;

  static Future<AppState> load() async {
    String dir;
    String zone = 'UTC';
    if (Platform.isAndroid) {
      dir = await _channel.invokeMethod<String>('filesDir') ?? Directory.systemTemp.path;
      zone = await _channel.invokeMethod<String>('timeZone') ?? 'UTC';
    } else {
      dir = '${Platform.environment['APPDATA'] ?? Directory.systemTemp.path}${Platform.pathSeparator}Mihrab-native';
    }
    await Directory(dir).create(recursive: true);
    final state = AppState._(File('$dir${Platform.pathSeparator}user-config.json'), zone);
    await state._init();
    return state;
  }

  Future<void> _init() async {
    Object? saved;
    if (await _file.exists()) {
      try {
        saved = jsonDecode(await _file.readAsString());
      } catch (_) {
        saved = null; // unreadable file: the core falls back to defaults
      }
    }
    final loaded = _core.call({'action': 'config_get', 'platform': platform, 'saved': saved}) as Map<String, dynamic>;
    config = loaded['config'] as Map<String, dynamic>;
    if (loaded['write'] == true) await _write();
    final countriesRaw = await rootBundle.loadString('assets/geography/countries.json');
    final countriesDecoded = await Isolate.run(() => jsonDecode(countriesRaw));
    _core.call({
      'action': 'geo_init',
      'countries': countriesDecoded,
    });
    countries = _core.call({'action': 'geo_countries'}) as List<dynamic>;
    // Saved locations keep the country's name as it was then: show the current (short) name.
    final code = _countryCode();
    final short = [for (final c in countries) if (c is Map && c['code'] == code) '${c['name']}'].firstOrNull;
    if (short != null && location['country'] != short) {
      await save({'location': {'country': short}});
      unawaited(syncHijriMonths(this));
      return;
    }
    await refreshDay();
    unawaited(syncHijriMonths(this));
    // The library catalog loads a little after start, so the books are there when the library opens.
    unawaited(Future<void>.delayed(const Duration(seconds: 4), BooksService.instance.ensureLoaded));
  }

  Future<void> _write() => _writeAtomic(_file, jsonEncode(config));

  /// Writes to a temporary file then renames it: closing the app mid-write never leaves a broken file.
  static Future<void> _writeAtomic(File file, String text) async {
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(text, flush: true);
    await tmp.rename(file.path);
  }

  /// Loads a country's cities into the core the first time they are needed.
  Future<List<dynamic>> cities(String code) async {
    final upper = code.toUpperCase();
    if (_core.call({'action': 'geo_has_cities', 'code': upper}) != true) {
      try {
        final rows = jsonDecode(await rootBundle.loadString('assets/geography/$upper.json'));
        _core.call({'action': 'geo_add_cities', 'code': upper, 'cities': rows});
      } catch (_) {
        return const [];
      }
    }
    return _core.call({'action': 'geo_cities', 'code': upper}) as List<dynamic>;
  }

  Map<String, dynamic> get location => (config['location'] as Map?)?.cast<String, dynamic>() ?? {};

  /// The saved country's code, or the code of the country named in the location (older and default settings
  /// carry only the name). Without that country's cities the core cannot find the city's time zone.
  /// Public form of [_countryCode] for the settings screens.
  String? get countryCode => _countryCode();

  String? _countryCode() {
    final code = location['countryCode'];
    if (code is String && code.isNotEmpty) return code;
    final name = location['country'];
    if (name is! String || name.isEmpty) return null;
    for (final c in countries) {
      if (c is Map && (c['name'] == name || ((c['aliases'] as List?) ?? const []).contains(name))) return '${c['code']}';
    }
    return null;
  }

  /// Today's prayer day from the core (times, next and previous prayer).
  Future<void> refreshDay() async {
    try {
      final code = _countryCode();
      if (code != null) await cities(code);
      day = _core.call({
        'action': 'prayer_day',
        'config': config,
        'nowMs': appNow().millisecondsSinceEpoch.toDouble(),
        'deviceZone': deviceZone,
      }) as Map<String, dynamic>;
      error = null;
    } catch (e) {
      error = '$e';
    }
    notifyListeners();
    _afterDay();
  }

  /// Another day's times (the prayer page's day arrows); today stays in [day].
  Map<String, dynamic>? dayAt(DateTime date) {
    try {
      return _core.call({
        'action': 'prayer_day',
        'config': config,
        'nowMs': DateTime(date.year, date.month, date.day, 0, 1).millisecondsSinceEpoch.toDouble(),
        'deviceZone': deviceZone,
      }) as Map<String, dynamic>;
    } catch (_) {
      return null;
    }
  }

  // The alarms and the widget follow the day; at most once a minute, after the screen has its times.
  DateTime? _scheduledAt;
  void _afterDay() {
    final now = appNow();
    if (day == null || (_scheduledAt != null && now.difference(_scheduledAt!).inSeconds < 60)) return;
    _scheduledAt = now;
    Future(() async {
      await syncNotificationPermissionState();
      await scheduleNotifications();
      await updateWidget();
    });
  }

  /// Saves a settings patch through the core's settings engine, then recomputes the day.
  Future<void> save(Map<String, Object?> patch) async {
    final result = _core.call({
      'action': 'config_save',
      'platform': platform,
      'saved': config,
      'patch': patch,
      'now': appNow().millisecondsSinceEpoch,
    }) as Map<String, dynamic>;
    config = result['config'] as Map<String, dynamic>;
    await _write();
    await refreshDay();
  }

  // ---------------------------------------------------------------------------------------------------------
  // Precise location (Capacitor mobile-location.js + mobile-api.js detectLocation): the device's position, the
  // nearest bundled city, then the location saved as synced from the device.

  /// The saved location came from the device or was verified (settings-ui.js updatePrayersLocationButtonState).
  bool get locationSynced => location['source'] == 'device' || location['verified'] == true;

  List<dynamic>? _locationIndex;

  /// Set when the last location request needs settings (app | locationServices); the chip then opens them.
  String? locationSettingsKind;

  /// A fresh device fix for the Qibla compass only: never saved, never touches the manual city or prayer times.
  /// error: denied | blocked (Android stopped asking) | disabled | unavailable | busy.
  Future<({double? lat, double? lng, String? error})> qiblaFix() async {
    try {
      final pos = await _channel.invokeMethod<Map<Object?, Object?>>('currentLocation');
      final err = pos?['error'];
      if (pos == null || err != null) return (lat: null, lng: null, error: '${err ?? 'unavailable'}');
      return (lat: (pos['lat'] as num).toDouble(), lng: (pos['lng'] as num).toDouble(), error: null);
    } catch (_) {
      return (lat: null, lng: null, error: 'unavailable');
    }
  }

  /// Opens the closest Android settings page for [kind] (locationServices | notifications | exactAlarms), else
  /// this app's info page (location / camera permissions Android no longer asks for).
  Future<void> openSettings([String kind = 'app']) async {
    try {
      await _channel.invokeMethod('openSettings', {'kind': kind});
    } catch (_) {}
  }

  /// Whether Android lets the app read the location now (it may be taken back in the phone's settings).
  Future<bool?> locationAllowed() async {
    try {
      return await _channel.invokeMethod<bool>('locationAllowed');
    } catch (_) {
      return null;
    }
  }

  /// Returns null when the location was saved, otherwise the Arabic message to show.
  Future<String?> syncPreciseLocation() async {
    Map<Object?, Object?>? pos;
    try {
      pos = await _channel.invokeMethod<Map<Object?, Object?>>('currentLocation');
    } catch (_) {
      pos = null;
    }
    final err = pos?['error'];
    if (pos == null || err != null) {
      await save({'locationPermissionAsked': true, 'locationPermissionDenied': err == 'denied' || err == 'blocked', 'location': {'autoUpdate': false}});
      // Android stopped asking, or location is off: the next tap on the chip opens the right settings page.
      if (err == 'blocked' || err == 'disabled') {
        locationSettingsKind = err == 'disabled' ? 'locationServices' : 'app';
        return err == 'disabled'
            ? 'خدمة الموقع متوقفة. اضغط زر الموقع مجددًا لتشغيلها.'
            : 'إذن الموقع محجوب. اضغط زر الموقع مجددًا لفتح الإعدادات.';
      }
      locationSettingsKind = null;
      return err == 'denied'
          ? 'إذن الموقع مرفوض. يمكنك السماح به من إعدادات الهاتف أو اختيار المدينة يدوياً.'
          : 'تعذر تحديد الموقع. تأكد من تشغيل خدمة الموقع ثم أعد المحاولة.';
    }
    final lat = (pos['lat'] as num).toDouble(), lng = (pos['lng'] as num).toDouble();
    _locationIndex ??= jsonDecode(await rootBundle.loadString('assets/geography/location-index.json')) as List<dynamic>;
    double rad(num v) => v * pi / 180;
    List<dynamic>? best;
    var km = double.infinity;
    for (final row in _locationIndex!) {
      final r = row as List<dynamic>;
      final y = (r[2] as num).toDouble(), x = (r[3] as num).toDouble();
      final a = pow(sin(rad(y - lat) / 2), 2) + cos(rad(lat)) * cos(rad(y)) * pow(sin(rad(x - lng) / 2), 2);
      final d = 6371 * 2 * atan2(sqrt(a), sqrt(max(0, 1 - a)));
      if (d < km) {
        km = d;
        best = r;
      }
    }
    if (best == null) return 'قاعدة المدن المحلية غير متاحة.';
    final code = '${best[0]}';
    await cities(code);
    final country = _core.call({'action': 'geo_country', 'value': code});
    final manual = location['calculationMethodSelection'] == 'manual';
    final normalized = _core.call({
      'action': 'geo_normalize',
      'location': {
        ...location,
        'lat': lat,
        'lng': lng,
        'city': km < 150 ? best[1] : 'موقعي الحالي',
        'countryCode': code,
        'country': country is Map ? country['name'] : code,
        'timeZone': best[4],
        'accuracy': pos['accuracy'],
        'calculationMethod': manual ? location['calculationMethod'] : null,
        'source': 'device',
        'verified': true,
        'autoDetect': true,
        'autoUpdate': true,
      },
      'deviceZone': deviceZone,
      'nowMs': appNow().millisecondsSinceEpoch.toDouble(),
    });
    await save({'location': normalized, 'locationPermissionAsked': true, 'locationPermissionDenied': false});
    return null;
  }

  /// The zones for the manual time-zone list (Capacitor fills it from Intl.supportedValuesOf): every zone a
  /// bundled city uses, sorted.
  Future<List<String>> timeZones() async {
    _locationIndex ??= jsonDecode(await rootBundle.loadString('assets/geography/location-index.json')) as List<dynamic>;
    return ({for (final r in _locationIndex!) '${(r as List)[4]}'}..remove('')).toList()..sort();
  }

  /// Manual city name, country name, zone and coordinates (settings-ui.js collectRegionSettings). Returns null
  /// when saved, otherwise the Arabic message.
  Future<String?> saveManualLocation({
    required String city,
    required String country,
    required String timeZone,
    required String lat,
    required String lng,
  }) async {
    final y = double.tryParse(lat.trim()), x = double.tryParse(lng.trim());
    if (city.trim().isEmpty || y == null || x == null) return 'اختر مدينة أو أدخل اسمها وإحداثياتها.';
    try {
      await save({
        'location': {
          'autoDetect': false,
          'source': 'manual',
          'verified': false,
          'city': city.trim(),
          'countryCode': ?countryCode,
          'country': country.trim(),
          'timeZone': timeZone,
          'calculationMethod': location['calculationMethod'],
          'calculationMethodSelection': location['calculationMethodSelection'] == 'manual' ? 'manual' : 'auto',
          'lat': y,
          'lng': x,
        },
      });
      return null;
    } catch (e) {
      return '$e';
    }
  }

  /// A pairing code read from a photo the user picks (local-sync-ui.js "قراءة الرمز من صورة"): the image is
  /// scaled to at most 1800 px, turned to grey and read by the core. Null when cancelled; throws the Arabic
  /// message when no code is readable.
  Future<String?> pickQrFromGallery() async {
    final bytes = await _channel.invokeMethod<Uint8List>('pickImage');
    if (bytes == null) return null;
    final text = await qrFromImage(bytes);
    if (text == null) throw 'لم يُعثر على رمز QR في هذه الصورة.';
    return text;
  }

  static Future<String?> qrFromImage(Uint8List bytes) async {
    final probe = await ui.ImmutableBuffer.fromUint8List(bytes);
    final desc = await ui.ImageDescriptor.encoded(probe);
    final longest = max(desc.width, desc.height);
    final scale = longest > 1800 ? 1800 / longest : 1.0;
    final codec = await desc.instantiateCodec(
      targetWidth: (desc.width * scale).round(),
      targetHeight: (desc.height * scale).round(),
    );
    final image = (await codec.getNextFrame()).image;
    final rgba = (await image.toByteData(format: ui.ImageByteFormat.rawRgba))!.buffer.asUint8List();
    final w = image.width, h = image.height;
    image.dispose();
    codec.dispose();
    desc.dispose();
    probe.dispose();
    final grey = Uint8List(w * h);
    for (var i = 0, j = 0; i < grey.length; i++, j += 4) {
      grey[i] = (rgba[j] * 77 + rgba[j + 1] * 150 + rgba[j + 2] * 29) >> 8;
    }
    return MihrabCore.instance.decodeQr(grey, w, h);
  }

  // ---------------------------------------------------------------------------------------------------------
  // Storage and usage (Capacitor settings «التخزين والاستهلاك»: refreshResourceStats, clearResourceCache,
  // deleteResourceData, network policy).

  static int _sizeOfPathSync(String path) {
    try {
      final type = FileSystemEntity.typeSync(path, followLinks: false);
      if (type == FileSystemEntityType.file) return File(path).lengthSync();
      if (type == FileSystemEntityType.directory) {
        var n = 0;
        for (final f in Directory(path).listSync(recursive: true, followLinks: false)) {
          if (f is File) n += f.lengthSync();
        }
        return n;
      }
    } catch (_) {}
    return 0;
  }

  /// Bytes on disk: real APK + native libs, saved user/library data, and Android cache.
  /// Runs recursive directory scans off the UI thread via [Isolate.run] to prevent frame drops.
  Future<Map<String, dynamic>> storageStats() async {
    int apkBytes = 0;
    int? androidCacheBytes;
    int? androidFilesBytes;
    if (_android) {
      try {
        final info = await _channel.invokeMapMethod<String, Object?>('diskInfo');
        if (info != null) {
          apkBytes = (info['apkBytes'] as num?)?.toInt() ?? 0;
          androidCacheBytes = (info['cacheBytes'] as num?)?.toInt();
          androidFilesBytes = (info['filesBytes'] as num?)?.toInt();
        }
      } catch (_) {}
    }

    final baseDir = _file.parent.path;
    final statePath = _file.path;
    final tempPath = Directory.systemTemp.path;
    final needTemp = androidCacheBytes == null;
    final needFiles = androidFilesBytes == null;
    final sizes = await Isolate.run(() => (
          temp: needTemp ? _sizeOfPathSync(tempPath) : 0,
          files: needFiles ? _sizeOfPathSync(baseDir) : 0,
          state: _sizeOfPathSync(statePath),
          lessonsMeta: _sizeOfPathSync('$baseDir/lessons-downloads.json') +
              _sizeOfPathSync('$baseDir/lessons-catalog-cache.json'),
          recitations: _sizeOfPathSync('$baseDir/recitations'),
          books: _sizeOfPathSync('$baseDir/books_offline'),
          hadith: _sizeOfPathSync('$baseDir/hadith-cache.json'),
          usage: _sizeOfPathSync('$baseDir/usage-log.json'),
        ));

    final cacheBytes = androidCacheBytes ?? sizes.temp;
    final filesBytes = androidFilesBytes ?? sizes.files;
    final audioDownloads = LibraryService.instance.totalDownloadedBytes + sizes.lessonsMeta;
    final recitationBytes = sizes.recitations;
    final booksBytes = sizes.books;
    final hadithBytes = sizes.hadith;
    final usageFile = _sibling('usage-log.json');
    final usageLogBytes = sizes.usage;
    final saved = sizes.state + audioDownloads + recitationBytes + booksBytes + hadithBytes + usageLogBytes;
    final appFiles = apkBytes + max(0, filesBytes - saved);
    final total = appFiles + saved + cacheBytes;

    // Update persistent daily UTC traffic ledger from Android TrafficStats (covers all app traffic including lessons).
    int trafficNow = 0;
    try {
      trafficNow = await _channel.invokeMethod<int>('trafficBytes') ?? 0;
    } catch (_) {}
    final ledger = await _recordTrafficLedger(usageFile, trafficNow, audioDownloads, recitationBytes);

    return {
      'total': total,
      'appFiles': appFiles,
      'saved': saved,
      'cache': cacheBytes,
      'memory': ProcessInfo.currentRss,
      'traffic': trafficNow,
      'audioBytes': audioDownloads,
      'recitationBytes': recitationBytes,
      'booksBytes': booksBytes,
      'hadithBytes': hadithBytes,
      'usageLogBytes': usageLogBytes,
      'usageDays': ledger['days'] ?? const <String, dynamic>{},
      'audioTraffic': (ledger['audioTotal'] as num?)?.toInt() ?? audioDownloads,
      'quranTraffic': (ledger['quranTotal'] as num?)?.toInt() ?? recitationBytes,
    };
  }

  Future<Map<String, dynamic>> _recordTrafficLedger(
    File usageFile,
    int trafficNow,
    int audioBytes,
    int quranBytes,
  ) async {
    Map<String, dynamic> ledger = {};
    if (await usageFile.exists()) {
      try {
        final decoded = jsonDecode(await usageFile.readAsString());
        if (decoded is Map) ledger = decoded.cast<String, dynamic>();
      } catch (_) {}
    }
    final days = ((ledger['days'] as Map?) ?? const {}).map((k, v) => MapEntry('$k', (v as num?)?.toInt() ?? 0));
    final lastRaw = (ledger['lastTraffic'] as num?)?.toInt();
    final delta = lastRaw == null
        ? trafficNow
        : (trafficNow >= lastRaw ? trafficNow - lastRaw : trafficNow);

    final nowUtc = appNow().toUtc();
    final todayKey = '${nowUtc.year.toString().padLeft(4, '0')}-${nowUtc.month.toString().padLeft(2, '0')}-${nowUtc.day.toString().padLeft(2, '0')}';
    final currentToday = days[todayKey] ?? 0;
    // Also ensure today reflects at least the delta; if delta > 0, accumulate it.
    days[todayKey] = currentToday + max(0, delta);

    // Keep last 45 days only.
    final sortedKeys = days.keys.toList()..sort();
    if (sortedKeys.length > 45) {
      for (final old in sortedKeys.take(sortedKeys.length - 45)) {
        days.remove(old);
      }
    }

    final out = <String, dynamic>{
      'lastTraffic': trafficNow,
      'audioTotal': max((ledger['audioTotal'] as num?)?.toInt() ?? 0, audioBytes),
      'quranTotal': max((ledger['quranTotal'] as num?)?.toInt() ?? 0, quranBytes),
      'days': days,
    };
    try {
      await usageFile.writeAsString(jsonEncode(out));
    } catch (_) {}
    return out;
  }

  Future<void> clearNetworkCache() async {
    if (_android) {
      try {
        await _channel.invokeMethod('clearCacheDir');
      } catch (_) {}
    }
    try {
      for (final e in Directory.systemTemp.listSync()) {
        try {
          e.deleteSync(recursive: true);
        } catch (_) {}
      }
    } catch (_) {}
  }

  /// Returns the Arabic result message.
  Future<String> deleteDataKind(String kind) async {
    switch (kind) {
      case 'audio':
        await LibraryService.instance.clearAllDownloads();
        for (final name in const ['lessons-catalog-cache.json']) {
          final f = _sibling(name);
          if (await f.exists()) await f.delete();
        }
        notifyListeners();
        return 'تم حذف ملفات مكتبة السماع المحفوظة.';
      case 'recitation':
        final dir = Directory('${_file.parent.path}/recitations');
        if (await dir.exists()) {
          for (final e in dir.listSync()) {
            try {
              e.deleteSync(recursive: true);
            } catch (_) {}
          }
        }
        notifyListeners();
        return 'تم حذف التلاوات الصوتية المحفوظة.';
      case 'hadith':
        // Fetched hadiths and the view history go; the bundled library is restored.
        final f = _sibling('hadith-cache.json');
        if (await f.exists()) await f.delete();
        _hadithOpen = false;
        await openHadiths();
        notifyListeners();
        return 'تم حذف الأحاديث المجلوبة وسجل العرض.';
      case 'usage':
        final f = _sibling('usage-log.json');
        if (await f.exists()) await f.delete();
        notifyListeners();
        return 'تم مسح سجل الاستهلاك.';
      default:
        return 'لا توجد بيانات محفوظة من هذا النوع.';
    }
  }

  /// config.network as the storage panel's switches and back.
  Map<String, bool> get networkSwitches {
    final n = (config['network'] as Map?) ?? const {};
    final c = (n['categories'] as Map?) ?? const {};
    return {
      'allowInternet': n['enabled'] != false,
      'audio': c['audio'] != false,
      'hadith': c['hadith'] != false,
      'other': c['other'] != false,
    };
  }

  Future<void> setNetworkSwitch(String key, bool enabled) async {
    const category = {'audio': 'audio', 'hadith': 'hadith', 'other': 'other'};
    if (key == 'allowInternet') {
      await save({'network': {'enabled': enabled}});
    } else if (category[key] case final c?) {
      await save({'network': {'categories': {c: enabled}}});
    }
  }

  /// Opens the prefilled feedback page (mobile-api.js openBugReport). [language] is the interface language code.
  Future<bool> openBugReport(BugReportPayload payload, String language) async {
    Map<String, String>? context;
    // What the encrypted line holds, kept in clear text only in this phone's report log so the user sees what we got.
    Map<String, String>? sharedPlace;
    if (payload.attachSystemInfo) {
      Map<Object?, Object?>? info;
      try {
        info = await _channel.invokeMethod<Map<Object?, Object?>>('appInfo');
      } catch (_) {}
      context = {
        'AppVersion': '${info?['version'] ?? ''}',
        'Platform': 'Android',
        'OS': '${info?['os'] ?? 'Android'}',
        'Language': RegExp(r'^[a-z]{2}$').hasMatch(language) ? language : '',
      };
      // What the chosen section depends on, nothing more.
      final loc = location;
      final plan = (config['wirdPlan'] as Map?) ?? const {};
      final sec = payload.section;
      final z = (uiPrefs['zakat'] as Map?) ?? const {};
      final zakat = const {'zakat-calculation', 'zakat-money-log', 'zakat-rulings'}.contains(sec);
      // The location (and the zakat country and currency, which reveal it) never leaves the device in clear text:
      // only for Google Forms, only after the consent screen, encrypted to the team's public key
      // (tools/report-decrypt.py). GitHub issues are public, so they never carry it.
      if (payload.shareLocation && payload.platform != 'github' && reportLocationSections.contains(sec)) {
        // The city in English (the geography file's ASCII name), whatever the app language: one spelling per city
        // for the team's statistics, and readable in any console.
        var city = '${loc['city'] ?? ''}';
        if (!zakat && city.isNotEmpty && (countryCode ?? '').isNotEmpty) {
          try {
            for (final c in (await cities(countryCode!)).whereType<Map>()) {
              if ('${c['city']}' == city || '${c['nativeName']}' == city || '${c['asciiName']}' == city) {
                final ascii = '${c['asciiName'] ?? ''}'.trim();
                if (ascii.isNotEmpty) city = ascii;
                break;
              }
            }
          } catch (_) {}
        }
        final place = zakat
            ? ['', '', '', '${z['country'] ?? countryCode ?? ''}', '${z['cur'] ?? ''}', '']
            // The calculation method is sealed too: a regional method (Habous, Umm al-Qura…) names the country.
            : ['${countryCode ?? ''}', city, '${loc['timeZone'] ?? ''}', '', '', '${loc['calculationMethod'] ?? ''}'];
        String? sealed;
        try {
          sealed = await _channel.invokeMethod<String>('encryptReport', {'text': place.join('|')});
        } catch (_) {}
        if (sealed != null && sealed.isNotEmpty) {
          context['Location (encrypted, readable only by the Mihrab team)'] = sealed;
          const keys = ['Country', 'City', 'TimeZone', 'ZakatCountry', 'Currency', 'Method'];
          sharedPlace = {for (var i = 0; i < keys.length; i++) if (place[i].isNotEmpty) keys[i]: place[i]};
        }
      }
      if (sec == 'hijri-calendar') context['HijriOffset'] = '${config['hijriOffset'] ?? 0}';
      if (const {'mushaf-wird-layout', 'wird-progress', 'hifz-plan', 'quran-text-tajweed', 'quran-translation'}.contains(sec)) {
        context['Recitation'] = '${(config['quranWird'] as Map?)?['riwaya'] ?? 'hafs'}';
      }
      if (sec == 'hifz-plan' || sec == 'wird-progress') {
        context['HifzOrder'] = '${plan['hifzOrder'] ?? ''}';
        context['MemorizedUnit'] = '${plan['memorizedUnit'] ?? ''}';
      }
      if (const {'zakat-calculation', 'zakat-money-log', 'zakat-rulings'}.contains(sec)) {
        context['NisabBasis'] = '${z['basis'] ?? 'default'}';
      }
    }
    // Google Forms only: a random report ID, kept on this phone so the user can ask us to delete the report.
    final reportId = payload.platform == 'github' ? null : newReportId();
    final url = buildReportUrl(payload, context, reportId: reportId);
    final opened = await _channel.invokeMethod<bool>('openUrl', {'url': url.toString()}) ?? false;
    if (opened) {
      final now = DateTime.now();
      final record = <String, Object?>{
        'key': reportId ?? 'gh-${now.millisecondsSinceEpoch}',
        'id': ?reportId,
        'at': now.toIso8601String().substring(0, 16),
        'platform': payload.platform,
        'type': payload.type,
        'section': payload.section,
        'details': payload.details,
        if (payload.note.isNotEmpty) 'note': payload.note,
        if (context != null)
          'tech': {
            for (final e in context.entries)
              if (e.value.isNotEmpty && !e.key.startsWith('Location')) e.key: e.value,
          },
        'place': ?sharedPlace,
      };
      await saveUiPrefs({'sentReports': [record, ...sentReports].take(50).toList()});
    }
    return opened;
  }

  /// The reports prepared on this phone, newest first: what was sent, kept only here. Older entries hold only
  /// `id`, `at` and `section`.
  List<Map<String, Object?>> get sentReports => [
        for (final r in (uiPrefs['sentReports'] as List?) ?? const [])
          if (r is Map) {
            for (final e in r.entries) '${e.key}': e.value,
            if (r['key'] == null) 'key': r['id'],
            if (r['platform'] == null) 'platform': 'google_forms',
          },
      ];

  Future<void> forgetReport(String key) =>
      saveUiPrefs({'sentReports': sentReports.where((r) => r['key'] != key).toList()});

  /// Opens the mail app with a ready deletion request for one Google Forms report; the user sends it.
  /// [subject] and [body] are written by the report page in the user's language.
  Future<bool> requestReportDeletion(String id, String subject, String body) async {
    // Uri.encodeComponent keeps every Arabic letter and line break intact (percent-encoded UTF-8).
    final url = 'mailto:privacy@mihrabhub.com?subject=${Uri.encodeComponent(subject)}&body=${Uri.encodeComponent(body)}';
    return _android && await _channel.invokeMethod<bool>('openUrl', {'url': url}) == true;
  }

  /// The device compass for the qibla dialog: starts the sensor and returns the heading as it changes, plus a
  /// function that stops it. The heading stays null on a device without the sensor.
  /// [accuracy] is the magnetometer accuracy (0 unreliable … 3 high), null while unknown.
  (ValueNotifier<double?>, ValueNotifier<int?>, void Function()) startCompass() {
    final heading = ValueNotifier<double?>(null);
    final accuracy = ValueNotifier<int?>(null);
    Timer? timer;
    var ticks = 0;
    _channel.invokeMethod<bool>('compassStart').then((ok) {
      if (ok != true) return;
      timer = Timer.periodic(const Duration(milliseconds: 80), (_) async {
        final v = await _channel.invokeMethod<double>('compassHeading');
        if (v != null) heading.value = v;
        if (ticks++ % 2 == 0) {
          final a = await _channel.invokeMethod<int>('compassAccuracy');
          if (timer?.isActive ?? false) accuracy.value = (a == null || a < 0) ? null : a;
        }
      });
    }).catchError((_) {});
    return (
      heading,
      accuracy,
      () {
        timer?.cancel();
        _channel.invokeMethod('compassStop');
        heading.dispose();
        accuracy.dispose();
      }
    );
  }

  /// Whether the OS currently allows Mihrab to post notifications.
  bool get systemNotificationsAllowed => (config['systemPermissions'] as Map?)?['notifications'] != false;

  /// Syncs `config.systemPermissions.notifications` with Android's real permission state.
  Future<bool> syncNotificationPermissionState() async {
    if (!_android) return true;
    final ok = await notificationsAllowed();
    final sysPerm = (config['systemPermissions'] as Map?) ?? const {};
    if (sysPerm['notifications'] != ok) {
      await save({'systemPermissions': {...sysPerm, 'notifications': ok}});
    }
    return ok;
  }

  /// The per-prayer reminder toggle on the timings cards (settings-ui.js prayer-notice-toggle).
  bool prayerReminderOn(String key) {
    if (!systemNotificationsAllowed) return false;
    final n = (config['notifications'] as Map?) ?? const {};
    return n['prayerEnabled'] != false && (n['prayers'] as Map?)?[key] != false;
  }

  Future<void> togglePrayerReminder(String key) async {
    if (!systemNotificationsAllowed) return;
    final n = (config['notifications'] as Map?) ?? const {};
    final enabled = prayerReminderOn(key);
    final prayers = <String, Object?>{
      if (n['prayerEnabled'] == false)
        for (final id in const ['fajr', 'dhuhr', 'asr', 'maghrib', 'isha', 'friday']) id: false,
    };
    prayers[key] = !enabled;
    await save({
      'notifications': {'prayerEnabled': true, 'prayers': prayers},
    });
  }

  /// What the core says about the calculation for [location] (the automatic route and the documented methods).
  Map<String, dynamic> methodCatalog([Map<String, dynamic>? override]) => _core.call({
        'action': 'method_catalog',
        // Older and default locations carry only the country's name; the catalog needs its code (as the
        // Capacitor method dialog passes the selected country's code), or every country falls back to MWL.
        'location': {...location, 'countryCode': ?_countryCode(), ...?override},
        'config': config,
      }) as Map<String, dynamic>;

  // ---------------------------------------------------------------------------------------------------------
  // Hadith: the library lives in the core; its database is stored by Flutter in hadith-cache.json.

  Future<void> _writeHadithDb(Object? db) async {
    if (db != null) await _writeAtomic(_sibling('hadith-cache.json'), jsonEncode(db));
  }

  bool? _hadithDevLong;
  bool _hadithDevListening = false;

  /// Developer mode toggled on the lessons page: reload the hadith at once with the new length rule.
  void _onDevModeChanged() {
    if (_hadithOpen && _hadithDevLong != LibraryService.instance.devIncludeRestricted) refreshHadith();
  }

  /// Opens the hadith library; reopens it when developer mode (lessons page) toggles the 200-word limit.
  Future<void> openHadiths() async {
    if (!_hadithDevListening) {
      _hadithDevListening = true;
      LibraryService.instance.addListener(_onDevModeChanged);
    }
    final devLong = LibraryService.instance.devIncludeRestricted;
    if (_hadithOpen && _hadithDevLong == devLong) return;
    final inflight = _hadithOpening;
    if (inflight != null && _hadithDevLong == devLong) {
      await inflight;
      return;
    }
    final completer = Completer<void>();
    _hadithOpening = completer.future;
    try {
      try {
        _core.call({'action': 'hadith_dev_long', 'enabled': devLong});
      } catch (_) {} // an older core without this action keeps the 200-word limit
      _hadithDevLong = devLong;
      final file = _sibling('hadith-cache.json');
      // A cache cut off mid-write (app closed while saving) is dropped and rebuilt from the seeds.
      String? storedRaw;
      try {
        storedRaw = await file.exists() ? await file.readAsString() : null;
      } catch (_) {
        storedRaw = null;
        try {
          await file.delete();
        } catch (_) {}
      }
      final seedsRaw = await rootBundle.loadString('assets/data/seed-hadiths.json');
      final sharhRaw = await rootBundle.loadString('assets/data/local-hadith-sharh.json');
      final decoded = await Isolate.run(() {
        Object? stored;
        if (storedRaw != null) {
          try {
            stored = jsonDecode(storedRaw);
          } catch (_) {
            stored = null;
          }
        }
        return (stored, jsonDecode(seedsRaw), jsonDecode(sharhRaw));
      });
      final result = _core.call({
        'action': 'hadith_open',
        'stored': decoded.$1,
        'seeds': decoded.$2,
        'sharh': decoded.$3,
        'now': appNow().toUtc().toIso8601String(),
      }) as Map<String, dynamic>;
      await _writeHadithDb(result['write']);
      _hadithOpen = true;
      completer.complete();
    } catch (e, st) {
      completer.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_hadithOpening, completer.future)) _hadithOpening = null;
    }
  }

  Future<void>? _hadithOpening;

  /// The prayer the hadith belongs to: the one that has come in (previous), else the general slot.
  String get _hadithPrayerKey {
    final previous = day?['previousPrayer'];
    final id = previous is Map ? previous['id'] : null;
    return id is String && id.isNotEmpty ? id : 'general';
  }

  /// The hadith for the current prayer; [rotate] draws a new one.
  Future<void> refreshHadith({bool rotate = false}) async {
    try {
      await openHadiths();
      final result = _core.call({
        'action': 'hadith_for_prayer',
        'prayerKey': _hadithPrayerKey,
        'forceRotate': rotate,
      }) as Map<String, dynamic>;
      await _writeHadithDb(result['write']);
      hadith = (result['value'] as Map?)?.cast<String, dynamic>();
      hadithError = null;
    } catch (e) {
      hadithError = '$e';
    }
    notifyListeners();
  }

  /// A page of the hadith library (`query` filters the text).
  Future<Map<String, dynamic>> hadithLibrary({String query = '', int offset = 0, int limit = 30}) async {
    await openHadiths();
    return _core.call({'action': 'hadith_library', 'query': query, 'offset': offset, 'limit': limit})
        as Map<String, dynamic>;
  }

  /// Fetches new hadiths from HadeethEnc.com (gated by [NetGuard]) and merges them into `hadith-cache.json`.
  /// Returns the number of newly added hadiths, or `-1` if blocked/cancelled by the user.
  Future<int> fetchOnlineHadiths(String query) async {
    if (!await NetGuard.instance.allow(NetFeature.hadith, askOnMetered: false)) return -1;
    final q = query.trim();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 15);
    try {
      final listUri = q.isNotEmpty
          ? Uri.parse('https://hadeethenc.com/api/v1/hadeeths/search/?language=ar&phrase=${Uri.encodeQueryComponent(q)}')
          : Uri.parse('https://hadeethenc.com/api/v1/hadeeths/list/?language=ar&category_id=1&page=1&per_page=10');
      final req = await client.getUrl(listUri);
      final res = await req.close().timeout(const Duration(seconds: 20));
      if (res.statusCode != 200) return 0;
      final listJson = jsonDecode(await res.transform(utf8.decoder).join());
      final rawList = (listJson is Map ? listJson['data'] : listJson) as List? ?? const [];
      final ids = rawList
          .map((e) => e is Map ? '${e['id'] ?? ''}' : '')
          .where((id) => id.isNotEmpty)
          .take(10)
          .toList();
      if (ids.isEmpty) return 0;

      final detailReq = await client.getUrl(
        Uri.parse('https://hadeethenc.com/api/v1/hadeeths/multiple/?language=ar&ids=${ids.join(',')}'),
      );
      final detailRes = await detailReq.close().timeout(const Duration(seconds: 20));
      if (detailRes.statusCode != 200) return 0;
      final detailJson = jsonDecode(await detailRes.transform(utf8.decoder).join());
      final items = (detailJson is List ? detailJson : (detailJson is Map ? detailJson['data'] : null)) as List? ?? const [];
      if (items.isEmpty) return 0;

      final file = _sibling('hadith-cache.json');
      Map<String, dynamic> db = {};
      if (await file.exists()) {
        try {
          final parsed = jsonDecode(await file.readAsString());
          if (parsed is Map) db = parsed.cast<String, dynamic>();
        } catch (_) {}
      }
      final existing = (db['hadiths'] is List ? List<dynamic>.from(db['hadiths'] as List) : <dynamic>[]);
      final seenIds = existing.map((e) => e is Map ? '${e['id'] ?? ''}' : '').toSet();
      int added = 0;
      for (final item in items) {
        if (item is! Map) continue;
        final id = 'hadeethenc:${item['id'] ?? ''}';
        if (seenIds.contains(id) || seenIds.contains('${item['id']}')) continue;
        final text = '${item['hadeeth'] ?? ''}'.trim();
        if (text.isEmpty) continue;
        existing.add({
          'id': id,
          'hadith_text': text,
          'title': '${item['title'] ?? ''}'.trim(),
          'attribution': '${item['attribution'] ?? ''}'.trim(),
          'grade': '${item['grade'] ?? ''}'.trim(),
          'explanation': '${item['explanation'] ?? ''}'.trim(),
          'source': 'hadeethenc',
        });
        seenIds.add(id);
        added++;
      }
      if (added > 0) {
        db['hadiths'] = existing;
        await _writeHadithDb(db);
        _hadithOpen = false;
        await openHadiths();
      }
      return added;
    } finally {
      client.close(force: true);
    }
  }

  /// Developer tool: shows the stored hadith closest to [words] words; returns its real word count.
  Future<int?> showHadithNearLength(int words) async {
    await openHadiths();
    final found = _core.call({'action': 'hadith_near_length', 'words': words});
    if (found is! Map || found['key'] == null) return null;
    await selectHadith('${found['key']}');
    return (found['words'] as num?)?.toInt();
  }

  /// Makes [key] the current hadith.
  Future<void> selectHadith(String key) async {
    await openHadiths();
    final result = _core.call({'action': 'hadith_select', 'key': key}) as Map<String, dynamic>;
    await _writeHadithDb(result['write']);
    hadith = (result['value'] as Map?)?.cast<String, dynamic>();
    notifyListeners();
  }

  // ---------------------------------------------------------------------------------------------------------
  // Wird: the reading and memorization plan. Its settings are part of user-config (`quranWird`), so a
  // changed settings file comes back as `write` and replaces [config].

  Future<void>? _wirdLoading;

  Future<void> _loadWird() async {
    if (_wirdLoaded) return;
    if (_wirdLoading != null) {
      await _wirdLoading;
      return;
    }
    final c = Completer<void>();
    _wirdLoading = c.future;
    try {
      final hafsRaw = await rootBundle.loadString('assets/data/quran-meta-hafs.json');
      final warshRaw = await rootBundle.loadString('assets/data/quran-meta-warsh.json');
      final decoded = await Isolate.run(() => (jsonDecode(hafsRaw), jsonDecode(warshRaw)));
      _core.call({'action': 'wird_load', 'riwaya': 'hafs', 'data': decoded.$1});
      _core.call({'action': 'wird_load', 'riwaya': 'warsh', 'data': decoded.$2});
      _wirdLoaded = true;
      c.complete();
    } catch (e, st) {
      c.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_wirdLoading, c.future)) _wirdLoading = null;
    }
  }

  /// Quietly pre-warms Hadith, Wird, and Adhkar datasets in background isolates after Frame 1
  /// so first tap on any tab opens instantaneously with zero loading screen or UI stutter.
  Future<void> prewarmTabsData() async {
    try {
      await refreshHadith();
    } catch (_) {}
    try {
      await refreshWird();
    } catch (_) {}
    try {
      await _loadAdhkar();
    } catch (_) {}
  }

  Future<Object?> _wirdCall(Map<String, Object?> request) async {
    await _loadWird();
    final result = _core.call({
      ...request,
      'platform': platform,
      'saved': config,
      'now': appNow().millisecondsSinceEpoch,
      'fallbackZone': deviceZone,
    }) as Map<String, dynamic>;
    final written = result['write'];
    if (written is Map) {
      config = written.cast<String, dynamic>();
      await _write();
    }
    return result['value'];
  }

  Future<void> refreshWird() async {
    try {
      wird = (await _wirdCall({'action': 'wird_status', 'prayerData': day}) as Map?)?.cast<String, dynamic>();
      wirdError = null;
    } catch (e) {
      wirdError = '$e';
    }
    notifyListeners();
  }

  /// Marks today's portion of [kind] ('reading' or 'hifz') as done and moves to the next one.
  Future<void> advanceWird(String kind) async {
    await _recordWirdDay(kind);
    // Memorizing from An-Nas upward (phone plan): the next portion is the one before, wrapping to the end.
    final reverse = kind == 'hifz' && (config['wirdPlan'] as Map?)?['hifzOrder'] == 'reverse';
    lastReward = null;
    if (reverse) {
      // Units downward, each from its head in mushaf order: on past the unit's end, it joins the memorized run
      // and the unit below begins.
      final summary = (wird?['hifzSummary'] as Map?) ?? const {};
      final start = (summary['startNumber'] as num?)?.toInt();
      final amount = (summary['amount'] as num?)?.toInt() ?? 1;
      final plan = ((config['wirdPlan'] as Map?) ?? const {}).cast<String, Object?>();
      if (start != null) {
        final corpus = await QuranCorpus.load('${(config['quranWird'] as Map?)?['riwaya'] ?? 'hafs'}');
        final unit = '${plan['memorizedUnit'] ?? 'juz'}';
        final count = corpus.units[unit]!.length;
        final mem = {for (final n in (plan['memorizedUnits'] as List?) ?? const []) (n as num).toInt()};
        final u = reverseTarget(mem, count);
        if (u != null) {
          if (start + amount <= unitPages(corpus, unit, u).$2) {
            await setWirdUnitPosition('hifz', start + amount);
            return;
          }
          final now = {...mem, u};
          await save({'wirdPlan': {...plan, 'memorizedUnits': now.toList()..sort()}});
          final next = reverseTarget(now, count);
          lastReward = next == null ? 'hifzDone' : 'hifzUnit:$unit:$u';
          if (next == null) await _beginTaahud();
          await setWirdUnitPosition('hifz', next == null ? 1 : unitPages(corpus, unit, next).$1);
          return;
        }
      }
    }
    final before = (wird?['${kind}Summary'] as Map?);
    final beforeStart = (before?['startNumber'] as num?)?.toInt();
    // Random surahs (phone plan): pages within the chosen surah; past its end, the next guided pick.
    final plan = (config['wirdPlan'] as Map?)?.cast<String, Object?>();
    if (kind == 'hifz' && plan?['hifzOrder'] == 'random' && plan?['hifzSurah'] is num) {
      final summary = (wird?['hifzSummary'] as Map?) ?? const {};
      final start = (summary['startNumber'] as num?)?.toInt();
      final amount = (summary['amount'] as num?)?.toInt() ?? 1;
      if (start != null) {
        final corpus = await QuranCorpus.load('${(config['quranWird'] as Map?)?['riwaya'] ?? 'hafs'}');
        final surah = (plan!['hifzSurah'] as num).toInt();
        final end = unitPages(corpus, 'surah', surah).$2;
        if (start + amount <= end) {
          await setWirdUnitPosition('hifz', start + amount);
          return;
        }
        final memorized = {for (final n in (plan['memorizedSurahs'] as List?) ?? const []) (n as num).toInt(), surah};
        final next = pickRandomSurah(memorized);
        await save({
          'wirdPlan': {...plan, 'memorizedSurahs': memorized.toList()..sort(), 'hifzSurah': next},
        });
        if (next != null) await setWirdUnitPosition('hifz', unitPages(corpus, 'surah', next).$1);
        return;
      }
    }
    try {
      final expected = (wird?['${kind}Summary'] as Map?);
      wird = (await _wirdCall({
        'action': 'wird_advance',
        'kind': kind,
        'expected': expected == null
            ? null
            : {for (final k in ['unit', 'startNumber', 'endNumber', 'riwaya']) k: expected[k]},
      }) as Map?)?.cast<String, dynamic>();
      await refreshWird();
      await _rewardAfter(kind, before, beforeStart);
    } catch (e) {
      wirdError = '$e';
      notifyListeners();
    }
  }

  /// What the last [advanceWird] completed, for the reward screen: 'khatma' (a full reading), 'hifzUnit:juz:25'
  /// (a memorized unit) or 'hifzDone' (the whole Quran memorized). Read once by the caller.
  String? lastReward;

  Future<void> _rewardAfter(String kind, Map? before, int? beforeStart) async {
    final after = (wird?['${kind}Summary'] as Map?);
    final afterStart = (after?['startNumber'] as num?)?.toInt();
    if (before == null || beforeStart == null || afterStart == null || before['unit'] != after?['unit']) return;
    final plan = ((config['wirdPlan'] as Map?) ?? const {}).cast<String, Object?>();
    if (kind == 'reading') {
      if (afterStart >= beforeStart) return;
      final count = ((plan['khatmas'] as num?)?.toInt() ?? 0) + 1;
      final began = DateTime.tryParse('${plan['khatmaStart'] ?? ''}');
      lastReward = 'khatma:$count:${began == null ? 0 : appNow().difference(began).inDays + 1}';
      await save({'wirdPlan': {...plan, 'khatmas': count, 'khatmaStart': appNow().toIso8601String().substring(0, 10)}});
      return;
    }
    if (kind != 'hifz' || plan['hifzOrder'] == 'random' || plan['hifzOrder'] == 'reverse') return;
    // From Al-Baqara: a juz is done once the portion has moved past its last page.
    final corpus = await QuranCorpus.load('${(config['quranWird'] as Map?)?['riwaya'] ?? 'hafs'}');
    final unitK = '${after!['unit'] ?? 'page'}';
    final a = unitPages(corpus, unitK, beforeStart).$1, b = unitPages(corpus, unitK, afterStart).$1;
    for (var j = 30; j >= 1; j--) {
      final end = unitPages(corpus, 'juz', j).$2;
      if (a <= end && b > end) {
        lastReward = j == 30 ? 'hifzDone' : 'hifzUnit:juz:$j';
        if (j == 30) await _beginTaahud();
        return;
      }
    }
  }

  /// The plan's progress for [kind] in percent: advanced only when a portion is marked done.
  double wirdProgress(String kind) =>
      (((config['wirdPlan'] as Map?)?['progress'] as Map?)?[kind] as num?)?.toDouble().clamp(0, 100).toDouble() ?? 0;

  /// Today's date in `wirdPlan.history[kind]` (the daily page's week strip and streak), last 120 days kept, and
  /// the finished portion's share added to `wirdPlan.progress[kind]` (a full khatma starts again from it).
  /// The whole Quran memorized: the hifz wird becomes the keeping plan (`wirdPlan.taahud`).
  Future<void> _beginTaahud() async {
    final plan = ((config['wirdPlan'] as Map?) ?? const {}).cast<String, Object?>();
    await save({'wirdPlan': {...plan, 'taahud': true}});
  }

  bool get taahud => (config['wirdPlan'] as Map?)?['taahud'] == true;

  /// The keeping plan's juz for [day]: Monday to Saturday five juz each (1–5 … 26–30), Sunday the whole Quran.
  (int, int) taahudJuz(DateTime day) => day.weekday == DateTime.sunday ? (1, 30) : ((day.weekday - 1) * 5 + 1, day.weekday * 5);

  /// A keeping-plan day done: counted in the week strip and the streak.
  Future<void> completeTaahudDay() async {
    await _recordWirdDay('hifz');
    notifyListeners();
  }

  Future<void> _recordWirdDay(String kind) async {
    final summary = (wird?['${kind}Summary'] as Map?)?['progress'] as Map?;
    final share = (((summary?['endPercentage'] as num?) ?? 0) - ((summary?['startPercentage'] as num?) ?? 0)).toDouble().abs();
    final before = wirdProgress(kind);
    final after = before >= 99.9 ? share : math.min(100.0, before + share);
    final now = appNow();
    final today = '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
    final plan = (config['wirdPlan'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
    final history = (plan['history'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
    final days = [for (final d in (history[kind] as List?) ?? const []) '$d'];
    if (!days.contains(today)) days.add(today);
    if (days.length > 120) days.removeRange(0, days.length - 120);
    final progress = (plan['progress'] as Map?)?.cast<String, Object?>() ?? <String, Object?>{};
    try {
      await save({
        'wirdPlan': {...plan, 'history': {...history, kind: days}, 'progress': {...progress, kind: after}},
      });
    } catch (_) {}
  }

  /// Draws a new random reading portion (random mode).
  Future<void> rollWird() async {
    await _wirdCall({'action': 'wird_roll'});
    await refreshWird();
  }

  /// Moves the [kind] portion to [requested] (the wird settings' start point); returns the core's message.
  Future<Object?> setWirdPosition(String kind, Map<String, Object?> requested) async {
    final message = await _wirdCall({'action': 'wird_set_position', 'kind': kind, 'requested': requested});
    await refreshWird();
    return message;
  }

  /// Directly sets the starting unit number (Juz / Hizb / Rub / Page / Surah) matching Capacitor `setQuranPosition`.
  Future<String> setWirdUnitPosition(String kind, int requested) async {
    final message = await _wirdCall({'action': 'wird_set_position', 'kind': kind, 'requested': requested});
    await refreshWird();
    return message is String ? message : '';
  }

  /// Saves the reader's stopping point inside the current [kind] portion (from the mushaf).
  /// A null [bookmark] removes it (quran-reader.js removeMark).
  Future<void> saveWirdBookmark(String kind, Map<String, Object?>? bookmark) async {
    await _wirdCall({'action': 'wird_save_bookmark', 'kind': kind, 'bookmark': bookmark});
    await refreshWird();
  }

  static Map<String, Object?> _deepMerge(Map? base, Map patch) {
    final out = <String, Object?>{...?base?.cast<String, Object?>()};
    patch.forEach((k, v) {
      out['$k'] = v is Map && out[k] is Map ? _deepMerge(out[k] as Map, v) : v;
    });
    return out;
  }

  /// Saves quranWird settings like mobile-api.js saveSettings: merge, convert positions and bookmarks when the
  /// riwaya or unit changes (wird_convert), validate, then save. Throws the core's message.
  Future<void> saveWirdSettings(Map<String, Object?> patch) async {
    final previous = (config['quranWird'] as Map?)?.cast<String, Object?>() ?? const <String, Object?>{};
    final merged = _deepMerge(previous, patch);
    final converted = await _wirdCall({'action': 'wird_convert', 'previous': previous, 'next': merged});
    final valid = await _wirdCall({'action': 'wird_validate', 'raw': converted});
    await save({'quranWird': valid});
    await refreshWird();
  }

  /// The reading/hifz reminder shortcut (mobile-api.js toggleQuranNotification).
  Future<void> toggleWirdNotification(String kind) async {
    final current = '${(config['quranWird'] as Map?)?['notificationMode'] ?? 'both'}';
    var reading = current == 'both' || current == 'reading_only';
    var hifz = current == 'both' || current == 'hifz_only';
    if (kind == 'reading') {
      reading = !reading;
    } else {
      hifz = !hifz;
    }
    final mode = reading ? (hifz ? 'both' : 'reading_only') : (hifz ? 'hifz_only' : 'none');
    await save({'quranWird': {'notificationMode': mode}});
    await refreshWird();
  }

  bool wirdNotificationOn(String kind) {
    final mode = '${(config['quranWird'] as Map?)?['notificationMode'] ?? 'both'}';
    return mode == 'both' || mode == '${kind}_only';
  }

  /// The wird reminders to schedule (times derived by the core from today's prayers).
  Future<Object?> wirdSchedules() => _wirdCall({'action': 'wird_schedules', 'prayerData': day});

  // ---------------------------------------------------------------------------------------------------------
  // Notifications: the core plans the whole list (adhan, pre-prayer, adhkar and wird reminders); Flutter only
  // hands it to the system scheduler.

  /// Prayer days from yesterday to [ahead] days on, each read at local noon, as the planner expects them.
  List<Map<String, Object?>> prayerDays({int ahead = 3, DateTime? from}) {
    final base = from ?? appNow();
    return [
      for (var i = -1; i <= ahead; i++)
        () {
          final noon = DateTime(base.year, base.month, base.day + i, 12);
          return {
            'date': noon.toUtc().toIso8601String(),
            'data': _core.call({
              'action': 'prayer_day',
              'config': config,
              'nowMs': noon.millisecondsSinceEpoch.toDouble(),
              'deviceZone': deviceZone,
            }),
          };
        }(),
    ];
  }

  /// The notifications to schedule from now: ids, titles, bodies, times and channels, all from the core.
  List<dynamic> notificationPlan({bool exact = true, Map<String, Object?>? recommendation, DateTime? now}) {
    final at = now ?? appNow();
    final days = prayerDays(from: at);
    return _core.call({
      'action': 'notify_plan',
      'today': days[1]['data'],
      'config': config,
      'recommendation': recommendation,
      'days': days,
      'appNow': at.millisecondsSinceEpoch.toDouble(),
      'now': at.millisecondsSinceEpoch.toDouble(),
      'exact': exact,
      'fallbackZone': deviceZone,
    }) as List<dynamic>;
  }

  // ---------------------------------------------------------------------------------------------------------
  // Scheduling: the plan above goes to the system alarms (adhan sound on the adhan channel), and the widget
  // gets the prayers from yesterday to a week on. Both run after every change of day or settings.

  bool get _android => Platform.isAndroid;

  /// Asks for the notification permission (Android 13+) when it is missing.
  Future<bool> ensureNotificationPermission() async {
    if (!_android) return false;
    if (await notificationsAllowed()) return true;
    final granted = await _channel.invokeMethod<bool>('requestNotifications') == true;
    return granted || await notificationsAllowed();
  }

  /// Removes the shade notifications of a page the user just opened (prayer | pre | wird | lesson | adhkar | custom).
  Future<void> clearNotifications(List<String> slots) async {
    if (!_android || slots.isEmpty) return;
    try {
      await _channel.invokeMethod('clearNotifications', {'slots': slots});
    } catch (_) {}
  }

  /// After a refusal: whether Android stopped showing the dialog for [kind] (notifications | camera | location).
  Future<bool> permissionBlocked(String kind) async {
    if (!_android) return false;
    try {
      return await _channel.invokeMethod<bool>('permissionBlocked', {'kind': kind}) == true;
    } catch (_) {
      return true;
    }
  }

  Future<bool> notificationsAllowed() async =>
      _android && await _channel.invokeMethod<bool>('notificationsAllowed') == true;

  /// Opens the system notification settings page for Mihrab (when permission was denied or turned off in settings).
  Future<void> openNotificationSettings() async {
    if (_android) await _channel.invokeMethod('openNotificationSettings');
  }

  /// Whether the system lets the adhan fire at its exact minute (Android 12+ "Alarms & reminders").
  Future<bool> exactAlarmsAllowed() async =>
      !_android || await _channel.invokeMethod<bool>('exactAlarmsAllowed') != false;

  /// Opens the system page where the user allows exact alarms for Mihrab.
  Future<void> requestExactAlarms() async {
    if (_android) await _channel.invokeMethod('requestExactAlarms');
  }

  /// Saves the custom reminders like mobile-api.js saveCustomReminders: validate, drop duplicates, save,
  /// reschedule. Throws the core's message.
  Future<List<dynamic>> saveCustomReminders(List<Map<String, Object?>> rows) async {
    if (rows.any((r) => r['type'] == 'adhkar')) {
      throw 'الأذكار لها تذكيراتها الخاصة.';
    }
    _core.call({'action': 'notify_validate_reminders', 'rows': rows});
    final unique = _core.call({'action': 'notify_unique_reminders', 'rows': rows});
    await save({'notifications': {'customReminders': unique}});
    await scheduleNotifications();
    return ((config['notifications'] as Map?)?['customReminders'] as List?) ?? const [];
  }

  /// Once: the automatic wird notifications become custom «ورد القرآن» reminders at the same time (the
  /// phone plan no longer has a wird category). quranWird itself is left alone (shared with the desktop).
  Future<void> _migrateWirdReminders() async {
    final n = (config['notifications'] as Map?) ?? const {};
    if (n['wirdMigrated'] == true) return;
    final rows = [for (final r in (n['customReminders'] as List?) ?? const []) if (r is Map) r.cast<String, Object?>()];
    final qw = (config['quranWird'] as Map?) ?? const {};
    final mode = '${qw['notificationMode'] ?? 'both'}';
    Map<String, Object?> row(String id, Map? block, String prayer, Object? minutes) {
      final fixed = block?['timingMode'] == 'fixed' || (block?['timingMode'] == null && block?['customTimeEnabled'] == true);
      return {
        'id': id,
        'type': 'quran',
        'start': appNow().millisecondsSinceEpoch,
        if (fixed) ...{'mode': 'fixed', 'clock': '${block?['customTime'] ?? '21:00'}'}
        else ...{'mode': 'prayer', 'prayer': '${block?['afterPrayer'] ?? block?['prayer'] ?? prayer}', 'offset': (minutes as num?)?.toInt() ?? 30},
      };
    }
    final add = <Map<String, Object?>>[
      if ((mode == 'both' || mode == 'reading_only') && rows.length < maxCustomReminders)
        row('wird-reading-1', qw['reading'] as Map?, 'isha', (qw['reading'] as Map?)?['afterPrayerMinutes'] ?? (qw['reading'] as Map?)?['afterIshaMinutes'] ?? 30),
      if ((mode == 'both' || mode == 'hifz_only') && rows.length + 1 < maxCustomReminders)
        row('wird-hifz-0001', qw['hifz'] as Map?, 'fajr', (qw['hifz'] as Map?)?['afterPrayerMinutes'] ?? (qw['hifz'] as Map?)?['afterFajrMinutes'] ?? 30),
    ];
    final next = [...rows, ...add];
    try {
      _core.call({'action': 'notify_validate_reminders', 'rows': next});
      await save({'notifications': {'customReminders': next, 'wirdMigrated': true}});
    } catch (_) {
      await save({'notifications': {'wirdMigrated': true}});
    }
  }

  /// Once: custom «ذكر» rows are removed (adhkar have their own reminders) and the daily lesson, when on,
  /// becomes a custom «درس صوتي» reminder at its time; the lesson category is then turned off on the phone.
  Future<void> _migrateRedesign() async {
    final n = (config['notifications'] as Map?) ?? const {};
    if (n['redesignMigrated'] == true) return;
    final rows = [
      for (final r in (n['customReminders'] as List?) ?? const [])
        if (r is Map && r['type'] != 'adhkar') r.cast<String, Object?>()
    ];
    final l = (n['lessons'] as Map?) ?? const {};
    final lessonOn = l['enabled'] != false;
    if (lessonOn && rows.length < maxCustomReminders) {
      final fixed = l['timingMode'] == 'fixed';
      rows.add({
        'id': 'lesson-daily-1',
        'type': 'video',
        'start': appNow().millisecondsSinceEpoch,
        if (fixed) ...{'mode': 'fixed', 'clock': '${l['customTime'] ?? '20:45'}'}
        else ...{
          'mode': 'prayer',
          'prayer': '${l['prayer'] ?? 'isha'}',
          'offset': ((l['minutesAfter'] as num?)?.toInt() ?? (n['dailyVideoAfterIshaMinutes'] as num?)?.toInt() ?? 45).clamp(0, 240),
        },
      });
    }
    try {
      _core.call({'action': 'notify_validate_reminders', 'rows': rows});
      await save({'notifications': {'customReminders': rows, 'lessons': {'enabled': false}, 'redesignMigrated': true}});
    } catch (_) {
      await save({'notifications': {'lessons': {'enabled': false}, 'redesignMigrated': true}});
    }
  }

  /// Replaces the scheduled notifications with the core's plan; returns how many were set.
  Future<int> scheduleNotifications() async {
    if (!_android) return 0;
    try {
      await _migrateWirdReminders();
      await _migrateRedesign();
      final now = appNow();
      final rec = LibraryService.instance.notificationRecommendation();
      // The core's plan (same as Capacitor) refined by the phone rules: adhkar, no wird category, no clashes.
      final plan = [
        ...refinePhonePlan(notificationPlan(now: now, recommendation: rec), prayerDays(from: now), config, now),
        ...zakatReminderItems(this, now),
      ];
      return await _channel.invokeMethod<int>('scheduleAlarms', {'plan': jsonEncode(plan)}) ?? 0;
    } catch (e) {
      error = '$e';
      return 0;
    }
  }

  /// The widgets' language and colors, set by the UI (homeWidgetLook); a change sends them again.
  Map<String, Object?> _widgetLook = const {};
  String _widgetLookJson = '';
  void setWidgetLook(Map<String, Object?> look) {
    final j = jsonEncode(look);
    if (j == _widgetLookJson) return;
    _widgetLookJson = j;
    _widgetLook = look;
    unawaited(updateWidget());
  }

  /// Publishes the prayers of the coming days, the Hijri dates and the zakat day to the home-screen widgets.
  Future<void> updateWidget() async {
    if (!_android) return;
    try {
      final days = prayerDays(ahead: 7);
      final names = (_widgetLook['prayerNames'] as Map?) ?? const {};
      final prayers = [
        for (final d in days)
          for (final p in ((d['data'] as Map)['prayers'] as List? ?? const []))
            if (p is Map && p['time'] is String)
              {
                'id': p['id'],
                'name': names[p['id']] ?? p['name'],
                'at': DateTime.parse('${p['time']}').millisecondsSinceEpoch,
                'time24': p['time24'],
              },
      ];
      // The Hijri date of each of the coming days, as the prayer card shows it (keyed by local yyyy-mm-dd).
      final cal = hijriCalendarOf(this);
      final today = DateTime.now();
      final hijri = <String, String>{};
      for (var i = 0; i < 8; i++) {
        final d = DateTime(today.year, today.month, today.day + i);
        final h = cal.of(d);
        if (h != null) hijri['${d.year}-${d.month}-${d.day}'] = '${h.day} ${hijriMonthNames[h.month - 1]} ${h.year}';
      }
      // The zakat day (the hawl's end): its date, and its Hijri label.
      final z = zakatPrefs(this);
      final zDay = z['dm'] == null ? null : nextZakatDay(this, (z['dm'] as num).toInt(), (z['dd'] as num?)?.toInt() ?? 1);
      final zH = zDay == null ? null : cal.of(zDay);
      await _channel.invokeMethod('updateWidget', {
        'schedule': jsonEncode({
          'city': location['city'],
          'timeZone': (day?['location'] as Map?)?['timeZone'] ?? location['timeZone'] ?? deviceZone,
          'graceMs': 25 * 60 * 1000,
          ..._widgetLook,
          'hijri': hijri,
          'zakat': {
            if (zDay != null) 'day': '${zDay.year}-${zDay.month}-${zDay.day}',
            if (zH != null) 'hijri': '${zH.day} ${hijriMonthNames[zH.month - 1]} ${zH.year}',
          },
          'prayers': prayers,
        }),
      });
    } catch (_) {
      // The widget is optional; the app works without it.
    }
  }

  // ---------------------------------------------------------------------------------------------------------
  // Adhkar (Hisn al-Muslim): groups, chapters and search from the core. Counting is the screen's.

  bool _adhkarLoaded = false;
  Future<void>? _adhkarLoading;

  Future<void> _loadAdhkar() async {
    if (_adhkarLoaded) return;
    if (_adhkarLoading != null) {
      await _adhkarLoading;
      return;
    }
    final c = Completer<void>();
    _adhkarLoading = c.future;
    try {
      final raw = await rootBundle.loadString('assets/data/adhkar.json');
      final data = await Isolate.run(() => jsonDecode(raw));
      _core.call({'action': 'adhkar_load', 'data': data});
      _adhkarLoaded = true;
      c.complete();
    } catch (e, st) {
      c.completeError(e, st);
      rethrow;
    } finally {
      if (identical(_adhkarLoading, c.future)) _adhkarLoading = null;
    }
  }

  Future<List<dynamic>> adhkarGroups() async {
    await _loadAdhkar();
    return _core.call({'action': 'adhkar_groups'}) as List<dynamic>;
  }

  Future<Map<String, dynamic>> adhkarChapter(int id) async {
    await _loadAdhkar();
    return (_core.call({'action': 'adhkar_chapter', 'id': id}) as Map).cast<String, dynamic>();
  }

  Future<List<dynamic>> adhkarSearch(String query) async {
    await _loadAdhkar();
    return _core.call({'action': 'adhkar_search', 'query': query, 'limit': 60}) as List<dynamic>;
  }

  // ---------------------------------------------------------------------------------------------------------
  // Replayed engines (lessons, local sync): the core lists the requests it needs, Flutter performs them and
  // calls again with the answers until the operation completes (see native/src/replay.rs).

  Future<Map<String, dynamic>> _replay(
    Map<String, Object?> request,
    Future<Map<String, Object?>> Function(Map need) perform,
    String Function(Map need) key,
  ) async {
    final answers = <String, Object?>{};
    for (var round = 0; round < 12; round++) {
      final out = (_core.call({...request, 'answers': answers}) as Map).cast<String, dynamic>();
      final need = out['need'];
      if (need is! List) return out;
      await Future.wait([
        for (final n in need.cast<Map>()) perform(n).then((a) => answers[key(n)] = a),
      ]);
    }
    throw MihrabCoreException('too many network rounds');
  }

  /// Opens an allowlisted external URL (GitHub, Privacy Policy Gist, PayPal, QuranEnc) in the browser.
  Future<bool> openExternalUrl(String url) async =>
      _android && await _channel.invokeMethod<bool>('openUrl', {'url': url}) == true;

  // Local sync with the desktop (pairing by the desktop's invitation code, then exchange rounds). The link
  // state is sealed by Android's keystore; requests go over TLS 1.3 pinned to the desktop's certificate.

  bool _syncLoaded = false;
  Map<String, dynamic>? syncStatus;
  List<dynamic> syncEvents = const [];

  /// Developer-mode runtime override for Local Sync protocol version (defaults to Rust PROTOCOL_VERSION = 5).
  /// Ignored completely unless Developer Mode is active.
  int? devSyncProtocolOverride;

  void setDevSyncProtocolOverride(int? version) {
    devSyncProtocolOverride = version;
    notifyListeners();
  }

  String _randomHex(int bytes) {
    final r = Random.secure();
    return List.generate(bytes, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }

  Future<Map<String, Object?>> _exchange(Map need) async {
    try {
      final reply = await _channel.invokeMapMethod<String, Object?>('syncExchange', {
        'host': need['host'],
        'pin': need['pin'],
        'token': need['token'],
        'route': need['route'],
        'body': need['body'],
      });
      return {'status': reply?['status'] ?? 0, 'body': reply?['body'] ?? ''};
    } on PlatformException catch (e) {
      return {'error': e.message ?? e.code};
    }
  }

  Future<Map<String, dynamic>> _syncRun(String op, [Map<String, Object?> args = const {}]) async {
    if (!_android) throw MihrabCoreException('المزامنة المحلية متاحة على الهاتف فقط.');
    final shared = (config['sharedSettings'] as Map?) ?? const {'language': 'ar', 'theme': 'emerald-sanctuary', 'mode': 'dark'};
    final out = await _replay({
      'action': 'sync_run',
      'op': op,
      'config': {...config, 'sharedSettings': shared},
      'deviceName': await _channel.invokeMethod<String>('deviceName'),
      'location': location,
      'gps': false,
      'precise': false,
      'nowMs': appNow().millisecondsSinceEpoch.toDouble(),
      'random': _randomHex(24 * 8),
      if (LibraryService.instance.devIncludeRestricted && devSyncProtocolOverride != null)
        'protocolVersion': devSyncProtocolOverride,
      ...args,
    }, _exchange, (n) => '${n['key']}');
    if (out['state'] is String) await _channel.invokeMethod('syncSaveState', {'state': out['state']});
    final patches = (out['patches'] as List?) ?? const [];
    for (final patch in patches) {
      final result = _core.call({
        'action': 'config_save',
        'platform': platform,
        'saved': config,
        'patch': patch,
        'fromSync': true,
        'now': appNow().millisecondsSinceEpoch,
      }) as Map<String, dynamic>;
      config = result['config'] as Map<String, dynamic>;
      await _write();
    }
    if (patches.isNotEmpty) await refreshDay();
    syncEvents = (out['events'] as List?) ?? const [];
    for (final tick in ((out['followUps'] as List?) ?? const []).cast<Map>()) {
      await _syncRun('tick', tick.cast<String, Object?>());
    }
    return out;
  }

  Future<void> _loadSync() async {
    if (_syncLoaded) return;
    final stored = await _channel.invokeMapMethod<String, Object?>('syncLoadState');
    await _syncRun('load', {'stored': stored?['state'], 'recovered': stored?['recovered'] == true});
    _syncLoaded = true;
  }

  /// Runs a local-sync operation (status, pair, finish, cancel, autoSync, configure, dropLocation, unlink,
  /// tick); the result carries `value` or `error` ({message, code}).
  Future<Map<String, dynamic>> syncCall(String op, [Map<String, Object?> args = const {}]) async {
    await _loadSync();
    final out = await _syncRun(op, args);
    final status = await _syncRun('status');
    syncStatus = (status['value'] as Map?)?.cast<String, dynamic>();
    notifyListeners();
    return out;
  }
}

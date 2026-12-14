// Store screenshots: the real screens with a public location (Makkah) and a fixed clock, never the device's own
// data. Runs only with --dart-define=CAPTURE_STORE=true. Output: build/store-capture/<lang>/<name>.png at 3x.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/core/app_clock.dart';
import 'package:mihrab_native/core/app_state.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/lessons/library_service.dart';
import 'package:mihrab_native/main.dart';
import 'package:mihrab_native/perf/performance_mode.dart';
import 'package:mihrab_native/screens/adhkar_flow.dart';
import 'package:mihrab_native/theme.dart';
import 'package:mihrab_native/zakat/zakat_log.dart';
import 'package:mihrab_native/zakat/zakat_screen.dart';
import 'package:mihrab_native/widgets/svg_canvas.dart';

const bool _kCapture = bool.fromEnvironment('CAPTURE_STORE');
const String _lang = String.fromEnvironment('STORE_LANG', defaultValue: 'ar');

Future<void> _fonts() async {
  Future<void> family(String name, List<String> paths) async {
    final loader = FontLoader(name);
    for (final p in paths) {
      if (File(p).existsSync()) loader.addFont(Future.value(ByteData.sublistView(File(p).readAsBytesSync())));
    }
    await loader.load();
  }

  if (_lang == 'bn') {
    await family('IBMPlexSansArabic', [r'C:\Windows\Fonts\Nirmala.ttc']);
  } else if (_lang == 'tr') {
    await family('IBMPlexSansArabic', [
      r'C:\Windows\Fonts\segoeui.ttf',
      r'C:\Windows\Fonts\segoeuisl.ttf',
      r'C:\Windows\Fonts\segoeuib.ttf',
    ]);
  } else {
    await family('IBMPlexSansArabic', [
      for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) 'assets/fonts/IBMPlexSansArabic-$w.ttf',
    ]);
  }
  await family('Amiri', ['assets/fonts/Amiri-Regular.ttf', 'assets/fonts/Amiri-Bold.ttf']);
  await family('Hafs', ['assets/quran/hafs.ttf']);
  await family('MaterialIcons', [
    r'C:\disk D files\My_Git\tools\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
  ]);
  await family('Nirmala UI', [r'C:\Windows\Fonts\Nirmala.ttc']);
}

Future<void> _capture(WidgetTester t, GlobalKey key, String path) async {
  await t.pump();
  await t.pump(const Duration(milliseconds: 150));
  final bytes = await t.runAsync<Uint8List?>(() async {
    final b = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await b.toImage(pixelRatio: 3.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data?.buffer.asUint8List();
  });
  final f = File(path)..parent.createSync(recursive: true);
  f.writeAsBytesSync(bytes!, flush: true);
  debugPrint('STORE: $path');
}

void main() {
  testWidgets('store screenshots: home', skip: !_kCapture, timeout: const Timeout(Duration(seconds: 200)), (t) async {
    t.view.physicalSize = const Size(1080, 2520); // 360x840 logical @ 3x
    t.view.devicePixelRatio = 3.0;
    addTearDown(t.view.reset);

    // A chosen day, not the day of capture.
    appClockShift = DateTime(2027, 1, 15, 11, 50).difference(DateTime.now());
    addTearDown(() => appClockShift = Duration.zero);
    // Public catalogs (lessons) come from the network; the test binding blocks it by default.
    HttpOverrides.global = null;
    late AppState state;
    late MihrabI18n i18n;
    await t.runAsync(() async {
      await _fonts();
      for (final spec in mihrabThemes) {
        for (final mode in ['dark', 'light']) {
          for (final kind in ['page', 'card', 'book']) {
            await MihrabSvgCache.loadAsset('assets/patterns/${spec.id}-$mode-$kind.svg');
          }
        }
      }
      state = await AppState.load();
      final cities = (await state.cities('SA')).cast<Map>();
      final city = cities.firstWhere((c) => c['id'] == 'makkah', orElse: () => cities.first);
      await state.save({
        'themeId': defaultMihrabThemeId,
        'themeMode': 'dark',
        'interfaceLanguage': _lang,
        'performanceMode': 'full',
        'location': {
          'autoDetect': false,
          'city': city['city'],
          'country': city['country'],
          'countryCode': 'SA',
          'calculationMethod': city['method'],
          'calculationMethodSelection': 'auto',
          'timeZone': city['timeZone'],
          'lat': city['lat'],
          'lng': city['lng'],
        },
      });
      await state.refreshHadith();
      await state.refreshWird();
      await state.saveUiPrefs({
        'zakatTour': 'done',
        // Example prices, dated now so nothing is fetched.
        'zakatMetals': {
          'usdPerGram': {'gold': 120, 'silver': 1.4},
          'rates': {'USD': 1, 'SAR': 3.75},
          'updated': DateTime.now().toIso8601String(),
        },
        'zakat': {
          'cash': {'home': 8000, 'bank': 42000, 'wallet': 1500},
          'metals': [
            {'g': true, 'w': 85, 'p': 21, 'u': 1},
          ],
        },
      });
      await saveMoneyLog(state, demoMoneyLog(state));
      // A reader 23 days into a monthly khatma: today's portion is the 24th, the streak runs back 23 days.
      for (var i = 0; i < 23; i++) {
        await state.advanceWird('reading');
      }
      final now = appNow();
      String key(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final plan = Map<String, dynamic>.from((state.config['wirdPlan'] as Map?) ?? const {});
      plan['history'] = {'reading': [for (var i = 23; i >= 1; i--) key(now.subtract(Duration(days: i)))]};
      await state.save({'wirdPlan': plan});
      await state.refreshWird();
      i18n = await MihrabI18n.load(_lang);
      try {
        await LibraryService.instance.loadHome();
      } catch (e) {
        debugPrint('STORE lessons: $e');
      }
    });

    final key = GlobalKey();
    await t.pumpWidget(RepaintBoundary(
      key: key,
      child: MihrabNativeApp(
        key: const ValueKey('home'),
        state: state,
        initialI18n: i18n,
        initialTab: 0,
        initialPerfTier: MihrabPerfTier.full,
        fixedClock: '14:50:00',
      ),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
    await t.pump(const Duration(milliseconds: 300));
    await _capture(t, key, 'build/store-capture/$_lang/01-home.png');
    final listBtn = find.textContaining(i18n.tr('عرض أوضح', 'Clearer view'));
    if (listBtn.evaluate().isNotEmpty) {
      await t.tap(listBtn.first);
      await t.pump(const Duration(milliseconds: 400));
      await _capture(t, key, 'build/store-capture/$_lang/01-home-list.png');
    }
    // Each feature in its own look, so the store images do not all read the same.
    const looks = {
      1: ('hadith', 'andalusian-sand', 'light'),
      2: ('quran', 'royal-sapphire', 'dark'),
      3: ('adhkar', 'copper-courtyard', 'light'),
      4: ('lessons', 'dusk-atelier', 'dark'),
    };
    for (final e in looks.entries) {
      final (name, theme, mode) = e.value;
      await t.runAsync(() => state.save({'themeId': theme, 'themeMode': mode}));
      await t.pumpWidget(RepaintBoundary(key: key, child: MihrabNativeApp(key: ValueKey(name), state: state, initialI18n: i18n, initialTab: e.key, initialPerfTier: MihrabPerfTier.full, fixedClock: '14:50:00')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
      await t.pump(const Duration(milliseconds: 400));
      await _capture(t, key, 'build/store-capture/$_lang/0${e.key + 1}-$name.png');
      if (name == 'adhkar') {
        // The reader itself, not the list of sections: the morning adhkar (chapter 26).
        for (final (start, taps, tag) in [(6, 1, 'reader'), (2, 1, 'reader-surahs'), (1, 0, 'reader-long')]) {
          openAdhkarFullScreenReader(t.element(find.byType(Scaffold).first), state: state, chapterId: 26, trail: [i18n.tr('الأذكار', 'Adhkar'), i18n.tr('أذكار الصباح', 'Morning adhkar')], startIndex: start);
          await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 900)));
          for (var i = 0; i < 5; i++) {
            await t.pump(const Duration(milliseconds: 200));
          }
          for (var i = 0; i < taps; i++) {
            await t.tapAt(t.getCenter(find.byType(AnimatedSwitcher).last));
            await t.pump(const Duration(milliseconds: 400));
            await t.pump(const Duration(milliseconds: 400));
            await t.pump(const Duration(milliseconds: 400));
          }
          await _capture(t, key, 'build/store-capture/$_lang/04-adhkar-$tag.png');
          Navigator.of(t.element(find.byType(AnimatedSwitcher).last)).pop();
          await t.pump(const Duration(milliseconds: 500));
        }
      }
    }
    // Zakat: example amounts (not anyone's money), then the money log with the example records.
    await t.runAsync(() => state.save({'themeId': 'amber-gold', 'themeMode': 'dark'}));
    debugPrint('STORE z0');
    for (final page in ['zakat', 'zakat-log']) {
      debugPrint('STORE z $page');
      await t.pumpWidget(RepaintBoundary(key: key, child: MihrabNativeApp(key: ValueKey(page), state: state, initialI18n: i18n, initialTab: 0, initialPerfTier: MihrabPerfTier.full, fixedClock: '14:50:00')));
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 500)));
      await t.pump(const Duration(milliseconds: 300));
      final ctx = t.element(find.byType(Scaffold).first);
      if (page == 'zakat') {
        openZakatCalculator(ctx, state);
        debugPrint('STORE z opened');
      } else {
        // The phone lock answers yes, so the image shows the numbers the log keeps.
        t.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('mihrab/platform'), (call) async => call.method == 'confirmDevice' ? 'ok' : null);
        openMoneyLog(ctx, state);
      }
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 1500)));
      for (var i = 0; i < 6; i++) {
        await t.pump(const Duration(milliseconds: 200));
      }
      if (page == 'zakat-log') {
        final fp = find.byIcon(Icons.fingerprint_rounded);
        if (fp.evaluate().isNotEmpty) {
          await t.tap(fp.first);
          for (var i = 0; i < 4; i++) {
            await t.pump(const Duration(milliseconds: 200));
          }
        }
      }
      await _capture(t, key, 'build/store-capture/$_lang/$page.png');
    }
    await t.pumpWidget(const SizedBox());
    await t.pump(const Duration(seconds: 30));
    debugPrint('STORE location: ${state.location['city']} / ${state.location['countryCode']}');
  });
}

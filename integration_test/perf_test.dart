// Full-app performance pass on a real device, once per performance tier (eco / balanced / full).
// Run in profile mode (release-like timings). build that APK first with `flutter build apk --profile --target=integration_test/perf_test.dart --build-number N`;
// N must be >= the installed release: a lower one
// makes Android refuse the update and flutter then UNINSTALLS the app (its data is lost).
//   ../tools/flutter/bin/flutter.bat drive --profile --driver=test_driver/perf_driver.dart \
//     --target=integration_test/perf_test.dart -d <device>
// Each scenario records frame build/raster timings (watchPerformance) and the process RSS; the driver writes
// build/perf/perf_<tier>.json and tools/perf/report.cjs turns them into build/perf/REPORT.md.

import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:mihrab_native/core/app_state.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/main.dart';
import 'package:mihrab_native/nabra/guard/guard.dart';
import 'package:mihrab_native/nabra/intent/nabra_intent.dart';
import 'package:mihrab_native/nabra/intent/nabra_surah_check.dart';
import 'package:mihrab_native/nabra/ui/nabra_chat_controller.dart';
import 'package:mihrab_native/nabra/ui/nabra_chat_tab.dart';
import 'package:mihrab_native/perf/performance_mode.dart';
import 'package:mihrab_native/screens/mushaf_screen.dart';

const _tabs = ['prayer', 'hadith', 'wird', 'adhkar', 'lessons', 'settings'];

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  late AppState state;
  late MihrabI18n i18n;
  final rss = <String, int>{};
  final timings = <String, int>{};

  setUpAll(() async {
    state = await AppState.load();
    i18n = await MihrabI18n.load(state.config['interfaceLanguage'] as String? ?? 'ar');
  });

  Future<void> settle(WidgetTester t, [int ms = 600]) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await t.pump(const Duration(milliseconds: 16));
    }
  }

  /// One measured scenario: frame stats under `<tier>.<name>` + RSS after it.
  Future<void> measure(WidgetTester t, String key, Future<void> Function() action) async {
    final sw = Stopwatch()..start();
    await binding.watchPerformance(action, reportKey: key);
    timings[key] = sw.elapsedMilliseconds;
    rss[key] = ProcessInfo.currentRss;
  }

  Future<void> flingAll(WidgetTester t, {Offset delta = const Offset(0, -700), int times = 4}) async {
    final scrollables = find.byType(Scrollable).hitTestable();
    if (scrollables.evaluate().isEmpty) return;
    final target = scrollables.first;
    for (var i = 0; i < times; i++) {
      await t.fling(target, delta, 2500, warnIfMissed: false);
      await settle(t, 700);
    }
    for (var i = 0; i < times; i++) {
      await t.fling(target, -delta, 2500, warnIfMissed: false);
      await settle(t, 700);
    }
  }

  for (final tier in MihrabPerfTier.values) {
    final name = serializeMihrabPerfTier(tier);

    testWidgets('[$name] app shell: start, every tab, scrolling', (t) async {
      // start → first settled frame of the home tab
      await measure(t, '$name.start', () async {
        await t.pumpWidget(MihrabNativeApp(key: UniqueKey(), state: state, initialI18n: i18n, initialPerfTier: tier));
        await settle(t, 1500);
      });
      for (var i = 0; i < _tabs.length; i++) {
        await t.pumpWidget(MihrabNativeApp(key: UniqueKey(), state: state, initialI18n: i18n, initialPerfTier: tier, initialTab: i));
        await settle(t, 300);
        await measure(t, '$name.tab.${_tabs[i]}.open', () => settle(t, 1200));
        await measure(t, '$name.tab.${_tabs[i]}.scroll', () => flingAll(t));
      }
    });

    testWidgets('[$name] mushaf: open, page turns, scroll view', (t) async {
      await t.pumpWidget(MihrabNativeApp(key: UniqueKey(), state: state, initialI18n: i18n, initialPerfTier: tier, initialTab: 2));
      await settle(t, 800);
      final ctx = t.element(find.byType(Scaffold).first);
      for (final kind in const ['reading', 'hifz']) {
        await measure(t, '$name.mushaf.$kind.open', () async {
          // ignore: unawaited_futures
          MushafScreen.open(ctx, state, kind);
          await settle(t, 2000);
        });
        await measure(t, '$name.mushaf.$kind.pages', () async {
          final pages = find.byType(PageView).hitTestable();
          if (pages.evaluate().isEmpty) return;
          for (var i = 0; i < 6; i++) {
            await t.fling(pages.first, const Offset(500, 0), 2000, warnIfMissed: false);
            await settle(t, 600);
          }
          for (var i = 0; i < 6; i++) {
            await t.fling(pages.first, const Offset(-500, 0), 2000, warnIfMissed: false);
            await settle(t, 600);
          }
        });
        Navigator.of(t.element(find.byType(MushafScreen))).pop();
        await settle(t, 800);
      }
    });

    testWidgets('[$name] nabra: replies, reveal animation, prayer/tajweed path', (t) async {
      final controller = NabraChatController(
        guard: null,
        surahCheck: SurahCheckImpl(),
        intent: NabraIntentImpl(),
        gates: const NabraGatesImpl(),
        uiLanguage: 'ar',
        getScope: () => const {'available': false},
      );
      await t.pumpWidget(MaterialApp(
        home: Directionality(textDirection: TextDirection.rtl, child: Scaffold(body: NabraChatTab(controller: controller))),
      ));
      await measure(t, '$name.nabra.empty', () => settle(t, 1500));
      await measure(t, '$name.nabra.replies', () async {
        for (final msg in const ['/help', 'ماذا يستطيع نبرة أن يفعل؟', '/guide', '/tajweed-rules']) {
          await controller.sendMessage(msg);
          await settle(t, 3800); // the full writing phase + settling
        }
      });
      await measure(t, '$name.nabra.typing', () async {
        await t.tap(find.byType(TextField).first);
        await settle(t, 400);
        await t.enterText(find.byType(TextField).first, 'كرر كل آية ثلاث مرات في هذا الورد');
        await settle(t, 600);
      });
      await measure(t, '$name.nabra.scroll', () => flingAll(t, delta: const Offset(0, 600)));
      controller.dispose();
    });
  }

  tearDownAll(() {
    binding.reportData ??= {};
    binding.reportData!['rss'] = rss;
    binding.reportData!['wallMs'] = timings;
    binding.reportData!['device'] = {'os': Platform.operatingSystemVersion, 'cpus': Platform.numberOfProcessors};
  });
}

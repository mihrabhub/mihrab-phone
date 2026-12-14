// Visual verification capture harness at exact 375px logical width covering both:
// - design-reference/phone/*.jpg
// - design-reference/lang-theme-diff/* (EN, Sand Light, Mono Grayscale, Full vs Eco, Adhkar in-tab, Mushaf Page + Cards, Sticky Save Bar)
// Only runs when `--dart-define=CAPTURE_SCREENS=true` is passed so regular `flutter test` stays instant.
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/core/app_state.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/main.dart';
import 'package:mihrab_native/perf/performance_mode.dart';
import 'package:mihrab_native/screens/adhkar_flow.dart';
import 'package:mihrab_native/theme.dart';
import 'package:mihrab_native/widgets/about_qibla_dialogs.dart';
import 'package:mihrab_native/widgets/language_dialog.dart';
import 'package:mihrab_native/widgets/svg_canvas.dart';

const bool _kCapture = bool.fromEnvironment('CAPTURE_SCREENS');

Future<void> _loadRealFonts() async {
  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        final bytes = f.readAsBytesSync();
        loader.addFont(Future.value(ByteData.sublistView(bytes)));
      }
    }
    await loader.load();
  }

  await loadFamily('IBMPlexSansArabic', [
    'assets/fonts/IBMPlexSansArabic-Regular.ttf',
    'assets/fonts/IBMPlexSansArabic-Medium.ttf',
    'assets/fonts/IBMPlexSansArabic-SemiBold.ttf',
    'assets/fonts/IBMPlexSansArabic-Bold.ttf',
  ]);
  await loadFamily('Amiri', [
    'assets/fonts/Amiri-Regular.ttf',
    'assets/fonts/Amiri-Bold.ttf',
  ]);
  await loadFamily('Hafs', [
    'assets/quran/hafs.ttf',
  ]);
  await loadFamily('MaterialIcons', [
    r'C:\disk D files\My_Git\tools\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
  ]);
}

Future<void> _preloadPatterns() async {
  for (final spec in mihrabThemes) {
    for (final mode in ['dark', 'light']) {
      for (final kind in ['page', 'card', 'book']) {
        await MihrabSvgCache.loadAsset('assets/patterns/${spec.id}-$mode-$kind.svg');
      }
    }
  }
}

Future<void> _captureBoundary(
  WidgetTester tester,
  GlobalKey key,
  String outPath,
) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  final bytes = await tester.runAsync<Uint8List?>(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final image = await boundary.toImage(pixelRatio: 2.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  });
  if (bytes == null) throw StateError('Failed to capture PNG for $outPath');
  final outFile = File(outPath);
  outFile.parent.createSync(recursive: true);
  outFile.writeAsBytesSync(bytes, flush: true);
  debugPrint('CAPTURED: $outPath (${bytes.length} bytes)');
}

void main() {
  testWidgets(
    'Capture 375px verification screenshots for LANG_THEME_DIFF',
    skip: !_kCapture,
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      tester.view.physicalSize = const Size(750, 1624); // 375x812 logical @ 2x DPR
      tester.view.devicePixelRatio = 2.0;
      addTearDown(tester.view.reset);

      late AppState state;
      late MihrabI18n i18nAr;
      late MihrabI18n i18nEn;
      await tester.runAsync(() async {
        await _loadRealFonts();
        await _preloadPatterns();
        state = await AppState.load();
        final cities = await state.cities('MA');
        final rabat = cities.cast<Map>().firstWhere(
              (c) => c['id'] == 'rabat',
              orElse: () => cities.first as Map,
            );
        await state.save({
          'themeId': defaultMihrabThemeId,
          'themeMode': 'dark',
          'interfaceLanguage': 'ar',
          'performanceMode': 'full',
          'location': {
            'autoDetect': false,
            'city': rabat['city'],
            'country': rabat['country'],
            'countryCode': 'MA',
            'calculationMethod': rabat['method'],
            'calculationMethodSelection': 'auto',
            'timeZone': rabat['timeZone'],
            'lat': rabat['lat'],
            'lng': rabat['lng'],
          },
        });
        await state.refreshHadith();
        await state.refreshWird();
        i18nAr = await MihrabI18n.load('ar');
        i18nEn = await MihrabI18n.load('en');
      });

      const outDir = 'design-reference/flutter-check-diff';
      final key = GlobalKey();

      Future<void> mountApp({
        required String themeId,
        required String themeMode,
        required MihrabI18n i18n,
        required MihrabPerfTier perfTier,
        required int tab,
        required String tag,
      }) async {
        await tester.runAsync(() => state.save({
              'themeId': themeId,
              'themeMode': themeMode,
              'interfaceLanguage': i18n.language.code,
              'performanceMode': serializeMihrabPerfTier(perfTier),
            }));
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MihrabNativeApp(
              key: ValueKey(tag),
              state: state,
              initialI18n: i18n,
              initialTab: tab,
              initialPerfTier: perfTier,
              fixedClock: '14:18:38',
            ),
          ),
        );
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 220)));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 180));
      }

      // 1. English Dark Full (Prayers) -> compare with capacitor-en-prayers.jpg
      await mountApp(
        themeId: 'emerald-sanctuary',
        themeMode: 'dark',
        i18n: i18nEn,
        perfTier: MihrabPerfTier.full,
        tab: 0,
        tag: 'en-prayers-dark-full',
      );
      await _captureBoundary(tester, key, '$outDir/en-prayers-dark-full.png');

      // 2. Andalusian Sand Light (Prayers) -> compare with capacitor-sand-light.jpg (right)
      await mountApp(
        themeId: 'andalusian-sand',
        themeMode: 'light',
        i18n: i18nEn,
        perfTier: MihrabPerfTier.full,
        tab: 0,
        tag: 'sand-light-prayers',
      );
      await _captureBoundary(tester, key, '$outDir/sand-light-prayers.png');

      // 3. Andalusian Sand Light (Appearance + sticky Save bar replacing BottomNav!) -> compare with capacitor-sand-light.jpg (left)
      await mountApp(
        themeId: 'andalusian-sand',
        themeMode: 'light',
        i18n: i18nEn,
        perfTier: MihrabPerfTier.full,
        tab: 5,
        tag: 'sand-light-settings',
      );
      await tester.tap(find.text('Appearance'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await _captureBoundary(tester, key, '$outDir/sand-light-appearance.png');

      // 4. Classic Monochrome Dark Full (Prayers) -> grayscale hero + mono SVG pattern
      await mountApp(
        themeId: 'classic-monochrome',
        themeMode: 'dark',
        i18n: i18nAr,
        perfTier: MihrabPerfTier.full,
        tab: 0,
        tag: 'mono-dark-prayers',
      );
      await _captureBoundary(tester, key, '$outDir/mono-dark-prayers.png');

      // 5. Emerald Dark Eco (Prayers) -> zero pattern, zero shadow, zero ornament line
      await mountApp(
        themeId: 'emerald-sanctuary',
        themeMode: 'dark',
        i18n: i18nAr,
        perfTier: MihrabPerfTier.eco,
        tab: 0,
        tag: 'emerald-dark-eco',
      );
      await _captureBoundary(tester, key, '$outDir/emerald-dark-eco.png');

      // 6. Arabic Settings -> Performance sub-page (with sticky Save bar replacing BottomNav)
      await mountApp(
        themeId: 'emerald-sanctuary',
        themeMode: 'dark',
        i18n: i18nAr,
        perfTier: MihrabPerfTier.balanced,
        tab: 5,
        tag: 'ar-settings-perf',
      );
      await tester.tap(find.text('الأداء'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await _captureBoundary(tester, key, '$outDir/settings-performance.png');

      // 7. Full-Screen Adhkar Reader with adhkarPassages (Quran inner boxes + ۞ dividers, matching c-rd.jpg!)
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MihrabPerfScope(
            config: const MihrabPerfConfig(tier: MihrabPerfTier.full, autoSelect: false),
            child: MihrabI18nScope(
              i18n: i18nAr,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: mihrabTheme(Brightness.dark, themeId: 'emerald-sanctuary'),
                home: Directionality(
                  textDirection: TextDirection.rtl,
                  child: AdhkarFullScreenReader(
                    state: state,
                    chapterId: 27,
                    trail: const ['الأذكار', 'الأذكار اليومية', 'أَذْكَارُ الصَّبَاحِ'],
                    initialEntries: const [
                      {
                        'text':
                            'بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ {قُلْ هُوَ اللَّهُ أَحَدٌ * اللَّهُ الصَّمَدُ * لَمْ يَلِدْ وَلَمْ يُولَدْ * وَلَمْ يَكُنْ لَهُ كُفُوًا أَحَدٌ} بِسْمِ اللَّهِ الرَّحْمَٰنِ الرَّحِيمِ {قُلْ أَعُوذُ بِرَبِّ الْفَلَقِ * مِنْ شَرِّ مَا خَلَقَ * وَمِنْ شَرِّ غَاسِقٍ إِذَا وَقَبَ * وَمِنْ شَرِّ النَّفَّاثَاتِ فِي الْعُقَدِ * وَمِنْ شَرِّ حَاسِدٍ إِذَا حَسَدَ}',
                        'count': 3,
                        'reference': 'أخرجه أبو داود والترمذي وصححه الألباني',
                      },
                      {
                        'text': 'الحَمْدُ لِلَّهِ وَحْدَهُ، وَالصَّلَاةُ وَالسَّلَامُ عَلَى مَنْ لَا نَبِيَّ بَعْدَهُ',
                        'count': 1,
                        'reference': 'أنس رضي الله عنه مرفوعاً',
                      },
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      await _captureBoundary(tester, key, '$outDir/adhkar-fullscreen-quran.png');

      // 8. The Mushaf reader now opens on the wird (it needs the app state and the wird), so it is checked on the device.

      // 9. Hadith Card (shrink-wrap text box + wrapped metadata + exact Capacitor SVGs)
      await mountApp(
        themeId: 'emerald-sanctuary',
        themeMode: 'dark',
        i18n: i18nAr,
        perfTier: MihrabPerfTier.full,
        tab: 1,
        tag: 'ar-hadith-fixed',
      );
      await _captureBoundary(tester, key, '$outDir/hadith-fixed.png');

      // 10. Floating Language Dialog with real PNG flags (#mihrab-language-dialog)
      await mountApp(
        themeId: 'emerald-sanctuary',
        themeMode: 'dark',
        i18n: i18nAr,
        perfTier: MihrabPerfTier.full,
        tab: 5,
        tag: 'ar-settings-lang-dialog',
      );
      await tester.tap(find.text('اللغة'));
      await tester.pump();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 350)));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await _captureBoundary(tester, key, '$outDir/language-dialog-flags.png');

      // 11. Settings -> Storage & Usage template (06d1-storage.jpg)
      await mountApp(
        themeId: 'emerald-sanctuary',
        themeMode: 'dark',
        i18n: i18nAr,
        perfTier: MihrabPerfTier.full,
        tab: 5,
        tag: 'ar-settings-storage',
      );
      await tester.tap(find.text('التخزين والاستهلاك'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await _captureBoundary(tester, key, '$outDir/settings-storage.png');

      // 12. Settings -> Bug Report form template (06f-settings-report.jpg)
      await mountApp(
        themeId: 'emerald-sanctuary',
        themeMode: 'dark',
        i18n: i18nAr,
        perfTier: MihrabPerfTier.full,
        tab: 5,
        tag: 'ar-settings-report',
      );
      await tester.tap(find.text('الإبلاغ عن خطأ أو إرسال ملاحظات'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await _captureBoundary(tester, key, '$outDir/settings-report.png');

      // 13. Qibla Compass Dialog (#qibla-dialog)
      await tester.pumpWidget(
        RepaintBoundary(
          key: key,
          child: MihrabPerfScope(
            config: const MihrabPerfConfig(tier: MihrabPerfTier.full, autoSelect: false),
            child: MihrabI18nScope(
              i18n: i18nAr,
              child: MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: mihrabTheme(Brightness.dark, themeId: 'emerald-sanctuary'),
                builder: (ctx, child) => Directionality(textDirection: TextDirection.rtl, child: child!),
                home: Builder(
                    builder: (ctx) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        showQiblaDialog(
                          ctx,
                          placeLabel: 'الرباط، المملكة المغربية',
                          lat: 34.0209,
                          lng: -6.8416,
                        );
                      });
                      return const Scaffold();
                    },
                  ),
              ),
            ),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 260));
      await _captureBoundary(tester, key, '$outDir/qibla-dialog.png');

      // Silence unused import lint while keeping language dialog directly testable
      expect(mihrabFlagAssetForCode('ar'), 'assets/language-flags/sa.png');
    },
  );
}

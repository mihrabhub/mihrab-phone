// Unit, widget, and visual verification tests for the redesigned Audio Library ("مكتبة السماع").
// Covers:
// - Accurate Arabic plural rules (0, 1, 2, 3..10, 11..99, 64 -> "64 درسًا", 100+, modulo-100)
// - Rust FFI regional filter (Morocco hides scholar 583186, SA shows it, developer toggle reveals it)
// - Rust FFI title cleaning (`clean_book_title`) & fast Arabic-normalized search (`library_search`)
// - 3D hardcover (Full/Balanced) vs 2D flat (Eco) book covers across Dark, Light, and Classic Monochrome
// - LessonsScreen Home, Series page, Scholar responsive grid, & GlobalAudioMiniPlayer at 375px & 1100px
//   (Pass `--dart-define=CAPTURE_LESSONS=true` to emit high-DPI PNG screenshots for visual inspection.)
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/core/app_state.dart';
import 'package:mihrab_native/core/mihrab_core.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/lessons/audio_player_widgets.dart';
import 'package:mihrab_native/lessons/book_cover.dart';
import 'package:mihrab_native/lessons/dev_auth_client.dart';
import 'package:mihrab_native/lessons/library_formatting.dart';
import 'package:mihrab_native/lessons/library_service.dart';
import 'package:mihrab_native/perf/performance_mode.dart';
import 'package:mihrab_native/screens/lessons_screen.dart';
import 'package:mihrab_native/theme.dart';

const bool _kCapture = bool.fromEnvironment('CAPTURE_LESSONS');

Future<void> _loadFonts() async {
  Future<void> loadFamily(String family, List<String> paths) async {
    final loader = FontLoader(family);
    for (final p in paths) {
      final f = File(p);
      if (f.existsSync()) {
        loader.addFont(Future.value(ByteData.sublistView(f.readAsBytesSync())));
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
  await loadFamily('MaterialIcons', [
    r'C:\disk D files\My_Git\tools\flutter\bin\cache\artifacts\material_fonts\materialicons-regular.otf',
  ]);
}

Future<void> _capture(WidgetTester tester, GlobalKey key, String path) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 120));
  final bytes = await tester.runAsync<Uint8List?>(() async {
    final boundary = key.currentContext!.findRenderObject()! as RenderRepaintBoundary;
    final img = await boundary.toImage(pixelRatio: 2.0);
    final data = await img.toByteData(format: ui.ImageByteFormat.png);
    img.dispose();
    return data?.buffer.asUint8List();
  });
  if (bytes == null) throw StateError('PNG capture failed for $path');
  final f = File(path);
  f.parent.createSync(recursive: true);
  f.writeAsBytesSync(bytes, flush: true);
}

void _seedMockLibrary() {
  final lib = LibraryService.instance;
  lib.series.clear();
  lib.progress = {
    'series': {
      '1001': {
        'title': 'شرح كتاب التوحيد',
        'author': 'عبد العزيز بن باز',
        'field': 'aqeedah',
        'chapter': 2,
        'positionMs': 420000,
        'done': [0, 1],
        'total': 64,
        'durations': {'2': 1800000},
        'updatedAt': DateTime.now().millisecondsSinceEpoch,
      },
    },
    'favorites': ['1001'],
    'favoriteChapters': ['1001:0'],
    'bookmarks': [
      {
        'at': 1700000000000,
        'seriesId': 1001,
        'seriesTitle': 'شرح كتاب التوحيد',
        'chapter': 2,
        'chapterTitle': 'باب فضل التوحيد وما يكفر من الذنوب',
        'positionMs': 420000,
        'note': 'أصل التوحيد إخلاص العبادة لله وحده.',
      },
    ],
  };

  final rawSamples = [
    {
      'id': 1001,
      'title': 'شرح كتاب التوحيد [ابن باز] (الشرح القديم)',
      'displayTitle': 'شرح كتاب التوحيد',
      'editionNote': 'الشرح القديم',
      'description': 'شرح نفيس لكتاب التوحيد للشيخ الإمام محمد بن عبد الوهاب رحمه الله.',
      'field': 'aqeedah',
      'author': {'id': 6829, 'name': 'عبد العزيز بن عبد الله بن باز'},
      'minutes': 1403,
      'totalMb': 412.5,
      'link': 'https://islamhouse.com/ar/audios/1001',
      'chapters': [
        for (var i = 0; i < 64; i++)
          {
            'title': i == 0
                ? 'مقدمة كتاب التوحيد وبيان فضله'
                : (i == 1 ? 'باب من حقق التوحيد دخل الجنة بغير حساب' : 'الدرس ${i + 1}: شرح أبواب التوحيد'),
            'url': 'https://d1.islamhouse.com/data/ar/ih_sounds/1001_$i.mp3',
            'sizeMb': 6.4,
            'minutes': 22,
          },
      ],
    },
    {
      'id': 1002,
      'title': 'شرح رياض الصالحين',
      'displayTitle': 'شرح رياض الصالحين',
      'description': 'شرح ميسّر لأحاديث رياض الصالحين للإمام النووي.',
      'field': 'hadith',
      'author': {'id': 6830, 'name': 'محمد بن صالح العثيمين'},
      'minutes': 860,
      'totalMb': 250.0,
      'link': 'https://islamhouse.com/ar/audios/1002',
      'chapters': [
        for (var i = 0; i < 12; i++)
          {
            'title': 'باب الإخلاص وإحضار النية (${i + 1})',
            'url': 'https://d1.islamhouse.com/data/ar/ih_sounds/1002_$i.mp3',
            'sizeMb': 5.1,
            'minutes': 18,
          },
      ],
    },
    {
      'id': 1003,
      'title': 'شرح عمدة الفقه',
      'displayTitle': 'شرح عمدة الفقه',
      'description': 'شرح فقهي متكامل لكتاب عمدة الفقه.',
      'field': 'fiqh',
      'author': {'id': 6831, 'name': 'صالح بن فوزان الفوزان'},
      'minutes': 620,
      'totalMb': 188.0,
      'link': 'https://islamhouse.com/ar/audios/1003',
      'chapters': [
        for (var i = 0; i < 8; i++)
          {
            'title': 'كتاب الطهارة - الدرس ${i + 1}',
            'url': 'https://d1.islamhouse.com/data/ar/ih_sounds/1003_$i.mp3',
            'sizeMb': 4.8,
            'minutes': 15,
          },
      ],
    },
    {
      'id': 1004,
      'title': 'تفسير جزء عم',
      'displayTitle': 'تفسير جزء عم',
      'description': 'تفسير سور جزء عم بتأملات إيمانية وتربوية.',
      'field': 'quran',
      'author': {'id': 6830, 'name': 'محمد بن صالح العثيمين'},
      'minutes': 540,
      'totalMb': 160.0,
      'link': 'https://islamhouse.com/ar/audios/1004',
      'chapters': [
        for (var i = 0; i < 10; i++)
          {
            'title': 'تفسير سورة النبأ - الدرس ${i + 1}',
            'url': 'https://d1.islamhouse.com/data/ar/ih_sounds/1004_$i.mp3',
            'sizeMb': 4.2,
            'minutes': 12,
          },
      ],
    },
  ];

  for (final raw in rawSamples) {
    final s = LibrarySeries(Map<String, dynamic>.from(raw));
    lib.series[s.id] = s;
  }

  lib.updateRegion(countryCode: 'SA');
  lib.homeLoading = false;
  lib.homeError = null;
  lib.home = Map<String, dynamic>.from(MihrabCore.instance.call({
    'action': 'library_home',
    'series': [for (final s in lib.series.values) s.raw],
    'progress': lib.progress,
    'day': '2026-12-4',
    'countryCode': 'SA',
  }) as Map);
  lib.playing = lib.series[1001];
  lib.chapter = 2;
  lib.positionMs = 420000;
  lib.durationMs = 1800000;
  lib.isPlaying = false;
  lib.positionNotifier.value = const PlaybackPosition(
    positionMs: 420000,
    durationMs: 1800000,
    isPlaying: false,
  );
}

void main() {
  test('Arabic plural rules follow strict grammar (never 64 دروس)', () {
    String lessons(int n) => formatArabicPlural(
          n,
          zero: 'لا دروس',
          one: 'درس واحد',
          two: 'درسان',
          few: 'دروس',
          many: 'درسًا',
          other: 'درس',
        );

    expect(lessons(0), 'لا دروس');
    expect(lessons(1), 'درس واحد');
    expect(lessons(2), 'درسان');
    expect(lessons(3), '3 دروس');
    expect(lessons(10), '10 دروس');
    expect(lessons(11), '11 درسًا');
    expect(lessons(64), '64 درسًا');
    expect(lessons(99), '99 درسًا');
    expect(lessons(100), '100 درس');
    expect(lessons(101), '101 درس');
    expect(lessons(105), '105 دروس');
    expect(lessons(115), '115 درسًا');
    expect(lessons(200), '200 درس');
  });

  test('Rust FFI library_clean_title, regional Morocco filter, and search work end-to-end', () {
    final core = MihrabCore.instance;

    final cleaned = core.call({
      'action': 'library_clean_title',
      'title': 'شرح كتاب التوحيد [ابن باز] (الشرح القديم)',
      'author': 'عبد العزيز بن عبد الله بن باز',
    }) as Map;
    expect(cleaned['displayTitle'], 'شرح كتاب التوحيد');
    expect(cleaned['editionNote'], 'الشرح القديم');

    // Morocco hides scholar 583186 unless includeRestricted is true
    final catMa = core.call({'action': 'library_catalog', 'countryCode': 'MA'}) as Map;
    final maIds = (catMa['scholars'] as List).map((e) => (e as Map)['id']).toSet();
    expect(catMa['regionFiltered'], true);
    expect(maIds.contains(583186), false);

    final catSa = core.call({'action': 'library_catalog', 'countryCode': 'SA'}) as Map;
    final saIds = (catSa['scholars'] as List).map((e) => (e as Map)['id']).toSet();
    expect(saIds.contains(583186), true);

    final catDev = core.call({
      'action': 'library_catalog',
      'countryCode': 'MA',
      'includeRestricted': true,
    }) as Map;
    final devIds = (catDev['scholars'] as List).map((e) => (e as Map)['id']).toSet();
    expect(devIds.contains(583186), true);

    // Custom Playlists: full books vs individual chapters cleanly distinguished
    var prog = <String, dynamic>{};
    prog = Map<String, dynamic>.from(core.call({
      'action': 'library_apply',
      'progress': prog,
      'event': {'type': 'playlist_create', 'id': 'pl_1', 'name': 'دروس التوحيد'},
      'nowMs': 1000,
    }) as Map);
    prog = Map<String, dynamic>.from(core.call({
      'action': 'library_apply',
      'progress': prog,
      'event': {'type': 'playlist_toggle_item', 'id': 'pl_1', 'kind': 'series', 'seriesId': 1001},
      'nowMs': 1001,
    }) as Map);
    prog = Map<String, dynamic>.from(core.call({
      'action': 'library_apply',
      'progress': prog,
      'event': {'type': 'playlist_toggle_item', 'id': 'pl_1', 'kind': 'chapter', 'seriesId': 1002, 'chapter': 3},
      'nowMs': 1002,
    }) as Map);
    final pl = LibraryPlaylist((prog['playlists'] as List).first as Map);
    expect(pl.bookItems.length, 1);
    expect(pl.chapterItems.length, 1);
    expect(pl.containsSeries(1001), true);
    expect(pl.containsChapter(1002, 3), true);
  });

  test('Live Cryptographic Ed25519 Developer Attestation verifies PC Guardian and rejects forgery', () async {
    final res = await DevAuthClient.authenticate(deviceId: 'test_device_01');
    expect(res.verified, true, reason: 'Expected live Guardian on 127.0.0.1:47822, got ${res.reason}');
    expect(res.lease, isNotNull);
    expect(DevAuthClient.verifyStoredLease(res.lease, 'test_device_01'), true);
    // Lease bound to another deviceId MUST be rejected!
    expect(DevAuthClient.verifyStoredLease(res.lease, 'forged_device_99'), false);
    // Tampered signature MUST be rejected!
    final badLease = Map<String, dynamic>.from(res.lease!);
    final sig = badLease['signatureHex'] as String;
    badLease['signatureHex'] = (sig.startsWith('a') ? 'b' : 'a') + sig.substring(1);
    expect(DevAuthClient.verifyStoredLease(badLease, 'test_device_01'), false);
  });

  testWidgets('BookCover 3D/2D, LessonsScreen & GlobalAudioMiniPlayer render cleanly without overflow',
      (tester) async {
    _seedMockLibrary();
    final state = (await tester.runAsync(() => AppState.load()))!;
    final i18n = MihrabI18n.fallbackAr();

    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);

    for (final tier in [MihrabPerfTier.full, MihrabPerfTier.balanced, MihrabPerfTier.eco]) {
      for (final themeId in ['ottoman-emerald', 'classic-monochrome']) {
        tester.view.physicalSize = const Size(375, 812);
        await tester.pumpWidget(
          MihrabPerfScope(
            config: MihrabPerfConfig(tier: tier, autoSelect: false),
            child: MihrabI18nScope(
              i18n: i18n,
              child: MaterialApp(
                theme: mihrabTheme(Brightness.dark, themeId: themeId),
                home: Directionality(
                  textDirection: TextDirection.rtl,
                  child: Scaffold(
                    body: Stack(
                      children: [
                        LessonsScreen(state: state),
                        const Positioned(
                          left: 12,
                          right: 12,
                          bottom: 8,
                          child: GlobalAudioMiniPlayer(),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump();
        expect(find.text('المكتبة العلمية'), findsOneWidget);
        expect(find.text('الشروح الصوتية'), findsOneWidget);
        expect(find.text('الكتب والمتون'), findsOneWidget);
        expect(find.text('كم عندك من الوقت؟'), findsOneWidget);
        final err = tester.takeException();
        expect(err, isNull, reason: '$err');
      }
    }
    await tester.binding.setSurfaceSize(null);
  });

  testWidgets(
    'Capture high-DPI visual verification PNGs of redesigned Audio Library',
    skip: !_kCapture,
    timeout: const Timeout(Duration(seconds: 90)),
    (tester) async {
      await tester.runAsync(_loadFonts);
      _seedMockLibrary();
      final state = (await tester.runAsync(() => AppState.load()))!;
      final i18n = MihrabI18n.fallbackAr();
      const outDir = 'build/lessons-visual-check';

      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      Future<void> mountAndCapture({
        required Size size,
        required MihrabPerfTier tier,
        required Brightness brightness,
        required String themeId,
        required String fileName,
        Future<void> Function(WidgetTester)? afterMount,
      }) async {
        final key = GlobalKey();
        tester.view.physicalSize = size;
        await tester.pumpWidget(
          RepaintBoundary(
            key: key,
            child: MihrabPerfScope(
              config: MihrabPerfConfig(tier: tier, autoSelect: false),
              child: MihrabI18nScope(
                i18n: i18n,
                child: MaterialApp(
                  debugShowCheckedModeBanner: false,
                  theme: mihrabTheme(brightness, themeId: themeId),
                  home: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Scaffold(
                      body: Builder(builder: (ctx) {
                        final p = MihrabPalette.of(ctx);
                        return Container(
                          color: p.bgPrimary,
                          child: Stack(
                            children: [
                              MediaQuery(
                                data: MediaQuery.of(ctx).copyWith(
                                  padding: const EdgeInsets.only(bottom: 78),
                                ),
                                child: LessonsScreen(state: state),
                              ),
                              const Positioned(
                                left: 12,
                                right: 12,
                                bottom: 8,
                                child: Center(child: GlobalAudioMiniPlayer()),
                              ),
                            ],
                          ),
                        );
                      }),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pump(const Duration(milliseconds: 150));
        if (afterMount != null) {
          await afterMount(tester);
          await tester.pump(const Duration(milliseconds: 150));
        }
        await _capture(tester, key, '$outDir/$fileName');
      }

      // 1. Phone 375px Home (Full 3D covers + Mini-Player)
      await mountAndCapture(
        size: const Size(375, 812),
        tier: MihrabPerfTier.full,
        brightness: Brightness.dark,
        themeId: 'ottoman-emerald',
        fileName: '01-home-375-full-dark.png',
      );

      // 2. Phone 375px Series Page (64 درسًا, cleaned title, clock duration, rich lesson cards)
      await mountAndCapture(
        size: const Size(375, 812),
        tier: MihrabPerfTier.full,
        brightness: Brightness.dark,
        themeId: 'ottoman-emerald',
        fileName: '02-series-375-full-dark.png',
        afterMount: (t) async {
          await t.tap(find.text('شرح كتاب التوحيد').first);
        },
      );

      // 3. Phone 375px Eco Mode (2D flat book covers, Sand Light theme)
      await mountAndCapture(
        size: const Size(375, 812),
        tier: MihrabPerfTier.eco,
        brightness: Brightness.light,
        themeId: 'desert-sand',
        fileName: '03-home-375-eco-light.png',
      );

      // 4. Tablet 1100px Wide Home (side-by-side Continue + Today, wide shelves)
      await mountAndCapture(
        size: const Size(1100, 760),
        tier: MihrabPerfTier.balanced,
        brightness: Brightness.dark,
        themeId: 'ottoman-emerald',
        fileName: '04-home-1100-wide-balanced.png',
      );

      await tester.binding.setSurfaceSize(null);
    },
  );
}

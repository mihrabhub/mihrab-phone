// Mihrab native — Flutter UI on the shared Rust core (mihrab-core).
// Supports all 7 authentic Mihrab themes (6 modern + classic monochrome, Dark & Light),
// exact per-theme SVG patterns, 3 performance tiers (Eco/Balanced/Full), 7 languages (RTL/LTR),
// floating Language/About/Qibla dialogs, sticky Settings Save Bar with dirty-draft status,
// uniform internal back hooks for PopScope, and responsive Desktop/Mobile layouts.
import 'dart:async';
import 'package:flutter/services.dart';
import 'core/home_widgets.dart';
import 'screens/release_105.dart';
import 'screens/adhkar_flow.dart' show TasbihPage;
import 'zakat/zakat_screen.dart' show openZakatCalculator;
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/hijri_sync.dart';
import 'i18n.dart';
import 'lessons/audio_player_widgets.dart';
import 'lessons/library_service.dart';
import 'perf/device_perf_service.dart';
import 'perf/perf_overlay.dart';
import 'perf/performance_mode.dart';
import 'screens/adhkar_screen.dart';
import 'screens/hadith_card.dart';
import 'screens/lessons_screen.dart';
import 'screens/prayer_screen.dart';
import 'screens/notifications_panel.dart';
import 'screens/settings_screen.dart';
import 'screens/wird_screen.dart';
import 'screens/wird_onboarding.dart';
import 'theme.dart';
import 'widgets/about_qibla_dialogs.dart';
import 'core/diag_log.dart';
import 'core/net_guard.dart';
import 'widgets/language_dialog.dart';
import 'widgets/mihrab_chrome.dart';
import 'widgets/mihrab_icons.dart';

Future<void> main() async {
  PerfStats.instance; // start the clock before the engine is up
  WidgetsFlutterBinding.ensureInitialized();
  DiagLog.instance.captureErrors();
  PerfStats.instance.start();
  final state = await AppState.load();
  final initialLang = state.config['interfaceLanguage'] as String? ?? deviceInterfaceLanguage();
  final i18n = await MihrabI18n.load(initialLang);
  runApp(MihrabNativeApp(state: state, initialI18n: i18n));
}

class MihrabNativeApp extends StatefulWidget {
  const MihrabNativeApp({
    super.key,
    required this.state,
    this.initialI18n,
    this.initialTab = 0,
    this.initialPerfTier,
    this.fixedClock,
  });

  final AppState state;
  final MihrabI18n? initialI18n;
  final int initialTab;
  final MihrabPerfTier? initialPerfTier;
  final String? fixedClock;

  @override
  State<MihrabNativeApp> createState() => _MihrabNativeAppState();
}

class _MihrabNativeAppState extends State<MihrabNativeApp> with WidgetsBindingObserver {
  final GlobalKey<NavigatorState> _navigatorKey = GlobalKey<NavigatorState>();
  final GlobalKey<AdhkarScreenState> _adhkarKey = GlobalKey<AdhkarScreenState>();
  final GlobalKey<LessonsScreenState> _lessonsKey = GlobalKey<LessonsScreenState>();
  final GlobalKey<SettingsScreenState> _settingsKey = GlobalKey<SettingsScreenState>();

  late String _themeId;
  late ThemeMode _mode;
  late MihrabI18n _i18n;
  late MihrabPerfConfig _perf;


  late int _tab;
  bool _showPerf = false;
  SettingsSubPage? _settingsSubPage;
  List<dynamic>? _loadedCities;
  String? _loadedCitiesCode;

  // Wide layout: round buttons (38 px) 5 px from the edges, plus a little air before the page; the floating
  // dock (about 74 px tall) 12 px above the bottom, with the page ending 8 px above it.
  static const _edgeInset = 5.0;
  static const _edgeButtonsRoom = _edgeInset + 38 + 7;
  static const _dockGap = 12.0;
  static const _dockRoom = _dockGap + 74 + 8;
  static const _miniPlayerRoom = 78.0;
  // Sidebar ↔ dock switch: one long, decelerating curve for every moving part (smoother than desktop's).
  static const _switchTime = Duration(milliseconds: 460);
  static const _switchCurve = Curves.easeInOutCubicEmphasized;

  /// Runs [go] once the notifications page's unsaved changes are saved or discarded.
  Future<void> _guardLeave(VoidCallback go) async {
    final ctx = _settingsKey.currentContext;
    if (ctx == null || await confirmLeaveNotifications(ctx)) go();
  }

  /// Uniform internal-back dispatcher for Android/phone PopScope.
  /// Returns `true` when an inner sub-page or Adhkar level consumed the back event.
  bool handleInternalBack() {
    if (_tab == 5 && (_settingsKey.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_tab == 3 && (_adhkarKey.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_tab == 4 && (_lessonsKey.currentState?.handleBack() ?? false)) {
      return true;
    }
    if (_tab != 0) {
      _guardLeave(() => _goToTab(0));
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _themeId = (widget.state.config['themeId'] as String?) ?? defaultMihrabThemeId;
    _mode = _parseThemeMode(widget.state.config['themeMode'] as String?);
    // What is shown is the same on every device; the hardware only steers background resources (caches).
    _perf = MihrabPerfConfig(tier: widget.initialPerfTier ?? MihrabPerfTier.full, autoSelect: false);
    DevicePerfService.instance.applyBudgets();
    NetGuard.instance.attach(
      navigator: _navigatorKey,
      state: widget.state,
      openNetworkSettings: () {
        _goToTab(5);
        setState(() => _settingsSubPage = SettingsSubPage.storage);
      },
    );

    _i18n = widget.initialI18n ?? MihrabI18n.fallbackAr();
    if (widget.initialI18n == null) {
      _setLanguage((widget.state.config['interfaceLanguage'] as String?) ?? deviceInterfaceLanguage(), persist: false);
    }
    _ensureCitiesLoaded();
    widget.state.addListener(_ensureCitiesLoaded);
    WidgetsBinding.instance.addObserver(this);
    if (widget.initialPerfTier == null) {
      _refreshHardwarePerf();
    }
    _scheduleBackgroundPrewarm();
    _askFirstRunPermissions();
    LibraryService.onOpenTab = _openFromNotification;
    if (widget.initialPerfTier == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        try {
          final tab = await const MethodChannel('mihrab/platform').invokeMethod<String>('launchTab');
          if (tab != null && tab.isNotEmpty) _openFromNotification(tab);
        } catch (_) {}
      });
    }
    if (widget.initialPerfTier == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _clearTabNotifications(_tab));
    }
  }

  /// First launch only: location, then notifications, one after the other. `locationPermissionAsked` is saved by
  /// the location request whatever the answer, so this never repeats; a refusal falls back to the in-place buttons.
  /// Then, once per release, the 1.0.5 "Mihrab, renewed" page (after the permission questions, never over them).
  void _askFirstRunPermissions() {
    if (widget.initialPerfTier != null) return;
    final ask = widget.state.config['locationPermissionAsked'] != true;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      if (!mounted) return;
      if (ask) {
        await widget.state.syncPreciseLocation();
        if (!mounted) return;
        if (await widget.state.ensureNotificationPermission()) {
          await widget.state.syncNotificationPermissionState();
          await widget.state.scheduleNotifications();
        }
        if (!mounted) return;
      }
      await maybeShowRelease105(context, widget.state);
    });
  }

  /// Quietly pre-warms Hadith, Wird, and Adhkar datasets in background isolates after Frame 1
  /// so first tap on any tab opens instantaneously with zero loading screen.
  void _scheduleBackgroundPrewarm() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      Future<void>.delayed(const Duration(milliseconds: 120), () {
        if (!mounted) return;
        widget.state.prewarmTabsData();
      });
    });
  }

  /// Re-reads the hardware (RAM, heat, battery saver…) and resizes the background caches to match.
  Future<void> _refreshHardwarePerf() async {
    await DevicePerfService.instance.refresh();
    DevicePerfService.instance.applyBudgets();
  }


  /// The system is short of memory: drop decoded images that are not on screen.
  @override
  void didHaveMemoryPressure() {
    PaintingBinding.instance.imageCache.clear();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && widget.initialPerfTier == null) {
      _refreshHardwarePerf();
      _clearTabNotifications(_tab);
      unawaited(syncHijriMonths(widget.state));
    }
    // Leaving the app: the widgets take what changed meanwhile (zakat day, Hijri correction).
    if (state == AppLifecycleState.paused) unawaited(widget.state.updateWidget());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.state.removeListener(_ensureCitiesLoaded);
    super.dispose();
  }

  void _ensureCitiesLoaded() {
    final code = '${widget.state.location['countryCode'] ?? ''}'.trim().toUpperCase();
    if (code.isEmpty || code == _loadedCitiesCode) return;
    _loadedCitiesCode = code;
    widget.state.cities(code).then((list) {
      if (mounted && _loadedCitiesCode == code) {
        setState(() => _loadedCities = list);
      }
    });
  }

  static ThemeMode _parseThemeMode(String? raw) => switch (raw) {
        'light' => ThemeMode.light,
        'system' => ThemeMode.system,
        _ => ThemeMode.dark,
      };

  static String _serializeThemeMode(ThemeMode mode) => switch (mode) {
        ThemeMode.light => 'light',
        ThemeMode.dark => 'dark',
        ThemeMode.system => 'system',
      };

  void _setThemeId(String id) {
    setState(() {
      _themeId = id;
    });
    widget.state.save({'themeId': id});
  }

  /// Full-screen 3D Glass Qibla Compass strictly gated on precise device GPS.
  Future<void> _openQibla(BuildContext context) async {
    final loc = widget.state.location;
    final place = _i18n.formatPlace(loc, widget.state.countries, loadedCities: _loadedCities);
    final (heading, accuracy, stop) = widget.state.startCompass();
    await showQiblaDialog(
      context,
      placeLabel: place,
      // The compass never uses the saved/manual location: it takes its own fresh GPS fix on every open.
      liveHeading: heading,
      liveAccuracy: accuracy,
      isPreciseLocation: false,
      acquireFix: widget.state.qiblaFix,
      onOpenSettings: widget.state.openSettings,
    );
    stop();
  }

  /// Wide layout (tablet sideways, desktop): the side panel instead of the floating dock, as on desktop.
  bool _sidebar = false;

  /// A tapped notification: its tab, and for adhkar the section (`tab-adhkar:morning`).
  void _openFromNotification(String tabId) {
    if (!mounted) return;
    final parts = tabId.split(':');
    // A home-screen widget's own page.
    if (parts.first == 'tool-tasbih' || parts.first == 'tool-zakat') {
      _goToTab(0);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _navigatorKey.currentContext;
        if (ctx == null || !mounted) return;
        Navigator.of(ctx).popUntil((r) => r.isFirst);
        if (parts.first == 'tool-tasbih') {
          TasbihPage.open(ctx, widget.state);
        } else {
          openZakatCalculator(ctx, widget.state);
        }
      });
      return;
    }
    final index = switch (parts.first) {
      'tab-prayers' => 0,
      'tab-hadith' => 1,
      'tab-quran' => 2,
      'tab-adhkar' => 3,
      'tab-lessons' => 4,
      _ => -1,
    };
    if (index < 0) return;
    _goToTab(index);
    if (index == 3 && parts.length > 1) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _adhkarKey.currentState?.openSectionById(parts[1]));
    }
  }

  /// The notifications a page answers: opening it clears them from the shade.
  void _clearTabNotifications(int tab) {
    final slots = switch (tab) {
      0 => ['prayer', 'pre'],
      2 => ['wird'],
      3 => ['adhkar'],
      4 => ['lesson'],
      _ => const <String>[],
    };
    widget.state.clearNotifications(slots);
  }

  void _goToTab(int i) {
    if (i == _tab) return;
    // First visit to the Quran page: the wird questions open over it.
    if (i == 2 && wirdOnboardingDue(widget.state)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final ctx = _navigatorKey.currentContext;
        if (ctx != null && mounted && wirdOnboardingDue(widget.state)) showWirdOnboarding(ctx, widget.state);
      });
    }
    _clearTabNotifications(i);
    setState(() {
      _tab = i;
      if (i != 5) _settingsSubPage = null;
      PerfStats.instance.reset();
    });
    // Developer measurement: with the performance bar on, log this page's frames and memory after 7 s.
    if (_showPerf) {
      Future<void>.delayed(const Duration(seconds: 7), () {
        if (!mounted || _tab != i) return;
        final st = PerfStats.instance;
        debugPrint('[mihrab-perf] tab=$i frames=${st.frames} jank=${st.jank} worst=${st.worstMs.toStringAsFixed(1)}ms '
            'build=${st.avgBuildMs.toStringAsFixed(2)}ms raster=${st.avgRasterMs.toStringAsFixed(2)}ms rss=${st.rssMb.toStringAsFixed(0)}MB');
      });
    }
  }

  void _selectTab(int i) => _guardLeave(() => _goToTab(i));

  void _setThemeMode(ThemeMode mode) {
    setState(() {
      _mode = mode;
    });
    widget.state.save({'themeMode': _serializeThemeMode(mode)});
  }



  Future<void> _setLanguage(String code, {bool persist = true}) async {
    final loaded = await MihrabI18n.load(code);
    if (!mounted) return;
    setState(() => _i18n = loaded);
    if (persist) {
      await widget.state.save({'interfaceLanguage': loaded.language.code});
    }
  }

  void _openLanguageDialog(BuildContext context) {
    showMihrabLanguageDialog(
      context,
      currentCode: _i18n.language.code,
      onSelected: (code) => _setLanguage(code),
    );
  }

  @override
  Widget build(BuildContext context) {
    return MihrabPerfScope(
      config: _perf,
      child: MihrabI18nScope(
        i18n: _i18n,
        child: MaterialApp(
          navigatorKey: _navigatorKey,
          title: _i18n.t('app.name', 'محراب'),
          debugShowCheckedModeBanner: false,
          scrollBehavior: const _MihrabScrollBehavior(),
          theme: mihrabTheme(Brightness.light, themeId: _themeId),
          darkTheme: mihrabTheme(Brightness.dark, themeId: _themeId),
          themeMode: _mode,
          locale: Locale(_i18n.language.code),
          builder: (context, child) => MihrabTabletScale(
            child: Directionality(
              textDirection: _i18n.textDirection,
              child: child!,
            ),
          ),
          home: Builder(
            builder: (context) {
              final p = MihrabPalette.of(context);
              // The home-screen widgets follow the app's language and colors.
              widget.state.setWidgetLook(homeWidgetLook(_i18n, p));
              final wide = MediaQuery.sizeOf(context).width >= 820;
              final inSettingsSubPage = _tab == 5 && _settingsSubPage != null;
              final sidebarOpen = wide && _sidebar && !inSettingsSubPage;

              final pages = _SoftTabFade(
                index: _tab,
                child: IndexedStack(
                  index: _tab,
                  children: [
                    RepaintBoundary(
                      child: PrayerScreen(
                        state: widget.state,
                        onQiblaTap: () => _openQibla(context),
                        onOpenTab: _selectTab,
                        onOpenAdhkar: (id) {
                          _selectTab(3);
                          WidgetsBinding.instance.addPostFrameCallback((_) => _adhkarKey.currentState?.openSectionById(id));
                        },
                      ),
                    ),
                    RepaintBoundary(child: HadithCard(state: widget.state)),
                    RepaintBoundary(child: WirdScreen(state: widget.state)),
                    RepaintBoundary(child: AdhkarScreen(key: _adhkarKey, state: widget.state)),
                    RepaintBoundary(child: LessonsScreen(key: _lessonsKey, state: widget.state)),
                    RepaintBoundary(
                      child: SettingsScreen(
                        key: _settingsKey,
                        state: widget.state,
                        themeId: _themeId,
                        themeMode: _mode,
                        languageCode: _i18n.language.code,
                        perfConfig: _perf,
                        showPerfOverlay: _showPerf,
                        activeSubPage: _settingsSubPage,
                        onThemeIdChanged: _setThemeId,
                        onThemeModeChanged: _setThemeMode,
                        onLanguageChanged: (code) => _setLanguage(code),
                        onPerfOverlayChanged: (v) => setState(() {
                          _showPerf = v;
                          PerfStats.instance.reset();
                        }),
                        onSubPageChanged: (sub) => setState(() {
                          _settingsSubPage = sub;
                        }),
                      ),
                    ),
                  ],
                ),
              );

              return PopScope(
                canPop: _tab == 0 && _settingsSubPage == null,
                onPopInvokedWithResult: (didPop, _) {
                  if (didPop) return;
                  handleInternalBack();
                },
                child: Scaffold(
                  backgroundColor: p.bgPrimary,
                  body: MihrabShellBackground(
                    child: Stack(children: [
                    SafeArea(
                      bottom: false,
                      child: Row(
                        children: [
                          // Sidebar ↔ dock: the sidebar slides its width open/closed (clipped, fading), while the
                          // page's start padding and the dock/toggle button animate on the same curve and time.
                          if (wide && !inSettingsSubPage)
                            ClipRect(
                              child: AnimatedAlign(
                                alignment: AlignmentDirectional.centerEnd,
                                widthFactor: sidebarOpen ? 1 : 0,
                                duration: _switchTime,
                                curve: _switchCurve,
                                child: AnimatedOpacity(
                                  opacity: sidebarOpen ? 1 : 0,
                                  duration: _switchTime,
                                  curve: _switchCurve,
                                  child: MihrabSidebar(
                                    selectedIndex: _tab,
                                    onSelected: _selectTab,
                                    onCollapse: () => setState(() => _sidebar = false),
                                  ),
                                ),
                              ),
                            ),
                          Expanded(
                            child: AnimatedPadding(
                              duration: _switchTime,
                              curve: _switchCurve,
                              // The round buttons sit 5 px from the screen edges; the whole page (header and
                              // content) keeps clear of them, and of the floating dock at the bottom.
                              padding: EdgeInsetsDirectional.only(
                                start: wide && !inSettingsSubPage && !_sidebar ? _edgeButtonsRoom : 0,
                                end: wide && !inSettingsSubPage ? _edgeButtonsRoom : 0,
                              ),
                              child: Builder(
                                builder: (context) {
                                  // The old place-and-clock bar is gone; other pages keep clear of the status bar only.
                                  final topHeader = (!inSettingsSubPage && _tab != 4 && _tab != 0 && false)
                                      ? ListenableBuilder(
                                          listenable: widget.state,
                                          builder: (context, _) {
                                            final loc = widget.state.location;
                                            final place = _i18n.formatPlace(
                                              loc,
                                              widget.state.countries,
                                              loadedCities: _loadedCities,
                                            );
                                            return MihrabTopHeader(
                                              place: place,
                                              showUtilityRow: false,
                                              fixedClock: widget.fixedClock,
                                              onLocationTap: () =>
                                                  showRegionSettingsDialog(context, widget.state),
                                              onLanguageTap: () => _openLanguageDialog(context),
                                              onInfoTap: () => showAboutMihrabDialog(
                                                context,
                                                onOpenExternalUrl: (url) => widget.state.openExternalUrl(url),
                                              ),
                                              // Qibla is integrated directly into the Prayer screen on phones
                                              onQiblaTap: null,
                                            );
                                          },
                                        )
                                      : null;

                                  final contentBody = ValueListenableBuilder<bool>(
                                    valueListenable: LibraryService.instance.hasPlayingNotifier,
                                    child: pages,
                                    builder: (context, hasAudio, cachedPages) {
                                      final dockOffset = wide && !inSettingsSubPage && !_sidebar
                                          ? _dockRoom + MediaQuery.paddingOf(context).bottom
                                          : 0.0;
                                      final contentBottomPad = dockOffset + (hasAudio ? _miniPlayerRoom : 0.0);

                                      return Stack(
                                        children: [
                                          MediaQuery(
                                            data: MediaQuery.of(context).copyWith(
                                              padding: MediaQuery.paddingOf(context).copyWith(
                                                bottom: contentBottomPad,
                                              ),
                                            ),
                                            child: cachedPages!,
                                          ),
                                          if (hasAudio && !inSettingsSubPage)
                                            Positioned(
                                              left: 12,
                                              right: 12,
                                              bottom: dockOffset + 8,
                                              child: Center(
                                                child: GlobalAudioMiniPlayer(
                                                  onNavigateToSeries: (id) {
                                                    _selectTab(4);
                                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                                      _lessonsKey.currentState?.openSeriesById(id);
                                                    });
                                                  },
                                                  onNavigateToScholar: (id) {
                                                    _selectTab(4);
                                                    WidgetsBinding.instance.addPostFrameCallback((_) {
                                                      _lessonsKey.currentState?.openScholarById(id);
                                                    });
                                                  },
                                                ),
                                              ),
                                            ),
                                          if (_showPerf)
                                            const Positioned(
                                              left: 0,
                                              right: 0,
                                              bottom: 0,
                                              child: PerfOverlay(),
                                            ),
                                        ],
                                      );
                                    },
                                  );

                                  // Always keep NestedScrollView as the single consistent ancestor (avoids GlobalKey
                                  // reparenting crashes across tabs), locking its scroll physics on full-fit tabs.
                                  final lockScrollHeader = _tab == 0 || _tab == 2;
                                  return NestedScrollView(
                                    physics: lockScrollHeader
                                        ? const NeverScrollableScrollPhysics()
                                        : const ClampingScrollPhysics(),
                                    headerSliverBuilder: (context, _) => [
                                      if (topHeader != null) SliverToBoxAdapter(child: topHeader),
                                      if (!inSettingsSubPage && _tab != 0 && _tab != 4)
                                        SliverToBoxAdapter(child: SizedBox(height: MediaQuery.paddingOf(context).top + 8)),
                                    ],
                                    body: contentBody,
                                  );
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (wide && !inSettingsSubPage)
                      Positioned(
                        left: 0,
                        right: 0,
                        bottom: _dockGap + MediaQuery.paddingOf(context).bottom,
                        child: _SwitchIn(
                          shown: !_sidebar,
                          offset: const Offset(0, .6),
                          child: Center(
                          child: MihrabFloatingDock(
                            selectedIndex: _tab,
                            onSelected: _selectTab,
                            dark: Theme.of(context).brightness == Brightness.dark,
                            onDark: (d) => _setThemeMode(d ? ThemeMode.dark : ThemeMode.light),
                          ),
                          ),
                        ),
                      ),
                    if (wide && !inSettingsSubPage)
                      PositionedDirectional(
                        top: _edgeInset + MediaQuery.paddingOf(context).top,
                        start: _edgeInset,
                        child: _SwitchIn(
                          shown: !_sidebar,
                          offset: Offset(Directionality.of(context) == TextDirection.rtl ? .5 : -.5, 0),
                          child: MihrabCircleButton(
                            svg: MihrabIcons.sidebarLayout,
                            tip: _i18n.t('nav.sidebar', 'القائمة الجانبية'),
                            onTap: () => setState(() => _sidebar = true),
                          ),
                        ),
                      ),
                    if (wide && !inSettingsSubPage)
                      PositionedDirectional(
                        top: _edgeInset + MediaQuery.paddingOf(context).top,
                        end: _edgeInset,
                        child: MihrabUtilityColumn(buttons: [
                          (MihrabIcons.navSettings, _i18n.t('nav.settings', 'الإعدادات'), () => _selectTab(5)),
                          (MihrabIcons.globe, _i18n.t('settings.language', 'اللغة'), () => _openLanguageDialog(context)),
                          (
                            MihrabIcons.info,
                            _i18n.t('about.title', 'عن محراب'),
                            () => showAboutMihrabDialog(
                                  context,
                                  onOpenExternalUrl: (url) => widget.state.openExternalUrl(url),
                                ),
                          ),
                          (MihrabIcons.qibla, _i18n.t('qibla.title', 'القبلة'), () => _openQibla(context)),
                        ]),
                      ),
                    ]),
                  ),
                  bottomNavigationBar: wide && !inSettingsSubPage
                      ? null
                      : inSettingsSubPage
                              ? null
                              : MihrabBottomNav(
                                  selectedIndex: _tab,
                                  onSelected: _selectTab,
                                ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}


/// Fades and slides a wide-layout control in or out with the sidebar ↔ dock switch; hidden ones take no taps.
class _SwitchIn extends StatelessWidget {
  const _SwitchIn({required this.shown, required this.offset, required this.child});
  final bool shown;
  final Offset offset;
  final Widget child;

  @override
  Widget build(BuildContext context) => IgnorePointer(
        ignoring: !shown,
        child: AnimatedSlide(
          offset: shown ? Offset.zero : offset,
          duration: _MihrabNativeAppState._switchTime,
          curve: _MihrabNativeAppState._switchCurve,
          child: AnimatedOpacity(
            opacity: shown ? 1 : 0,
            duration: _MihrabNativeAppState._switchTime,
            curve: _MihrabNativeAppState._switchCurve,
            child: child,
          ),
        ),
      );
}

/// Prevents rubber-band/overscroll movement on pages whose content already fits the viewport.
class _MihrabScrollBehavior extends MaterialScrollBehavior {
  const _MihrabScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) => const ClampingScrollPhysics();

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) =>
      child;
}

/// Ultra-lightweight 110ms soft fade on tab switch (instant response even on rapid tapping).
class _SoftTabFade extends StatefulWidget {
  const _SoftTabFade({required this.index, required this.child});
  final int index;
  final Widget child;

  @override
  State<_SoftTabFade> createState() => _SoftTabFadeState();
}

class _SoftTabFadeState extends State<_SoftTabFade> with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 110),
    value: 1.0,
  );
  late final Animation<double> _opacity =
      Tween<double>(begin: 0.88, end: 1.0).animate(CurvedAnimation(parent: _ctrl, curve: Curves.easeOut));

  @override
  void didUpdateWidget(covariant _SoftTabFade oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.index != widget.index) {
      if (MihrabPerfConfig.of(context).isEco) {
        _ctrl.value = 1.0;
      } else {
        _ctrl.forward(from: 0.0);
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(opacity: _opacity, child: widget.child);
}

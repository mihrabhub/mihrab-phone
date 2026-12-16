// Prayer Times screen matching Capacitor mihrab-phone (dark & light, all 7 themes, 7 languages, 3 perf tiers).
// Zero prayer math in UI: reads day, prayers, nextPrayer, location strictly from AppState.
import '../core/app_clock.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hijri_sync.dart';
import '../i18n.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/svg_canvas.dart';
import 'hijri_settings.dart';
import 'settings_screen.dart';
import '../zakat/zakat_screen.dart';
import '../lessons/library_service.dart';
import 'adhkar_flow.dart' show TasbihPage;
import 'hijri_calendar_page.dart';
import 'mushaf_screen.dart';
import '../core/hijri.dart';

// Line icons per prayer: the sun's path through the day, then the night.
String prayerIconSvg(String prayerId) => switch (prayerId) {
      // Dawn: light over the horizon, rising.
      'fajr' => '<path d="M3 19h18M7 22h10"/><path d="M8 19a4 4 0 0 1 8 0"/><path d="M12 4v6M9.5 6.5 12 4l2.5 2.5"/>',
      // Sunrise: half sun on the horizon with rays.
      'sunrise' => '<path d="M2 19h20M6 22h12"/><path d="M7 19a5 5 0 0 1 10 0"/>'
          '<path d="M12 8.5v2M5.2 12.2l1.4 1.4M18.8 12.2l-1.4 1.4M3 16.5h1.5M19.5 16.5H21"/>',
      // Noon: the full sun high.
      'dhuhr' => '<circle cx="12" cy="12" r="4"/><path d="M12 2.5v2M12 19.5v2M2.5 12h2M19.5 12h2'
          'M5.3 5.3l1.4 1.4M17.3 17.3l1.4 1.4M5.3 18.7l1.4-1.4M17.3 6.7l1.4-1.4"/>',
      // Afternoon: the sun halfway down toward the horizon.
      'asr' => '<circle cx="12" cy="11" r="3.6"/><path d="M12 4v1.6M6.3 6.3l1.1 1.1M17.7 6.3l-1.1 1.1M4.5 11h1.6M17.9 11h1.6"/>'
          '<path d="M3 19h18M7 22h10"/>',
      // Sunset: half sun going down.
      'maghrib' => '<path d="M3 19h18M7 22h10"/><path d="M8 19a4 4 0 0 1 8 0"/><path d="M12 4v6M9.5 7.5 12 10l2.5-2.5"/>',
      // Night: a crescent.
      'isha' => '<path d="M19 14.5A7.5 7.5 0 1 1 9.5 5a6 6 0 0 0 9.5 9.5Z"/>',
      _ => '<circle cx="12" cy="12" r="9"/><path d="M12 7v5l3 2"/>',
    };

class PrayerScreen extends StatefulWidget {
  const PrayerScreen({super.key, required this.state, this.onQiblaTap, this.onOpenTab, this.onOpenAdhkar});
  final AppState state;
  final VoidCallback? onQiblaTap;
  final ValueChanged<int>? onOpenTab;

  /// Opens an adhkar section (`morning`, `evening`).
  final ValueChanged<String>? onOpenAdhkar;

  @override
  State<PrayerScreen> createState() => _PrayerScreenState();
}

class _PrayerScreenState extends State<PrayerScreen> with WidgetsBindingObserver {
  bool _locating = false;
  bool? _locAllowed;
  late bool _listOpen = widget.state.uiPrefs['prayerListOpen'] == true;
  // For 25 minutes after a prayer's adhan the card stays on it and counts the time since,
  // then moves on to the next prayer.
  static const _afterAdhan = Duration(minutes: 25);
  Timer? _afterAdhanEnd;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _checkLocation();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _afterAdhanEnd?.cancel();
    super.dispose();
  }

  // Back from the phone's settings: the permission may have changed there.
  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) _checkLocation();
  }

  Future<void> _checkLocation() async {
    final ok = await widget.state.locationAllowed();
    if (mounted && ok != _locAllowed) setState(() => _locAllowed = ok);
  }

  /// Which adhkar fit now: morning from dawn until asr, evening until isha, sleep after (and before dawn).
  String _adhkarNow(List<Map> prayers) {
    DateTime? at(String id) => _at(prayers.where((x) => x['id'] == id).firstOrNull);
    final now = appNow(), fajr = at('fajr'), asr = at('asr'), isha = at('isha');
    if (fajr == null || asr == null || isha == null) {
      return now.hour >= 4 && now.hour < 15 ? 'morning' : (now.hour >= 15 && now.hour < 20 ? 'evening' : 'sleep');
    }
    if (!now.isBefore(fajr) && now.isBefore(asr)) return 'morning';
    if (!now.isBefore(asr) && now.isBefore(isha)) return 'evening';
    return 'sleep';
  }

  Future<void> _toggleAdhan(bool on) async {
    final i18n = MihrabI18n.of(context);
    // The adhan's sound only: the prayer notifications stay as they are.
    await widget.state.save({'notifications': {'playAdhanAudio': !on}});
    if (!mounted) return;
    showMihrabFeedback(
      context,
      on
          ? i18n.tr('أُوقف صوت الأذان، وتبقى إشعارات الصلاة تصلك بلا صوت أذان.', 'The adhan sound is off; prayer notifications still arrive, without the adhan.')
          : i18n.tr('فُعّل صوت الأذان مع إشعارات الصلاة.', 'The adhan sound is on with the prayer notifications.'),
    );
  }

  /// Days away from today shown in the times panel (the hero always stays on today).
  int _dayOffset = 0;

  // The precise-location chip (settings-ui.js runPreciseLocationSync).
  Future<void> _syncLocation() async {
    final i18n = MihrabI18n.of(context);
    final pendingSettings = widget.state.locationSettingsKind;
    if (pendingSettings != null) {
      widget.state.locationSettingsKind = null;
      await widget.state.openSettings(pendingSettings);
      return;
    }
    setState(() => _locating = true);
    final error = await widget.state.syncPreciseLocation();
    if (!mounted) return;
    setState(() => _locating = false);
    _checkLocation();
    showMihrabFeedback(
      context,
      error == null
          ? i18n.tr('تم تحديث موقعك الدقيق ومواقيت الصلاة.', 'Your precise location and prayer times were updated.')
          : i18n.tr(error, 'Could not update the location.'),
    );
  }

  DateTime? _at(dynamic prayer) {
    final iso = prayer is Map ? prayer['time'] : null;
    return iso is String ? DateTime.tryParse(iso)?.toLocal() : null;
  }

  static String _skyAsset(String prayerId) => switch (prayerId) {
        'fajr' || 'sunrise' => 'assets/sun/fajr.webp',
        'dhuhr' => 'assets/sun/dhuhr.webp',
        'asr' => 'assets/sun/asr.webp',
        'maghrib' => 'assets/sun/maghrib.webp',
        'isha' => 'assets/sun/isha.webp',
        _ => 'assets/sun/dhuhr.webp',
      };

  static String _to12Hour(String time24, bool isRtl) {
    final parts = time24.split(':');
    if (parts.length < 2) return time24;
    final h = int.tryParse(parts[0]) ?? 0;
    final m = parts[1];
    final isPm = h >= 12;
    final h12 = h % 12 == 0 ? 12 : h % 12;
    final suffix = isRtl ? (isPm ? 'م' : 'ص') : (isPm ? 'PM' : 'AM');
    return '$h12:$m $suffix';
  }

  Future<void> _openRegionModal() async {
    await showRegionSettingsDialog(context, widget.state);
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final perf = MihrabPerfConfig.of(context);
    final i18n = MihrabI18n.of(context);

    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final day = widget.state.day;
        if (day == null) {
          return Center(
            child: Text(
              widget.state.error ?? i18n.t('prayer.calculating', 'جارٍ الحساب…'),
              style: TextStyle(color: p.textPrimary),
            ),
          );
        }
        final prayers = (day['prayers'] as List).cast<Map>();
        final next = day['nextPrayer'] as Map?;
        final prev = day['previousPrayer'] as Map?;
        final nextAt = _at(next);
        final prevAt = _at(prev);
        final nextId = '${next?['id'] ?? 'dhuhr'}';
        final nextTime24 = '${next?['time24'] ?? ''}';
        final nextTime12 = nextTime24.isNotEmpty ? _to12Hour(nextTime24, i18n.isRtl) : '';
        final prevId = '${prev?['id'] ?? ''}';
        final sinceAdhan = prevAt == null ? null : appNow().difference(prevAt);
        final afterAdhan = prevId.isNotEmpty && prevId != 'sunrise' && sinceAdhan != null &&
            !sinceAdhan.isNegative && sinceAdhan < _afterAdhan;
        _afterAdhanEnd?.cancel();
        if (afterAdhan) {
          _afterAdhanEnd = Timer(_afterAdhan - sinceAdhan, () { if (mounted) setState(() {}); });
        }
        final prevTime24 = '${prev?['time24'] ?? ''}';
        final shownTime12 = afterAdhan
            ? (prevTime24.isNotEmpty ? _to12Hour(prevTime24, i18n.isRtl) : '')
            : nextTime12;
        // Compute live progress ratio between previous prayer and next prayer for the yellow bottom bar
        double prayerProgress = 0.35;
        if (prevAt != null && nextAt != null) {
          final totalSec = nextAt.difference(prevAt).inSeconds;
          if (totalSec > 0) {
            final elapsedSec = appNow().difference(prevAt).inSeconds;
            prayerProgress = (elapsedSec / totalSec).clamp(0.06, 1.0);
          }
        }
        // Pure prayer name only (no "صلاة" prefix, no "(غداً)" suffix)
        final rawNextShort = '${next?['shortName'] ?? next?['name'] ?? '-'}';
        final nextTitle = i18n.language.code == 'ar'
            ? rawNextShort
                .replaceFirst(RegExp(r'^صلاة\s+'), '')
                .replaceAll(RegExp(r'\s*\(.*?\)\s*'), '')
                .trim()
            : i18n.prayerName(nextId, rawNextShort);
        final rawPrevShort = '${prev?['shortName'] ?? prev?['name'] ?? '-'}';
        final prevTitle = i18n.language.code == 'ar'
            ? rawPrevShort.replaceFirst(RegExp(r'^صلاة\s+'), '').replaceAll(RegExp(r'\s*\(.*?\)\s*'), '').trim()
            : i18n.prayerName(prevId, rawPrevShort);
        final cityOnly = i18n.cityName(widget.state.location).isNotEmpty
            ? i18n.cityName(widget.state.location)
            : '${widget.state.location['country'] ?? ''}'.trim();
        final warning = day['calculationWarning'];

        final isDark = p.isDark;
        // Tall phones: the card and the service tiles grow so the page is not left half empty.
        // The clearer list already fills the page: growing then would push the tiles under the bar.
        // Fixed sizes: the hero and the buttons keep their original size whatever the screen height.
        const grow = 0.0;
        final heroH = 158 + 110 * grow;

        return Center(
          child: ConstrainedBox(
            // Wide layout (desktop, tablet sideways) uses the full width like desktop.
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width >= 820 ? 1600 : 720),
            child: ListView(
              // No top bar on this page: it starts below the status bar.
              padding: EdgeInsets.fromLTRB(12, MediaQuery.paddingOf(context).top + 12, 12, 20 + MediaQuery.paddingOf(context).bottom),
              children: [
                // 1. Minimalist Next-Prayer Hero Card:
                //    Start: per-prayer icon + pure prayer name + time & city
                //    End: frameless countdown + "متبقٍّ"
                //    Bottom: warm golden-yellow live progress bar anchored cleanly at the bottom edge.
                Container(
                  constraints: BoxConstraints(minHeight: heroH),
                  decoration: BoxDecoration(
                    color: p.bgSurfaceElevated,
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(color: p.borderSubtle),
                    boxShadow: p.cardShadows(perf),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(23),
                    child: Material(
                      type: MaterialType.transparency,
                      child: InkWell(
                        onTap: _openRegionModal,
                        child: Stack(
                          children: [
                            Positioned.fill(
                              child: Image.asset(
                                  _skyAsset(nextId),
                                  fit: BoxFit.cover,
                                  cacheWidth: perf.skyImageCacheWidth,
                                  errorBuilder: (_, _, _) => DecoratedBox(
                                    decoration: BoxDecoration(
                                      gradient: LinearGradient(
                                        begin: Alignment.topCenter,
                                        end: Alignment.bottomCenter,
                                        colors: [p.accentDeep, p.bgPrimary],
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            // The Hijri date capsule: opens the Hijri date sheet.
                            Positioned(
                              top: 12,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Material(
                                  color: Colors.black.withValues(alpha: 0.28),
                                  shape: StadiumBorder(side: BorderSide(color: Colors.white.withValues(alpha: 0.3))),
                                  child: InkWell(
                                    customBorder: const StadiumBorder(),
                                    onTap: () async {
                                      await showHijriSettingsSheet(context, widget.state);
                                      if (mounted) setState(() {});
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                                        const Icon(Icons.nightlight_round, size: 14, color: Color(0xFFEF9F27)),
                                        const SizedBox(width: 6),
                                        Text(hijriDateLabel(hijriToday(widget.state), i18n),
                                            style: const TextStyle(color: Colors.white, fontSize: 13, fontWeight: FontWeight.w600,
                                                shadows: [Shadow(color: Color(0x99000000), blurRadius: 6)])),
                                        const SizedBox(width: 4),
                                        Icon(Icons.chevron_right_rounded, size: 16, color: Colors.white.withValues(alpha: 0.8)),
                                      ]),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            // Content sits low, just above the golden progress bar.
                            ConstrainedBox(
                              constraints: BoxConstraints(minHeight: heroH),
                              child: Align(
                              alignment: Alignment.bottomCenter,
                              heightFactor: 1,
                              child: Padding(
                              padding: const EdgeInsets.fromLTRB(18, 52, 18, 16),
                              child: Row(
                                crossAxisAlignment: CrossAxisAlignment.end,
                                children: [
                                  Expanded(
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      crossAxisAlignment: CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          afterAdhan ? prevTitle : nextTitle,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: const TextStyle(
                                            fontFamily: kFontDisplay,
                                            fontFamilyFallback: kFontFallback,
                                            color: Color(0xFFFFFFFF),
                                            fontSize: 27,
                                            fontWeight: FontWeight.w700,
                                            height: 1.15,
                                            shadows: _heroShadows,
                                          ),
                                        ),
                                        const SizedBox(height: 3),
                                        Text(
                                          [
                                            if (shownTime12.isNotEmpty) shownTime12,
                                            if (cityOnly.isNotEmpty) cityOnly,
                                          ].join(' · '),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: const Color(0xFFFFFFFF),
                                            fontSize: 12.2,
                                            fontWeight: FontWeight.w600,
                                            shadows: _heroShadows,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  const SizedBox(width: 10),
                                  Column(
                                    mainAxisSize: MainAxisSize.min,
                                    crossAxisAlignment: CrossAxisAlignment.end,
                                    children: [
                                      Directionality(
                                        textDirection: TextDirection.ltr,
                                        child: _LivePrayerCountdown(
                                          target: afterAdhan ? prevAt : nextAt,
                                          countUp: afterAdhan,
                                          color: const Color(0xFFFDFBF5),
                                          onReachedZero: widget.state.refreshDay,
                                        ),
                                      ),
                                      const SizedBox(height: 2),
                                      Text(
                                        afterAdhan ? i18n.tr('مضى على الأذان', 'since adhan') : i18n.tr('متبقٍّ', 'remaining'),
                                        style: TextStyle(
                                          color: const Color(0xFFFFFFFF),
                                          fontSize: 11.5,
                                          fontWeight: FontWeight.w600,
                                          shadows: _heroShadows,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            ),
                            ),
                            // Live golden-yellow progress bar anchored at the bottom of the hero image
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: SizedBox(
                                height: 5,
                                child: Stack(
                                  fit: StackFit.expand,
                                  children: [
                                    ColoredBox(color: Colors.white.withValues(alpha: 0.16)),
                                    FractionallySizedBox(
                                      alignment: AlignmentDirectional.centerStart,
                                      widthFactor: prayerProgress,
                                      child: DecoratedBox(
                                        decoration: BoxDecoration(
                                          gradient: LinearGradient(
                                            colors: [p.gradientAccentStart, p.gradientAccentEnd],
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),

                if (warning is String && warning.isNotEmpty) ...[
                  const SizedBox(height: 10),
                  MihrabCardPanel(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    radius: 14,
                    child: Text(
                      i18n.localize(warning),
                      style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.45),
                    ),
                  ),
                ],

                const SizedBox(height: 10),

                // 2. The times: a day bar (arrows move to other days), then one compact strip (default) or a
                //    plain list, one line per time. The hero above always stays on today.
                Builder(builder: (context) {
                final shown = _dayOffset == 0 ? prayers : ((widget.state.dayAt(appNow().add(Duration(days: _dayOffset)))?['prayers'] as List?)?.cast<Map>() ?? prayers);
                final shownNext = _dayOffset == 0 ? next : null;
                return MihrabCardPanel(
                  padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
                  radius: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _DayBar(
                        state: widget.state,
                        offset: _dayOffset,
                        onMove: (d) => setState(() => _dayOffset += d),
                        onToday: () => setState(() => _dayOffset = 0),
                      ),
                      Divider(height: 1, color: p.borderSubtle),
                      const SizedBox(height: 6),
                      if (!_listOpen)
                        Row(children: [
                          for (final pr in shown)
                            Expanded(
                              child: _StripCell(
                                prayer: pr,
                                isNext: _sameTime(pr, shownNext),
                                grow: grow,
                              ),
                            ),
                        ])
                      else
                        for (var i = 0; i < shown.length; i++) ...[
                          if (i > 0) const SizedBox(height: 2),
                          _PrayerLine(
                            prayer: shown[i],
                            state: widget.state,
                            reminderKey: widget.state.day?['isFriday'] == true && shown[i]['id'] == 'dhuhr' ? 'friday' : '${shown[i]['id']}',
                            isNext: _sameTime(shown[i], shownNext),
                          ),
                        ],
                      InkWell(
                        borderRadius: BorderRadius.circular(10),
                        onTap: () {
                          setState(() => _listOpen = !_listOpen);
                          widget.state.saveUiPrefs({'prayerListOpen': _listOpen});
                        },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 8),
                          child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            Text(_listOpen ? i18n.tr('عرض مختصر', 'Compact view') : i18n.tr('عرض أوضح', 'Clearer view'),
                                style: TextStyle(color: p.accentPrimary, fontSize: 12.5, fontWeight: FontWeight.w600)),
                            Icon(_listOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded, size: 18, color: p.accentPrimary),
                          ]),
                        ),
                      ),
                    ],
                  ),
                );
                }),

                // 3. Quick ways in, for whoever opened the app for something else: two rows of four.
                const SizedBox(height: 10),
                ListenableBuilder(
                  listenable: LibraryService.instance,
                  builder: (context, _) {
                    final kind = _adhkarNow(prayers);
                    final adhanOn = (widget.state.config['notifications'] as Map?)?['playAdhanAudio'] != false;
                    final tiles = <Widget>[
                      _Service(
                        grow: grow,
                        icon: adhanOn ? Icons.notifications_off_outlined : Icons.notifications_active_outlined,
                        label: adhanOn ? i18n.tr('تعطيل الأذان', 'Turn adhan off') : i18n.tr('تفعيل الأذان', 'Turn adhan on'),
                        onTap: () => _toggleAdhan(adhanOn),
                      ),
                      if (widget.onQiblaTap != null)
                        _Service(grow: grow, icon: Icons.explore_outlined, label: i18n.t('qibla.title', 'القبلة'), onTap: widget.onQiblaTap!),
                      _Service(grow: grow, icon: Icons.calendar_month_outlined, label: i18n.tr('التقويم', 'Calendar'), onTap: () => openHijriCalendar(context, widget.state)),
                      if (widget.onOpenAdhkar != null)
                        _Service(
                        grow: grow,
                          icon: switch (kind) {
                            'morning' => Icons.wb_sunny_outlined,
                            'evening' => Icons.wb_twilight_outlined,
                            _ => Icons.bedtime_outlined,
                          },
                          label: switch (kind) {
                            'morning' => i18n.tr('أذكار الصباح', 'Morning adhkar'),
                            'evening' => i18n.tr('أذكار المساء', 'Evening adhkar'),
                            _ => i18n.tr('أذكار النوم', 'Sleep adhkar'),
                          },
                          onTap: () => widget.onOpenAdhkar!(kind),
                        ),
                      _Service(
                        grow: grow,
                        icon: Icons.menu_book_outlined,
                        label: i18n.tr('المصحف', 'Mushaf'),
                        onTap: () => MushafScreen.open(context, widget.state, 'full'),
                      ),
                      _Service(grow: grow, icon: Icons.touch_app_outlined, label: i18n.tr('التسبيح', 'Tasbih'), onTap: () => TasbihPage.open(context, widget.state)),
                      _Service(
                        grow: grow,
                        icon: Icons.headphones_outlined,
                        label: LibraryService.instance.hasUnfinished ? i18n.tr('استئناف الدرس', 'Resume lesson') : i18n.tr('استمع لدرس', 'Hear a lesson'),
                        onTap: () async {
                          try {
                            await LibraryService.instance.playQuick();
                          } catch (_) {
                            if (context.mounted) showMihrabFeedback(context, i18n.tr('تعذر تشغيل الدرس.', 'Could not play the lesson.'));
                          }
                        },
                      ),
                      _Service(
                        grow: grow,
                        svg: zakatCalculatorSvg,
                        icon: Icons.calculate_outlined,
                        label: i18n.tr('الزكاة', 'Zakat'),
                        onTap: () => openZakatCalculator(context, widget.state),
                      ),
                    ];
                    return Column(children: [
                      for (var i = 0; i < tiles.length; i += 4) ...[
                        if (i > 0) const SizedBox(height: 6),
                        Row(children: [
                          ...tiles.sublist(i, math.min(i + 4, tiles.length)),
                          for (var k = tiles.length; k < i + 4; k++) const Expanded(child: SizedBox()),
                        ]),
                      ],
                    ]);
                  },
                ),

                // 4. Location: only when the permission is off (refused at first, or taken back in settings).
                if (_locAllowed == false) ...[
                  const SizedBox(height: 10),
                  Material(
                    color: const Color(0x1FBA7517),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: const BorderSide(color: Color(0xFFBA7517))),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: _locating ? null : _syncLocation,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        child: Row(children: [
                          MihrabSvgIcon(innerSvg: MihrabIcons.locPinOff, size: 16, color: const Color(0xFFEF9F27), strokeWidth: 1.9),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(i18n.tr('الموقع غير مسموح · اضغط للسماح', 'Location not allowed · tap to allow'),
                                style: TextStyle(color: p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600)),
                          ),
                        ]),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Close dark shadows under the hero's words, so they read on a light sky or a dark one without dimming the picture.
const _heroShadows = [
  Shadow(color: Color(0xD9000000), blurRadius: 3, offset: Offset(0, 1)),
  Shadow(color: Color(0x80000000), blurRadius: 10),
];

class _PrayerGridCard extends StatelessWidget {
  const _PrayerGridCard({
    required this.prayer,
    required this.isNext,
    required this.state,
    required this.reminderKey,
    this.singleRow = false,
    this.expandedNotif = false,
  });
  final Map prayer;
  final AppState state;
  final String reminderKey;
  final bool isNext;
  final bool singleRow;
  final bool expandedNotif;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final perf = MihrabPerfConfig.of(context);
    final i18n = MihrabI18n.of(context);
    final id = '${prayer['id'] ?? ''}';
    final isSunrise = id == 'sunrise';
    final permAllowed = state.systemNotificationsAllowed;
    final reminderOn = permAllowed && state.prayerReminderOn(reminderKey);
    final name = i18n.language.code == 'ar'
        ? '${prayer['shortName'] ?? prayer['name'] ?? ''}'
        : i18n.prayerName(id, '${prayer['shortName'] ?? ''}');
    final time24 = '${prayer['time24'] ?? ''}';
    final time12 = _PrayerScreenState._to12Hour(time24, i18n.isRtl);
    final adj = prayer['adjustment'];
    final hasAdj = adj is num && adj != 0;
    final adjText = hasAdj ? '${adj > 0 ? '+' : ''}$adj ${i18n.t('unit.min', 'د')}' : null;

    // Small decorative per-prayer icon (top corner) + separate notification bell button (bottom-left corner)
    final prayerIcon = MihrabSvgIcon(
      innerSvg: prayerIconSvg(id),
      size: 17,
      strokeWidth: 1.7,
      color: isNext ? p.accentPrimary : p.textSecondary.withValues(alpha: 0.8),
    );

    final bellButton = isSunrise
        ? const SizedBox(width: 26, height: 26)
        : Opacity(
            opacity: permAllowed ? 1.0 : 0.45,
            child: Material(
              color: reminderOn
                  ? p.accentPrimary.withValues(alpha: 0.14)
                  : p.bgPrimary.withValues(alpha: 0.45),
              shape: CircleBorder(
                side: BorderSide(
                  color: reminderOn ? p.accentPrimary.withValues(alpha: 0.5) : p.borderSubtle,
                ),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => _toggleReminder(context, name),
                child: SizedBox(
                  width: 26,
                  height: 26,
                  child: Center(
                    child: MihrabSvgIcon(
                      innerSvg: reminderOn ? MihrabIcons.bell : MihrabIcons.bellOff,
                      size: 12.5,
                      color: reminderOn ? p.accentPrimary : p.textSecondary.withValues(alpha: 0.72),
                      strokeWidth: 1.85,
                    ),
                  ),
                ),
              ),
            ),
          );

    if (singleRow) {
      // Compact vertical card so all 6 fit cleanly in ONE horizontal row on Landscape / Tablet / Desktop.
      // Large screens (>= 900px) get larger typography and the expanded notification pill button.
      return Container(
        padding: EdgeInsets.symmetric(
          horizontal: expandedNotif ? 10 : 6,
          vertical: expandedNotif ? 14 : 10,
        ),
        decoration: BoxDecoration(
          color: isNext ? p.bgSurfaceElevated : p.bgSurface,
          borderRadius: BorderRadius.circular(expandedNotif ? 20 : 16),
          border: Border.all(
            color: isNext ? p.accentPrimary : p.borderSubtle,
            width: isNext ? 1.7 : 1,
          ),
          boxShadow: isNext ? p.activePrayerShadows(perf) : null,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              name,
              textAlign: TextAlign.center,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: mihrabDisplayStyle(
                context,
                fontSize: expandedNotif ? 16.5 : 14.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            SizedBox(height: expandedNotif ? 8 : 6),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                time12,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: p.accentPrimary,
                  fontSize: expandedNotif ? 19 : 16.5,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
            if (adjText != null) ...[
              const SizedBox(height: 5),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1.5),
                decoration: BoxDecoration(
                  color: p.accentPrimary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  adjText,
                  style: TextStyle(color: p.accentPrimary, fontSize: 10.5, fontWeight: FontWeight.w700),
                ),
              ),
            ],
            SizedBox(height: expandedNotif ? 10 : 7),
            if (expandedNotif)
              GestureDetector(
                onTap: isSunrise ? null : () => _toggleReminder(context, name),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                  decoration: BoxDecoration(
                    color: reminderOn && !isSunrise
                        ? p.accentPrimary.withValues(alpha: 0.12)
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(9999),
                    border: Border.all(
                      color: isSunrise
                          ? p.borderSubtle.withValues(alpha: 0.5)
                          : p.accentPrimary.withValues(alpha: reminderOn ? 0.7 : 0.35),
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (!isSunrise) ...[
                        MihrabSvgIcon(
                          innerSvg: reminderOn ? MihrabIcons.bell : MihrabIcons.bellOff,
                          size: 13,
                          color: reminderOn ? p.accentPrimary : p.textSecondary,
                          strokeWidth: 1.85,
                        ),
                        const SizedBox(width: 4),
                      ],
                      Flexible(
                        child: Text(
                          isSunrise
                              ? i18n.t('ui.d2402074b83cabb7', i18n.t('prayer.sunriseNoAdhan', 'الشروق دون أذان'))
                              : reminderOn
                                  ? i18n.t('reminder.enabled', i18n.t('prayer.notifEnabled', 'الإشعار مفعّل'))
                                  : i18n.tr('الإشعار متوقف', 'Reminder Off'),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isSunrise
                                ? p.textSecondary.withValues(alpha: 0.65)
                                : (reminderOn ? p.accentPrimary : p.textSecondary),
                            fontSize: 11,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              )
            else
              bellButton,
          ],
        ),
      );
    }

    // Portrait Phone: sleek 2x3 compact card (zero repetition — all 6 prayers visible at once without scrolling!).
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9.5),
      decoration: BoxDecoration(
        color: isNext ? p.bgSurfaceElevated : p.bgSurface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(
          color: isNext ? p.accentPrimary : p.borderSubtle,
          width: isNext ? 1.7 : 1,
        ),
        boxShadow: isNext ? p.activePrayerShadows(perf) : null,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: mihrabDisplayStyle(context, fontSize: 15.5, fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(width: 4),
              prayerIcon,
            ],
          ),
          const SizedBox(height: 8),
          Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            children: [
              Expanded(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Flexible(
                      child: Text(
                        time12,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: p.accentPrimary,
                          fontSize: 17.5,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (adjText != null) ...[
                      const SizedBox(width: 5),
                      Text(
                        adjText,
                        style: TextStyle(
                          color: p.accentPrimary.withValues(alpha: 0.8),
                          fontSize: 10,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 4),
              bellButton,
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _toggleReminder(BuildContext context, String name) async {
    final i18n = MihrabI18n.of(context);
    if (!state.systemNotificationsAllowed) {
      showMihrabFeedback(
        context,
        i18n.tr(
          'إشعارات التطبيق غير مفعّلة — اسمح بها من الإعدادات ← الإشعارات أولاً.',
          'App notifications are disabled — allow them in Settings → Notifications first.',
        ),
      );
      return;
    }
    final wasOn = state.prayerReminderOn(reminderKey);
    try {
      await state.togglePrayerReminder(reminderKey);
      if (!context.mounted) return;
      showMihrabFeedback(
        context,
        wasOn
            ? i18n.tParams('prayerscreen.ReminderOffForNamed938d2b', {'name': '${name}'}, 'تم إيقاف إشعار {name}', 'Reminder off for {name}')
            : i18n.tParams('prayerscreen.ReminderOnForName80816d0', {'name': '${name}'}, 'تم تفعيل إشعار {name}', 'Reminder on for {name}'),
      );
    } catch (_) {
      if (!context.mounted) return;
      showMihrabFeedback(
        context,
        i18n.tr('تعذر تعديل إشعار الصلاة', 'Could not change the prayer reminder'),
      );
    }
  }
}

/// Isolated 1-second countdown leaf so [PrayerScreen] (sky image, ShaderMask, 5 prayer cards)
/// never rebuilds every second, and pauses automatically when the app goes to background.
class _LivePrayerCountdown extends StatefulWidget {
  const _LivePrayerCountdown({
    required this.target,
    required this.color,
    required this.onReachedZero,
    this.countUp = false,
  });

  /// Counts the time since [target] instead of the time left to it.
  final bool countUp;
  final DateTime? target;
  final Color color;
  final VoidCallback onReachedZero;

  @override
  State<_LivePrayerCountdown> createState() => _LivePrayerCountdownState();
}

class _LivePrayerCountdownState extends State<_LivePrayerCountdown> with WidgetsBindingObserver {
  Timer? _tick;
  bool _firedZero = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTimer();
  }

  @override
  void didUpdateWidget(covariant _LivePrayerCountdown oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.target != widget.target) {
      _firedZero = false;
    }
  }

  void _startTimer() {
    _tick?.cancel();
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      final t = widget.target;
      if (!widget.countUp && t != null && !t.isAfter(appNow())) {
        if (!_firedZero) {
          _firedZero = true;
          widget.onReachedZero();
        }
      } else if (mounted) {
        setState(() {});
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      final t = widget.target;
      if (!widget.countUp && t != null && !t.isAfter(appNow())) {
        widget.onReachedZero();
      } else if (mounted) {
        setState(() {});
      }
      _startTimer();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _tick?.cancel();
      _tick = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _tick?.cancel();
    super.dispose();
  }

  String _clock(Duration d) {
    if (d.isNegative) d = Duration.zero;
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(d.inHours)}:${two(d.inMinutes % 60)}:${two(d.inSeconds % 60)}';
  }

  @override
  Widget build(BuildContext context) {
    final target = widget.target;
    final rem = target == null
        ? Duration.zero
        : (widget.countUp ? appNow().difference(target) : target.difference(appNow()));
    return Text(
      _clock(rem),
      style: TextStyle(
        color: widget.color,
        fontSize: 24,
        fontWeight: FontWeight.w700,
        letterSpacing: 0.5,
        fontFeatures: const [FontFeature.tabularFigures()],
        shadows: _heroShadows,
      ),
    );
  }
}

// Line icons for the compact strip (the approved preview's set; sunrise is dawn's with the sun higher).
String prayerStripIconSvg(String id) => switch (id) {
      'fajr' => '<path d="M3 17h1m16 0h1M5.6 10.6l.7.7m12.1-.7-.7.7M8 17a4 4 0 0 1 8 0"/><path d="M3 21h18"/><path d="M12 9V3l3 3M9 6l3-3"/>',
      'sunrise' => '<path d="M3 17h1m16 0h1M5.6 10.6l.7.7m12.1-.7-.7.7M8.54 17a4 4 0 1 1 6.92 0"/><path d="M3 21h18"/><path d="M12 7.5V3l2.2 2.2M9.8 5.2 12 3"/>',
      'dhuhr' => '<circle cx="12" cy="12" r="4"/><path d="M3 12h1m8-9v1m8 8h1m-9 8v1M5.6 5.6l.7.7m12.1-.7-.7.7m0 11.4.7.7m-12.1-.7-.7.7"/>',
      'asr' => '<circle cx="12" cy="12" r="4"/><path d="M6.34 17.66l-1.41 1.41M6.34 6.34 4.93 4.93M17.66 6.34l1.41-1.41M17.66 17.66l1.41 1.41M4 12H2M12 4V2M20 12h2M12 20v2"/>',
      'maghrib' => '<path d="M3 17h1m16 0h1M5.6 10.6l.7.7m12.1-.7-.7.7M8 17a4 4 0 0 1 8 0"/><path d="M3 21h18"/><path d="M12 3v6l3-3M9 6l3 3"/>',
      'isha' => '<path d="M12 3h.39a7.5 7.5 0 0 0 7.92 12.45A9 9 0 1 1 12 3Z"/>',
      _ => '<circle cx="12" cy="12" r="9"/>',
    };

String _prayerName(BuildContext context, Map prayer) {
  final i18n = MihrabI18n.of(context);
  final id = '${prayer['id'] ?? ''}';
  return i18n.language.code == 'ar'
      ? '${prayer['shortName'] ?? prayer['name'] ?? ''}'
      : i18n.prayerName(id, '${prayer['shortName'] ?? ''}');
}

/// The next prayer among the shown ones: same id at the same instant.
bool _sameTime(Map p, Map? next) {
  if (next == null || p['id'] != next['id']) return false;
  // After Isha the next is tomorrow's Fajr, not in today's list: its row still stands for it.
  if (next['id'] == 'fajr' && next['time24'] == null) return true;
  final a = DateTime.tryParse('${p['time']}'), b = DateTime.tryParse('${next['time']}');
  if (a != null && b != null) return a.isAtSameMomentAs(b);
  return p['time'] == next['time'] || (p['time24'] != null && p['time24'] == next['time24']);
}

class _StripCell extends StatelessWidget {
  const _StripCell({required this.prayer, required this.isNext, this.grow = 0});
  final double grow;
  final Map prayer;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final id = '${prayer['id'] ?? ''}';
    final t = _PrayerScreenState._to12Hour('${prayer['time24'] ?? ''}', i18n.isRtl).replaceAll(RegExp(r'\s*(ص|م|AM|PM)$'), '');
    final fg = isNext ? p.onAccent : p.textPrimary;
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 1.5),
      padding: EdgeInsets.symmetric(vertical: 7 + 9 * grow),
      decoration: BoxDecoration(color: isNext ? p.accentPrimary : null, borderRadius: BorderRadius.circular(12)),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        MihrabSvgIcon(innerSvg: prayerStripIconSvg(id), size: 18 + 4 * grow, strokeWidth: 1.7, color: isNext ? p.onAccent : p.accentPrimary),
        const SizedBox(height: 3),
        FittedBox(fit: BoxFit.scaleDown, child: Text(_prayerName(context, prayer), style: TextStyle(color: fg, fontSize: 12, fontWeight: FontWeight.w600))),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(t, style: TextStyle(color: fg, fontSize: 13, fontWeight: FontWeight.w700, fontFeatures: const [FontFeature.tabularFigures()])),
        ),
      ]),
    );
  }
}

/// The clearer view: one line per time, its name, the time and the reminder bell only.
class _PrayerLine extends StatelessWidget {
  const _PrayerLine({required this.prayer, required this.state, required this.reminderKey, required this.isNext});
  final Map prayer;
  final AppState state;
  final String reminderKey;
  final bool isNext;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final id = '${prayer['id'] ?? ''}';
    final name = _prayerName(context, prayer);
    final on = state.systemNotificationsAllowed && state.prayerReminderOn(reminderKey);
    final style = TextStyle(color: isNext ? p.onAccent : p.textPrimary, fontSize: 15, fontWeight: isNext ? FontWeight.w700 : FontWeight.w500);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8),
      decoration: isNext ? BoxDecoration(color: p.accentPrimary, borderRadius: BorderRadius.circular(12)) : null,
      child: Row(children: [
        Expanded(child: Text(name, style: style)),
        Text(_PrayerScreenState._to12Hour('${prayer['time24'] ?? ''}', i18n.isRtl),
            style: style.copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
        const SizedBox(width: 8),
        SizedBox(
          width: 44,
          height: 44,
          child: id == 'sunrise'
              ? Center(
                  child: MihrabSvgIcon(innerSvg: MihrabIcons.bellOff, size: 18, strokeWidth: 1.85, color: p.textSecondary.withValues(alpha: 0.4)),
                )
              : IconButton(
                  onPressed: () => _PrayerGridCard(prayer: prayer, isNext: isNext, state: state, reminderKey: reminderKey)._toggleReminder(context, name),
                  icon: MihrabSvgIcon(
                    innerSvg: on ? MihrabIcons.bell : MihrabIcons.bellOff,
                    size: 18,
                    strokeWidth: 1.85,
                    color: isNext ? p.onAccent : (on ? p.accentPrimary : p.textSecondary.withValues(alpha: 0.72)),
                  ),
                ),
        ),
      ]),
    );
  }
}

/// A pocket calculator: its screen and a grid of keys.
const zakatCalculatorSvg = '<rect x="5" y="2.5" width="14" height="19" rx="2.5"/><rect x="8" y="5.5" width="8" height="4" rx="1"/>'
    '<path d="M8.5 13h.01M12 13h.01M15.5 13h.01M8.5 16h.01M12 16h.01M15.5 16h.01M8.5 19h.01M12 19h.01M15.5 19h.01"/>';

class _Service extends StatelessWidget {
  const _Service({required this.icon, required this.label, required this.onTap, this.svg, this.grow = 0});
  final double grow;
  final IconData icon;
  final String? svg;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Expanded(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Material(
          color: p.bgSurfaceElevated,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: p.borderSubtle)),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 12 + 10 * grow, horizontal: 4),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                svg != null
                    ? MihrabSvgIcon(innerSvg: svg!, size: 22 + 4 * grow, strokeWidth: 1.8, color: p.accentPrimary)
                    : Icon(icon, size: 22 + 4 * grow, color: p.accentPrimary),
                SizedBox(height: 5 + 3 * grow),
                FittedBox(fit: BoxFit.scaleDown, child: Text(label, style: TextStyle(color: p.textPrimary, fontSize: 12 + 1.5 * grow, fontWeight: FontWeight.w600))),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The day bar of the times panel: the weekday with the Hijri and Gregorian dates, arrows to move a day.
class _DayBar extends StatelessWidget {
  const _DayBar({required this.state, required this.offset, required this.onMove, required this.onToday});
  final AppState state;
  final int offset;
  final ValueChanged<int> onMove;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final d = appNow().add(Duration(days: offset));
    final h = hijriCalendarOf(state).of(d);
    final weekdays = i18n.tr('الاثنين الثلاثاء الأربعاء الخميس الجمعة السبت الأحد', 'Monday Tuesday Wednesday Thursday Friday Saturday Sunday').split(' ');
    final months = i18n
        .tr('يناير فبراير مارس أبريل مايو يونيو يوليو أغسطس سبتمبر أكتوبر نوفمبر ديسمبر', 'January February March April May June July August September October November December')
        .split(' ');
    return Row(children: [
      // Start side: the previous day; end side: the next (the chevrons turn with the reading direction).
      IconButton(onPressed: () => onMove(-1), icon: Icon(Icons.chevron_left_rounded, size: 30, color: p.accentPrimary)),
      Expanded(
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: offset == 0 ? null : onToday,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 6),
            child: Column(children: [
              Text('${weekdays[d.weekday - 1]} ${hijriDateLabel(h, i18n)}',
                  textAlign: TextAlign.center, style: TextStyle(color: p.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w600)),
              Text(offset == 0 ? '${d.day} ${i18n.gregMonthShort(d.month)} ${d.year}' : '${d.day} ${i18n.gregMonthShort(d.month)} ${d.year} · ${i18n.tr('العودة لليوم', 'Back to today')}',
                  textAlign: TextAlign.center, style: TextStyle(color: offset == 0 ? p.textSecondary : p.accentPrimary, fontSize: 12)),
            ]),
          ),
        ),
      ),
      IconButton(onPressed: () => onMove(1), icon: Icon(Icons.chevron_right_rounded, size: 30, color: p.accentPrimary)),
    ]);
  }
}

// Full-screen 3D Glass Qibla Compass over a serene desert plains & faceless camel silhouette backdrop.
// - Strictly requires precise device GPS (never renders a potentially inaccurate bearing from a fallback city).
// - Smooth shortest-arc angular interpolation (60/120fps, zero 359° <-> 0° jump glitch).
// - Zero clutter: no verbose text, maximized responsive compass ring for phones, tablets, portrait & landscape.
// - Tier-aware performance: Full (3D glass dome + 3-layer plains + camel + glow), Balanced (3D + 2-layer plains + camel),
//   Eco (crisp 2D flat compass + minimal horizon, zero extra fill cost).
import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../lessons/library_service.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import '../widgets/mihrab_chrome.dart';

typedef QiblaLocationSnapshot = ({bool precise, double? lat, double? lng});

/// A fresh device fix for the compass; error is denied | blocked | disabled | unavailable | busy.
typedef QiblaFix = ({double? lat, double? lng, String? error});

/// Great-circle Qibla bearing in degrees clockwise from True North [0, 360).
double computeQiblaBearingDegrees(double latDeg, double lngDeg) {
  const kaabaLat = 21.422487 * math.pi / 180.0;
  const kaabaLng = 39.826206 * math.pi / 180.0;
  final lat = latDeg * math.pi / 180.0;
  final lng = lngDeg * math.pi / 180.0;
  final dLng = kaabaLng - lng;
  final y = math.sin(dLng);
  final x = math.cos(lat) * math.tan(kaabaLat) - math.sin(lat) * math.cos(dLng);
  final bearing = math.atan2(y, x) * 180.0 / math.pi;
  return (bearing + 360.0) % 360.0;
}

class QiblaCompassScreen extends StatefulWidget {
  const QiblaCompassScreen({
    super.key,
    required this.isPreciseLocation,
    this.lat,
    this.lng,
    this.qiblaBearing,
    this.initialHeading = 0,
    this.liveHeading,
    this.liveAccuracy,
    this.locationListenable,
    this.readLocation,
    this.onRequestPreciseLocation,
    this.acquireFix,
    this.onOpenSettings,
  });

  final bool isPreciseLocation;
  final double? lat;
  final double? lng;
  final double? qiblaBearing;
  final double initialHeading;
  final ValueListenable<double?>? liveHeading;
  /// Magnetometer accuracy (0 unreliable … 3 high); 0–1 shows the figure-8 calibration animation.
  final ValueListenable<int?>? liveAccuracy;
  final Listenable? locationListenable;
  final QiblaLocationSnapshot Function()? readLocation;
  final Future<String?> Function()? onRequestPreciseLocation;
  /// When set, the compass takes its own GPS fix (on entry and on retry) and ignores any saved location.
  final Future<QiblaFix> Function()? acquireFix;
  /// Opens settings: app info (blocked permission) or 'locationServices' (location switched off).
  final Future<void> Function([String kind])? onOpenSettings;

  @override
  State<QiblaCompassScreen> createState() => _QiblaCompassScreenState();
}

class _QiblaCompassScreenState extends State<QiblaCompassScreen>
    with TickerProviderStateMixin {
  late bool _precise;
  double? _lat;
  double? _lng;
  bool _acquiring = false;
  String? _gpsError;
  /// Android refuses without asking: the button opens the app's settings instead.
  bool _blocked = false;
  /// Set only when the user taps "Open app settings": the permission request itself pauses/resumes the app,
  /// so retrying on every resume would loop forever while Android keeps refusing.
  bool _openedSettings = false;
  AppLifecycleListener? _lifecycle;

  // Smooth shortest-arc angular interpolation state
  late final Ticker _ticker;
  double _targetHeading = 0.0;
  double _smoothHeading = 0.0;
  bool _hasLiveReading = false;
  bool _wasAligned = false;

  // Figure-8 calibration animation: shown while accuracy is low, or for 10 s from the developer button.
  late final AnimationController _calib =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 2600));
  bool _lowAccuracy = false;
  Timer? _devPreview;
  Timer? _calibHide; // hides only after 3 s of continuously good readings (no flicker)
  bool get _calibVisible => _devPreview != null || _lowAccuracy;

  @override
  void initState() {
    super.initState();
    _precise = widget.isPreciseLocation;
    _lat = widget.lat;
    _lng = widget.lng;
    _targetHeading = widget.initialHeading;
    _smoothHeading = widget.initialHeading;
    _syncFromReader();

    widget.locationListenable?.addListener(_onLocationChanged);
    widget.liveHeading?.addListener(_onHeadingChanged);
    widget.liveAccuracy?.addListener(_onAccuracyChanged);
    if (widget.liveHeading?.value != null) {
      _targetHeading = widget.liveHeading!.value!;
      _smoothHeading = _targetHeading;
      _hasLiveReading = true;
    }

    _ticker = createTicker(_onTick)..start();

    // If precise GPS is not yet acquired, request it automatically on entry!
    if (widget.acquireFix != null) {
      _precise = false;
      _lat = null;
      _lng = null;
      // Back from Android settings: try again at once.
      _lifecycle = AppLifecycleListener(onResume: () {
        if (_openedSettings && !_precise) {
          _openedSettings = false;
          _requestGps();
        }
      });
      WidgetsBinding.instance.addPostFrameCallback((_) => _requestGps());
    } else if (!_precise && widget.onRequestPreciseLocation != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _requestGps());
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _lifecycle?.dispose();
    _calib.dispose();
    _devPreview?.cancel();
    _calibHide?.cancel();
    widget.liveAccuracy?.removeListener(_onAccuracyChanged);
    widget.locationListenable?.removeListener(_onLocationChanged);
    widget.liveHeading?.removeListener(_onHeadingChanged);
    super.dispose();
  }

  void _syncFromReader() {
    final snap = widget.readLocation?.call();
    if (snap != null) {
      _precise = snap.precise;
      _lat = snap.lat;
      _lng = snap.lng;
    }
  }

  void _onLocationChanged() {
    if (!mounted) return;
    setState(_syncFromReader);
  }

  void _onHeadingChanged() {
    final v = widget.liveHeading?.value;
    if (v == null || _calibVisible) return;
    _targetHeading = v;
    if (!_hasLiveReading) {
      _smoothHeading = v;
      _hasLiveReading = true;
    }
  }

  void _onAccuracyChanged() {
    final a = widget.liveAccuracy?.value;
    final low = a != null && a <= 1;
    if (!mounted) return;
    if (low) {
      _calibHide?.cancel();
      _calibHide = null;
      if (_lowAccuracy) return;
      setState(() => _lowAccuracy = true);
      _syncCalibAnimation();
    } else if (_lowAccuracy && _calibHide == null) {
      _calibHide = Timer(const Duration(seconds: 3), () {
        _calibHide = null;
        if (!mounted) return;
        setState(() => _lowAccuracy = false);
        _syncCalibAnimation();
      });
    }
  }

  void _syncCalibAnimation() {
    if (_calibVisible) {
      if (!_calib.isAnimating) _calib.repeat();
    } else {
      _calib.stop();
    }
  }

  /// Developer mode: plays the calibration animation for 10 seconds.
  void _previewCalibration() {
    _devPreview?.cancel();
    setState(() => _devPreview = Timer(const Duration(seconds: 10), () {
          if (!mounted) return;
          setState(() => _devPreview = null);
          _syncCalibAnimation();
        }));
    _syncCalibAnimation();
  }

  double get _bearing {
    if (widget.acquireFix == null && widget.qiblaBearing != null) return widget.qiblaBearing!;
    if (_lat != null && _lng != null) return computeQiblaBearingDegrees(_lat!, _lng!);
    return 0.0;
  }

  double _shortestDelta(double from, double to) {
    return ((to - from + 540.0) % 360.0) - 180.0;
  }

  void _onTick(Duration elapsed) {
    if (_calibVisible) {
      _hasLiveReading = false; // resume from a fresh reading once calibrated
      return;
    }
    final diff = _shortestDelta(_smoothHeading, _targetHeading);
    if (diff.abs() < 0.04) return;
    // Critically-damped smooth glide (slightly tighter in Eco, ultra-silky in Full/Balanced)
    final next = (_smoothHeading + diff * 0.16) % 360.0;
    final aligned = _precise && _shortestDelta(next, _bearing).abs() <= 3.0;
    if (aligned && !_wasAligned) {
      HapticFeedback.selectionClick();
    }
    _wasAligned = aligned;
    if (mounted) {
      setState(() => _smoothHeading = next < 0 ? next + 360.0 : next);
    }
  }

  Future<void> _requestGps() async {
    final acquire = widget.acquireFix;
    if (acquire != null) {
      if (_acquiring) return;
      setState(() {
        _acquiring = true;
        _gpsError = null;
      });
      final fix = await acquire();
      if (!mounted) return;
      setState(() {
        _acquiring = false;
        _blocked = fix.error == 'blocked' || fix.error == 'disabled';
        if (fix.error == null && fix.lat != null && fix.lng != null) {
          _precise = true;
          _lat = fix.lat;
          _lng = fix.lng;
        } else {
          _gpsError = fix.error ?? 'unavailable';
        }
      });
      return;
    }
    if (_acquiring || widget.onRequestPreciseLocation == null) return;
    setState(() {
      _acquiring = true;
      _gpsError = null;
    });
    try {
      final err = await widget.onRequestPreciseLocation!();
      if (!mounted) return;
      setState(() {
        _syncFromReader();
        _acquiring = false;
        if (!_precise) _gpsError = err;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _acquiring = false;
        _gpsError = 'gps_error';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final perf = MihrabPerfConfig.of(context);
    final i18n = MihrabI18n.of(context);
    final ready = _precise && _lat != null && _lng != null;
    final bearing = _bearing;
    final aligned = ready && _shortestDelta(_smoothHeading, bearing).abs() <= 3.0;

    return Scaffold(
      backgroundColor: p.bgPrimary,
      body: Stack(
        children: [
          // 1. Serene Desert Plains & Faceless Camel Silhouette Backdrop (tier-aware!)
          Positioned.fill(
            child: RepaintBoundary(
              child: CustomPaint(
                painter: _DesertQiblaBackdropPainter(
                  palette: p,
                  perf: perf,
                ),
              ),
            ),
          ),

          // 2. Main Responsive Content (Full-size 3D Compass OR Strict Precise-GPS Gate)
          SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final w = constraints.maxWidth;
                final h = constraints.maxHeight;
                final landscape = w > h * 1.15;

                if (!ready) {
                  return Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 380),
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: MihrabCardPanel(
                          elevated: true,
                          padding: const EdgeInsets.all(22),
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Container(
                                width: 58,
                                height: 58,
                                decoration: BoxDecoration(
                                  color: p.accentPrimary.withValues(alpha: 0.14),
                                  shape: BoxShape.circle,
                                  border: Border.all(color: p.accentPrimary.withValues(alpha: 0.45)),
                                ),
                                child: _acquiring
                                    ? Padding(
                                        padding: const EdgeInsets.all(16),
                                        child: CircularProgressIndicator(strokeWidth: 2.4, color: p.accentPrimary),
                                      )
                                    : Icon(Icons.my_location_rounded, size: 28, color: p.accentPrimary),
                              ),
                              const SizedBox(height: 14),
                              Text(
                                i18n.tr('يلزم تحديد الموقع الدقيق للقبلة', 'Precise GPS required for Qibla'),
                                textAlign: TextAlign.center,
                                style: mihrabDisplayStyle(context, fontSize: 18, color: p.textPrimary),
                              ),
                              const SizedBox(height: 8),
                              Text(
                                i18n.tr(
                                  'لا تعمل البوصلة دون موقع دقيق تجنبًا لاتجاه قبلة خاطئ. يبقى موقعك محليًا على جهازك فقط.',
                                  'The compass requires precise device GPS to prevent an inaccurate Qibla direction. Your location stays strictly on your device.',
                                ),
                                textAlign: TextAlign.center,
                                style: TextStyle(color: p.textSecondary, fontSize: 12.6, height: 1.55),
                              ),
                              if (_gpsError != null && _gpsError!.isNotEmpty && _gpsError != 'gps_error') ...[
                                const SizedBox(height: 8),
                                Text(
                                  switch (_gpsError) {
                                    'denied' => i18n.tr('لم يُمنح إذن الموقع.', 'Location permission was not granted.'),
                                    'blocked' => i18n.tr('فعّل الموقع من الإعدادات.', 'Turn on location in settings.'),
                                    'disabled' => i18n.tr('خدمة الموقع متوقفة. شغّلها ثم أعد المحاولة.', 'Location services are off. Turn them on and try again.'),
                                    'unavailable' || 'busy' => i18n.tr('تعذر تحديد الموقع. أعد المحاولة.', 'Could not get your location. Try again.'),
                                    _ => _gpsError!,
                                  },
                                  textAlign: TextAlign.center,
                                  style: TextStyle(color: p.accentPrimary, fontSize: 12),
                                ),
                              ],
                              const SizedBox(height: 18),
                              if (_blocked && widget.onOpenSettings != null && !_acquiring)
                                MihrabPrimaryButton(
                                  label: _gpsError == 'disabled'
                                      ? i18n.tr('تشغيل خدمة الموقع', 'Turn on location')
                                      : i18n.tr('فتح الإعدادات', 'Open settings'),
                                  height: 44,
                                  onPressed: () {
                                    _openedSettings = true;
                                    widget.onOpenSettings!(_gpsError == 'disabled' ? 'locationServices' : 'app');
                                  },
                                )
                              else
                                MihrabPrimaryButton(
                                  label: _acquiring
                                      ? i18n.tr('جارٍ تحديد موقعك…', 'Locating…')
                                      : i18n.tr('تفعيل الموقع الدقيق', 'Enable precise location'),
                                  height: 44,
                                  onPressed: _acquiring ? null : _requestGps,
                                ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  );
                }

                // Responsive large compass ring sizing for phone portrait, phone landscape, tablet, desktop!
                final shortest = math.min(w, h);
                final ringSize = (shortest * (landscape ? 0.78 : 0.84)).clamp(236.0, 440.0);

                final compassWidget = RepaintBoundary(
                  child: SizedBox(
                    width: ringSize,
                    height: ringSize,
                    child: CustomPaint(
                      painter: _Qibla3DCompassPainter(
                        palette: p,
                        perf: perf,
                        headingDeg: _smoothHeading,
                        qiblaDeg: bearing,
                        aligned: aligned,
                        arabic: i18n.language.code == 'ar',
                      ),
                    ),
                  ),
                );

                final readoutPill = Container(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  decoration: BoxDecoration(
                    color: p.bgSurfaceElevated.withValues(alpha: perf.isEco ? 1.0 : 0.86),
                    borderRadius: BorderRadius.circular(99),
                    border: Border.all(
                      color: aligned ? p.accentPrimary : p.borderStrong,
                      width: aligned ? 1.5 : 1.0,
                    ),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 10,
                        height: 10,
                        decoration: BoxDecoration(
                          color: aligned ? p.accentPrimary : p.textSecondary.withValues(alpha: 0.5),
                          shape: BoxShape.circle,
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        '${bearing.round()}°',
                        style: TextStyle(
                          color: aligned ? p.accentPrimary : p.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ],
                  ),
                );

                if (landscape) {
                  return Center(
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        compassWidget,
                        const SizedBox(width: 28),
                        readoutPill,
                      ],
                    ),
                  );
                }

                return Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      compassWidget,
                      const SizedBox(height: 20),
                      readoutPill,
                    ],
                  ),
                );
              },
            ),
          ),

          // Developer mode: preview the calibration animation for 10 seconds.
          if (LibraryService.instance.devIncludeRestricted)
            PositionedDirectional(
              top: MediaQuery.paddingOf(context).top + 10,
              end: 14,
              child: Material(
                color: p.bgSurfaceElevated.withValues(alpha: perf.isEco ? 1.0 : 0.78),
                shape: CircleBorder(side: BorderSide(color: p.accentPrimary.withValues(alpha: 0.6))),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _previewCalibration,
                  child: Tooltip(
                    message: i18n.tr('معاينة المعايرة (10 ث)', 'Preview calibration (10 s)'),
                    child: SizedBox(
                      width: 42,
                      height: 42,
                      child: Icon(Icons.all_inclusive_rounded, size: 22, color: p.accentPrimary),
                    ),
                  ),
                ),
              ),
            ),

          // 4. Full-screen figure-8 calibration over a dimmed compass (no dismiss: it leaves once accuracy recovers)
          if (_calibVisible && (ready || _devPreview != null))
            Positioned.fill(
              child: _CalibrationOverlay(
                palette: p,
                animation: _calib,
                title: i18n.tr('حرّك هاتفك على شكل 8', 'Move your phone in a figure 8'),
                body: i18n.tr(
                  'لتحسين دقة المستشعرات. البوصلة متوقفة ولا تُستخدم المستشعرات حتى تُضبط بدقة.',
                  'This improves sensor accuracy. The compass is paused and sensors are not used until they are precisely calibrated.',
                ),
              ),
            ),

          // 5. Minimal Top Back Button (floating cleanly over the full-screen scene)
          PositionedDirectional(
            top: MediaQuery.paddingOf(context).top + 10,
            start: 14,
            child: Material(
              color: p.bgSurfaceElevated.withValues(alpha: perf.isEco ? 1.0 : 0.78),
              shape: CircleBorder(side: BorderSide(color: p.borderStrong)),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => Navigator.of(context).pop(),
                child: SizedBox(
                  width: 42,
                  height: 42,
                  child: Icon(Icons.arrow_back_rounded, size: 22, color: p.textPrimary),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// =============================================================================
// Serene Desert Plains & Faceless Camel Silhouette Backdrop (Tier-Aware)
// =============================================================================

class _DesertQiblaBackdropPainter extends CustomPainter {
  const _DesertQiblaBackdropPainter({
    required this.palette,
    required this.perf,
  });

  final MihrabPalette palette;
  final MihrabPerfConfig perf;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final p = palette;

    // 1. Sky gradient (flat in Eco)
    if (perf.isEco) {
      canvas.drawRect(Offset.zero & size, Paint()..color = p.bgPrimary);
    } else {
      final skyTop = p.isDark
          ? Color.lerp(p.bgPrimary, Colors.black, 0.25)!
          : Color.lerp(p.bgPrimary, p.accentSecondary, 0.14)!;
      final skyHorizon = p.isDark
          ? Color.lerp(p.bgSecondary, p.accentDeep, 0.26)!
          : Color.lerp(p.bgSecondary, p.accentPrimary, 0.18)!;
      canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [skyTop, p.bgPrimary, skyHorizon],
            stops: const [0.0, 0.62, 1.0],
          ).createShader(Offset.zero & size),
      );
    }

    // Subtle twilight glow & faint stars in Full mode only
    if (perf.isFull && !p.isClassic) {
      final glowCenter = Offset(w * 0.5, h * 0.74);
      canvas.drawCircle(
        glowCenter,
        w * 0.55,
        Paint()
          ..shader = RadialGradient(
            colors: [
              p.accentPrimary.withValues(alpha: p.isDark ? 0.14 : 0.18),
              Colors.transparent,
            ],
          ).createShader(Rect.fromCircle(center: glowCenter, radius: w * 0.55)),
      );
    }

    // 2. Rolling desert plains layers (3 layers in Full, 2 in Balanced, 1 minimal line in Eco)
    final baseY = h * 0.78;
    final farColor = Color.lerp(p.bgSecondary, p.accentDeep, p.isDark ? 0.25 : 0.16)!;
    final midColor = Color.lerp(p.bgSecondary, Colors.black, p.isDark ? 0.22 : 0.08)!;
    final foreColor = Color.lerp(p.bgPrimary, Colors.black, p.isDark ? 0.42 : 0.18)!;

    if (perf.isFull) {
      final far = Path()
        ..moveTo(0, baseY - h * 0.04)
        ..quadraticBezierTo(w * 0.26, baseY - h * 0.11, w * 0.55, baseY - h * 0.03)
        ..quadraticBezierTo(w * 0.80, baseY + h * 0.02, w, baseY - h * 0.06)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(far, Paint()..color = farColor.withValues(alpha: 0.75));
    }

    if (!perf.isEco) {
      final mid = Path()
        ..moveTo(0, baseY + h * 0.02)
        ..quadraticBezierTo(w * 0.30, baseY - h * 0.04, w * 0.62, baseY + h * 0.03)
        ..quadraticBezierTo(w * 0.84, baseY + h * 0.06, w, baseY)
        ..lineTo(w, h)
        ..lineTo(0, h)
        ..close();
      canvas.drawPath(mid, Paint()..color = midColor.withValues(alpha: 0.88));
    }

    // Foreground desert plain
    final fore = Path()
      ..moveTo(0, baseY + h * 0.08)
      ..quadraticBezierTo(w * 0.28, baseY + h * 0.03, w * 0.58, baseY + h * 0.09)
      ..quadraticBezierTo(w * 0.82, baseY + h * 0.13, w, baseY + h * 0.07)
      ..lineTo(w, h)
      ..lineTo(0, h)
      ..close();
    canvas.drawPath(fore, Paint()..color = foreColor);

    // 3. Peaceful, completely faceless camel silhouette walking along the desert ridge (Full & Balanced)
    if (!perf.isEco) {
      final camelScale = (math.min(w, h) * 0.00145).clamp(0.45, 0.85);
      final camelX = w * 0.74;
      final camelY = baseY + h * 0.065;
      _drawFacelessCamelSilhouette(
        canvas,
        Offset(camelX, camelY),
        camelScale,
        foreColor,
      );
    }
  }

  /// Draws a smooth, dignified, completely faceless desert camel silhouette (zero facial features).
  void _drawFacelessCamelSilhouette(Canvas canvas, Offset footPos, double s, Color color) {
    canvas.save();
    canvas.translate(footPos.dx, footPos.dy);
    canvas.scale(s, s);

    final path = Path()
      // Back left leg -> rump -> smooth hump -> neck -> headless/faceless soft profile -> chest -> front legs
      ..moveTo(-26, 0)
      ..lineTo(-23, -24)
      ..quadraticBezierTo(-27, -34, -22, -43)
      // Smooth camel hump
      ..quadraticBezierTo(-10, -64, 5, -44)
      // Graceful curved neck & faceless smooth silhouette head
      ..quadraticBezierTo(15, -36, 22, -52)
      ..quadraticBezierTo(25, -58, 33, -57)
      ..quadraticBezierTo(37, -55, 35, -51)
      ..quadraticBezierTo(29, -49, 24, -40)
      // Chest & front legs
      ..quadraticBezierTo(20, -28, 16, -24)
      ..lineTo(19, 0)
      ..lineTo(14, 0)
      ..lineTo(10, -22)
      ..lineTo(5, 0)
      ..lineTo(0, 0)
      ..lineTo(2, -23)
      // Belly
      ..quadraticBezierTo(-8, -22, -16, -23)
      ..lineTo(-14, 0)
      ..lineTo(-19, 0)
      ..lineTo(-20, -20)
      ..lineTo(-22, 0)
      ..close();

    canvas.drawPath(path, Paint()..color = color);
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _DesertQiblaBackdropPainter old) =>
      old.palette != palette || old.perf != perf;
}

// =============================================================================
// 3D Metallic & Glass Dome Qibla Compass Painter (Tier-Aware)
// =============================================================================

class _Qibla3DCompassPainter extends CustomPainter {
  const _Qibla3DCompassPainter({
    required this.palette,
    required this.perf,
    required this.headingDeg,
    required this.qiblaDeg,
    required this.aligned,
    required this.arabic,
  });

  final MihrabPalette palette;
  final MihrabPerfConfig perf;
  final double headingDeg;
  final double qiblaDeg;
  final bool aligned;
  final bool arabic;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height / 2);
    final r = size.width / 2;
    final p = palette;
    final eco = perf.isEco;

    // 1. Subtle 3D ground shadow beneath compass housing (Full & Balanced, zero MaskFilter.blur!)
    if (!eco) {
      canvas.drawCircle(
        c + const Offset(0, 8),
        r * 0.98,
        Paint()..color = Colors.black.withValues(alpha: p.isDark ? 0.34 : 0.16),
      );
    }

    // 2. Outer 3D metallic beveled bezel
    final bezelRect = Rect.fromCircle(center: c, radius: r);
    if (eco) {
      canvas.drawCircle(c, r, Paint()..color = p.bgSurfaceElevated);
      canvas.drawCircle(
        c,
        r - 1.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.5
          ..color = aligned ? p.accentPrimary : p.borderStrong,
      );
    } else {
      final rimLight = aligned
          ? p.accentPrimary
          : Color.lerp(p.accentPrimary, Colors.white, 0.32)!;
      final rimDark = Color.lerp(p.bgPrimary, Colors.black, 0.55)!;
      canvas.drawCircle(
        c,
        r,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [rimLight, p.bgSurfaceElevated, rimDark],
            stops: const [0.0, 0.48, 1.0],
          ).createShader(bezelRect),
      );
      // Inner recessed bevel step
      canvas.drawCircle(
        c,
        r * 0.915,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.bottomRight,
            end: Alignment.topLeft,
            colors: [rimLight.withValues(alpha: 0.45), rimDark],
          ).createShader(Rect.fromCircle(center: c, radius: r * 0.915)),
      );
    }

    // 3. Deep compass dial face
    final dialR = r * 0.885;
    final dialRect = Rect.fromCircle(center: c, radius: dialR);
    canvas.drawCircle(
      c,
      dialR,
      Paint()
        ..shader = eco
            ? null
            : RadialGradient(
                center: const Alignment(-0.22, -0.25),
                radius: 1.05,
                colors: [
                  Color.lerp(p.bgSurfaceElevated, Colors.white, p.isDark ? 0.05 : 0.20)!,
                  p.bgSurface,
                  Color.lerp(p.bgPrimary, Colors.black, p.isDark ? 0.35 : 0.08)!,
                ],
              ).createShader(dialRect)
        ..color = p.bgSurface,
    );

    // 4. Fixed top alignment index notch (12 o'clock phone nose)
    final notchPath = Path()
      ..moveTo(c.dx, c.dy - r * 0.97)
      ..lineTo(c.dx - 6, c.dy - r * 0.87)
      ..lineTo(c.dx + 6, c.dy - r * 0.87)
      ..close();
    canvas.drawPath(
      notchPath,
      Paint()..color = aligned ? p.accentPrimary : p.textSecondary.withValues(alpha: 0.7),
    );

    // 5. Rotating Compass Rose & Degree Ring (-headingDeg)
    canvas.save();
    canvas.translate(c.dx, c.dy);
    canvas.rotate(-headingDeg * math.pi / 180.0);

    // Degree tick marks
    for (var deg = 0; deg < 360; deg += 5) {
      final major = deg % 30 == 0;
      final cardinal = deg % 90 == 0;
      final rad = (deg - 90) * math.pi / 180.0;
      final inner = dialR * (cardinal ? 0.78 : (major ? 0.83 : 0.88));
      final outer = dialR * 0.94;
      canvas.drawLine(
        Offset(math.cos(rad) * inner, math.sin(rad) * inner),
        Offset(math.cos(rad) * outer, math.sin(rad) * outer),
        Paint()
          ..color = cardinal
              ? (deg == 0 ? p.accentPrimary : p.textPrimary.withValues(alpha: 0.85))
              : p.textSecondary.withValues(alpha: major ? 0.55 : 0.26)
          ..strokeWidth = cardinal ? 2.2 : (major ? 1.4 : 0.9),
      );
    }

    // Cardinal letters
    final labels = arabic ? const ['ش', 'ق', 'ج', 'غ'] : const ['N', 'E', 'S', 'W'];
    for (var i = 0; i < 4; i++) {
      final rad = (i * 90 - 90) * math.pi / 180.0;
      final pos = Offset(math.cos(rad) * dialR * 0.66, math.sin(rad) * dialR * 0.66);
      final tp = TextPainter(
        text: TextSpan(
          text: labels[i],
          style: TextStyle(
            color: i == 0 ? p.accentPrimary : p.textSecondary,
            fontSize: dialR * 0.12,
            fontWeight: FontWeight.w800,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }

    // 6. Qibla Needle & Kaaba Marker pointing strictly to qiblaDeg!
    canvas.rotate(qiblaDeg * math.pi / 180.0);

    // Subtle inner guide ring
    canvas.drawCircle(
      Offset.zero,
      dialR * 0.46,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.9
        ..color = p.borderSubtle,
    );

    // Sculpted 3D needle pointing UP (toward Qibla)
    final needleTipY = -dialR * 0.74;
    final needleTailY = dialR * 0.42;
    final halfW = dialR * 0.085;

    final leftHalf = Path()
      ..moveTo(0, needleTipY)
      ..lineTo(-halfW, 0)
      ..lineTo(0, needleTailY * 0.25)
      ..close();
    final rightHalf = Path()
      ..moveTo(0, needleTipY)
      ..lineTo(halfW, 0)
      ..lineTo(0, needleTailY * 0.25)
      ..close();
    final tail = Path()
      ..moveTo(-halfW * 0.65, 0)
      ..lineTo(0, needleTailY)
      ..lineTo(halfW * 0.65, 0)
      ..close();

    final needleMain = aligned ? p.accentPrimary : p.accentPrimary.withValues(alpha: 0.92);
    final needleShade = Color.lerp(needleMain, Colors.black, 0.26)!;
    canvas.drawPath(tail, Paint()..color = p.textSecondary.withValues(alpha: 0.35));
    canvas.drawPath(leftHalf, Paint()..color = needleMain);
    canvas.drawPath(rightHalf, Paint()..color = eco ? needleMain : needleShade);

    // Miniature Kaaba emblem right at the Qibla rim!
    final kaabaCenter = Offset(0, -dialR * 0.84);
    final ks = dialR * 0.13;
    final kaabaRect = Rect.fromCenter(center: kaabaCenter, width: ks, height: ks);
    canvas.drawRRect(
      RRect.fromRectAndRadius(kaabaRect, const Radius.circular(3)),
      Paint()..color = const Color(0xFF1A1A1A),
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(kaabaRect, const Radius.circular(3)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = aligned ? p.accentPrimary : const Color(0xFFE5B85B),
    );
    // Gold Kiswah band across upper third of Kaaba
    canvas.drawLine(
      Offset(kaabaRect.left + 1.5, kaabaRect.top + ks * 0.32),
      Offset(kaabaRect.right - 1.5, kaabaRect.top + ks * 0.32),
      Paint()
        ..color = const Color(0xFFE5B85B)
        ..strokeWidth = 1.6,
    );

    canvas.restore();

    // 7. Center metallic pivot cap
    canvas.drawCircle(c, dialR * 0.085, Paint()..color = p.bgSurfaceElevated);
    canvas.drawCircle(
      c,
      dialR * 0.085,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.0
        ..color = p.accentPrimary,
    );
    canvas.drawCircle(c, dialR * 0.032, Paint()..color = p.accentPrimary);

    // 8. Light Curved Glass Dome Overlay (Full & Balanced only — zero BackdropFilter!)
    if (!eco) {
      canvas.save();
      canvas.clipPath(Path()..addOval(dialRect));

      // Upper-left curved glass reflection crescent
      final glassOval = Rect.fromCenter(
        center: Offset(c.dx - dialR * 0.18, c.dy - dialR * 0.42),
        width: dialR * 1.48,
        height: dialR * 0.92,
      );
      canvas.drawOval(
        glassOval,
        Paint()
          ..shader = LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [
              Colors.white.withValues(alpha: perf.isFull ? 0.17 : 0.11),
              Colors.white.withValues(alpha: 0.0),
            ],
          ).createShader(glassOval),
      );

      // Subtle inner glass edge rim highlight
      if (perf.isFull) {
        canvas.drawArc(
          dialRect.deflate(2),
          -math.pi * 0.85,
          math.pi * 0.70,
          false,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 1.8
            ..color = Colors.white.withValues(alpha: 0.20),
        );
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _Qibla3DCompassPainter old) =>
      old.headingDeg != headingDeg ||
      old.qiblaDeg != qiblaDeg ||
      old.aligned != aligned ||
      old.palette != palette ||
      old.perf != perf ||
      old.arabic != arabic;
}


// =============================================================================
// Calibration: a phone tracing a figure 8 (lemniscate) with a fading trail
// =============================================================================

class _CalibrationOverlay extends StatelessWidget {
  const _CalibrationOverlay({
    required this.palette,
    required this.animation,
    required this.title,
    required this.body,
  });

  final MihrabPalette palette;
  final Animation<double> animation;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = math.min(size.width * 0.9, 520.0);
    final h = math.min(w * 0.55, size.height * 0.42);
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.66),
      child: SafeArea(
        child: Center(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: w,
                  height: h,
                  child: RepaintBoundary(
                    child: CustomPaint(painter: _FigureEightPainter(animation, palette, scale: h / 110)),
                  ),
                ),
                const SizedBox(height: 28),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 22, fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 10),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 420),
                  child: Text(
                    body,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withValues(alpha: 0.82), fontSize: 14.5, height: 1.6),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FigureEightPainter extends CustomPainter {
  _FigureEightPainter(this.t, this.p, {this.scale = 1}) : super(repaint: t);

  final double scale;

  final Animation<double> t;
  final MihrabPalette p;

  Offset _at(double u, Size size) {
    // Lemniscate of Gerono: x = sin(a), y = sin(a)cos(a)
    final a = u * 2 * math.pi;
    return Offset(
      size.width / 2 + math.sin(a) * size.width * 0.38,
      size.height / 2 + math.sin(a) * math.cos(a) * size.height * 0.62,
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    // Faint full path
    final guide = Path();
    for (var i = 0; i <= 120; i++) {
      final o = _at(i / 120, size);
      i == 0 ? guide.moveTo(o.dx, o.dy) : guide.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(
      guide,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5 * scale
        ..color = Colors.white.withValues(alpha: 0.28),
    );

    // Fading trail behind the phone
    final now = t.value;
    const steps = 28;
    for (var i = 0; i < steps; i++) {
      final a = _at(now - (i + 1) * 0.012, size);
      final b = _at(now - i * 0.012, size);
      canvas.drawLine(
        a,
        b,
        Paint()
          ..strokeWidth = 5 * scale
          ..strokeCap = StrokeCap.round
          ..color = p.accentPrimary.withValues(alpha: (1 - i / steps) * 0.9),
      );
    }

    // Phone, tilted along the direction of travel
    final pos = _at(now, size);
    final ahead = _at(now + 0.004, size);
    final tilt = math.atan2(ahead.dy - pos.dy, ahead.dx - pos.dx) * 0.35;
    canvas.save();
    canvas.translate(pos.dx, pos.dy);
    canvas.rotate(tilt);
    canvas.scale(scale);
    final body = RRect.fromRectAndRadius(
      Rect.fromCenter(center: Offset.zero, width: 22, height: 38),
      const Radius.circular(5),
    );
    canvas.drawRRect(body, Paint()..color = p.bgSurfaceElevated);
    canvas.drawRRect(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = p.accentPrimary,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromCenter(center: const Offset(0, -1), width: 15, height: 26),
        const Radius.circular(2),
      ),
      Paint()..color = p.accentPrimary.withValues(alpha: 0.22),
    );
    canvas.restore();
  }

  @override
  bool shouldRepaint(_FigureEightPainter old) => old.p != p;
}

// Live performance telemetry & adaptive jank window (uses real display refresh-rate budget).
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';

import 'device_perf_service.dart';

class PerfStats extends ChangeNotifier {
  PerfStats._();
  static final PerfStats instance = PerfStats._();

  final Stopwatch sinceMain = Stopwatch()..start();
  int? firstFrameMs;
  int frames = 0;
  int jank = 0;
  double worstMs = 0;
  double _buildTotal = 0;
  double _rasterTotal = 0;

  // Rolling 120-frame window for live FPS and adaptive jank guard (after 3s startup grace).
  int _winFrames = 0;
  int _winJank = 0;
  double _winTotalMs = 0;
  double liveFps = 0;
  VoidCallback? onHighJank;

  double get avgBuildMs => frames == 0 ? 0 : _buildTotal / frames;
  double get avgRasterMs => frames == 0 ? 0 : _rasterTotal / frames;
  double get rssMb => ProcessInfo.currentRss / (1024 * 1024);

  void start() {
    SchedulerBinding.instance.addPostFrameCallback((_) {
      firstFrameMs = sinceMain.elapsedMilliseconds;
      debugPrint('[mihrab-perf] first-frame ${firstFrameMs}ms');
      notifyListeners();
    });
    SchedulerBinding.instance.addTimingsCallback(_onTimings);
  }

  void reset() {
    frames = 0;
    jank = 0;
    worstMs = 0;
    _buildTotal = 0;
    _rasterTotal = 0;
    _winFrames = 0;
    _winJank = 0;
    _winTotalMs = 0;
    liveFps = 0;
    notifyListeners();
  }

  void _onTimings(List<FrameTiming> timings) {
    // Skip per-frame work when nobody is listening and no jank guard is attached.
    if (!hasListeners && onHighJank == null) return;
    final hz = DevicePerfService.instance.profile.effectiveRefreshRate;
    final budgetMs = 1000.0 / hz;
    final pastGrace = sinceMain.elapsedMilliseconds > 3000;

    for (final t in timings) {
      final build = t.buildDuration.inMicroseconds / 1000.0;
      final raster = t.rasterDuration.inMicroseconds / 1000.0;
      final total = t.totalSpan.inMicroseconds / 1000.0;
      frames++;
      _buildTotal += build;
      _rasterTotal += raster;
      final isJank = total > budgetMs * 1.15;
      if (isJank) jank++;
      if (total > worstMs) worstMs = total;

      if (pastGrace) {
        _winFrames++;
        if (isJank) _winJank++;
        _winTotalMs += total < budgetMs ? budgetMs : total;
        if (_winFrames >= 120) {
          final avgFrame = _winTotalMs / _winFrames;
          liveFps = avgFrame > 0 ? (1000.0 / avgFrame).clamp(1.0, hz) : hz;
          final jankRatio = _winJank / _winFrames;
          _winFrames = 0;
          _winJank = 0;
          _winTotalMs = 0;
          if (jankRatio > 0.22) {
            onHighJank?.call();
          }
        }
      }
    }
    if (hasListeners) notifyListeners();
  }

  String summary() {
    final hz = DevicePerfService.instance.profile.roundedHz;
    final fpsText = liveFps > 0 ? '${liveFps.round()}/${hz}fps' : '${hz}Hz';
    return '$fpsText · ${rssMb.toStringAsFixed(0)}MB · jank $jank/$frames · '
        'b:${avgBuildMs.toStringAsFixed(1)} r:${avgRasterMs.toStringAsFixed(1)}ms';
  }
}

class PerfOverlay extends StatelessWidget {
  const PerfOverlay({super.key});

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: PerfStats.instance,
      builder: (context, _) => Directionality(
        textDirection: TextDirection.ltr,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
          color: const Color(0xCC000000),
          child: Text(
            PerfStats.instance.summary(),
            style: const TextStyle(color: Color(0xFFFFFFFF), fontSize: 11, fontFamily: 'monospace'),
          ),
        ),
      ),
    );
  }
}

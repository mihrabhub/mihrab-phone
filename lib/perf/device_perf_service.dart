// Hardware-aware adaptive performance service for Mihrab.
// Probes real device capability (RAM, low-RAM flag, display refresh rate, power-save mode,
// thermal status, animator scale) via `mihrab/platform` `devicePerfInfo` on Android and
// CPU/OS heuristics on desktop, classifies the optimal tier, applies Flutter ImageCache
// budgets, and runs a lightweight non-flapping jank guard when autoSelect is enabled.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import 'performance_mode.dart';

enum DevicePerfReason {
  powerSaveMode,
  systemReducedMotion,
  thermalThrottle,
  lowRamDevice,
  lowRamBytes,
  lowCoreOldAndroid,
  highEndAndroid,
  highEndDesktop,
  midRangeBalanced,
  runtimeJankGuard,
}

class DevicePerfProfile {
  const DevicePerfProfile({
    required this.totalRamMb,
    required this.availRamMb,
    required this.isLowRam,
    required this.cpuCores,
    required this.sdkInt,
    required this.mediaPerfClass,
    required this.refreshRate,
    required this.maxRefreshRate,
    required this.powerSaveMode,
    required this.thermalStatus,
    required this.animatorScale,
    required this.isDesktop,
    required this.probed,
  });

  final int totalRamMb;
  final int availRamMb;
  final bool isLowRam;
  final int cpuCores;
  final int sdkInt;
  final int mediaPerfClass;
  final double refreshRate;
  final double maxRefreshRate;
  final bool powerSaveMode;
  final int thermalStatus; // Android PowerManager.THERMAL_STATUS_* (0=none, 2=moderate, 3=severe+)
  final double animatorScale;
  final bool isDesktop;
  final bool probed;

  static DevicePerfProfile fallback() {
    final desktop = !Platform.isAndroid && !Platform.isIOS;
    return DevicePerfProfile(
      totalRamMb: 0,
      availRamMb: 0,
      isLowRam: false,
      cpuCores: Platform.numberOfProcessors,
      sdkInt: 0,
      mediaPerfClass: 0,
      refreshRate: 60.0,
      maxRefreshRate: 60.0,
      powerSaveMode: false,
      thermalStatus: 0,
      animatorScale: 1.0,
      isDesktop: desktop,
      probed: desktop,
    );
  }

  double get effectiveRefreshRate => refreshRate >= 30.0 ? refreshRate : 60.0;
  double get frameBudgetMs => 1000.0 / effectiveRefreshRate;
  int get roundedHz => effectiveRefreshRate.round().clamp(30, 240);
  int get roundedMaxHz => (maxRefreshRate >= 30.0 ? maxRefreshRate : effectiveRefreshRate).round().clamp(30, 240);

  String get ramLabel {
    if (totalRamMb <= 0) return '—';
    final gb = totalRamMb / 1024.0;
    return gb >= 10 ? '${gb.toStringAsFixed(0)} GB' : '${gb.toStringAsFixed(1)} GB';
  }
}

class DevicePerfDecision {
  const DevicePerfDecision({required this.tier, required this.reason});
  final MihrabPerfTier tier;
  final DevicePerfReason reason;
}

class DevicePerfService extends ChangeNotifier {
  DevicePerfService._();
  static final DevicePerfService instance = DevicePerfService._();

  static const _channel = MethodChannel('mihrab/platform');

  DevicePerfProfile _profile = DevicePerfProfile.fallback();
  DevicePerfDecision _decision = classifyProfile(DevicePerfProfile.fallback());
  bool _runtimeSteppedDown = false;
  DateTime? _lastStepDownAt;

  DevicePerfProfile get profile => _profile;
  DevicePerfDecision get decision => _decision;
  MihrabPerfTier get recommendedTier => _decision.tier;

  /// Pure deterministic hardware + power-state classifier (exported for unit tests).
  static DevicePerfDecision classifyProfile(DevicePerfProfile p) {
    // 1. Immediate Eco triggers: power save, disabled system animations, severe thermal, or low RAM.
    if (p.powerSaveMode) {
      return const DevicePerfDecision(tier: MihrabPerfTier.eco, reason: DevicePerfReason.powerSaveMode);
    }
    if (p.animatorScale <= 0.01) {
      return const DevicePerfDecision(tier: MihrabPerfTier.eco, reason: DevicePerfReason.systemReducedMotion);
    }
    if (p.thermalStatus >= 3) {
      return const DevicePerfDecision(tier: MihrabPerfTier.eco, reason: DevicePerfReason.thermalThrottle);
    }
    if (p.isLowRam) {
      return const DevicePerfDecision(tier: MihrabPerfTier.eco, reason: DevicePerfReason.lowRamDevice);
    }
    if (p.totalRamMb > 0 && p.totalRamMb <= 3584) {
      return const DevicePerfDecision(tier: MihrabPerfTier.eco, reason: DevicePerfReason.lowRamBytes);
    }
    if (!p.isDesktop && p.sdkInt > 0 && p.sdkInt < 29 && p.cpuCores <= 4) {
      return const DevicePerfDecision(tier: MihrabPerfTier.eco, reason: DevicePerfReason.lowCoreOldAndroid);
    }

    // 2. Moderate thermal throttling caps Full devices down to Balanced.
    if (p.thermalStatus == 2) {
      return const DevicePerfDecision(tier: MihrabPerfTier.balanced, reason: DevicePerfReason.thermalThrottle);
    }

    // 3. Full tier triggers: capable desktop or flagship/upper-midrange Android.
    if (p.isDesktop) {
      if (p.cpuCores >= 6) {
        return const DevicePerfDecision(tier: MihrabPerfTier.full, reason: DevicePerfReason.highEndDesktop);
      }
      return const DevicePerfDecision(tier: MihrabPerfTier.balanced, reason: DevicePerfReason.midRangeBalanced);
    }

    final highRam = p.totalRamMb >= 7400; // 8 GB+ devices report ~7400–7900 MB usable RAM
    final highHz = p.maxRefreshRate >= 89.0 || p.refreshRate >= 89.0;
    final modernFast = p.mediaPerfClass >= 31 || (p.sdkInt >= 33 && p.cpuCores >= 8);
    if (highRam && (highHz || modernFast)) {
      return const DevicePerfDecision(tier: MihrabPerfTier.full, reason: DevicePerfReason.highEndAndroid);
    }

    return const DevicePerfDecision(tier: MihrabPerfTier.balanced, reason: DevicePerfReason.midRangeBalanced);
  }

  /// Queries native Android hardware/power telemetry (safe no-op on desktop/tests).
  Future<DevicePerfDecision> refresh() async {
    if (Platform.isAndroid) {
      try {
        final raw = await _channel.invokeMapMethod<String, Object?>('devicePerfInfo');
        if (raw != null) {
          _profile = DevicePerfProfile(
            totalRamMb: (raw['totalRamMb'] as num?)?.toInt() ?? 0,
            availRamMb: (raw['availRamMb'] as num?)?.toInt() ?? 0,
            isLowRam: raw['isLowRam'] == true,
            cpuCores: (raw['cpuCores'] as num?)?.toInt() ?? Platform.numberOfProcessors,
            sdkInt: (raw['sdkInt'] as num?)?.toInt() ?? 0,
            mediaPerfClass: (raw['mediaPerfClass'] as num?)?.toInt() ?? 0,
            refreshRate: (raw['refreshRate'] as num?)?.toDouble() ?? 60.0,
            maxRefreshRate: (raw['maxRefreshRate'] as num?)?.toDouble() ?? 60.0,
            powerSaveMode: raw['powerSaveMode'] == true,
            thermalStatus: (raw['thermalStatus'] as num?)?.toInt() ?? 0,
            animatorScale: (raw['animatorScale'] as num?)?.toDouble() ?? 1.0,
            isDesktop: false,
            probed: true,
          );
          _decision = classifyProfile(_profile);
          _runtimeSteppedDown = false;
          notifyListeners();
          return _decision;
        }
      } catch (_) {}
    }
    _profile = DevicePerfProfile.fallback();
    _decision = classifyProfile(_profile);
    notifyListeners();
    return _decision;
  }

  /// Applies hardware-matched Flutter ImageCache budgets for the active tier.
  void applyBudgets([MihrabPerfConfig? _]) {
    MihrabPerfConfig.hardwareTier = _decision.tier;
    const cfg = MihrabPerfConfig(tier: MihrabPerfTier.full, autoSelect: false);
    try {
      final cache = PaintingBinding.instance.imageCache;
      cache.maximumSizeBytes = cfg.imageCacheMaxBytes;
      cache.maximumSize = cfg.imageCacheMaxEntries;
    } catch (_) {}
  }

  /// Non-flapping runtime jank guard: steps down one tier at most once per 60s when autoSelect is on.
  MihrabPerfTier? considerRuntimeStepDown(MihrabPerfTier currentTier) {
    if (_runtimeSteppedDown) return null;
    final now = DateTime.now();
    if (_lastStepDownAt != null && now.difference(_lastStepDownAt!).inSeconds < 60) {
      return null;
    }
    final next = switch (currentTier) {
      MihrabPerfTier.full => MihrabPerfTier.balanced,
      MihrabPerfTier.balanced => MihrabPerfTier.eco,
      MihrabPerfTier.eco => null,
    };
    if (next == null) return null;
    _runtimeSteppedDown = true;
    _lastStepDownAt = now;
    _decision = DevicePerfDecision(tier: next, reason: DevicePerfReason.runtimeJankGuard);
    notifyListeners();
    return next;
  }

  String reasonLabel(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final p = _profile;
    return switch (_decision.reason) {
      DevicePerfReason.powerSaveMode => i18n.tr('وضع توفير الطاقة مفعّل في النظام', 'System battery saver is active'),
      DevicePerfReason.systemReducedMotion => i18n.tr('تقليل الحركة مفعّل في إعدادات النظام', 'System reduced-motion is enabled'),
      DevicePerfReason.thermalThrottle => i18n.tr('تهدئة تلقائية بسبب حرارة الجهاز', 'Throttled due to device temperature'),
      DevicePerfReason.lowRamDevice => i18n.tf('جهاز بذاكرة اقتصادية ({ramLabel})', 'Low-RAM device ({ramLabel})', {'ramLabel': p.ramLabel}),
      DevicePerfReason.lowRamBytes => i18n.tf('ذاكرة محدودة ({ramLabel})', 'Limited memory ({ramLabel})', {'ramLabel': p.ramLabel}),
      DevicePerfReason.lowCoreOldAndroid => i18n.tf('عتاد قديم ({cpuCores} أنوية)', 'Older hardware ({cpuCores} cores)', {'cpuCores': p.cpuCores}),
      DevicePerfReason.highEndAndroid => i18n.tf('{ramLabel} RAM · شاشة {roundedMaxHz} Hz', '{ramLabel} RAM · {roundedMaxHz} Hz display', {'ramLabel': p.ramLabel, 'roundedMaxHz': p.roundedMaxHz}),
      DevicePerfReason.highEndDesktop => i18n.tf('حاسوب ({cpuCores} أنوية)', 'Desktop ({cpuCores} cores)', {'cpuCores': p.cpuCores}),
      DevicePerfReason.midRangeBalanced => p.totalRamMb > 0
          ? i18n.tf('فئة متوسطة ({ramLabel} · {roundedHz} Hz)', 'Mid-range ({ramLabel} · {roundedHz} Hz)', {'ramLabel': p.ramLabel, 'roundedHz': p.roundedHz})
          : i18n.tf('توازن افتراضي ({cpuCores} أنوية)', 'Balanced default ({cpuCores} cores)', {'cpuCores': p.cpuCores}),
      DevicePerfReason.runtimeJankGuard => i18n.tr('خفض تلقائي لحماية السلاسة أثناء التشغيل', 'Auto-adjusted for smoother frame pacing'),
    };
  }
}

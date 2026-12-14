import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/perf/device_perf_service.dart';
import 'package:mihrab_native/perf/performance_mode.dart';

DevicePerfProfile _profile({
  int totalRamMb = 6144,
  bool isLowRam = false,
  int cpuCores = 8,
  int sdkInt = 33,
  int mediaPerfClass = 0,
  double refreshRate = 60,
  double maxRefreshRate = 60,
  bool powerSaveMode = false,
  int thermalStatus = 0,
  double animatorScale = 1.0,
  bool isDesktop = false,
}) =>
    DevicePerfProfile(
      totalRamMb: totalRamMb,
      availRamMb: totalRamMb ~/ 2,
      isLowRam: isLowRam,
      cpuCores: cpuCores,
      sdkInt: sdkInt,
      mediaPerfClass: mediaPerfClass,
      refreshRate: refreshRate,
      maxRefreshRate: maxRefreshRate,
      powerSaveMode: powerSaveMode,
      thermalStatus: thermalStatus,
      animatorScale: animatorScale,
      isDesktop: isDesktop,
      probed: true,
    );

void main() {
  group('DevicePerfService.classifyProfile', () {
    test('battery saver forces Eco even on flagship hardware', () {
      final d = DevicePerfService.classifyProfile(
        _profile(totalRamMb: 12288, maxRefreshRate: 120, powerSaveMode: true),
      );
      expect(d.tier, MihrabPerfTier.eco);
      expect(d.reason, DevicePerfReason.powerSaveMode);
    });

    test('reduced motion forces Eco', () {
      final d = DevicePerfService.classifyProfile(_profile(totalRamMb: 8192, animatorScale: 0.0));
      expect(d.tier, MihrabPerfTier.eco);
      expect(d.reason, DevicePerfReason.systemReducedMotion);
    });

    test('low-RAM flag or <= 3.5GB RAM chooses Eco', () {
      expect(
        DevicePerfService.classifyProfile(_profile(totalRamMb: 4096, isLowRam: true)).tier,
        MihrabPerfTier.eco,
      );
      expect(
        DevicePerfService.classifyProfile(_profile(totalRamMb: 3072)).tier,
        MihrabPerfTier.eco,
      );
    });

    test('mid-range 6GB 60Hz Android chooses Balanced', () {
      final d = DevicePerfService.classifyProfile(_profile(totalRamMb: 6144, maxRefreshRate: 60));
      expect(d.tier, MihrabPerfTier.balanced);
      expect(d.reason, DevicePerfReason.midRangeBalanced);
    });

    test('flagship 8GB+ 120Hz Android chooses Full', () {
      final d = DevicePerfService.classifyProfile(
        _profile(totalRamMb: 7800, refreshRate: 120, maxRefreshRate: 120),
      );
      expect(d.tier, MihrabPerfTier.full);
      expect(d.reason, DevicePerfReason.highEndAndroid);
    });

    test('moderate thermal caps flagship to Balanced; severe drops to Eco', () {
      expect(
        DevicePerfService.classifyProfile(_profile(totalRamMb: 12288, maxRefreshRate: 120, thermalStatus: 2)).tier,
        MihrabPerfTier.balanced,
      );
      expect(
        DevicePerfService.classifyProfile(_profile(totalRamMb: 12288, maxRefreshRate: 120, thermalStatus: 3)).tier,
        MihrabPerfTier.eco,
      );
    });

    test('desktop with >= 6 cores chooses Full', () {
      final d = DevicePerfService.classifyProfile(_profile(totalRamMb: 0, cpuCores: 8, isDesktop: true));
      expect(d.tier, MihrabPerfTier.full);
      expect(d.reason, DevicePerfReason.highEndDesktop);
    });

    test('tier budgets scale monotonically from Eco to Full', () {
      const eco = MihrabPerfConfig(tier: MihrabPerfTier.eco, autoSelect: true);
      const bal = MihrabPerfConfig(tier: MihrabPerfTier.balanced, autoSelect: true);
      const full = MihrabPerfConfig(tier: MihrabPerfTier.full, autoSelect: true);
      expect(eco.imageCacheMaxBytes < bal.imageCacheMaxBytes, isTrue);
      expect(bal.imageCacheMaxBytes < full.imageCacheMaxBytes, isTrue);
      expect(eco.pdfCacheCap < bal.pdfCacheCap && bal.pdfCacheCap < full.pdfCacheCap, isTrue);
      expect(eco.pdfMaxDpr < bal.pdfMaxDpr && bal.pdfMaxDpr < full.pdfMaxDpr, isTrue);
    });
  });
}

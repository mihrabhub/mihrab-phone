// Performance tier system matching Capacitor style.css (Tier 1 Eco, Tier 2 Balanced, Tier 3 Full).
// Controls SVG pattern overlays, animations, transitions, shadows, card ornaments, backdrop blur, and swipe previews.
import 'package:material_ui/material_ui.dart';

enum MihrabPerfTier { eco, balanced, full }

MihrabPerfTier parseMihrabPerfTier(Object? raw) {
  final s = '$raw'.toLowerCase().trim();
  return switch (s) {
    'eco' || 'economy' => MihrabPerfTier.eco,
    'full' || 'high' => MihrabPerfTier.full,
    _ => MihrabPerfTier.balanced,
  };
}

String serializeMihrabPerfTier(MihrabPerfTier tier) => switch (tier) {
      MihrabPerfTier.eco => 'eco',
      MihrabPerfTier.balanced => 'balanced',
      MihrabPerfTier.full => 'full',
    };

class MihrabPerfConfig {
  const MihrabPerfConfig({
    required this.tier,
    required this.autoSelect,
  });

  final MihrabPerfTier tier;
  final bool autoSelect;

  /// The device's own class (RAM, cores, display, power, heat), set by DevicePerfService. It manages
  /// resources in the background only (caches, decode sizes, prefetch): what is shown is the same for everyone.
  static MihrabPerfTier hardwareTier = MihrabPerfTier.balanced;

  /// The hardware class is economical: lighter background work (caches, prefetch).
  static bool get lowResources => hardwareTier == MihrabPerfTier.eco;

  bool get isEco => tier == MihrabPerfTier.eco;
  bool get isBalanced => tier == MihrabPerfTier.balanced;
  bool get isFull => tier == MihrabPerfTier.full;

  /// Tier 1 (Eco): removes `.app-shell::before` pattern layer.
  bool get showPagePattern => !isEco;

  /// Card interior pattern layer (`.card-panel` subtle texture in full/balanced).
  bool get showCardPattern => isFull;

  /// Page pattern opacity: 0.78 in balanced, 1.0 in full, 0.0 in eco.
  double get pagePatternOpacity => switch (tier) {
        MihrabPerfTier.eco => 0.0,
        MihrabPerfTier.balanced => 0.78,
        MihrabPerfTier.full => 1.0,
      };

  /// Tier 1 (Eco): cancels all animations & transitions (`Duration.zero`).
  bool get enableAnimations => !isEco;

  /// Tier 1 & 2 disable continuous `backdrop-filter` blur; only Full enables it.
  bool get enableBackdropBlur => isFull;

  /// Tier 1 (Eco): removes card & dock box-shadows.
  bool get enableShadows => !isEco;

  /// Tier 1 (Eco): removes `.card-panel::after` top ornament line.
  bool get enableCardOrnament => !isEco;

  /// Tier 1 (Eco): disables swipe drag preview & 3D page flip.
  bool get enableSwipePreview => !isEco;

  /// Hardware-matched image cache memory budget (bytes).
  int get imageCacheMaxBytes => switch (hardwareTier) {
        MihrabPerfTier.eco => 30 * 1024 * 1024,
        MihrabPerfTier.balanced => 65 * 1024 * 1024,
        MihrabPerfTier.full => 120 * 1024 * 1024,
      };

  /// Hardware-matched image cache entry cap.
  int get imageCacheMaxEntries => switch (hardwareTier) {
        MihrabPerfTier.eco => 40,
        MihrabPerfTier.balanced => 80,
        MihrabPerfTier.full => 150,
      };

  /// Mushaf: pages kept ready on each side of the current one.
  static int get mushafWindow => switch (hardwareTier) {
        MihrabPerfTier.eco => 1,
        MihrabPerfTier.balanced => 2,
        MihrabPerfTier.full => 3,
      };

  /// Mushaf: the highest pixel ratio a page is rendered at (lower = lighter bitmaps, slightly softer text).
  static double get mushafMaxDpr => switch (hardwareTier) {
        MihrabPerfTier.eco => 1.5,
        MihrabPerfTier.balanced => 2.0,
        MihrabPerfTier.full => 3.0,
      };

  /// Mushaf: hard cap on the memory held by rendered page bitmaps.
  static int get mushafImageBudgetBytes => switch (hardwareTier) {
        MihrabPerfTier.eco => 20 * 1024 * 1024,
        MihrabPerfTier.balanced => 40 * 1024 * 1024,
        MihrabPerfTier.full => 72 * 1024 * 1024,
      };

  /// Mushaf: cached frame (weave) images.
  static int get mushafWeaveCap => switch (hardwareTier) {
        MihrabPerfTier.eco => 1,
        MihrabPerfTier.balanced => 2,
        MihrabPerfTier.full => 3,
      };

  /// PDF rendered-page LRU cap inside BookReaderScreen.
  int get pdfCacheCap => switch (hardwareTier) {
        MihrabPerfTier.eco => 4,
        MihrabPerfTier.balanced => 8,
        MihrabPerfTier.full => 14,
      };

  /// Max devicePixelRatio multiplier for PDF bitmap rendering.
  double get pdfMaxDpr => switch (hardwareTier) {
        MihrabPerfTier.eco => 1.35,
        MihrabPerfTier.balanced => 1.8,
        MihrabPerfTier.full => 2.2,
      };

  /// Proactive adjacent PDF page prefetch offsets.
  List<int> get pdfPrefetchOffsets => switch (hardwareTier) {
        MihrabPerfTier.eco => const [1],
        MihrabPerfTier.balanced => const [1, -1],
        MihrabPerfTier.full => const [1, -1, 2, -2],
      };

  /// Max decode width for large decorative sky/backdrop images.
  int get skyImageCacheWidth => switch (hardwareTier) {
        MihrabPerfTier.eco => 640,
        MihrabPerfTier.balanced => 960,
        MihrabPerfTier.full => 1280,
      };

  /// Scales animation durations cleanly across tiers (0 in eco, 0.85x in balanced, 1x in full).
  Duration duration(Duration fullDuration) {
    if (isEco) return Duration.zero;
    if (isBalanced) {
      return Duration(milliseconds: (fullDuration.inMilliseconds * 0.85).round());
    }
    return fullDuration;
  }

  static const MihrabPerfConfig defaultBalanced =
      MihrabPerfConfig(tier: MihrabPerfTier.balanced, autoSelect: true);

  static MihrabPerfConfig of(BuildContext context) {
    return context.dependOnInheritedWidgetOfExactType<MihrabPerfScope>()?.config ??
        defaultBalanced;
  }

  @override
  bool operator ==(Object other) =>
      other is MihrabPerfConfig && other.tier == tier && other.autoSelect == autoSelect;

  @override
  int get hashCode => Object.hash(tier, autoSelect);
}

class MihrabPerfScope extends InheritedWidget {
  const MihrabPerfScope({
    super.key,
    required this.config,
    required super.child,
  });

  final MihrabPerfConfig config;

  @override
  bool updateShouldNotify(covariant MihrabPerfScope oldWidget) =>
      oldWidget.config != config;
}

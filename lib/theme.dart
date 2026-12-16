// Design tokens for all 7 Mihrab themes (from mihrab-phone/themes/*.json).
// Every theme carries its exact family ('modern'/'classic'), dark & light SVG pattern assets
// (`assets/patterns/<id>-<mode>-{page,card,book}.svg`), hero image filter/tint, ornament line, and shadows.
import 'package:material_ui/material_ui.dart';

import 'perf/performance_mode.dart';

const String kFontUi = 'IBMPlexSansArabic';
const String kFontDisplay = 'Amiri';
const List<String> kFontFallback = [kFontUi, 'Nirmala UI', 'Noto Sans Bengali', 'Segoe UI'];
const String kFontQuran = 'Hafs';

class MihrabThemeSpec {
  const MihrabThemeSpec({
    required this.id,
    required this.family,
    required this.nameAr,
    required this.nameEn,
    required this.light,
    required this.dark,
  });

  final String id;

  /// Matches Capacitor `family`: `'modern'` (6 themes) or `'classic'` (`classic-monochrome`).
  final String family;
  final String nameAr;
  final String nameEn;
  final MihrabPalette light;
  final MihrabPalette dark;

  bool get isModern => family == 'modern';
  bool get isClassic => family == 'classic';

  MihrabPalette paletteFor(Brightness brightness) =>
      brightness == Brightness.dark ? dark : light;
}

class MihrabPalette extends ThemeExtension<MihrabPalette> {
  const MihrabPalette({
    required this.themeId,
    required this.isDark,
    this.isClassic = false,
    required this.bgPrimary,
    required this.bgSecondary,
    required this.bgSurface,
    required this.bgSurfaceElevated,
    required this.textPrimary,
    required this.textSecondary,
    required this.accentPrimary,
    required this.accentSecondary,
    required this.accentDeep,
    required this.accentGlow,
    this.accentGoldGlow = const Color(0x38E5B85B),
    required this.gradientAccentStart,
    required this.gradientAccentEnd,
    required this.onAccent,
    required this.borderSubtle,
    required this.borderStrong,
    required this.ornamentColor,
    required this.heroTintStart,
    required this.heroTintEnd,
    this.heroGrayscale = false,
    this.heroBrightness = 0.82,
    this.heroContrast = 1.06,
    this.heroSaturation = 0.80,
    required this.shadowCardColor,
    required this.shadowActiveGlow,
    required this.page,
    required this.tajweed,
    this.patternSize = 98,
    this.patternSizeCard = 88,
  });

  final String themeId;
  final bool isDark;
  final bool isClassic;

  final Color bgPrimary;
  final Color bgSecondary;
  final Color bgSurface;
  final Color bgSurfaceElevated;
  final Color textPrimary;
  final Color textSecondary;
  final Color accentPrimary;
  final Color accentSecondary;
  final Color accentDeep;
  final Color accentGlow;
  final Color accentGoldGlow;
  final Color gradientAccentStart;
  final Color gradientAccentEnd;
  final Color onAccent;
  final Color borderSubtle;
  final Color borderStrong;
  final Color ornamentColor;
  final Color heroTintStart;
  final Color heroTintEnd;
  final bool heroGrayscale;
  final double heroBrightness;
  final double heroContrast;
  final double heroSaturation;
  final Color shadowCardColor;
  final Color shadowActiveGlow;
  final Color page;
  final List<Color> tajweed;
  final double patternSize;
  final double patternSizeCard;

  // Backwards-compatible aliases
  Color get background => bgPrimary;
  Color get backgroundSecondary => bgSecondary;
  Color get card => bgSurface;
  Color get text => textPrimary;
  Color get textMuted => textSecondary;
  Color get accent => accentPrimary;
  Color get border => borderSubtle;

  String get _modeKey => isDark ? 'dark' : 'light';
  String get bookPatternAsset => 'assets/patterns/$themeId-$_modeKey-book.svg';

  LinearGradient get accentGradient => LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: [gradientAccentStart, gradientAccentEnd],
      );

  LinearGradient get ornamentGradient => LinearGradient(
        colors: [Colors.transparent, ornamentColor, Colors.transparent],
      );

  LinearGradient get heroTintGradient => LinearGradient(
        begin: Alignment.centerLeft,
        end: Alignment.centerRight,
        colors: [heroTintStart, heroTintEnd],
      );

  /// Exact CSS `--hero-image-filter` matrix (`grayscale(1)` for monochrome, brightness/contrast/saturate for modern).
  ColorFilter get heroColorFilter {
    if (heroGrayscale) {
      return const ColorFilter.matrix(<double>[
        0.2126, 0.7152, 0.0722, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
        0.2126, 0.7152, 0.0722, 0, 0,
        0, 0, 0, 1, 0,
      ]);
    }
    final b = heroBrightness;
    final c = heroContrast;
    final s = heroSaturation;
    final lumR = 0.2126, lumG = 0.7152, lumB = 0.0722;
    final sr = (1 - s) * lumR;
    final sg = (1 - s) * lumG;
    final sb = (1 - s) * lumB;
    final scale = b * c;
    final offset = 128.0 * (1.0 - c) * b;
    return ColorFilter.matrix(<double>[
      (sr + s) * scale, sg * scale, sb * scale, 0, offset,
      sr * scale, (sg + s) * scale, sb * scale, 0, offset,
      sr * scale, sg * scale, (sb + s) * scale, 0, offset,
      0, 0, 0, 1, 0,
    ]);
  }

  List<BoxShadow> cardShadows(MihrabPerfConfig perf) {
    if (!perf.enableShadows || isDark) return const [];
    // Crisp low-radius shadow only on Light themes (avoids expensive Gaussian blur passes on mobile OpenGLES GPUs).
    return [
      BoxShadow(
        color: shadowCardColor.withValues(alpha: 0.08),
        blurRadius: 4,
        offset: const Offset(0, 2),
      ),
    ];
  }

  List<BoxShadow> activePrayerShadows(MihrabPerfConfig perf) {
    if (!perf.enableShadows) return const [];
    return [
      BoxShadow(color: accentPrimary.withValues(alpha: 0.55), blurRadius: 0, spreadRadius: 1),
      if (!isClassic)
        BoxShadow(color: shadowActiveGlow, blurRadius: 25, spreadRadius: 0),
    ];
  }

  static const tajweedLight = [
    Color(0xFF0A4D9B),
    Color(0xFF4263EB),
    Color(0xFF15803D),
    Color(0xFF9C36B5),
    Color(0xFF0E7490),
    Color(0xFFC2410C),
    Color(0xFFC92A2A),
  ];

  static const tajweedDark = [
    Color(0xFF5CA4FF),
    Color(0xFF8DA2FB),
    Color(0xFF4ADE80),
    Color(0xFFD884F0),
    Color(0xFF38BDF8),
    Color(0xFFFB923C),
    Color(0xFFF87171),
  ];

  static MihrabPalette of(BuildContext context) {
    return Theme.of(context).extension<MihrabPalette>() ?? mihrabThemes.first.dark;
  }

  @override
  MihrabPalette copyWith({
    String? themeId,
    bool? isDark,
    bool? isClassic,
    Color? bgPrimary,
    Color? bgSecondary,
    Color? bgSurface,
    Color? bgSurfaceElevated,
    Color? textPrimary,
    Color? textSecondary,
    Color? accentPrimary,
    Color? accentSecondary,
    Color? accentDeep,
    Color? accentGlow,
    Color? accentGoldGlow,
    Color? gradientAccentStart,
    Color? gradientAccentEnd,
    Color? onAccent,
    Color? borderSubtle,
    Color? borderStrong,
    Color? ornamentColor,
    Color? heroTintStart,
    Color? heroTintEnd,
    bool? heroGrayscale,
    double? heroBrightness,
    double? heroContrast,
    double? heroSaturation,
    Color? shadowCardColor,
    Color? shadowActiveGlow,
    Color? page,
    List<Color>? tajweed,
    double? patternSize,
    double? patternSizeCard,
  }) {
    return MihrabPalette(
      themeId: themeId ?? this.themeId,
      isDark: isDark ?? this.isDark,
      isClassic: isClassic ?? this.isClassic,
      bgPrimary: bgPrimary ?? this.bgPrimary,
      bgSecondary: bgSecondary ?? this.bgSecondary,
      bgSurface: bgSurface ?? this.bgSurface,
      bgSurfaceElevated: bgSurfaceElevated ?? this.bgSurfaceElevated,
      textPrimary: textPrimary ?? this.textPrimary,
      textSecondary: textSecondary ?? this.textSecondary,
      accentPrimary: accentPrimary ?? this.accentPrimary,
      accentSecondary: accentSecondary ?? this.accentSecondary,
      accentDeep: accentDeep ?? this.accentDeep,
      accentGlow: accentGlow ?? this.accentGlow,
      accentGoldGlow: accentGoldGlow ?? this.accentGoldGlow,
      gradientAccentStart: gradientAccentStart ?? this.gradientAccentStart,
      gradientAccentEnd: gradientAccentEnd ?? this.gradientAccentEnd,
      onAccent: onAccent ?? this.onAccent,
      borderSubtle: borderSubtle ?? this.borderSubtle,
      borderStrong: borderStrong ?? this.borderStrong,
      ornamentColor: ornamentColor ?? this.ornamentColor,
      heroTintStart: heroTintStart ?? this.heroTintStart,
      heroTintEnd: heroTintEnd ?? this.heroTintEnd,
      heroGrayscale: heroGrayscale ?? this.heroGrayscale,
      heroBrightness: heroBrightness ?? this.heroBrightness,
      heroContrast: heroContrast ?? this.heroContrast,
      heroSaturation: heroSaturation ?? this.heroSaturation,
      shadowCardColor: shadowCardColor ?? this.shadowCardColor,
      shadowActiveGlow: shadowActiveGlow ?? this.shadowActiveGlow,
      page: page ?? this.page,
      tajweed: tajweed ?? this.tajweed,
      patternSize: patternSize ?? this.patternSize,
      patternSizeCard: patternSizeCard ?? this.patternSizeCard,
    );
  }

  @override
  MihrabPalette lerp(covariant ThemeExtension<MihrabPalette>? other, double t) {
    if (other is! MihrabPalette) return this;
    return MihrabPalette(
      themeId: t < 0.5 ? themeId : other.themeId,
      isDark: t < 0.5 ? isDark : other.isDark,
      isClassic: t < 0.5 ? isClassic : other.isClassic,
      bgPrimary: Color.lerp(bgPrimary, other.bgPrimary, t)!,
      bgSecondary: Color.lerp(bgSecondary, other.bgSecondary, t)!,
      bgSurface: Color.lerp(bgSurface, other.bgSurface, t)!,
      bgSurfaceElevated: Color.lerp(bgSurfaceElevated, other.bgSurfaceElevated, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      accentPrimary: Color.lerp(accentPrimary, other.accentPrimary, t)!,
      accentSecondary: Color.lerp(accentSecondary, other.accentSecondary, t)!,
      accentDeep: Color.lerp(accentDeep, other.accentDeep, t)!,
      accentGlow: Color.lerp(accentGlow, other.accentGlow, t)!,
      accentGoldGlow: Color.lerp(accentGoldGlow, other.accentGoldGlow, t)!,
      gradientAccentStart: Color.lerp(gradientAccentStart, other.gradientAccentStart, t)!,
      gradientAccentEnd: Color.lerp(gradientAccentEnd, other.gradientAccentEnd, t)!,
      onAccent: Color.lerp(onAccent, other.onAccent, t)!,
      borderSubtle: Color.lerp(borderSubtle, other.borderSubtle, t)!,
      borderStrong: Color.lerp(borderStrong, other.borderStrong, t)!,
      ornamentColor: Color.lerp(ornamentColor, other.ornamentColor, t)!,
      heroTintStart: Color.lerp(heroTintStart, other.heroTintStart, t)!,
      heroTintEnd: Color.lerp(heroTintEnd, other.heroTintEnd, t)!,
      heroGrayscale: t < 0.5 ? heroGrayscale : other.heroGrayscale,
      heroBrightness: heroBrightness + (other.heroBrightness - heroBrightness) * t,
      heroContrast: heroContrast + (other.heroContrast - heroContrast) * t,
      heroSaturation: heroSaturation + (other.heroSaturation - heroSaturation) * t,
      shadowCardColor: Color.lerp(shadowCardColor, other.shadowCardColor, t)!,
      shadowActiveGlow: Color.lerp(shadowActiveGlow, other.shadowActiveGlow, t)!,
      page: Color.lerp(page, other.page, t)!,
      tajweed: [
        for (var i = 0; i < tajweed.length; i++) Color.lerp(tajweed[i], other.tajweed[i], t)!,
      ],
      patternSize: patternSize,
      patternSizeCard: patternSizeCard,
    );
  }
}

const String defaultMihrabThemeId = 'emerald-sanctuary';
const String classicMihrabThemeId = 'classic-monochrome';

/// All 7 authentic Mihrab themes in exact Capacitor order:
/// 6 modern themes (emerald, sapphire, sand, copper, dusk, amber) + classic-monochrome.
const List<MihrabThemeSpec> mihrabThemes = [
  MihrabThemeSpec(
    id: 'emerald-sanctuary',
    family: 'modern',
    nameAr: 'محراب الزمرد',
    nameEn: 'Emerald Sanctuary',
    light: MihrabPalette(
      themeId: 'emerald-sanctuary',
      isDark: false,
      bgPrimary: Color(0xFFD6EADB),
      bgSecondary: Color(0xFFC6E2CE),
      bgSurface: Color(0xF0EBF8EE),
      bgSurfaceElevated: Color(0xF7F2FCF4),
      textPrimary: Color(0xFF163929),
      textSecondary: Color(0xFF3E6553),
      accentPrimary: Color(0xFF146041),
      accentSecondary: Color(0xFF0E4B32),
      accentDeep: Color(0xFF0A3925),
      accentGlow: Color(0x2E146041),
      gradientAccentStart: Color(0xFF146041),
      gradientAccentEnd: Color(0xFF0D4A31),
      onAccent: Color(0xFFFFFFFF),
      borderSubtle: Color(0x45146041),
      borderStrong: Color(0x8C146041),
      ornamentColor: Color(0xFF146041),
      heroTintStart: Color(0x3DD6EADB),
      heroTintEnd: Color(0xADF2FCF4),
      heroBrightness: 1.03,
      heroContrast: 0.96,
      heroSaturation: 0.76,
      shadowCardColor: Color(0x61163929),
      shadowActiveGlow: Color(0x38146041),
      page: Color(0xFFFDFBF6),
      tajweed: MihrabPalette.tajweedLight,
    ),
    dark: MihrabPalette(
      themeId: 'emerald-sanctuary',
      isDark: true,
      bgPrimary: Color(0xFF071913),
      bgSecondary: Color(0xFF0E261E),
      bgSurface: Color(0xF015332A),
      bgSurfaceElevated: Color(0xF7193A30),
      textPrimary: Color(0xFFEAF7F0),
      textSecondary: Color(0xFFA2C7B7),
      accentPrimary: Color(0xFF7FD8AB),
      accentSecondary: Color(0xFFB3E8CD),
      accentDeep: Color(0xFF1E6648),
      accentGlow: Color(0x2E7FD8AB),
      gradientAccentStart: Color(0xFF7FD8AB),
      gradientAccentEnd: Color(0xFF5DC491),
      onAccent: Color(0xFF082218),
      borderSubtle: Color(0x457FD8AB),
      borderStrong: Color(0x8C7FD8AB),
      ornamentColor: Color(0xFF7FD8AB),
      heroTintStart: Color(0x3D071913),
      heroTintEnd: Color(0xAD193A30),
      heroBrightness: 0.82,
      heroContrast: 1.06,
      heroSaturation: 0.80,
      shadowCardColor: Color(0x61000000),
      shadowActiveGlow: Color(0x387FD8AB),
      page: Color(0xFF0C1D16),
      tajweed: MihrabPalette.tajweedDark,
    ),
  ),
  MihrabThemeSpec(
    id: 'royal-sapphire',
    family: 'modern',
    nameAr: 'ياقوت المسجد',
    nameEn: 'Royal Sapphire',
    light: MihrabPalette(
      themeId: 'royal-sapphire',
      isDark: false,
      bgPrimary: Color(0xFFDCECFF),
      bgSecondary: Color(0xFFCDE1FA),
      bgSurface: Color(0xF0F1F7FF),
      bgSurfaceElevated: Color(0xF7F8FCFF),
      textPrimary: Color(0xFF163454),
      textSecondary: Color(0xFF436386),
      accentPrimary: Color(0xFF174E90),
      accentSecondary: Color(0xFF134077),
      accentDeep: Color(0xFF0E325F),
      accentGlow: Color(0x2E174E90),
      gradientAccentStart: Color(0xFF174E90),
      gradientAccentEnd: Color(0xFF113E75),
      onAccent: Color(0xFFFFFFFF),
      borderSubtle: Color(0x45174E90),
      borderStrong: Color(0x8C174E90),
      ornamentColor: Color(0xFF174E90),
      heroTintStart: Color(0x3DDCECFF),
      heroTintEnd: Color(0xADF8FCFF),
      heroBrightness: 1.03,
      heroContrast: 0.96,
      heroSaturation: 0.78,
      shadowCardColor: Color(0x61163454),
      shadowActiveGlow: Color(0x38174E90),
      page: Color(0xFFFAFBFD),
      tajweed: MihrabPalette.tajweedLight,
    ),
    dark: MihrabPalette(
      themeId: 'royal-sapphire',
      isDark: true,
      bgPrimary: Color(0xFF10172F),
      bgSecondary: Color(0xFF182241),
      bgSurface: Color(0xF0222E52),
      bgSurfaceElevated: Color(0xF72A375C),
      textPrimary: Color(0xFFF1F4FF),
      textSecondary: Color(0xFFB2C0E1),
      accentPrimary: Color(0xFFAEBEFF),
      accentSecondary: Color(0xFFD0D9FF),
      accentDeep: Color(0xFF283E78),
      accentGlow: Color(0x2EAEBEFF),
      gradientAccentStart: Color(0xFFAEBEFF),
      gradientAccentEnd: Color(0xFF8CA2F5),
      onAccent: Color(0xFF18234A),
      borderSubtle: Color(0x45AEBEFF),
      borderStrong: Color(0x8CAEBEFF),
      ornamentColor: Color(0xFFAEBEFF),
      heroTintStart: Color(0x3D10172F),
      heroTintEnd: Color(0xAD2A375C),
      heroBrightness: 0.82,
      heroContrast: 1.06,
      heroSaturation: 0.82,
      shadowCardColor: Color(0x61000000),
      shadowActiveGlow: Color(0x38AEBEFF),
      page: Color(0xFF121A31),
      tajweed: MihrabPalette.tajweedDark,
    ),
  ),
  MihrabThemeSpec(
    id: 'andalusian-sand',
    family: 'modern',
    nameAr: 'رمال الأندلس',
    nameEn: 'Andalusian Sand',
    light: MihrabPalette(
      themeId: 'andalusian-sand',
      isDark: false,
      bgPrimary: Color(0xFFF5DDC9),
      bgSecondary: Color(0xFFEFCDB1),
      bgSurface: Color(0xF0FFF0E2),
      bgSurfaceElevated: Color(0xF7FFF5EC),
      textPrimary: Color(0xFF482514),
      textSecondary: Color(0xFF774B35),
      accentPrimary: Color(0xFF963D19),
      accentSecondary: Color(0xFF813517),
      accentDeep: Color(0xFF6B280D),
      accentGlow: Color(0x2E963D19),
      gradientAccentStart: Color(0xFF963D19),
      gradientAccentEnd: Color(0xFF7A2F11),
      onAccent: Color(0xFFFFFFFF),
      borderSubtle: Color(0x45963D19),
      borderStrong: Color(0x8C963D19),
      ornamentColor: Color(0xFF963D19),
      heroTintStart: Color(0x3DF5DDC9),
      heroTintEnd: Color(0xADFFF5EC),
      heroBrightness: 1.03,
      heroContrast: 0.96,
      heroSaturation: 0.78,
      shadowCardColor: Color(0x61482514),
      shadowActiveGlow: Color(0x38963D19),
      page: Color(0xFFFFFBF4),
      tajweed: MihrabPalette.tajweedLight,
    ),
    dark: MihrabPalette(
      themeId: 'andalusian-sand',
      isDark: true,
      bgPrimary: Color(0xFF21130E),
      bgSecondary: Color(0xFF321C13),
      bgSurface: Color(0xF03E2419),
      bgSurfaceElevated: Color(0xF74A2C20),
      textPrimary: Color(0xFFFFF1E5),
      textSecondary: Color(0xFFDDAD93),
      accentPrimary: Color(0xFFF2A276),
      accentSecondary: Color(0xFFFFD1AE),
      accentDeep: Color(0xFF7A3A1E),
      accentGlow: Color(0x2EF2A276),
      gradientAccentStart: Color(0xFFF2A276),
      gradientAccentEnd: Color(0xFFDC8758),
      onAccent: Color(0xFF34190B),
      borderSubtle: Color(0x45F2A276),
      borderStrong: Color(0x8CF2A276),
      ornamentColor: Color(0xFFF2A276),
      heroTintStart: Color(0x3D21130E),
      heroTintEnd: Color(0xAD4A2C20),
      heroBrightness: 0.82,
      heroContrast: 1.05,
      heroSaturation: 0.80,
      shadowCardColor: Color(0x61000000),
      shadowActiveGlow: Color(0x38F2A276),
      page: Color(0xFF1E130E),
      tajweed: MihrabPalette.tajweedDark,
    ),
  ),
  MihrabThemeSpec(
    id: 'copper-courtyard',
    family: 'modern',
    nameAr: 'فناء النحاس',
    nameEn: 'Copper Courtyard',
    light: MihrabPalette(
      themeId: 'copper-courtyard',
      isDark: false,
      bgPrimary: Color(0xFFF4E6D9),
      bgSecondary: Color(0xFFEAD7C6),
      bgSurface: Color(0xF5FFF6EE),
      bgSurfaceElevated: Color(0xFAFFFBF7),
      textPrimary: Color(0xFF43271E),
      textSecondary: Color(0xFF695045),
      accentPrimary: Color(0xFF933D25),
      accentSecondary: Color(0xFF813924),
      accentDeep: Color(0xFF6B2A18),
      accentGlow: Color(0x29933D25),
      gradientAccentStart: Color(0xFF933D25),
      gradientAccentEnd: Color(0xFF772E1A),
      onAccent: Color(0xFFFFFFFF),
      borderSubtle: Color(0x40933D25),
      borderStrong: Color(0x80933D25),
      ornamentColor: Color(0xFF933D25),
      heroTintStart: Color(0x33F4E6D9),
      heroTintEnd: Color(0xCCFFFBF7),
      heroBrightness: 1.03,
      heroContrast: 0.96,
      heroSaturation: 0.76,
      shadowCardColor: Color(0x52000000),
      shadowActiveGlow: Color(0x30933D25),
      page: Color(0xFFFFFBF6),
      tajweed: MihrabPalette.tajweedLight,
    ),
    dark: MihrabPalette(
      themeId: 'copper-courtyard',
      isDark: true,
      bgPrimary: Color(0xFF251E19),
      bgSecondary: Color(0xFF322820),
      bgSurface: Color(0xF5382C24),
      bgSurfaceElevated: Color(0xFA45362C),
      textPrimary: Color(0xFFFFF2E7),
      textSecondary: Color(0xFFE0C6B3),
      accentPrimary: Color(0xFFF2AB7A),
      accentSecondary: Color(0xFFFFD0A6),
      accentDeep: Color(0xFF774325),
      accentGlow: Color(0x29F2AB7A),
      gradientAccentStart: Color(0xFFF2AB7A),
      gradientAccentEnd: Color(0xFFFFD0A6),
      onAccent: Color(0xFF28170F),
      borderSubtle: Color(0x40F2AB7A),
      borderStrong: Color(0x80F2AB7A),
      ornamentColor: Color(0xFFF2AB7A),
      heroTintStart: Color(0x33251E19),
      heroTintEnd: Color(0xCC45362C),
      heroBrightness: 0.82,
      heroContrast: 1.06,
      heroSaturation: 0.80,
      shadowCardColor: Color(0x52000000),
      shadowActiveGlow: Color(0x30F2AB7A),
      page: Color(0xFF221A15),
      tajweed: MihrabPalette.tajweedDark,
    ),
  ),
  MihrabThemeSpec(
    id: 'dusk-atelier',
    family: 'modern',
    nameAr: 'مرسم الغسق',
    nameEn: 'Dusk Atelier',
    light: MihrabPalette(
      themeId: 'dusk-atelier',
      isDark: false,
      bgPrimary: Color(0xFFEEE7F8),
      bgSecondary: Color(0xFFE1D6F3),
      bgSurface: Color(0xF5FBF6FF),
      bgSurfaceElevated: Color(0xFAFFFBFF),
      textPrimary: Color(0xFF332645),
      textSecondary: Color(0xFF5D4D74),
      accentPrimary: Color(0xFF633C92),
      accentSecondary: Color(0xFF583A7E),
      accentDeep: Color(0xFF47296B),
      accentGlow: Color(0x29633C92),
      gradientAccentStart: Color(0xFF633C92),
      gradientAccentEnd: Color(0xFF4D2D75),
      onAccent: Color(0xFFFFFFFF),
      borderSubtle: Color(0x40633C92),
      borderStrong: Color(0x80633C92),
      ornamentColor: Color(0xFF633C92),
      heroTintStart: Color(0x33EEE7F8),
      heroTintEnd: Color(0xCCFFFBFF),
      heroBrightness: 1.03,
      heroContrast: 0.96,
      heroSaturation: 0.76,
      shadowCardColor: Color(0x52000000),
      shadowActiveGlow: Color(0x30633C92),
      page: Color(0xFFFDFAFF),
      tajweed: MihrabPalette.tajweedLight,
    ),
    dark: MihrabPalette(
      themeId: 'dusk-atelier',
      isDark: true,
      bgPrimary: Color(0xFF1B1728),
      bgSecondary: Color(0xFF262038),
      bgSurface: Color(0xF5302844),
      bgSurfaceElevated: Color(0xFA3A3050),
      textPrimary: Color(0xFFF6F1FC),
      textSecondary: Color(0xFFC8BCE0),
      accentPrimary: Color(0xFFD6B4FF),
      accentSecondary: Color(0xFFE6D2FF),
      accentDeep: Color(0xFF583882),
      accentGlow: Color(0x29D6B4FF),
      gradientAccentStart: Color(0xFFD6B4FF),
      gradientAccentEnd: Color(0xFFBA91F2),
      onAccent: Color(0xFF1B1728),
      borderSubtle: Color(0x40D6B4FF),
      borderStrong: Color(0x80D6B4FF),
      ornamentColor: Color(0xFFD6B4FF),
      heroTintStart: Color(0x331B1728),
      heroTintEnd: Color(0xCC3A3050),
      heroBrightness: 0.82,
      heroContrast: 1.06,
      heroSaturation: 0.80,
      shadowCardColor: Color(0x52000000),
      shadowActiveGlow: Color(0x30D6B4FF),
      page: Color(0xFF191525),
      tajweed: MihrabPalette.tajweedDark,
    ),
  ),
  MihrabThemeSpec(
    id: 'amber-gold',
    family: 'modern',
    nameAr: 'ذهب العنبر',
    nameEn: 'Amber Gold',
    light: MihrabPalette(
      themeId: 'amber-gold',
      isDark: false,
      bgPrimary: Color(0xFFF0E5B5),
      bgSecondary: Color(0xFFE7D89B),
      bgSurface: Color(0xF0FCF3CE),
      bgSurfaceElevated: Color(0xF7FFF9E0),
      textPrimary: Color(0xFF413304),
      textSecondary: Color(0xFF6B581A),
      accentPrimary: Color(0xFF735100),
      accentSecondary: Color(0xFF614500),
      accentDeep: Color(0xFF4F3800),
      accentGlow: Color(0x2E735100),
      gradientAccentStart: Color(0xFF735100),
      gradientAccentEnd: Color(0xFF5B3F00),
      onAccent: Color(0xFFFFFFFF),
      borderSubtle: Color(0x45735100),
      borderStrong: Color(0x8C735100),
      ornamentColor: Color(0xFF735100),
      heroTintStart: Color(0x3DF0E5B5),
      heroTintEnd: Color(0xADFFF9E0),
      heroBrightness: 1.03,
      heroContrast: 0.96,
      heroSaturation: 0.78,
      shadowCardColor: Color(0x61413304),
      shadowActiveGlow: Color(0x38735100),
      page: Color(0xFFFFFCF0),
      tajweed: MihrabPalette.tajweedLight,
    ),
    dark: MihrabPalette(
      themeId: 'amber-gold',
      isDark: true,
      bgPrimary: Color(0xFF21170F),
      bgSecondary: Color(0xFF302216),
      bgSurface: Color(0xF03D2B1C),
      bgSurfaceElevated: Color(0xF7493321),
      textPrimary: Color(0xFFFDF2DF),
      textSecondary: Color(0xFFD7BC98),
      accentPrimary: Color(0xFFEFBB62),
      accentSecondary: Color(0xFFF8D69B),
      accentDeep: Color(0xFF7B571D),
      accentGlow: Color(0x2EEFBB62),
      gradientAccentStart: Color(0xFFEFBB62),
      gradientAccentEnd: Color(0xFFD9A043),
      onAccent: Color(0xFF2D1D08),
      borderSubtle: Color(0x45EFBB62),
      borderStrong: Color(0x8CEFBB62),
      ornamentColor: Color(0xFFEFBB62),
      heroTintStart: Color(0x3D21170F),
      heroTintEnd: Color(0xAD493321),
      heroBrightness: 0.82,
      heroContrast: 1.06,
      heroSaturation: 0.82,
      shadowCardColor: Color(0x61000000),
      shadowActiveGlow: Color(0x38EFBB62),
      page: Color(0xFF1F160E),
      tajweed: MihrabPalette.tajweedDark,
    ),
  ),
  MihrabThemeSpec(
    id: 'classic-monochrome',
    family: 'classic',
    nameAr: 'كلاسيكي أحادي',
    nameEn: 'Classic Monochrome',
    light: MihrabPalette(
      themeId: 'classic-monochrome',
      isDark: false,
      isClassic: true,
      bgPrimary: Color(0xFFF3F3F3),
      bgSecondary: Color(0xFFE7E7E7),
      bgSurface: Color(0xF5FCFCFC),
      bgSurfaceElevated: Color(0xFAFFFFFF),
      textPrimary: Color(0xFF1C1C1C),
      textSecondary: Color(0xFF5A5A5A),
      accentPrimary: Color(0xFF353535),
      accentSecondary: Color(0xFF4D4D4D),
      accentDeep: Color(0xFF1A1A1A),
      accentGlow: Color(0x29353535),
      gradientAccentStart: Color(0xFF353535),
      gradientAccentEnd: Color(0xFF1F1F1F),
      onAccent: Color(0xFFFFFFFF),
      borderSubtle: Color(0x40353535),
      borderStrong: Color(0x80353535),
      ornamentColor: Color(0xFF353535),
      heroTintStart: Color(0x33F3F3F3),
      heroTintEnd: Color(0xCCFFFFFF),
      heroGrayscale: true,
      shadowCardColor: Color(0x52000000),
      shadowActiveGlow: Color(0x30353535),
      page: Color(0xFFFFFFFF),
      tajweed: MihrabPalette.tajweedLight,
    ),
    dark: MihrabPalette(
      themeId: 'classic-monochrome',
      isDark: true,
      isClassic: true,
      bgPrimary: Color(0xFF171717),
      bgSecondary: Color(0xFF202020),
      bgSurface: Color(0xF5252525),
      bgSurfaceElevated: Color(0xFA303030),
      textPrimary: Color(0xFFF5F5F5),
      textSecondary: Color(0xFFC6C6C6),
      accentPrimary: Color(0xFFE2E2E2),
      accentSecondary: Color(0xFFCCCCCC),
      accentDeep: Color(0xFF444444),
      accentGlow: Color(0x29E2E2E2),
      gradientAccentStart: Color(0xFFE2E2E2),
      gradientAccentEnd: Color(0xFFC4C4C4),
      onAccent: Color(0xFF171717),
      borderSubtle: Color(0x40E2E2E2),
      borderStrong: Color(0x80E2E2E2),
      ornamentColor: Color(0xFFE2E2E2),
      heroTintStart: Color(0x33171717),
      heroTintEnd: Color(0xCC303030),
      heroGrayscale: true,
      shadowCardColor: Color(0x52000000),
      shadowActiveGlow: Color(0x30E2E2E2),
      page: Color(0xFF141414),
      tajweed: MihrabPalette.tajweedDark,
    ),
  ),
];

/// The 6 modern themes shown in the Appearance theme picker (in exact Capacitor order).
List<MihrabThemeSpec> get mihrabModernThemes =>
    mihrabThemes.where((t) => t.isModern).toList(growable: false);

MihrabThemeSpec mihrabThemeSpecById(String? id) {
  if (id == null || id.isEmpty) return mihrabThemes.first;
  for (final t in mihrabThemes) {
    if (t.id == id) return t;
  }
  return mihrabThemes.first;
}

TextStyle mihrabDisplayStyle(
  BuildContext context, {
  double fontSize = 19,
  FontWeight fontWeight = FontWeight.w700,
  Color? color,
  double? height,
}) {
  return TextStyle(
    fontFamily: kFontDisplay,
    fontFamilyFallback: kFontFallback,
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color ?? MihrabPalette.of(context).textPrimary,
    height: height,
  );
}

ThemeData mihrabTheme(
  Brightness brightness, {
  String themeId = defaultMihrabThemeId,
}) {
  final spec = mihrabThemeSpecById(themeId);
  final p = spec.paletteFor(brightness);
  final dark = brightness == Brightness.dark;

  final scheme = ColorScheme(
    brightness: brightness,
    primary: p.accentPrimary,
    onPrimary: p.onAccent,
    secondary: p.accentSecondary,
    onSecondary: p.onAccent,
    error: dark ? const Color(0xFFF87171) : const Color(0xFFB91C1C),
    onError: Colors.white,
    surface: p.bgSurface,
    onSurface: p.textPrimary,
    surfaceContainerLowest: p.bgPrimary,
    surfaceContainerLow: p.bgSecondary,
    surfaceContainer: p.bgSurface,
    surfaceContainerHigh: p.bgSurfaceElevated,
    surfaceContainerHighest: p.bgSurfaceElevated,
    outline: p.borderSubtle,
    outlineVariant: p.borderStrong,
  );

  final baseText = (dark ? Typography.whiteMountainView : Typography.blackMountainView).apply(
    fontFamily: kFontUi,
    fontFamilyFallback: kFontFallback,
    bodyColor: p.textPrimary,
    displayColor: p.textPrimary,
  );

  return ThemeData(
    useMaterial3: true,
    brightness: brightness,
    fontFamily: kFontUi,
    fontFamilyFallback: kFontFallback,
    textTheme: baseText,
    colorScheme: scheme,
    scaffoldBackgroundColor: p.bgPrimary,
    canvasColor: p.bgPrimary,
    dividerColor: p.borderSubtle,
    appBarTheme: AppBarTheme(
      backgroundColor: Colors.transparent,
      foregroundColor: p.textPrimary,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      centerTitle: false,
      titleTextStyle: TextStyle(
        fontFamily: kFontUi,
        fontFamilyFallback: kFontFallback,
        color: p.textPrimary,
        fontSize: 17,
        fontWeight: FontWeight.w700,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: p.bgSecondary,
      surfaceTintColor: Colors.transparent,
      indicatorColor: p.accentPrimary,
      labelTextStyle: WidgetStateProperty.resolveWith((states) {
        final selected = states.contains(WidgetState.selected);
        return TextStyle(
          fontFamily: kFontUi,
          fontSize: 10,
          fontWeight: FontWeight.w600,
          color: selected ? p.onAccent : p.textSecondary,
        );
      }),
    ),
    navigationRailTheme: NavigationRailThemeData(
      backgroundColor: p.bgSecondary,
      indicatorColor: p.accentPrimary.withValues(alpha: 0.2),
      selectedIconTheme: IconThemeData(color: p.accentPrimary),
      unselectedIconTheme: IconThemeData(color: p.textSecondary),
    ),
    dialogTheme: DialogThemeData(
      backgroundColor: p.bgSurfaceElevated,
      surfaceTintColor: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(22),
        side: BorderSide(color: p.accentPrimary.withValues(alpha: 0.49)),
      ),
    ),
    inputDecorationTheme: InputDecorationTheme(
      filled: true,
      fillColor: p.bgPrimary,
      contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      hintStyle: TextStyle(fontFamily: kFontUi, color: p.textSecondary, fontSize: 13),
      labelStyle: TextStyle(fontFamily: kFontUi, color: p.textSecondary, fontSize: 13),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.borderSubtle),
      ),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.borderSubtle),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: p.accentPrimary, width: 1.5),
      ),
    ),
    filledButtonTheme: FilledButtonThemeData(
      style: FilledButton.styleFrom(
        backgroundColor: p.accentPrimary,
        foregroundColor: p.onAccent,
        textStyle: const TextStyle(fontFamily: kFontUi, fontFamilyFallback: kFontFallback, fontWeight: FontWeight.w700, fontSize: 13),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 11),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
        foregroundColor: p.textPrimary,
        backgroundColor: p.bgSecondary,
        textStyle: const TextStyle(fontFamily: kFontUi, fontFamilyFallback: kFontFallback, fontWeight: FontWeight.w600, fontSize: 12),
        side: BorderSide(color: p.borderSubtle),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      ),
    ),
    extensions: [p],
  );
}

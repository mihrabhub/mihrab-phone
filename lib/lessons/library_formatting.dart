// Formatting, accurate Arabic plural grammar, and theme-aware palette helpers for "مكتبة السماع".
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';

/// Formats milliseconds as `MM:SS` or `H:MM:SS`.
String formatClock(int ms) {
  final totalSec = (ms / 1000).floor().clamp(0, 359999);
  final h = totalSec ~/ 3600;
  final m = (totalSec % 3600) ~/ 60;
  final s = totalSec % 60;
  String two(int n) => n.toString().padLeft(2, '0');
  return h > 0 ? '$h:${two(m)}:${two(s)}' : '${two(m)}:${two(s)}';
}

/// Accurate Arabic pluralization for lessons ("درس"):
/// 0 -> لا دروس | 1 -> درس واحد | 2 -> درسان | 3..10 -> X دروس | 11..99 -> X درسًا | 100 -> 100 درس
/// Modulo-100 rules apply above 100 (e.g. 103..110 -> دروس، 111..199 -> درسًا، 101/102/200 -> درس).
String formatLessonsCount(BuildContext context, int count) {
  final i18n = MihrabI18n.of(context);
  if (i18n.language.code != 'ar') {
    return count == 1 ? '1 lesson' : '$count lessons';
  }
  return formatArabicPlural(
    count,
    zero: 'لا دروس',
    one: 'درس واحد',
    two: 'درسان',
    few: 'دروس',
    many: 'درسًا',
    other: 'درس',
  );
}

/// Accurate Arabic pluralization for series / books ("شرح").
String formatSeriesCount(BuildContext context, int count) {
  final i18n = MihrabI18n.of(context);
  if (i18n.language.code != 'ar') {
    return count == 1 ? '1 series' : '$count series';
  }
  return formatArabicPlural(
    count,
    zero: 'لا شروح',
    one: 'شرح واحد',
    two: 'شرحان',
    few: 'شروح',
    many: 'شرحًا',
    other: 'شرح',
  );
}

/// Accurate Arabic pluralization for readable books ("كتاب").
String formatBooksCount(BuildContext context, int count) {
  final i18n = MihrabI18n.of(context);
  if (i18n.language.code != 'ar') {
    return count == 1 ? '1 book' : '$count books';
  }
  return formatArabicPlural(
    count,
    zero: 'لا كتب',
    one: 'كتاب واحد',
    two: 'كتابان',
    few: 'كتب',
    many: 'كتابًا',
    other: 'كتاب',
  );
}

/// Accurate Arabic pluralization for bookmarks / notes ("فائدة").
String formatNotesCount(BuildContext context, int count) {
  final i18n = MihrabI18n.of(context);
  if (i18n.language.code != 'ar') {
    return count == 1 ? '1 note' : '$count notes';
  }
  return formatArabicPlural(
    count,
    zero: 'لا فوائد',
    one: 'فائدة واحدة',
    two: 'فائدتان',
    few: 'فوائد',
    many: 'فائدة',
    other: 'فائدة',
  );
}

/// Pure Arabic plural helper (exported for unit testing).
String formatArabicPlural(
  int count, {
  required String zero,
  required String one,
  required String two,
  required String few,
  required String many,
  required String other,
}) {
  if (count <= 0) return zero;
  if (count == 1) return one;
  if (count == 2) return two;
  final mod100 = count % 100;
  if (mod100 >= 3 && mod100 <= 10) return '$count $few';
  if (mod100 >= 11 && mod100 <= 99) return '$count $many';
  return '$count $other';
}

/// Formats minutes cleanly without ugly `≈` symbols (e.g., "نحو 23 س 23 د" or "25 د").
String formatDurationSmart(BuildContext context, int minutes, {bool approx = false}) {
  final i18n = MihrabI18n.of(context);
  final clamped = minutes < 1 ? 1 : minutes;
  final String core;
  if (clamped >= 60) {
    final h = clamped ~/ 60;
    final r = clamped % 60;
    core = r == 0 ? i18n.tf('{h} س', '{h}h', {'h': h}) : i18n.tf('{h} س {r} د', '{h}h {r}m', {'h': h, 'r': r});
  } else {
    core = i18n.tf('{clamped} د', '{clamped} min', {'clamped': clamped});
  }
  if (!approx) return core;
  return i18n.tParams('libraryformatting.Core2199236', {'core': '${core}'}, 'نحو {core}', '~{core}');
}

/// Byte sizes always in English units, scaled so the number stays small: 98 B, 162.7 KB, 8.11 MB, 1.2 GB.
String formatSizeBytes(num bytes) {
  const units = ['B', 'KB', 'MB', 'GB', 'TB'];
  var v = bytes.toDouble();
  if (v < 0) v = 0;
  var u = 0;
  while (v >= 1024 && u < units.length - 1) {
    v /= 1024;
    u++;
  }
  final digits = u == 0 ? 0 : (v < 10 ? 2 : (v < 100 ? 1 : 0));
  return '${v.toStringAsFixed(digits)} ${units[u]}';
}

/// Megabytes, shown with the same auto-scaled English units.
String formatMb(BuildContext context, double mb) => formatSizeBytes(mb * 1024 * 1024);

/// Byte sizes with auto-scaled English units.
String formatBytes(BuildContext context, int bytes) => formatSizeBytes(bytes);

/// Harmonious manuscript cover & badge color for each Islamic discipline,
/// tuned for Dark, Light, and Classic Monochrome themes.
Color fieldAccentColor(BuildContext context, String field) {
  final p = MihrabPalette.of(context);
  if (p.isClassic) {
    // Classic monochrome stays authentically ink-and-slate across fields.
    const shadesDark = {
      'aqeedah': Color(0xFF2B2F33),
      'fiqh': Color(0xFF34322E),
      'hadith': Color(0xFF282D34),
      'quran': Color(0xFF26302B),
      'arabic': Color(0xFF302B33),
      'seerah': Color(0xFF342B2B),
      'general': Color(0xFF2E2E2E),
    };
    const shadesLight = {
      'aqeedah': Color(0xFF393E44),
      'fiqh': Color(0xFF47443E),
      'hadith': Color(0xFF343B44),
      'quran': Color(0xFF334039),
      'arabic': Color(0xFF413A45),
      'seerah': Color(0xFF473A3A),
      'general': Color(0xFF3F3F3F),
    };
    return (p.isDark ? shadesDark : shadesLight)[field] ??
        (p.isDark ? const Color(0xFF2E2E2E) : const Color(0xFF3F3F3F));
  }

  // Deep jewel/leather manuscript tones that feel authentic & dignified on all 6 modern themes.
  const hues = {
    'aqeedah': 164.0, // Deep emerald
    'fiqh': 26.0,     // Burnished cedar / leather
    'hadith': 210.0,  // Sapphire slate
    'quran': 142.0,   // Medina olive-green
    'arabic': 268.0,  // Royal indigo-plum
    'seerah': 352.0,  // Deep Damascus burgundy
    'general': 42.0,  // Antique bronze-gold
  };
  final hue = hues[field] ?? 42.0;
  return HSLColor.fromAHSL(
    1.0,
    hue,
    p.isDark ? 0.40 : 0.44,
    p.isDark ? 0.25 : 0.34,
  ).toColor();
}

/// Lighter metallic foil/trim accent paired with a book cover's base color.
Color fieldFoilColor(BuildContext context, Color base) {
  final p = MihrabPalette.of(context);
  if (p.isClassic) {
    return p.isDark ? const Color(0xFFD6D6D6) : const Color(0xFFEBEBEB);
  }
  return Color.lerp(p.accentPrimary, const Color(0xFFF3DFA2), 0.45)!;
}

/// Extracts a concise calligraphic emblem text from a scholar's short name.
String scholarEmblemText(String shortName) {
  final clean = shortName.trim();
  if (clean.isEmpty) return 'ع';
  final words = clean.split(RegExp(r'\s+'));
  if (words.length <= 2) return clean;
  return '${words[0]} ${words[1]}';
}

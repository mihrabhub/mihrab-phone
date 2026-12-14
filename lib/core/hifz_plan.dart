// Memorization plan helpers (phone-only `wirdPlan`): surah size classes by letter count, the guided random
// surah pick, and page lookups for juz / hizb / surah starts in the riwaya's mushaf.
import 'dart:math' as math;

import '../screens/mushaf_engine.dart';

/// Surahs under 1000 letters (Hafs text, letters only, no marks). User-approved classes.
const shortSurahs = {
  1, 61, 62, 63, 70, 71, 73, 75, 77, 78, 79, 80, 81, 82, 83, 84, 85, 86, 87, 88, 89, 90, 91, 92, 93, 94, 95,
  96, 97, 98, 99, 100, 101, 102, 103, 104, 105, 106, 107, 108, 109, 110, 111, 112, 113, 114,
};

/// Surahs over 4000 letters.
const longSurahs = {2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 16, 17, 18, 20, 21, 22, 23, 24, 26, 27, 28, 29, 33, 39, 40};

/// 0 short, 1 medium, 2 long.
int surahClass(int n) => shortSurahs.contains(n) ? 0 : longSurahs.contains(n) ? 2 : 1;

/// The next surah to memorize: random within the first class (short → medium → long) that still has
/// unmemorized surahs. Null when everything is memorized.
int? pickRandomSurah(Set<int> memorized, [math.Random? rng]) {
  for (var c = 0; c < 3; c++) {
    final left = [for (var n = 1; n <= 114; n++) if (surahClass(n) == c && !memorized.contains(n)) n];
    if (left.isNotEmpty) return left[(rng ?? math.Random()).nextInt(left.length)];
  }
  return null;
}

/// The mushaf page holding verse [index].
int pageOfVerse(QuranCorpus corpus, int index) {
  final pages = corpus.units['page']!;
  var lo = 0, hi = pages.length - 1;
  while (lo < hi) {
    final mid = (lo + hi) >> 1;
    if (index > pages[mid][1]) {
      lo = mid + 1;
    } else {
      hi = mid;
    }
  }
  return lo + 1;
}

/// First and last page of unit [number] (1-based) of [kind]: juz, hizb or surah.
(int, int) unitPages(QuranCorpus corpus, String kind, int number) {
  final u = corpus.units[kind]![number - 1];
  return (pageOfVerse(corpus, u[0]), pageOfVerse(corpus, u[1]));
}

/// Pages left to memorize when [memorized] units of [kind] are known.
int pagesLeft(QuranCorpus corpus, String kind, Set<int> memorized) {
  final total = corpus.units['page']!.length;
  var known = 0;
  for (final n in memorized) {
    final (a, b) = unitPages(corpus, kind, n);
    known += b - a + 1;
  }
  return (total - known).clamp(1, total);
}

/// From An-Nas: the unit being memorized now, the one just below the memorized run that touches the end (none
/// memorized: the last). Null when the run reaches the first unit.
int? reverseTarget(Set<int> memorized, int count) {
  var m = count + 1;
  while (m > 1 && memorized.contains(m - 1)) {
    m--;
  }
  return m > 1 ? m - 1 : null;
}

/// Start page of the hifz portion for an ordered plan: right after the memorized run that touches the start
/// end (from Al-Baqara: juz 1, 2…; from An-Nas: the last juz downward).
int orderedStartPage(QuranCorpus corpus, String kind, Set<int> memorized, bool reverse, int amount) {
  final count = corpus.units[kind]!.length;
  if (!reverse) {
    var k = 0;
    while (k < count && memorized.contains(k + 1)) {
      k++;
    }
    return k >= count ? 1 : unitPages(corpus, kind, k + 1).$1;
  }
  // From An-Nas: units go downward (30, 29…), but each unit is memorized from its head in mushaf order.
  final u = reverseTarget(memorized, count);
  return u == null ? 1 : unitPages(corpus, kind, u).$1;
}

/// Today's hifz portion to the verse. The core gives whole pages; a page shared with the memorized run is cut
/// where the run begins (from An-Nas: page 502 in Warsh → Al-Jathiya 32–36, not on into Al-Ahqaf) or ends
/// (from Al-Baqara). Null when [summary] has no range.
(int, int)? hifzVerses(QuranCorpus c, Map? plan, Map? summary) {
  final unitK = '${summary?['unit'] ?? 'page'}';
  final sn = (summary?['startNumber'] as num?)?.toInt(), en = (summary?['endNumber'] as num?)?.toInt() ?? sn;
  final list = c.units[unitK];
  if (sn == null || en == null || list == null || sn < 1 || en > list.length) return null;
  var s = list[sn - 1][0], e = list[en - 1][1];
  final order = '${plan?['hifzOrder'] ?? 'forward'}';
  if (order == 'random') return (s, e);
  final unit = '${plan?['memorizedUnit'] ?? 'juz'}';
  final units = c.units[unit]!;
  final mem = {for (final n in (plan?['memorizedUnits'] as List?) ?? const []) (n as num).toInt()};
  if (order == 'reverse') {
    final u = reverseTarget(mem, units.length);
    if (u != null) {
      if (s < units[u - 1][0] && e >= units[u - 1][0]) s = units[u - 1][0];
      if (e > units[u - 1][1] && s <= units[u - 1][1]) e = units[u - 1][1];
    }
  } else {
    var k = 0;
    while (k < units.length && mem.contains(k + 1)) {
      k++;
    }
    if (k > 0) {
      final runEnd = units[k - 1][1];
      if (s <= runEnd && e > runEnd) s = runEnd + 1;
    }
  }
  return (s, e);
}

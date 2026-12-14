// The Hijri calendar, offline: Umm al-Qura (1318–1500 AH, generated from .NET's UmAlQuraCalendar), corrected per
// country by how many days its announced months differ (`hijriMonths` in the config, fetched as one list for every
// country: the device's country is never sent) or by the user's own offset in days (`hijriOffset`), which wins.

const _firstYear = 1318;
/// 1318-01-01 AH.
final _epoch = DateTime.utc(1900, 4, 30);

/// Per year, 12 bits: bit m-1 set when month m has 30 days.
const _years = [
  0x2ea, 0x6e9, 0xed2, 0xea4, 0xd4a, 0xa96, 0x536, 0xab5, 0xdaa, 0xba4, 0xb49, 0xa93,
  0x52b, 0xa57, 0x4b6, 0xab5, 0x5aa, 0xd55, 0xd2a, 0xa56, 0x4ae, 0x95d, 0x2ec, 0x6d5,
  0x6aa, 0x555, 0x4ab, 0x95b, 0x2ba, 0x575, 0xbb2, 0x764, 0x749, 0x655, 0x2ab, 0x55b,
  0xada, 0x6d4, 0xec9, 0xd92, 0xd25, 0xa4d, 0x2ad, 0x56d, 0xb6a, 0xb52, 0xaa5, 0xa4b,
  0x497, 0x937, 0x2b6, 0x575, 0xd6a, 0xd52, 0xa96, 0x92d, 0x25d, 0x4dd, 0xada, 0x5d4,
  0xda9, 0xd52, 0xaaa, 0x4d6, 0x9b6, 0x374, 0x769, 0x752, 0x6a5, 0x54b, 0xaab, 0x55a,
  0xad5, 0xdd2, 0xda4, 0xd49, 0xa95, 0x52d, 0xa5d, 0x55a, 0xad5, 0x6aa, 0x695, 0x52b,
  0xa57, 0x4ae, 0x976, 0x56c, 0xb55, 0xaaa, 0xa55, 0x4ad, 0x95d, 0x2da, 0x5d9, 0xdb2,
  0xba4, 0xb4a, 0xa55, 0x2b5, 0x575, 0xb6a, 0xbd2, 0xbc4, 0xb89, 0xa95, 0x52d, 0x5ad,
  0xb6a, 0x6d4, 0xdc9, 0xd92, 0xaa6, 0x956, 0x2ae, 0x56d, 0x36a, 0xb55, 0xaaa, 0x94d,
  0x49d, 0x95d, 0x2ba, 0x5b5, 0x5aa, 0xd55, 0xa9a, 0x92e, 0x26e, 0x55d, 0xada, 0x6d4,
  0x6a5, 0x54b, 0xa97, 0x54e, 0xaae, 0x5ac, 0xba9, 0xd92, 0xb25, 0x64b, 0xcab, 0x55a,
  0xb55, 0x6d2, 0xea5, 0xe4a, 0xa95, 0x52d, 0xaad, 0x36c, 0x759, 0x6d2, 0x695, 0x52d,
  0xa5b, 0x4ba, 0x9ba, 0x3b4, 0xb69, 0xb52, 0xaa6, 0x4b6, 0x96d, 0x2ec, 0x6d9, 0xeb2,
  0xd54, 0xd2a, 0xa56, 0x4ae, 0x96d, 0xd6a, 0xb54, 0xb29, 0xa93, 0x52b, 0xa57, 0x536,
  0xab5, 0x6aa, 0xe93,
];

class HijriDate {
  const HijriDate(this.year, this.month, this.day);
  final int year, month, day;
  /// "1448-09": a month's key in the announcement list.
  String get monthKey => '$year-${month.toString().padLeft(2, '0')}';
  @override
  String toString() => '$year-${month.toString().padLeft(2, '0')}-${day.toString().padLeft(2, '0')}';
}

DateTime _day(DateTime t) => DateTime.utc(t.year, t.month, t.day);

/// Umm al-Qura start of [year]/[month] (month may run past 12 or below 1), or null out of the table.
DateTime? ummAlQuraStart(int year, int month) {
  year += (month - 1) ~/ 12;
  month = (month - 1) % 12 + 1;
  if (year < _firstYear || year >= _firstYear + _years.length) return null;
  var days = 0;
  for (var y = _firstYear; y < year; y++) {
    days += 348 + _bits(_years[y - _firstYear]);
  }
  final b = _years[year - _firstYear];
  for (var m = 1; m < month; m++) {
    days += (b >> (m - 1)) & 1 == 1 ? 30 : 29;
  }
  return _epoch.add(Duration(days: days));
}

int _bits(int v) {
  var n = 0;
  for (; v != 0; v >>= 1) {
    n += v & 1;
  }
  return n;
}

/// The Hijri calendar for one country: Umm al-Qura, with the official corrections of the table ([uqFix]) and
/// the country's announced differences ([shifts], "1448-09" → +1 = a day later), or shifted by [offset] days.
class HijriCalendar {
  const HijriCalendar({this.shifts = const {}, this.uqFix = const {}, this.offset = 0});
  final Map<String, int> shifts, uqFix;
  final int offset;

  static String _key(int y, int m) => '$y-${m.toString().padLeft(2, '0')}';

  DateTime? _base(int year, int month) => ummAlQuraStart(year, month)?.add(Duration(days: uqFix[_key(year, month)] ?? 0));

  DateTime? monthStart(int year, int month) {
    final i0 = year * 12 + month - 1;
    final base = _base(i0 ~/ 12, i0 % 12 + 1);
    if (base == null) return null;
    // +1 = one Hijri day more today, so the month began a day earlier.
    if (offset != 0) return base.add(Duration(days: -offset));
    // The last announced month up to a year back carries its difference (a late Ramadan makes a late Shawwal
    // until Shawwal itself is announced); a month announced on Umm al-Qura's day is simply absent.
    for (var back = 0; back < 12; back++) {
      final i = i0 - back;
      final d = shifts[_key(i ~/ 12, i % 12 + 1)];
      if (d != null) return base.add(Duration(days: d));
    }
    return base;
  }

  /// The month's length: up to the next month's start.
  int monthLength(int year, int month) {
    final a = monthStart(year, month), b = monthStart(year, month + 1);
    return a == null || b == null ? 30 : b.difference(a).inDays;
  }

  HijriDate? of(DateTime date) {
    final d = _day(date);
    // Umm al-Qura's month for the date, then the neighbours: a correction moves a start by a day or two.
    final days = d.difference(_epoch).inDays;
    if (days < 0) return null;
    var y = _firstYear + days ~/ 354.367, m = 1;
    while (true) {
      final s = ummAlQuraStart(y, m + 1);
      if (s == null) return null;
      if (s.isAfter(d)) break;
      m++;
      if (m > 12) {
        y++;
        m = 1;
      }
    }
    while ((ummAlQuraStart(y, m) ?? d).isAfter(d)) {
      m--;
      if (m < 1) {
        y--;
        m = 12;
      }
    }
    for (final k in [1, 0, -1]) {
      final s = monthStart(y, m + k);
      if (s != null && !s.isAfter(d)) {
        final i = y * 12 + m - 1 + k;
        return HijriDate(i ~/ 12, i % 12 + 1, d.difference(s).inDays + 1);
      }
    }
    return null;
  }
}

const hijriMonthNames = [
  'محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة',
  'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة',
];

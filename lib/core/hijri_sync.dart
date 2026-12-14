// The Hijri month announcements, kept on the device. One small public list for every country is downloaded
// (nothing about the user is sent, not even the country) and the device keeps only its own country's differences
// from Umm al-Qura (or those of the reference the user chose): `hijriMonths` = {country, shifts: {"1448-09": 1}, uq: {table corrections}, fetchedAt}. Checked every 10 minutes
// around the month's turn (Umm al-Qura days 28–3) until the new month is announced, otherwise once a week. `hijriOffset` (−2..2) is the user's own correction.
import 'app_clock.dart';
import 'dart:convert';
import 'dart:io';

import 'app_state.dart';
import 'hijri.dart';

/// Written by the crawler (mihrab-crawler). Changing it needs a new build.
const hijriMonthsUrl = 'https://raw.githubusercontent.com/mihrabhub/mihrab-crawler/main/offsets.json';

/// Whose announcements the calendar follows: the user's choice (`hijriReference`: a country code, or 'UQ' for
/// Umm al-Qura alone), else the device's country. Choosing matters where no state body announces (Europe,
/// the Americas): Saudi Arabia, Turkey's computed calendar, Morocco…
String? hijriReference(AppState s) => (s.config['hijriReference'] as String?) ?? s.countryCode;

/// References the user can pick, with the country codes of offsets.json.
const hijriReferences = ['SA', 'TR', 'MA', 'EG', 'JO'];

HijriCalendar hijriCalendarOf(AppState s) {
  final offset = (s.config['hijriOffset'] as num?)?.toInt() ?? 0;
  final saved = s.config['hijriMonths'] as Map?;
  Map<String, int> ints(Object? m) => {
        for (final e in ((m as Map?) ?? const {}).entries)
          if (e.value is num) '${e.key}': (e.value as num).toInt(),
      };
  // A manual offset replaces the announcements: Umm al-Qura (with its table fixes) moved by the user's days.
  final mine = offset == 0 && saved != null && saved['country'] == hijriReference(s);
  return HijriCalendar(shifts: mine ? ints(saved['shifts']) : const {}, uqFix: ints(saved?['uq']), offset: offset);
}

HijriDate? hijriToday(AppState s) => hijriCalendarOf(s).of(appNow());

bool _syncing = false;

Future<void> syncHijriMonths(AppState s, {bool force = false}) async {
  if (_syncing || s.networkSwitches['allowInternet'] == false || s.networkSwitches['other'] == false) return;
  final country = hijriReference(s);
  if (country == null) return;
  final saved = s.config['hijriMonths'] as Map?;
  final last = DateTime.tryParse('${saved?['fetchedAt'] ?? ''}');
  // A month's turn on Umm al-Qura (day 28 to day 3): every 10 minutes until the reference's announcement of the
  // new month is in the saved list, then quiet again. The crawler checks every 15 minutes over the same days.
  final uq = const HijriCalendar().of(appNow());
  final turn = uq != null && (uq.day >= 28 || uq.day <= 3);
  var documented = false;
  if (turn) {
    final i = uq.year * 12 + uq.month - 1 + (uq.day >= 28 ? 1 : 0);
    final key = '${i ~/ 12}-${(i % 12 + 1).toString().padLeft(2, '0')}';
    documented = saved?['country'] == country && ((saved?['shifts'] as Map?)?.containsKey(key) ?? false);
  }
  final wait = turn && !documented ? const Duration(minutes: 10) : const Duration(days: 7);
  if (!force && saved?['country'] == country && last != null && appNow().difference(last) < wait) return;
  _syncing = true;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(Uri.parse(hijriMonthsUrl));
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) return;
    final data = jsonDecode(await response.transform(utf8.decoder).join());
    Map<String, int> valid(Object? m) => {
          for (final e in ((m as Map?) ?? const {}).entries)
            if (RegExp(r'^\d{4}-\d{2}$').hasMatch('${e.key}') && e.value is int && (e.value as int).abs() <= 3) '${e.key}': e.value as int,
        };
    final map = data as Map;
    if (map['v'] != 1) return;
    await s.save({
      'hijriMonths': {
        'country': country,
        'shifts': valid((map['countries'] as Map?)?[country]),
        'uq': valid(map['uq']),
        'fetchedAt': appNow().toIso8601String(),
      },
    });
  } catch (_) {
    // Offline or no list yet: Umm al-Qura stays.
  } finally {
    client.close(force: true);
    _syncing = false;
  }
}

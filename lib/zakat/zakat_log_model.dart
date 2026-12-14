// The money log ("سجلّ المال"): what the user records by hand — balance updates per account, income, large
// spending, and a fixed monthly salary — turned into a balance series and the state of the hawl.
// Pure Dart (no Flutter, no AppState) so the hawl rules can be tested. Rules: docs/zakat-fiqh.zubda.md §17 and
// docs/zakat-hawl-research.md.
//
// Hawl, by the user's reference:
//  * ends only (Hanafi; Kuwait; Selangor): the hawl starts when the total reaches the nisab and only losing
//    everything cuts it; at its end the total must be at least the nisab, otherwise it lapses.
//  * whole year (Maliki, Shafii, Hanbali): any record below the nisab cuts the hawl; it starts again when the total
//    reaches the nisab again.
// Accuracy is that of the records: a dip between two records is not seen.

enum LogKind { balance, income, expense }

class LogEntry {
  const LogEntry({required this.id, required this.kind, required this.amount, required this.date, this.account = 0, this.note = '', this.nisab});
  final int id;
  final LogKind kind;
  final double amount;
  final DateTime date;
  final int account;
  final String note;

  /// The nisab in the user's currency on the day of the record (prices of that day), when known.
  final double? nisab;

  Map<String, Object?> toJson() => {
        'id': id,
        'k': kind.name,
        'a': amount,
        'd': date.toIso8601String(),
        'acc': account,
        if (note.isNotEmpty) 'n': note,
        'ns': ?nisab,
      };

  static LogEntry? fromJson(Object? m) {
    if (m is! Map) return null;
    final kind = LogKind.values.where((k) => k.name == m['k']).firstOrNull;
    final date = DateTime.tryParse('${m['d']}');
    final a = m['a'];
    if (kind == null || date == null || a is! num) return null;
    return LogEntry(
      id: (m['id'] as num?)?.toInt() ?? date.millisecondsSinceEpoch,
      kind: kind,
      amount: a.toDouble(),
      date: date,
      account: (m['acc'] as num?)?.toInt() ?? 0,
      note: '${m['n'] ?? ''}',
      nisab: (m['ns'] as num?)?.toDouble(),
    );
  }
}

class Salary {
  const Salary({required this.amount, required this.day, required this.since});
  final double amount;
  final int day; // 1..28 of the Gregorian month, when it is paid
  final DateTime since;

  Map<String, Object?> toJson() => {'a': amount, 'day': day, 'since': since.toIso8601String()};
  static Salary? fromJson(Object? m) {
    if (m is! Map || m['a'] is! num) return null;
    final since = DateTime.tryParse('${m['since']}');
    if (since == null) return null;
    return Salary(amount: (m['a'] as num).toDouble(), day: ((m['day'] as num?)?.toInt() ?? 1).clamp(1, 28), since: since);
  }
}

class MoneyLog {
  MoneyLog({List<String>? accounts, List<LogEntry>? entries, this.salary}) : accounts = accounts ?? ['الحساب البنكي'], entries = entries ?? [];
  final List<String> accounts;
  final List<LogEntry> entries;
  Salary? salary;

  Map<String, Object?> toJson() => {
        'acc': accounts,
        'e': [for (final e in entries) e.toJson()],
        if (salary != null) 'sal': salary!.toJson(),
      };

  static MoneyLog fromJson(Object? m) {
    if (m is! Map) return MoneyLog();
    final acc = [for (final a in (m['acc'] as List?) ?? const []) '$a'];
    return MoneyLog(
      accounts: acc.isEmpty ? null : acc,
      entries: [for (final e in (m['e'] as List?) ?? const []) ?LogEntry.fromJson(e)],
      salary: Salary.fromJson(m['sal']),
    );
  }

  /// Recorded entries plus one income per salary payday up to [until], in date order.
  List<LogEntry> events(DateTime until) {
    final out = [...entries];
    final s = salary;
    if (s != null) {
      var d = DateTime(s.since.year, s.since.month, s.day);
      if (d.isBefore(s.since)) d = DateTime(d.year, d.month + 1, s.day);
      var i = 0;
      while (!d.isAfter(until) && i < 600) {
        out.add(LogEntry(id: -1 - i, kind: LogKind.income, amount: s.amount, date: d, note: 'salary'));
        d = DateTime(d.year, d.month + 1, s.day);
        i++;
      }
    }
    out.sort((a, b) => a.date.compareTo(b.date));
    return out;
  }
}

class BalancePoint {
  const BalancePoint(this.date, this.total, this.nisab);
  final DateTime date;
  final double total;
  final double nisab;
}

class HawlState {
  const HawlState({required this.points, required this.total, this.start, this.end, this.lastBroken, this.completed = const []});
  final List<BalancePoint> points;
  final double total;

  /// Start of the running hawl, or null when none is running.
  final DateTime? start;

  /// When the running hawl ends (lunar year), computed by the caller's calendar.
  final DateTime? end;

  /// The last record that cut a hawl, if any.
  final DateTime? lastBroken;

  /// Hawl end dates reached with the nisab (zakat became due).
  final List<DateTime> completed;
}

/// Walks the records. [hawlEnd] gives the end of a hawl that started on a day (same Hijri date a lunar year on);
/// [nisabNow] is used for records that carry no nisab of their own.
HawlState hawlOf(
  MoneyLog log, {
  required DateTime now,
  required bool endsOnly,
  required double nisabNow,
  required DateTime Function(DateTime start) hawlEnd,
}) {
  final balances = <int, double>{};
  final points = <BalancePoint>[];
  DateTime? start, end, broken;
  final completed = <DateTime>[];
  double lastNisab = nisabNow;

  double sum() => balances.values.fold(0.0, (a, b) => a + b);

  void closeUpTo(DateTime d) {
    // Hawls that ended before this record: judged on the total held at their end.
    while (start != null && end != null && !end!.isAfter(d)) {
      final t = sum();
      if (t >= lastNisab && t > 0) {
        completed.add(end!);
        start = end;
        end = hawlEnd(start!);
      } else {
        broken = end;
        start = null;
        end = null;
      }
    }
  }

  for (final e in log.events(now)) {
    closeUpTo(e.date);
    switch (e.kind) {
      case LogKind.balance:
        balances[e.account] = e.amount;
      case LogKind.income:
        balances[e.account] = (balances[e.account] ?? 0) + e.amount;
      case LogKind.expense:
        balances[e.account] = (balances[e.account] ?? 0) - e.amount;
    }
    final nisab = e.nisab ?? lastNisab;
    if (e.nisab != null) lastNisab = e.nisab!;
    final t = sum();
    points.add(BalancePoint(e.date, t, nisab));
    if (start == null) {
      if (t >= nisab && nisab > 0) {
        start = e.date;
        end = hawlEnd(e.date);
      }
    } else if (endsOnly ? t <= 0 : t < nisab) {
      broken = e.date;
      start = null;
      end = null;
    }
  }
  closeUpTo(now);
  return HawlState(points: points, total: sum(), start: start, end: end, lastBroken: broken, completed: completed);
}

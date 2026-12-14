import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/zakat/zakat_log_model.dart';

DateTime end(DateTime s) => s.add(const Duration(days: 354));

void main() {
  final d0 = DateTime(2026, 1, 1);
  LogEntry b(int id, int day, double a) => LogEntry(id: id, kind: LogKind.balance, amount: a, date: d0.add(Duration(days: day)));

  test('whole-year view: a record below the nisab cuts the hawl', () {
    final log = MoneyLog(entries: [b(1, 0, 10000), b(2, 100, 3000), b(3, 150, 9000)]);
    final h = hawlOf(log, now: d0.add(const Duration(days: 200)), endsOnly: false, nisabNow: 7000, hawlEnd: end);
    expect(h.start, d0.add(const Duration(days: 150)));
    expect(h.lastBroken, d0.add(const Duration(days: 100)));
  });

  test('ends-only view: a dip does not cut the hawl', () {
    final log = MoneyLog(entries: [b(1, 0, 10000), b(2, 100, 3000), b(3, 150, 9000)]);
    final h = hawlOf(log, now: d0.add(const Duration(days: 200)), endsOnly: true, nisabNow: 7000, hawlEnd: end);
    expect(h.start, d0);
  });

  test('hawl completes with the nisab and a new one starts', () {
    final log = MoneyLog(entries: [b(1, 0, 10000)]);
    final h = hawlOf(log, now: d0.add(const Duration(days: 400)), endsOnly: false, nisabNow: 7000, hawlEnd: end);
    expect(h.completed, [d0.add(const Duration(days: 354))]);
    expect(h.start, d0.add(const Duration(days: 354)));
  });

  test('ends-only: below the nisab at the end, the hawl lapses', () {
    final log = MoneyLog(entries: [b(1, 0, 10000), b(2, 300, 2000)]);
    final h = hawlOf(log, now: d0.add(const Duration(days: 400)), endsOnly: true, nisabNow: 7000, hawlEnd: end);
    expect(h.completed, isEmpty);
    expect(h.start, isNull);
  });

  test('salary adds up until the nisab is reached', () {
    final log = MoneyLog(salary: Salary(amount: 3000, day: 25, since: d0));
    final h = hawlOf(log, now: DateTime(2026, 4, 1), endsOnly: false, nisabNow: 7000, hawlEnd: end);
    expect(h.total, 9000);
    expect(h.start, DateTime(2026, 3, 25));
  });
}

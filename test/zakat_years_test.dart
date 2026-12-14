import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/zakat/zakat_engine.dart';

// Edge cases of a weak debt received after several years: each year's zakat lowers the amount, and the years
// stop once it falls below the nisab, unless other cash pays the zakat.
void main() {
  const gold = 100.0, silver = 1.0; // gold nisab 8500, silver nisab 595
  final r = rulesFor(custom: Madhhab.shafii, basis: NisabBasis.gold);
  double z(double amount, int years, {double cash = 0}) => computeZakat(
        ZakatInput(cash: cash, receivables: [Receivable(amount: amount, strong: false, receivedNow: true, yearsHeld: years)]),
        r,
        goldPrice: gold,
        silverPrice: silver,
      ).receivedDebtZakat;

  test('exactly the nisab, three years, nothing else: one year only', () {
    expect(z(8500, 3), closeTo(212.5, 1e-9));
  });
  test('below the nisab: nothing', () {
    expect(z(8000, 3), 0);
  });
  test('above the nisab: each year on what is left', () {
    final y1 = 10000 * 0.025, y2 = (10000 - y1) * 0.025, y3 = (10000 - y1 - y2) * 0.025;
    expect(z(10000, 3), closeTo(y1 + y2 + y3, 1e-9));
  });
  test('other cash pays the zakat: the amount does not shrink', () {
    expect(z(8500, 3, cash: 1000), closeTo(8500 * 0.025 * 3, 1e-9));
  });
}


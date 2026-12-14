import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/zakat/zakat_engine.dart';

const g = 100.0, s = 1.0; // gold nisab value 8500, silver 595
ZakatResult run(Madhhab m, ZakatInput i, {NisabBasis b = NisabBasis.gold}) =>
    computeZakat(i, rulesFor(custom: m, basis: b), goldPrice: g, silverPrice: s);
MetalItem gold(double w, double k, [MetalUse u = MetalUse.saved]) => MetalItem(isGold: true, weight: w, purity: k, use: u);
MetalItem silver(double w, [MetalUse u = MetalUse.saved]) => MetalItem(isGold: false, weight: w, purity: 1000, use: u);

void main() {
  for (final m in Madhhab.values) {
    test('$m cash exactly nisab', () => expect(run(m, const ZakatInput(cash: 8500)).reached, true));
    test('$m cash just below', () => expect(run(m, const ZakatInput(cash: 8499.99)).reached, false));
    test('$m 21k exactly 85 pure', () => expect(run(m, ZakatInput(metals: [gold(85 * 24 / 21, 21)])).reached, true));
    test('$m 18k exactly 85 pure', () => expect(run(m, ZakatInput(metals: [gold(85 * 24 / 18, 18)])).reached, true));
    test('$m 22k exactly 85 pure', () => expect(run(m, ZakatInput(metals: [gold(85 * 24 / 22, 22)])).reached, true));
    test('$m zakat never negative with big debts', () {
      final r = run(m, const ZakatInput(cash: 9000, payables: [Payable(amount: 50000, dueNow: true)]));
      expect(r.zakat >= 0, true);
      expect(r.moneyBase >= 0, true);
    });
    test('$m debts equal to all money', () {
      final r = run(m, const ZakatInput(cash: 9000, payables: [Payable(amount: 9000, dueNow: true)]));
      expect(r.zakat >= 0, true);
    });
  }
  test('hanafi fifths: exactly nisab + one fifth', () {
    final r = run(Madhhab.hanafi, ZakatInput(metals: [gold(85 + 17, 24)]));
    expect(r.zakat, closeTo(102 * 0.025 * g, 1e-6));
  });
  test('hanafi fifths: just under the next fifth', () {
    final r = run(Madhhab.hanafi, ZakatInput(metals: [gold(85 + 16.99, 24)]));
    expect(r.zakat, closeTo(85 * 0.025 * g, 1e-6));
  });
  test('hanafi fifths floating: 85 + 3 fifths', () {
    final r = run(Madhhab.hanafi, ZakatInput(metals: [gold(85 + 17 * 3, 24)]));
    expect(r.zakat, closeTo((85 + 51) * 0.025 * g, 1e-6));
  });
  test('maliki half gold + half silver joins', () {
    final r = run(Madhhab.maliki, ZakatInput(metals: [gold(42.5, 24), silver(297.5)]));
    expect(r.reached, true);
  });
  test('shafii half gold + half silver does not join', () {
    final r = run(Madhhab.shafii, ZakatInput(metals: [gold(42.5, 24), silver(297.5)]));
    expect(r.reached, false);
  });
  test('withheld bigger than zakat', () {
    final r = run(Madhhab.hanbali, const ZakatInput(cash: 10000, withheld: 99999));
    expect(r.zakat, 0);
  });
  test('zero cash zero everything', () {
    for (final m in Madhhab.values) {
      final r = run(m, const ZakatInput());
      expect(r.zakat, 0);
      expect(r.ratio.isNaN, false);
    }
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/zakat/zakat_engine.dart';

// A strong debt received now, and a debt bigger than the cash for the Malikis.
void main() {
  const g = 100.0, s = 1.0; // gold nisab value 8500
  ZakatResult run(Madhhab m, ZakatInput i) =>
      computeZakat(i, rulesFor(custom: m, basis: NisabBasis.gold), goldPrice: g, silverPrice: s);
  const back = Receivable(amount: 10000, strong: true, receivedNow: true, yearsHeld: 3);

  test('hanbali strong debt received: years on what is left', () {
    final y1 = 250.0, y2 = (10000 - y1) * .025, y3 = (10000 - y1 - y2) * .025;
    expect(run(Madhhab.hanbali, const ZakatInput(receivables: [back])).receivedDebtZakat, closeTo(y1 + y2 + y3, 1e-9));
  });
  test('maliki strong debt received: one year', () {
    expect(run(Madhhab.maliki, const ZakatInput(receivables: [back])).receivedDebtZakat, closeTo(250, 1e-9));
  });
  test('shafii strong debt received: nothing for the past (zakated yearly)', () {
    expect(run(Madhhab.shafii, const ZakatInput(receivables: [back])).receivedDebtZakat, 0);
  });
  test('maliki debt bigger than cash comes off the gold', () {
    final r = run(Madhhab.maliki, const ZakatInput(
      cash: 1000,
      metals: [MetalItem(isGold: true, weight: 100, purity: 24, use: MetalUse.saved)],
      payables: [Payable(amount: 3000, dueNow: true)],
    ));
    // 1000 cash + 10000 gold - 3000 debt = 8000 < 8500: no zakat
    expect(r.reached, false);
  });
  test('past years warn that today\'s nisab is used', () {
    expect(run(Madhhab.hanbali, const ZakatInput(receivables: [back])).notes, contains('past_years_today_nisab'));
    expect(run(Madhhab.maliki, const ZakatInput(receivables: [back])).notes, isNot(contains('past_years_today_nisab')));
  });
}

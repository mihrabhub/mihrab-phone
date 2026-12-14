import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/zakat/zakat_engine.dart';

void main() {
  test('purity: pure metal only', () {
    expect(const MetalItem(isGold: true, weight: 30, purity: 21, use: MetalUse.saved).pureGrams, 26.25);
    expect(const MetalItem(isGold: false, weight: 20, purity: 925, use: MetalUse.saved).pureGrams, 18.5);
  });

  test('Kuwait example from zakat-formulas.md section 10', () {
    final r = computeZakat(
      const ZakatInput(
        cash: 3000,
        metals: [
          MetalItem(isGold: true, weight: 40, purity: 21, use: MetalUse.worn),
          MetalItem(isGold: true, weight: 20, purity: 22, use: MetalUse.saved),
        ],
        receivables: [Receivable(amount: 500, strong: true)],
        payables: [Payable(amount: 800, dueNow: true)],
      ),
      rulesFor(country: 'KW'),
      goldPrice: 25,
      silverPrice: 0.3,
    );
    expect(r.moneyBase, 2200);
    expect(r.nisabValue, 2125);
    expect(r.ratio, closeTo(1.25, 0.01));
    expect(r.reached, isTrue);
    expect(r.zakat, closeTo(66.46, 0.01));
  });

  test('joining by parts (Maliki) vs separately (Shafii)', () {
    const i = ZakatInput(metals: [
      MetalItem(isGold: true, weight: 50, purity: 24, use: MetalUse.saved),
      MetalItem(isGold: false, weight: 300, purity: 1000, use: MetalUse.saved),
    ]);
    expect(computeZakat(i, rulesFor(custom: Madhhab.maliki), goldPrice: 25, silverPrice: 0.3).reached, isTrue);
    expect(computeZakat(i, rulesFor(custom: Madhhab.shafii), goldPrice: 25, silverPrice: 0.3).reached, isFalse);
  });

  test('Hanafi fifths: 100 g gold pays on 85 g', () {
    final r = computeZakat(
      const ZakatInput(metals: [MetalItem(isGold: true, weight: 100, purity: 24, use: MetalUse.worn)]),
      rulesFor(custom: Madhhab.hanafi),
      goldPrice: 1,
      silverPrice: 0.01,
    );
    expect(r.zakat, closeTo(2.125, 1e-9));
  });

  test('worn jewelry: Hanafi counts it, Egypt does not', () {
    const i = ZakatInput(metals: [MetalItem(isGold: true, weight: 100, purity: 24, use: MetalUse.worn)]);
    expect(computeZakat(i, rulesFor(custom: Madhhab.hanafi), goldPrice: 1, silverPrice: 0.01).reached, isTrue);
    expect(computeZakat(i, rulesFor(country: 'EG'), goldPrice: 1, silverPrice: 0.01).reached, isFalse);
  });

  test('Egypt 21 karat option lowers the nisab and warns', () {
    const i = ZakatInput(cash: 80);
    expect(computeZakat(i, rulesFor(country: 'EG'), goldPrice: 1, silverPrice: 0.01).reached, isFalse);
    final r = computeZakat(i, rulesFor(country: 'EG', egyptOfficial21: true), goldPrice: 1, silverPrice: 0.01);
    expect(r.reached, isTrue);
    expect(r.notes, contains('egypt_21k_warning'));
  });

  test('Saudi: lower nisab, debts not deducted', () {
    final r = computeZakat(
      const ZakatInput(cash: 1000, payables: [Payable(amount: 900, dueNow: true)]),
      rulesFor(country: 'SA'),
      goldPrice: 25,
      silverPrice: 0.3,
    );
    expect(r.nisabValue, closeTo(178.5, 1e-9));
    expect(r.zakat, 25);
  });

  test('broken year cancels zakat except for Hanafis', () {
    const i = ZakatInput(cash: 5000, droppedBelowNisab: true);
    expect(computeZakat(i, rulesFor(custom: Madhhab.maliki), goldPrice: 25, silverPrice: 0.3).zakat, 0);
    expect(computeZakat(i, rulesFor(custom: Madhhab.hanafi), goldPrice: 25, silverPrice: 0.3).zakat, 125);
  });

  test('withheld zakat is subtracted and never goes negative', () {
    final r = computeZakat(const ZakatInput(cash: 5000, withheld: 200), rulesFor(country: 'KW'), goldPrice: 25, silverPrice: 0.3);
    expect(r.zakat, 0);
  });
}

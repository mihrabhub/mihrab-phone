import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/zakat/zakat_engine.dart';

void main() {
  // 85 g of 24k worn gold: exempt for a woman outside the Hanafis, zakatable for a man in all four.
  for (final m in Madhhab.values) {
    test('worn gold by a man counts: ${m.name}', () {
      final rules = rulesFor(custom: m, basis: NisabBasis.gold);
      ZakatResult run(bool man) => computeZakat(
            ZakatInput(metals: [MetalItem(isGold: true, weight: 85, purity: 24, use: MetalUse.worn, forMan: man)]),
            rules, goldPrice: 100, silverPrice: 1);
      expect(run(true).zakat, closeTo(212.5, 0.01));
      expect(run(false).zakat, m == Madhhab.hanafi ? closeTo(212.5, 0.01) : 0);
    });
  }
  test('Egypt exempts worn jewelry but not a man\'s gold', () {
    final r = rulesFor(country: 'EG');
    final res = computeZakat(ZakatInput(metals: [const MetalItem(isGold: true, weight: 85, purity: 24, use: MetalUse.worn, forMan: true)]), r, goldPrice: 100, silverPrice: 1);
    expect(res.zakat, closeTo(212.5, 0.01));
  });
}

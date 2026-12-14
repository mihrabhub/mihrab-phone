// The zakat engine: pure arithmetic over what the user told us about their situation. Every rule here is written
// down, with its source, in docs/zakat-formulas.md and docs/zakat-fiqh.zubda.md; the section numbers in the
// comments below point there. No Flutter, no I/O, so it can be tested on its own.

enum Madhhab { hanafi, maliki, shafii, hanbali }

/// Which nisab paper money is measured against, as the country's reference decides (formulas 7.2).
enum NisabBasis { gold, silver, lowerOfTwo }

/// The user's saved nisab choice ('gold' / 'silver' / 'lowerOfTwo'; the old 'lower' too).
NisabBasis? basisFromPref(Object? v) => switch (v) {
      'gold' => NisabBasis.gold,
      'silver' => NisabBasis.silver,
      'lower' || 'lowerOfTwo' => NisabBasis.lowerOfTwo,
      _ => null,
    };

/// What the owner does with a piece of gold or silver (formulas 3).
enum MetalUse { worn, saved, trade, rented }

class MetalItem {
  const MetalItem({required this.isGold, required this.weight, required this.purity, required this.use, this.forMan = false});
  final bool isGold;
  final double weight;

  /// Karat out of 24 for gold, fineness out of 1000 for silver.
  final double purity;
  final MetalUse use;

  /// Gold worn by a man is forbidden jewelry, so it is zakatable in all four madhhabs (Radd al-Muhtar 2/298,
  /// al-Sharh al-Kabir 1/460, Tuhfat al-Muhtaj 3/274, Kashshaf al-Qina' 2/234).
  final bool forMan;

  /// Pure metal only, in every madhhab (formulas 2, app choice alloy_purity).
  double get pureGrams => isGold ? weight * purity / 24 : weight * purity / 1000;
}

class Receivable {
  const Receivable({required this.amount, required this.strong, this.receivedNow = false, this.yearsHeld = 1});
  final double amount;

  /// The debtor admits the debt and can pay.
  final bool strong;

  /// A weak debt the user got back this year, after [yearsHeld] years with the debtor.
  final bool receivedNow;
  final int yearsHeld;
}

class Payable {
  const Payable({required this.amount, required this.dueNow});
  final double amount;
  final bool dueNow;
}

class ZakatInput {
  const ZakatInput({
    this.cash = 0,
    this.metals = const [],
    this.receivables = const [],
    this.payables = const [],
    this.stocksForTrade = 0,
    this.business = false,
    this.businessContinuous = true,
    this.stock = 0,
    this.businessCash = 0,
    this.businessReceivables = 0,
    this.businessPayables = 0,
    this.withheld = 0,
    this.droppedBelowNisab = false,
  });
  final double cash;
  final List<MetalItem> metals;
  final List<Receivable> receivables;
  final List<Payable> payables;
  final double stocksForTrade;
  final bool business;

  /// Buys and sells all year (mudir) rather than holding goods for a rise (muhtakir), formulas 6.
  final bool businessContinuous;
  final double stock;
  final double businessCash;
  final double businessReceivables;
  final double businessPayables;

  /// Zakat an official body already took from the user this year (formulas 9.4).
  final double withheld;

  /// The money fell below the nisab at some point this year (formulas 8; ignored by the Hanafis).
  final bool droppedBelowNisab;
}

class ZakatRules {
  const ZakatRules({
    required this.madhhab,
    required this.basis,
    this.basisDecided = true,
    this.deductDebts = true,
    this.deductDueDebtsOnly = false,
    this.wornJewelryZakatable,
    this.weakDebtYearsOnReceipt,
    this.nisabGoldKarat = 24,
  });
  final Madhhab madhhab;
  final NisabBasis basis;

  /// False where neither the country nor the IIFA has said which nisab; the result carries a note.
  final bool basisDecided;
  final bool deductDebts;
  final bool deductDueDebtsOnly;

  /// Null keeps the madhhab's own ruling.
  final bool? wornJewelryZakatable;
  final int? weakDebtYearsOnReceipt;

  /// 24 normally; 21 only when an Egyptian user turns the official option on.
  final double nisabGoldKarat;
}

class ZakatResult {
  const ZakatResult({
    required this.moneyBase,
    required this.goldGrams,
    required this.silverGrams,
    required this.nisabValue,
    required this.ratio,
    required this.reached,
    required this.zakat,
    required this.receivedDebtZakat,
    required this.notes,
  });

  /// Cash, trade goods and strong debts after the debts owed by the user.
  final double moneyBase;
  final double goldGrams;
  final double silverGrams;
  final double nisabValue;

  /// 1.0 means exactly the nisab.
  final double ratio;
  final bool reached;

  /// What the user owes now, after anything withheld.
  final double zakat;

  /// Part of [zakat] that comes from weak debts received this year.
  final double receivedDebtZakat;
  final List<String> notes;
}

const double goldNisabGrams = 85;
const double silverNisabGrams = 595;
const double zakatRate = 0.025;

const Map<String, Madhhab> countryMadhhab = {
  'MA': Madhhab.maliki, 'DZ': Madhhab.maliki, 'TN': Madhhab.maliki, 'LY': Madhhab.maliki, 'MR': Madhhab.maliki,
  'SD': Madhhab.maliki, 'KW': Madhhab.maliki, 'AE': Madhhab.maliki, 'BH': Madhhab.maliki,
  'EG': Madhhab.hanafi, 'SY': Madhhab.hanafi, 'TR': Madhhab.hanafi, 'PK': Madhhab.hanafi, 'AF': Madhhab.hanafi,
  'IN': Madhhab.hanafi, 'BD': Madhhab.hanafi,
  'JO': Madhhab.shafii, 'PS': Madhhab.shafii, 'LB': Madhhab.shafii, 'YE': Madhhab.shafii, 'SO': Madhhab.shafii,
  'ID': Madhhab.shafii, 'MY': Madhhab.shafii, 'BN': Madhhab.shafii,
  'SA': Madhhab.hanbali, 'QA': Madhhab.hanbali,
};

const Map<String, NisabBasis> countryBasis = {
  'SA': NisabBasis.lowerOfTwo, 'PK': NisabBasis.lowerOfTwo, 'MA': NisabBasis.lowerOfTwo,
  'KW': NisabBasis.gold, 'AE': NisabBasis.gold, 'MY': NisabBasis.gold, 'JO': NisabBasis.gold, 'EG': NisabBasis.gold,
};

/// The rules for a country in automatic mode, or for a whole madhhab the user picked (custom mode: no country
/// overrides, docs/zakat-contemporary.md). [egyptOfficial21] is the warned opt-in for 21 karat.
///
/// A country with no documented reference of its own takes Saudi Arabia's rules, with the International Islamic
/// Fiqh Academy for modern wealth (user decision 2026-12-10). [basis] is the user's own nisab choice, open to all.
ZakatRules rulesFor({String? country, Madhhab? custom, bool egyptOfficial21 = false, NisabBasis? basis}) {
  if (country != null && !countryMadhhab.containsKey(country)) country = 'SA';
  final own = countryBasis[country];
  final b = basis ?? own;
  final decided = b != null;
  if (custom != null) {
    return ZakatRules(madhhab: custom, basis: b ?? NisabBasis.gold, basisDecided: decided);
  }
  final m = countryMadhhab[country] ?? Madhhab.hanbali;
  return switch (country) {
    'SA' => ZakatRules(madhhab: m, basis: b!, deductDebts: false, weakDebtYearsOnReceipt: 0),
    'KW' => ZakatRules(madhhab: m, basis: b!, deductDueDebtsOnly: true),
    'EG' => ZakatRules(madhhab: m, basis: b!, wornJewelryZakatable: false, nisabGoldKarat: egyptOfficial21 ? 21 : 24),
    _ => ZakatRules(madhhab: m, basis: b ?? NisabBasis.gold, basisDecided: decided),
  };
}

bool _metalCounts(MetalItem x, ZakatRules r) => x.isGold && x.forMan ? true : switch (x.use) {
      MetalUse.saved || MetalUse.trade => true,
      MetalUse.worn => r.wornJewelryZakatable ?? r.madhhab == Madhhab.hanafi,
      MetalUse.rented => r.madhhab == Madhhab.hanafi || r.madhhab == Madhhab.hanbali,
    };

ZakatResult computeZakat(ZakatInput i, ZakatRules r, {required double goldPrice, required double silverPrice}) {
  final notes = <String>[];
  final m = r.madhhab;

  // 3. Metals that enter zakat, as pure grams; trade jewelry joins the money at its value.
  double gold = 0, silver = 0, tradeMetal = 0;
  for (final x in i.metals) {
    if (!_metalCounts(x, r)) continue;
    if (x.use == MetalUse.trade) {
      tradeMetal += x.pureGrams * (x.isGold ? goldPrice : silverPrice);
    } else if (x.isGold) {
      gold += x.pureGrams;
    } else {
      silver += x.pureGrams;
    }
  }
  if (m == Madhhab.shafii && i.metals.any((x) => x.use != MetalUse.trade && _metalCounts(x, r))) {
    notes.add('shafii_jewelry_value');
  }

  // The nisab in money, needed here for the years of a weak debt (and in step 7).
  final goldNisab = goldNisabGrams * r.nisabGoldKarat / 24;
  final goldNisabValue = goldNisab * goldPrice;
  final silverNisabValue = silverNisabGrams * silverPrice;
  final nisabValue = switch (r.basis) {
    NisabBasis.gold => goldNisabValue,
    NisabBasis.silver => silverNisabValue,
    NisabBasis.lowerOfTwo => goldNisabValue < silverNisabValue ? goldNisabValue : silverNisabValue,
  };

  // 6. Debts owed to the user.
  double strongIn = 0, receivedDebtZakat = 0;
  // Other cash the zakat of past years can be paid from, so the debt itself does not shrink.
  var spare = i.cash + i.businessCash;
  // Year by year: each year's zakat leaves the amount (unless other cash pays it), and the years stop once
  // what is left, with that cash, falls below the nisab (Mughni al-Muhtaj 2/124).
  double pastYears(double amount, int years) {
    var left = amount, total = 0.0;
    // Past years are checked against today's nisab: the old prices are not known offline.
    if (years > 1 && !notes.contains('past_years_today_nisab')) notes.add('past_years_today_nisab');
    for (var y = 0; y < years; y++) {
      if (left + spare < nisabValue) break;
      final due = left * zakatRate;
      total += due;
      if (spare >= due) {
        spare -= due;
      } else {
        left -= due - spare;
        spare = 0;
      }
    }
    return total;
  }
  for (final d in i.receivables) {
    if (d.strong) {
      if (m == Madhhab.shafii || (m == Madhhab.maliki && i.business && i.businessContinuous)) {
        // Zakated every year while it was owed, so receiving it adds nothing for the past.
        if (!d.receivedNow) strongIn += d.amount;
      } else if (d.receivedNow) {
        // Paid on receipt: for the years it was owed (Hanafi, Hanbali), one year (Maliki).
        receivedDebtZakat += pastYears(d.amount, m == Madhhab.maliki ? 1 : d.yearsHeld);
      } else {
        notes.add('strong_debt_on_receipt');
      }
    } else if (d.receivedNow) {
      final years = r.weakDebtYearsOnReceipt ??
          switch (m) {
            Madhhab.hanafi => 0,
            Madhhab.maliki => 1,
            Madhhab.shafii || Madhhab.hanbali => d.yearsHeld,
          };
      receivedDebtZakat += pastYears(d.amount, years);
    }
  }

  // 4. Money: cash, trade goods, strong debts. A Maliki muhtakir pays on goods only when sold (formulas 6).
  final stock = i.business && !(m == Madhhab.maliki && !i.businessContinuous) ? i.stock : 0.0;
  if (i.business && m == Madhhab.maliki && !i.businessContinuous && i.stock > 0) notes.add('muhtakir_on_sale');
  double money = i.cash + i.businessCash + stock + i.stocksForTrade + strongIn + tradeMetal +
      (i.business ? i.businessReceivables : 0);

  // 5. Debts owed by the user.
  double owed = 0;
  if (r.deductDebts && m != Madhhab.shafii) {
    for (final d in i.payables) {
      if (!r.deductDueDebtsOnly || d.dueNow) owed += d.amount;
    }
    if (i.business) owed += i.businessPayables;
  }
  double fromMoney = owed < money ? owed : money;
  money -= fromMoney;
  final rest = owed - fromMoney;
  if (rest > 0 && m != Madhhab.shafii) {
    // What is left of the debt comes off the metals' value (for the Malikis gold and silver are 'ayn as well).
    var v = rest;
    final gv = gold * goldPrice;
    final takeG = v < gv ? v : gv;
    gold -= goldPrice > 0 ? takeG / goldPrice : 0;
    v -= takeG;
    final sv = silver * silverPrice;
    final takeS = v < sv ? v : sv;
    silver -= silverPrice > 0 ? takeS / silverPrice : 0;
  }

  // 7. The nisab (computed above).
  if (!r.basisDecided) notes.add('basis_pending');
  if (r.nisabGoldKarat != 24) notes.add('egypt_21k_warning');

  double ratio;
  double base;
  bool reached;
  switch (m) {
    case Madhhab.hanafi:
      final total = money + gold * goldPrice + silver * silverPrice;
      ratio = nisabValue > 0 ? total / nisabValue : 0;
      reached = ratio >= 1;
      base = total;
    case Madhhab.maliki:
    case Madhhab.hanbali:
      ratio = (nisabValue > 0 ? money / nisabValue : 0) + gold / goldNisab + silver / silverNisabGrams;
      reached = ratio >= 1;
      base = money + gold * goldPrice + silver * silverPrice;
    case Madhhab.shafii:
      // Paper money joins the basis metal by value; gold and silver are never joined (formulas 7.3, pending).
      final toGold = r.basis == NisabBasis.gold || (r.basis == NisabBasis.lowerOfTwo && goldNisabValue <= silverNisabValue);
      final g = gold + (toGold && goldPrice > 0 ? money / goldPrice : 0);
      final s = silver + (!toGold && silverPrice > 0 ? money / silverPrice : 0);
      final gr = g / goldNisab, sr = s / silverNisabGrams;
      ratio = gr > sr ? gr : sr;
      reached = gr >= 1 || sr >= 1;
      base = (gr >= 1 ? g * goldPrice : 0) + (sr >= 1 ? s * silverPrice : 0);
      notes.add('shafii_paper_join_pending');
  }

  // 8. The year broke if the money fell below the nisab (all but the Hanafis).
  if (reached && i.droppedBelowNisab && m != Madhhab.hanafi) {
    reached = false;
    notes.add('hawl_restarted');
  }

  // 9. The amount; the Hanafi fifths apply to metals held alone (formulas 9.2).
  double zakat = 0;
  if (reached) {
    if (m == Madhhab.hanafi && money == 0 && (gold > 0) != (silver > 0)) {
      final w = gold > 0 ? gold : silver;
      final n = gold > 0 ? goldNisab : silverNisabGrams;
      final fifth = n / 5;
      final counted = n + ((w - n) / fifth).floor() * fifth;
      zakat = counted * zakatRate * (gold > 0 ? goldPrice : silverPrice);
    } else {
      zakat = base * zakatRate;
    }
  }
  zakat += receivedDebtZakat;
  zakat -= i.withheld;
  if (zakat < 0) zakat = 0;

  return ZakatResult(
    moneyBase: money,
    goldGrams: gold,
    silverGrams: silver,
    nisabValue: nisabValue,
    ratio: ratio,
    reached: reached,
    zakat: zakat,
    receivedDebtZakat: receivedDebtZakat,
    notes: notes,
  );
}

// Gold and silver prices for the zakat calculator, from the crawler's metals.json (mihrab-crawler/metals.py):
// dollars per gram of pure gold and pure silver, and the dollar's rate in every currency. The whole file is
// downloaded, so nothing about the user (country, currency) is sent. Kept in ui-prefs as `zakatMetals`;
// refreshed at most every 3 hours, and never when the internet switch is off.
import 'dart:convert';
import 'dart:io';

import '../core/app_state.dart';
import '../i18n.dart';

/// Written by the crawler (mihrab-crawler). Changing it needs a new build.
const metalsUrl = 'https://raw.githubusercontent.com/mihrabhub/mihrab-crawler/main/metals.json';

/// The currency used by default in each country the calculator knows.
const Map<String, String> countryCurrency = {
  'SA': 'SAR', 'KW': 'KWD', 'AE': 'AED', 'QA': 'QAR', 'BH': 'BHD', 'OM': 'OMR', 'EG': 'EGP', 'SD': 'SDG',
  'MA': 'MAD', 'DZ': 'DZD', 'TN': 'TND', 'LY': 'LYD', 'MR': 'MRU', 'JO': 'JOD', 'PS': 'ILS', 'LB': 'LBP',
  'SY': 'SYP', 'YE': 'YER', 'SO': 'SOS', 'TR': 'TRY', 'PK': 'PKR', 'AF': 'AFN', 'IN': 'INR', 'BD': 'BDT',
  'MY': 'MYR', 'ID': 'IDR', 'BN': 'BND', 'IQ': 'IQD', 'US': 'USD', 'GB': 'GBP', 'FR': 'EUR', 'DE': 'EUR',
  'ES': 'EUR', 'IT': 'EUR', 'NL': 'EUR', 'BE': 'EUR', 'CA': 'CAD',
};

/// Currencies shown by name; any other code from the file is shown as its code.
String currencyName(MihrabI18n i18n, String code) => switch (code) {
      'SAR' => i18n.tr('ريال سعودي', 'Saudi riyal'),
      'KWD' => i18n.tr('دينار كويتي', 'Kuwaiti dinar'),
      'AED' => i18n.tr('درهم إماراتي', 'UAE dirham'),
      'QAR' => i18n.tr('ريال قطري', 'Qatari riyal'),
      'BHD' => i18n.tr('دينار بحريني', 'Bahraini dinar'),
      'OMR' => i18n.tr('ريال عماني', 'Omani rial'),
      'EGP' => i18n.tr('جنيه مصري', 'Egyptian pound'),
      'SDG' => i18n.tr('جنيه سوداني', 'Sudanese pound'),
      'MAD' => i18n.tr('درهم مغربي', 'Moroccan dirham'),
      'DZD' => i18n.tr('دينار جزائري', 'Algerian dinar'),
      'TND' => i18n.tr('دينار تونسي', 'Tunisian dinar'),
      'LYD' => i18n.tr('دينار ليبي', 'Libyan dinar'),
      'MRU' => i18n.tr('أوقية موريتانية', 'Mauritanian ouguiya'),
      'JOD' => i18n.tr('دينار أردني', 'Jordanian dinar'),
      'ILS' => i18n.tr('شيكل', 'Shekel'),
      'LBP' => i18n.tr('ليرة لبنانية', 'Lebanese pound'),
      'SYP' => i18n.tr('ليرة سورية', 'Syrian pound'),
      'YER' => i18n.tr('ريال يمني', 'Yemeni rial'),
      'SOS' => i18n.tr('شلن صومالي', 'Somali shilling'),
      'IQD' => i18n.tr('دينار عراقي', 'Iraqi dinar'),
      'TRY' => i18n.tr('ليرة تركية', 'Turkish lira'),
      'PKR' => i18n.tr('روبية باكستانية', 'Pakistani rupee'),
      'AFN' => i18n.tr('أفغاني', 'Afghani'),
      'INR' => i18n.tr('روبية هندية', 'Indian rupee'),
      'BDT' => i18n.tr('تاكا بنغلاديشية', 'Bangladeshi taka'),
      'MYR' => i18n.tr('رينغيت ماليزي', 'Malaysian ringgit'),
      'IDR' => i18n.tr('روبية إندونيسية', 'Indonesian rupiah'),
      'BND' => i18n.tr('دولار بروناي', 'Brunei dollar'),
      'USD' => i18n.tr('دولار أمريكي', 'US dollar'),
      'EUR' => i18n.tr('يورو', 'Euro'),
      'GBP' => i18n.tr('جنيه إسترليني', 'Pound sterling'),
      'CAD' => i18n.tr('دولار كندي', 'Canadian dollar'),
      _ => code,
    };

class MetalPrices {
  const MetalPrices({required this.goldUsd, required this.silverUsd, required this.rates, required this.updated});
  final double goldUsd, silverUsd;
  final Map<String, double> rates;
  final DateTime? updated;

  /// Grams of pure gold and silver priced in [currency]; null when the file lacks it.
  ({double gold, double silver})? perGram(String currency) {
    final r = rates[currency];
    if (r == null) return null;
    return (gold: goldUsd * r, silver: silverUsd * r);
  }

  List<String> get currencies => rates.keys.toList()..sort();

  static MetalPrices? fromJson(Object? m) {
    if (m is! Map) return null;
    final g = (m['usdPerGram'] as Map?)?['gold'], s = (m['usdPerGram'] as Map?)?['silver'];
    final rates = <String, double>{
      for (final e in ((m['rates'] as Map?) ?? const {}).entries)
        if (e.value is num && (e.value as num) > 0) '${e.key}': (e.value as num).toDouble(),
    };
    if (g is! num || s is! num || g <= 0 || s <= 0 || rates.isEmpty) return null;
    return MetalPrices(goldUsd: g.toDouble(), silverUsd: s.toDouble(), rates: rates, updated: DateTime.tryParse('${m['updated']}'));
  }
}

MetalPrices? savedMetalPrices(AppState s) => MetalPrices.fromJson(s.uiPrefs['zakatMetals']);

bool _syncing = false;

/// Downloads metals.json when the saved copy is older than 3 hours (or [force]). Returns the prices in hand.
Future<MetalPrices?> syncMetalPrices(AppState s, {bool force = false}) async {
  final saved = s.uiPrefs['zakatMetals'];
  final fetched = DateTime.tryParse('${saved is Map ? saved['fetchedAt'] : ''}');
  final fresh = fetched != null && DateTime.now().difference(fetched) < const Duration(hours: 3);
  if (_syncing || s.networkSwitches['allowInternet'] == false || s.networkSwitches['other'] == false || (fresh && !force)) return savedMetalPrices(s);
  _syncing = true;
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 12);
  try {
    final request = await client.getUrl(Uri.parse(metalsUrl));
    final response = await request.close().timeout(const Duration(seconds: 20));
    if (response.statusCode != 200) return savedMetalPrices(s);
    final data = jsonDecode(await response.transform(utf8.decoder).join());
    if (MetalPrices.fromJson(data) == null) return savedMetalPrices(s);
    await s.saveUiPrefs({
      'zakatMetals': {...(data as Map).cast<String, Object?>(), 'fetchedAt': DateTime.now().toIso8601String()},
    });
  } catch (_) {
    // Offline: the last saved prices (or manual ones) stay.
  } finally {
    client.close(force: true);
    _syncing = false;
  }
  return savedMetalPrices(s);
}

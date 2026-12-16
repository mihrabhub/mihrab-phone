// Seven-language localization layer backed directly by Mihrab's official locale catalogs
// (`assets/locales/{ar,en,fr,tr,id,ur,bn}.json`) with automatic RTL/LTR directionality,
// localized place formatting (e.g. "Rabat, Morocco"), and Arabic-inside-LTR BiDi helpers.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

class MihrabLanguage {
  const MihrabLanguage({
    required this.code,
    required this.nativeName,
    required this.englishName,
    required this.flagCode,
    required this.rtl,
  });

  final String code;
  final String nativeName;
  final String englishName;
  final String flagCode;
  final bool rtl;
  TextDirection get direction => rtl ? TextDirection.rtl : TextDirection.ltr;
}

const List<MihrabLanguage> mihrabLanguages = [
  MihrabLanguage(code: 'ar', nativeName: 'العربية', englishName: 'Arabic', flagCode: 'SA', rtl: true),
  MihrabLanguage(code: 'en', nativeName: 'English', englishName: 'English', flagCode: 'GB', rtl: false),
  MihrabLanguage(code: 'fr', nativeName: 'Français', englishName: 'French', flagCode: 'FR', rtl: false),
  MihrabLanguage(code: 'tr', nativeName: 'Türkçe', englishName: 'Turkish', flagCode: 'TR', rtl: false),
  MihrabLanguage(code: 'id', nativeName: 'Bahasa Indonesia', englishName: 'Indonesian', flagCode: 'ID', rtl: false),
  MihrabLanguage(code: 'ur', nativeName: 'اردو', englishName: 'Urdu', flagCode: 'PK', rtl: true),
  MihrabLanguage(code: 'bn', nativeName: 'বাংলা', englishName: 'Bengali', flagCode: 'BD', rtl: false),
];

MihrabLanguage mihrabLanguageByCode(String? code) {
  final c = (code ?? 'ar').toLowerCase().trim();
  for (final lang in mihrabLanguages) {
    if (lang.code == c) return lang;
  }
  return mihrabLanguages.first;
}

final RegExp _arabicCharsRe = RegExp(r'[\u0600-\u06FF\u0750-\u077F\u08A0-\u08FF]');

/// True if [text] contains Arabic/Urdu script characters.
bool containsArabicScript(String text) => _arabicCharsRe.hasMatch(text);

/// TextDirection to apply for a string: forces RTL for Arabic script even inside an LTR UI
/// so ellipsis and alignment never flip (`...مكة`).
TextDirection bidiDirectionFor(String text, TextDirection uiDirection) {
  if (containsArabicScript(text)) return TextDirection.rtl;
  return uiDirection;
}

/// The language before the user picks one: Arabic if it is anywhere in the phone's languages,
/// else the first one the app has in the phone's order, else English. Not saved, so it follows
/// the phone until the user chooses in settings.
String deviceInterfaceLanguage() {
  final codes = ui.PlatformDispatcher.instance.locales
      .map((l) => l.languageCode.toLowerCase())
      .map((c) => c == 'in' ? 'id' : c)
      .toList();
  if (codes.contains('ar')) return 'ar';
  final have = {for (final l in mihrabLanguages) l.code};
  for (final c in codes) {
    if (have.contains(c)) return c;
  }
  return 'en';
}

class MihrabI18n {
  MihrabI18n._(this.language, this._catalog, this._arabicReverse);

  final MihrabLanguage language;
  final Map<String, String> _catalog;
  final Map<String, String> _arabicReverse;

  static final Map<String, Map<String, String>> _cache = {};
  static Map<String, String>? _arReverseCache;
  static Map<String, dynamic>? _countryNames;
  static Map<String, dynamic>? _surahNames;
  static Map<String, dynamic>? _islamicNames;
  static Map<String, dynamic>? _adhkarSections;
  static Map<String, int>? _surahArToNum;

  bool get isRtl => language.rtl;
  TextDirection get textDirection => language.rtl ? TextDirection.rtl : TextDirection.ltr;

  /// Fallback dictionary matching Capacitor's exact wording in all 7 languages.
  static const Map<String, Map<String, String>> _builtins = {
    'ar': {
      'app.name': 'محراب',
      'nav.prayer': 'المواقيت',
      'nav.hadith': 'الحديث',
      'nav.quran': 'القرآن',
      'nav.adhkar': 'الأذكار',
      'nav.lessons': 'الدروس',
      'nav.lessonsShort': 'الدروس',
      'nav.mushaf': 'المصحف',
      'nav.settings': 'الإعدادات',
      'prayer.next': 'الصلاة القادمة',
      'prayer.calculating': 'جارٍ الحساب…',
      'prayer.badgeNext': 'القادمة',
      'prayer.regionSettings': 'إعدادات المنطقة',
      'prayer.sectionTitle': 'مواقيت الصلاة',
      'prayer.unsyncedLocation': 'الموقع غير مزامن',
      'prayer.noAdjustment': 'دون تعديل',
      'prayer.sunriseNoAdhan': 'الشروق دون أذان',
      'prayer.notifEnabled': 'الإشعار مفعّل',
      'prayer.reminderBefore': 'التنبيه قبل {prayer} بـ {min} دقيقة',
      'prayer.fajr': 'الفجر',
      'prayer.sunrise': 'الشروق',
      'prayer.dhuhr': 'الظهر',
      'prayer.asr': 'العصر',
      'prayer.maghrib': 'المغرب',
      'prayer.isha': 'العشاء',
      'prayer.friday': 'الجمعة',
      'hadith.title': 'الأحاديث',
      'unit.min': 'د',
      'perf.tooltip': 'قياس الأداء',
      'perf.eco': 'اقتصادي',
      'perf.balanced': 'متوازن',
      'perf.full': 'كامل',
      'perf.auto': 'اختيار المستوى تلقائياً حسب الجهاز',
      'theme.toggle': 'تبديل الوضع الليلي والنهاري',
      'theme.section': 'إعدادات المظهر',
      'theme.mode': 'الوضع اللوني',
      'theme.modeSystem': 'النظام',
      'theme.modeLight': 'الوضع النهاري',
      'theme.modeDark': 'الوضع الليلي',
      'theme.modernStyle': 'المظهر العصري',
      'theme.choose': 'اختر أحد القوالب',
      'lang.section': 'لغة الواجهة',
      'settings.groupInterface': 'الواجهة',
      'settings.groupAppDevice': 'التطبيق والجهاز',
      'settings.groupHelp': 'المساعدة',
      'settings.storageAndUsage': 'التخزين والاستهلاك',
      'settings.regionSection': 'الموقع وطريقة الحساب',
      'settings.country': 'الدولة',
      'settings.city': 'المدينة',
      'settings.method': 'طريقة الحساب',
      'settings.timeZone': 'المنطقة الزمنية',
      'settings.adjustments': 'تعديل الدقائق (+ / -)',
      'settings.resetAdjustments': 'إعادة الضبط',
      'settings.pickCountry': 'اختر الدولة',
      'settings.pickCity': 'اختر المدينة',
      'settings.noCities': 'لا توجد مدن لهذه الدولة.',
      'settings.savedCountry': 'تم حفظ الدولة وتحديث المواقيت.',
      'settings.savedCity': 'تم حفظ المدينة وتحديث المواقيت.',
      'settings.savedAdjust': 'تم حفظ التعديل.',
      'settings.savedAuto': 'تم اعتماد المسار التلقائي.',
      'settings.savedMethod': 'تم حفظ الطريقة.',
      'settings.savedAll': 'تم حفظ الإعدادات.',
      'action.close': 'إغلاق',
      'action.back': 'رجوع',
      'action.cancel': 'إلغاء',
      'action.saveAll': 'حفظ جميع الإعدادات',
      'method.title': 'طريقة حساب المواقيت',
      'method.autoActive': 'المسار التلقائي معتمد',
      'method.autoAdopt': 'اعتماد المسار التلقائي',
      'method.manualWarn': 'اختيار طريقة يدويًا يتجاوز المسار التلقائي، وقد تختلف المواقيت عن الجداول الرسمية لبلدك.',
      'method.selectedBadge': 'مختارة',
    },
    'en': {
      'app.name': 'Mihrab',
      'nav.prayer': 'Timings',
      'nav.hadith': 'Hadith',
      'nav.quran': 'Quran',
      'nav.adhkar': 'Adhkar',
      'nav.lessons': 'Lessons',
      'nav.lessonsShort': 'Lessons',
      'nav.mushaf': 'Mushaf',
      'nav.settings': 'Settings',
      'prayer.next': 'Next Prayer',
      'prayer.calculating': 'Calculating…',
      'prayer.badgeNext': 'Next',
      'prayer.regionSettings': 'Region',
      'prayer.sectionTitle': 'Prayer Times',
      'prayer.unsyncedLocation': 'Location is not synced',
      'prayer.noAdjustment': 'Without modification',
      'prayer.sunriseNoAdhan': 'Sunrise without call to prayer',
      'prayer.notifEnabled': 'Reminder On',
      'prayer.reminderBefore': 'Reminder {min} min before {prayer}',
      'prayer.fajr': 'Fajr',
      'prayer.sunrise': 'Sunrise',
      'prayer.dhuhr': 'Dhuhr',
      'prayer.asr': 'Asr',
      'prayer.maghrib': 'Maghrib',
      'prayer.isha': 'Isha',
      'prayer.friday': 'Jumuah',
      'hadith.title': 'Hadiths',
      'unit.min': 'min',
      'perf.tooltip': 'Performance',
      'perf.eco': 'Eco',
      'perf.balanced': 'Balanced',
      'perf.full': 'Full',
      'perf.auto': 'Auto-select level based on device',
      'theme.toggle': 'Toggle Light / Dark Mode',
      'theme.section': 'Appearance settings',
      'theme.mode': 'Color mode',
      'theme.modeSystem': 'System',
      'theme.modeLight': 'Light Mode',
      'theme.modeDark': 'Dark Mode',
      'theme.modernStyle': 'Modern style',
      'theme.choose': 'Choose a theme',
      'lang.section': 'Interface Language',
      'settings.groupInterface': 'Interface',
      'settings.groupAppDevice': 'App & Device',
      'settings.groupHelp': 'Help',
      'settings.storageAndUsage': 'Storage & Data',
      'settings.regionSection': 'Location & Calculation Method',
      'settings.country': 'Country',
      'settings.city': 'City',
      'settings.method': 'Calculation Method',
      'settings.timeZone': 'Time Zone',
      'settings.adjustments': 'Minute Adjustments (+ / -)',
      'settings.resetAdjustments': 'Reset',
      'settings.pickCountry': 'Choose Country',
      'settings.pickCity': 'Choose City',
      'settings.noCities': 'No cities found for this country.',
      'settings.savedCountry': 'Country saved and prayer times updated.',
      'settings.savedCity': 'City saved and prayer times updated.',
      'settings.savedAdjust': 'Adjustment saved.',
      'settings.savedAuto': 'Automatic route adopted.',
      'settings.savedMethod': 'Calculation method saved.',
      'settings.savedAll': 'Settings saved.',
      'action.close': 'Close',
      'action.back': 'Back',
      'action.cancel': 'Cancel',
      'action.saveAll': 'Save all settings',
      'method.title': 'Prayer Calculation Method',
      'method.autoActive': 'Automatic route active',
      'method.autoAdopt': 'Use automatic route',
      'method.manualWarn': 'Choosing a manual method overrides the automatic route and may differ from your country’s official schedules.',
      'method.selectedBadge': 'Selected',
    },
    'fr': {
      'app.name': 'Mihrab',
      'nav.prayer': 'Horaires',
      'nav.hadith': 'Hadith',
      'nav.quran': 'Coran',
      'nav.adhkar': 'Adhkar',
      'nav.lessons': 'Cours',
      'nav.lessonsShort': 'Cours',
      'nav.mushaf': 'Mushaf',
      'nav.settings': 'Paramètres',
      'prayer.next': 'Prochaine prière',
      'prayer.calculating': 'Calcul en cours…',
      'prayer.badgeNext': 'Suivante',
      'prayer.regionSettings': 'Région',
      'prayer.sectionTitle': 'Horaires de prière',
      'prayer.unsyncedLocation': 'Lieu non synchronisé',
      'prayer.noAdjustment': 'Sans modification',
      'prayer.sunriseNoAdhan': 'Lever sans appel à la prière',
      'prayer.notifEnabled': 'Rappel activé',
      'prayer.reminderBefore': 'Rappel {min} min avant {prayer}',
      'prayer.fajr': 'Fajr',
      'prayer.sunrise': 'Lever du soleil',
      'prayer.dhuhr': 'Dhuhr',
      'prayer.asr': 'Asr',
      'prayer.maghrib': 'Maghrib',
      'prayer.isha': 'Isha',
      'prayer.friday': 'Vendredi',
      'hadith.title': 'Hadiths',
      'unit.min': 'min',
      'perf.tooltip': 'Performances',
      'perf.eco': 'Éco',
      'perf.balanced': 'Équilibré',
      'perf.full': 'Complet',
      'perf.auto': 'Choisir automatiquement selon l’appareil',
      'theme.toggle': 'Mode clair / sombre',
      'theme.section': 'Apparence',
      'theme.mode': 'Mode de couleur',
      'theme.modeSystem': 'Système',
      'theme.modeLight': 'Mode clair',
      'theme.modeDark': 'Mode sombre',
      'theme.modernStyle': 'Style moderne',
      'theme.choose': 'Choisir un thème',
      'lang.section': 'Langue de l’interface',
      'settings.groupInterface': 'Interface',
      'settings.groupAppDevice': 'Application et appareil',
      'settings.groupHelp': 'Aide',
      'settings.storageAndUsage': 'Stockage et données',
      'settings.regionSection': 'Lieu et méthode de calcul',
      'settings.country': 'Pays',
      'settings.city': 'Ville',
      'settings.method': 'Méthode de calcul',
      'settings.timeZone': 'Fuseau horaire',
      'settings.adjustments': 'Ajustements en minutes (+ / -)',
      'settings.resetAdjustments': 'Réinitialiser',
      'settings.pickCountry': 'Choisir un pays',
      'settings.pickCity': 'Choisir une ville',
      'settings.noCities': 'Aucune ville trouvée pour ce pays.',
      'settings.savedCountry': 'Pays enregistré et horaires mis à jour.',
      'settings.savedCity': 'Ville enregistrée et horaires mis à jour.',
      'settings.savedAdjust': 'Ajustement enregistré.',
      'settings.savedAuto': 'Calcul automatique activé.',
      'settings.savedMethod': 'Méthode enregistrée.',
      'settings.savedAll': 'Paramètres enregistrés.',
      'action.close': 'Fermer',
      'action.back': 'Retour',
      'action.cancel': 'Annuler',
      'action.saveAll': 'Enregistrer tous les paramètres',
      'method.title': 'Méthode de calcul des prières',
      'method.autoActive': 'Calcul automatique actif',
      'method.autoAdopt': 'Utiliser le calcul automatique',
      'method.manualWarn': 'Le choix manuel remplace la méthode automatique et peut différer des horaires officiels de votre pays.',
      'method.selectedBadge': 'Sélectionnée',
    },
    'tr': {
      'app.name': 'Mihrab',
      'nav.prayer': 'Vakitler',
      'nav.hadith': 'Hadis',
      'nav.quran': 'Kur’an',
      'nav.adhkar': 'Zikirler',
      'nav.lessons': 'Dersler',
      'nav.lessonsShort': 'Dersler',
      'nav.mushaf': 'Mushaf',
      'nav.settings': 'Ayarlar',
      'prayer.next': 'Sıradaki Vakit',
      'prayer.calculating': 'Hesaplanıyor…',
      'prayer.badgeNext': 'Sıradaki',
      'prayer.regionSettings': 'Bölge',
      'prayer.sectionTitle': 'Namaz Vakitleri',
      'prayer.unsyncedLocation': 'Konum senkron değil',
      'prayer.noAdjustment': 'Değişiklik yok',
      'prayer.sunriseNoAdhan': 'Güneş ezansız',
      'prayer.notifEnabled': 'Hatırlatma Açık',
      'prayer.reminderBefore': '{prayer} vaktinden {min} dk önce hatırlatma',
      'prayer.fajr': 'İmsak / Sabah',
      'prayer.sunrise': 'Güneş',
      'prayer.dhuhr': 'Öğle',
      'prayer.asr': 'İkindi',
      'prayer.maghrib': 'Akşam',
      'prayer.isha': 'Yatsı',
      'prayer.friday': 'Cuma',
      'hadith.title': 'Hadisler',
      'unit.min': 'dk',
      'perf.tooltip': 'Performans',
      'perf.eco': 'Ekonomik',
      'perf.balanced': 'Dengeli',
      'perf.full': 'Tam',
      'perf.auto': 'Cihaza göre otomatik seç',
      'theme.toggle': 'Açık / Koyu Mod',
      'theme.section': 'Görünüm ayarları',
      'theme.mode': 'Renk modu',
      'theme.modeSystem': 'Sistem',
      'theme.modeLight': 'Açık Mod',
      'theme.modeDark': 'Koyu Mod',
      'theme.modernStyle': 'Modern stil',
      'theme.choose': 'Tema seçin',
      'lang.section': 'Arayüz Dili',
      'settings.groupInterface': 'Arayüz',
      'settings.groupAppDevice': 'Uygulama ve Cihaz',
      'settings.groupHelp': 'Yardım',
      'settings.storageAndUsage': 'Depolama ve Veri',
      'settings.regionSection': 'Konum ve Hesaplama Yöntemi',
      'settings.country': 'Ülke',
      'settings.city': 'Şehir',
      'settings.method': 'Hesaplama Yöntemi',
      'settings.timeZone': 'Saat Dilimi',
      'settings.adjustments': 'Dakika Ayarları (+ / -)',
      'settings.resetAdjustments': 'Sıfırla',
      'settings.pickCountry': 'Ülke Seçin',
      'settings.pickCity': 'Şehir Seçin',
      'settings.noCities': 'Bu ülke için şehir bulunamadı.',
      'settings.savedCountry': 'Ülke kaydedildi ve vakitler güncellendi.',
      'settings.savedCity': 'Şehir kaydedildi ve vakitler güncellendi.',
      'settings.savedAdjust': 'Ayar kaydedildi.',
      'settings.savedAuto': 'Otomatik yol etkinleştirildi.',
      'settings.savedMethod': 'Yöntem kaydedildi.',
      'settings.savedAll': 'Ayarlar kaydedildi.',
      'action.close': 'Kapat',
      'action.back': 'Geri',
      'action.cancel': 'İptal',
      'action.saveAll': 'Tüm ayarları kaydet',
      'method.title': 'Namaz Vakti Hesaplama Yöntemi',
      'method.autoActive': 'Otomatik yol etkin',
      'method.autoAdopt': 'Otomatik yolu kullan',
      'method.manualWarn': 'Manuel yöntem seçimi otomatik yolu geçersiz kılar ve ülkenizin resmi takviminden farklılık gösterebilir.',
      'method.selectedBadge': 'Seçili',
    },
    'id': {
      'app.name': 'Mihrab',
      'nav.prayer': 'Waktu',
      'nav.hadith': 'Hadis',
      'nav.quran': 'Al-Qur’an',
      'nav.adhkar': 'Zikir',
      'nav.lessons': 'Kajian',
      'nav.lessonsShort': 'Kajian',
      'nav.mushaf': 'Mushaf',
      'nav.settings': 'Pengaturan',
      'prayer.next': 'Salat Berikutnya',
      'prayer.calculating': 'Menghitung…',
      'prayer.badgeNext': 'Berikutnya',
      'prayer.regionSettings': 'Wilayah',
      'prayer.sectionTitle': 'Jadwal Salat',
      'prayer.unsyncedLocation': 'Lokasi belum disinkronkan',
      'prayer.noAdjustment': 'Tanpa perubahan',
      'prayer.sunriseNoAdhan': 'Terbit tanpa azan',
      'prayer.notifEnabled': 'Pengingat Aktif',
      'prayer.reminderBefore': 'Pengingat {min} mnt sebelum {prayer}',
      'prayer.fajr': 'Subuh',
      'prayer.sunrise': 'Terbit',
      'prayer.dhuhr': 'Zuhur',
      'prayer.asr': 'Asar',
      'prayer.maghrib': 'Magrib',
      'prayer.isha': 'Isya',
      'prayer.friday': 'Jumat',
      'hadith.title': 'Hadis',
      'unit.min': 'mnt',
      'perf.tooltip': 'Performa',
      'perf.eco': 'Hemat',
      'perf.balanced': 'Seimbang',
      'perf.full': 'Penuh',
      'perf.auto': 'Pilih otomatis sesuai perangkat',
      'theme.toggle': 'Mode Terang / Gelap',
      'theme.section': 'Pengaturan tampilan',
      'theme.mode': 'Mode warna',
      'theme.modeSystem': 'Sistem',
      'theme.modeLight': 'Mode Terang',
      'theme.modeDark': 'Mode Gelap',
      'theme.modernStyle': 'Gaya modern',
      'theme.choose': 'Pilih tema',
      'lang.section': 'Bahasa Antarmuka',
      'settings.groupInterface': 'Antarmuka',
      'settings.groupAppDevice': 'Aplikasi & Perangkat',
      'settings.groupHelp': 'Bantuan',
      'settings.storageAndUsage': 'Penyimpanan & Data',
      'settings.regionSection': 'Lokasi & Metode Hisab',
      'settings.country': 'Negara',
      'settings.city': 'Kota',
      'settings.method': 'Metode Perhitungan',
      'settings.timeZone': 'Zona Waktu',
      'settings.adjustments': 'Penyesuaian Menit (+ / -)',
      'settings.resetAdjustments': 'Reset',
      'settings.pickCountry': 'Pilih Negara',
      'settings.pickCity': 'Pilih Kota',
      'settings.noCities': 'Tidak ada kota untuk negara ini.',
      'settings.savedCountry': 'Negara disimpan dan jadwal diperbarui.',
      'settings.savedCity': 'Kota disimpan dan jadwal diperbarui.',
      'settings.savedAdjust': 'Penyesuaian disimpan.',
      'settings.savedAuto': 'Jalur otomatis diaktifkan.',
      'settings.savedMethod': 'Metode perhitungan disimpan.',
      'settings.savedAll': 'Pengaturan disimpan.',
      'action.close': 'Tutup',
      'action.back': 'Kembali',
      'action.cancel': 'Batal',
      'action.saveAll': 'Simpan semua pengaturan',
      'method.title': 'Metode Perhitungan Waktu Salat',
      'method.autoActive': 'Jalur otomatis aktif',
      'method.autoAdopt': 'Gunakan jalur otomatis',
      'method.manualWarn': 'Memilih metode manual menggantikan jalur otomatis dan dapat berbeda dari jadwal resmi negara Anda.',
      'method.selectedBadge': 'Dipilih',
    },
    'ur': {
      'app.name': 'محراب',
      'nav.prayer': 'اوقات',
      'nav.hadith': 'حدیث',
      'nav.quran': 'قرآن',
      'nav.adhkar': 'اذکار',
      'nav.lessons': 'دروس',
      'nav.lessonsShort': 'دروس',
      'nav.mushaf': 'مصحف',
      'nav.settings': 'ترتیبات',
      'prayer.next': 'اگلی نماز',
      'prayer.calculating': 'حساب جاری ہے…',
      'prayer.badgeNext': 'اگلی',
      'prayer.regionSettings': 'علاقہ',
      'prayer.sectionTitle': 'اوقاتِ نماز',
      'prayer.unsyncedLocation': 'مقام ہم آہنگ نہیں',
      'prayer.noAdjustment': 'بغیر تبدیلی',
      'prayer.sunriseNoAdhan': 'طلوع بغیر اذان',
      'prayer.notifEnabled': 'یاد دہانی فعال',
      'prayer.reminderBefore': '{prayer} سے {min} منٹ پہلے یاد دہانی',
      'prayer.fajr': 'فجر',
      'prayer.sunrise': 'طلوعِ آفتاب',
      'prayer.dhuhr': 'ظہر',
      'prayer.asr': 'عصر',
      'prayer.maghrib': 'مغرب',
      'prayer.isha': 'عشاء',
      'prayer.friday': 'جمعہ',
      'hadith.title': 'احادیث',
      'unit.min': 'منٹ',
      'perf.tooltip': 'کارکردگی',
      'perf.eco': 'معاشی',
      'perf.balanced': 'متوازن',
      'perf.full': 'مکمل',
      'perf.auto': 'ڈیوائس کے مطابق خودکار انتخاب',
      'theme.toggle': 'دن / رات کا انداز',
      'theme.section': 'ظاہری شکل کی ترتیبات',
      'theme.mode': 'رنگ کا انداز',
      'theme.modeSystem': 'سسٹم',
      'theme.modeLight': 'دن کا انداز',
      'theme.modeDark': 'رات کا انداز',
      'theme.modernStyle': 'جدید انداز',
      'theme.choose': 'تھیم منتخب کریں',
      'lang.section': 'انٹرفیس کی زبان',
      'settings.groupInterface': 'انٹرفیس',
      'settings.groupAppDevice': 'ایپ اور ڈیوائس',
      'settings.groupHelp': 'مدد',
      'settings.storageAndUsage': 'اسٹوریج اور ڈیٹا',
      'settings.regionSection': 'مقام اور حساب کا طریقہ',
      'settings.country': 'ملک',
      'settings.city': 'شہر',
      'settings.method': 'حساب کا طریقہ',
      'settings.timeZone': 'ٹائم زون',
      'settings.adjustments': 'منٹوں کی تبدیلی (+ / -)',
      'settings.resetAdjustments': 'دوبارہ ترتیب',
      'settings.pickCountry': 'ملک منتخب کریں',
      'settings.pickCity': 'شہر منتخب کریں',
      'settings.noCities': 'اس ملک کے لیے کوئی شہر نہیں ملا۔',
      'settings.savedCountry': 'ملک محفوظ ہو گیا اور اوقات تازہ ہو گئے۔',
      'settings.savedCity': 'شہر محفوظ ہو گیا اور اوقات تازہ ہو گئے۔',
      'settings.savedAdjust': 'تبدیلی محفوظ ہو گئی۔',
      'settings.savedAuto': 'خودکار طریقہ فعال ہو گیا۔',
      'settings.savedMethod': 'طریقہ محفوظ ہو گیا۔',
      'settings.savedAll': 'ترتیبات محفوظ ہو گئیں۔',
      'action.close': 'بند کریں',
      'action.back': 'واپس',
      'action.cancel': 'منسوخ',
      'action.saveAll': 'تمام ترتیبات محفوظ کریں',
      'method.title': 'اوقاتِ نماز کے حساب کا طریقہ',
      'method.autoActive': 'خودکار طریقہ فعال ہے',
      'method.autoAdopt': 'خودکار طریقہ اختیار کریں',
      'method.manualWarn': 'دستی طریقہ منتخب کرنے سے خودکار طریقہ معطل ہو جاتا ہے اور اوقات آپ کے ملک کے سرکاری جدول سے مختلف ہو سکتے ہیں۔',
      'method.selectedBadge': 'منتخب',
    },
    'bn': {
      'app.name': 'মিহরাব',
      'nav.prayer': 'সময়সূচি',
      'nav.hadith': 'হাদিস',
      'nav.quran': 'কুরআন',
      'nav.adhkar': 'যিকির',
      'nav.lessons': 'পাঠ',
      'nav.lessonsShort': 'পাঠ',
      'nav.mushaf': 'মুসহাফ',
      'nav.settings': 'সেটিংস',
      'prayer.next': 'পরবর্তী নামাজ',
      'prayer.calculating': 'হিসাব করা হচ্ছে…',
      'prayer.badgeNext': 'পরবর্তী',
      'prayer.regionSettings': 'অঞ্চল',
      'prayer.sectionTitle': 'নামাজের সময়সূচি',
      'prayer.unsyncedLocation': 'অবস্থান সিঙ্ক করা হয়নি',
      'prayer.noAdjustment': 'পরিবর্তন ছাড়া',
      'prayer.sunriseNoAdhan': 'আযান ছাড়া সূর্যোদয়',
      'prayer.notifEnabled': 'রিমাইন্ডার চালু',
      'prayer.reminderBefore': '{prayer}-এর {min} মি. আগে রিমাইন্ডার',
      'prayer.fajr': 'ফজর',
      'prayer.sunrise': 'সূর্যোদয়',
      'prayer.dhuhr': 'যোহর',
      'prayer.asr': 'আসর',
      'prayer.maghrib': 'মাগরিব',
      'prayer.isha': 'এশা',
      'prayer.friday': 'জুমা',
      'hadith.title': 'হাদিসসমূহ',
      'unit.min': 'মি.',
      'perf.tooltip': 'পারফরম্যান্স',
      'perf.eco': 'সাশ্রয়ী',
      'perf.balanced': 'সুষম',
      'perf.full': 'পূর্ণ',
      'perf.auto': 'ডিভাইস অনুযায়ী স্বয়ংক্রিয় নির্বাচন',
      'theme.toggle': 'হালকা / গাঢ় মোড',
      'theme.section': 'চেহারার সেটিংস',
      'theme.mode': 'রঙের মোড',
      'theme.modeSystem': 'সিস্টেম',
      'theme.modeLight': 'হালকা মোড',
      'theme.modeDark': 'গাঢ় মোড',
      'theme.modernStyle': 'আধুনিক শৈলী',
      'theme.choose': 'থিম নির্বাচন করুন',
      'lang.section': 'ইন্টারফেসের ভাষা',
      'settings.groupInterface': 'ইন্টারফেস',
      'settings.groupAppDevice': 'অ্যাপ ও ডিভাইস',
      'settings.groupHelp': 'সহায়তা',
      'settings.storageAndUsage': 'স্টোরেজ ও ডেটা',
      'settings.regionSection': 'অবস্থান ও হিসাবের পদ্ধতি',
      'settings.country': 'দেশ',
      'settings.city': 'শহর',
      'settings.method': 'হিসাবের পদ্ধতি',
      'settings.timeZone': 'টাইম জোন',
      'settings.adjustments': 'মিনিট সমন্বয় (+ / -)',
      'settings.resetAdjustments': 'রিসেট',
      'settings.pickCountry': 'দেশ নির্বাচন করুন',
      'settings.pickCity': 'শহর নির্বাচন করুন',
      'settings.noCities': 'এই দেশের কোনো শহর পাওয়া যায়নি।',
      'settings.savedCountry': 'দেশ সংরক্ষিত হয়েছে এবং সময় হালনাগাদ হয়েছে।',
      'settings.savedCity': 'শহর সংরক্ষিত হয়েছে এবং সময় হালনাগাদ হয়েছে।',
      'settings.savedAdjust': 'সমন্বয় সংরক্ষিত হয়েছে।',
      'settings.savedAuto': 'স্বয়ংক্রিয় পদ্ধতি চালু হয়েছে।',
      'settings.savedMethod': 'পদ্ধতি সংরক্ষিত হয়েছে।',
      'settings.savedAll': 'সেটিংস সংরক্ষিত হয়েছে।',
      'action.close': 'বন্ধ করুন',
      'action.back': 'ফিরে যান',
      'action.cancel': 'বাতিল',
      'action.saveAll': 'সব সেটিংস সংরক্ষণ করুন',
      'method.title': 'নামাজের সময় হিসাবের পদ্ধতি',
      'method.autoActive': 'স্বয়ংক্রিয় পদ্ধতি সক্রিয়',
      'method.autoAdopt': 'স্বয়ংক্রিয় পদ্ধতি ব্যবহার করুন',
      'method.manualWarn': 'ম্যানুয়াল পদ্ধতি বেছে নিলে স্বয়ংক্রিয় পদ্ধতি বাতিল হয় এবং আপনার দেশের সরকারি সময়সূচি থেকে ভিন্ন হতে পারে।',
      'method.selectedBadge': 'নির্বাচিত',
    },
  };

  /// Common default city names fallback before city JSON finishes loading asynchronously.
  static const Map<String, String> _commonCityAscii = {
    'الرباط': 'Rabat',
    'الدار البيضاء': 'Casablanca',
    'فاس': 'Fes',
    'مراكش': 'Marrakesh',
    'طنجة': 'Tangier',
    'مكة المكرمة': 'Makkah',
    'المدينة المنورة': 'Madinah',
    'الرياض': 'Riyadh',
    'جدة': 'Jeddah',
    'القاهرة': 'Cairo',
    'الإسكندرية': 'Alexandria',
    'إسطنبول': 'Istanbul',
    'أنقرة': 'Ankara',
    'جاكرتا': 'Jakarta',
    'كراتشي': 'Karachi',
    'لاهور': 'Lahore',
    'دكا': 'Dhaka',
    'باريس': 'Paris',
    'لندن': 'London',
    'دبي': 'Dubai',
    'أبو ظبي': 'Abu Dhabi',
    'الدوحة': 'Doha',
    'الكويت': 'Kuwait City',
    'عمان': 'Amman',
    'تونس': 'Tunis',
    'الجزائر': 'Algiers',
  };

  static Future<Map<String, String>> _loadRaw(String code) async {
    final cached = _cache[code];
    if (cached != null) return cached;
    try {
      final raw = await rootBundle.loadString('assets/locales/$code.json');
      final decoded = jsonDecode(raw) as Map<String, dynamic>;
      final map = <String, String>{
        for (final e in decoded.entries)
          if (e.value is String) e.key: e.value as String,
      };
      _cache[code] = map;
      return map;
    } catch (_) {
      return const {};
    }
  }

  static Future<void> _loadExtraTables() async {
    Future<Map<String, dynamic>> loadJson(String asset) async {
      try {
        return (jsonDecode(await rootBundle.loadString(asset)) as Map).cast<String, dynamic>();
      } catch (_) {
        return const {};
      }
    }
    _countryNames ??= await loadJson('assets/geography/country-names.json');
    _surahNames ??= await loadJson('assets/locales/surah-names.json');
    _islamicNames ??= await loadJson('assets/locales/islamic-names.json');
    _adhkarSections ??= await loadJson('assets/locales/adhkar-sections.json');
    if (_surahArToNum == null) {
      try {
        final list = jsonDecode(await rootBundle.loadString('assets/quran/hafs-surahs.json')) as List;
        _surahArToNum = {
          for (final item in list.whereType<Map>())
            if (item['name'] is String && item['number'] is num)
              (item['name'] as String).trim(): (item['number'] as num).toInt(),
        };
      } catch (_) {
        _surahArToNum = const {};
      }
    }
  }

  static Future<MihrabI18n> load(String? code) async {
    final lang = mihrabLanguageByCode(code);
    final ar = await _loadRaw('ar');
    _arReverseCache ??= {
      for (final e in ar.entries) e.value.trim(): e.key,
    };
    await _loadExtraTables();
    final catalog = lang.code == 'ar' ? ar : await _loadRaw(lang.code);
    return MihrabI18n._(lang, catalog, _arReverseCache!);
  }

  /// Sync fallback (Arabic) used only before async load finishes or in tests.
  static MihrabI18n fallbackAr() =>
      MihrabI18n._(mihrabLanguages.first, const {}, const {});

  /// Looks up a translation key from the official locale JSON, falling back to built-in 7-lang map.
  String t(String key, [String? fallback]) {
    final fromJson = _catalog[key];
    if (fromJson != null && fromJson.isNotEmpty) return fromJson;
    final fromBuiltins = _builtins[language.code]?[key];
    if (fromBuiltins != null && fromBuiltins.isNotEmpty) return fromBuiltins;
    if (fallback != null && fallback.isNotEmpty && language.code != 'ar') {
      final rev = localize(fallback);
      if (rev != fallback) return rev;
    }
    return fallback ?? _builtins['ar']?[key] ?? key;
  }

  /// Looks up [key] and interpolates `{param}` placeholders cleanly.
  String tParams(String key, Map<String, String> params, [String? fallback, String? enFallback]) {
    var out = t(key, language.code == 'ar' ? fallback : enFallback ?? fallback);
    params.forEach((k, v) => out = out.replaceAll('{$k}', v));
    return out;
  }

  /// Translates any Arabic string via exact reverse lookup in `assets/locales/ar.json` -> current catalog.
  String localize(String text) {
    if (language.code == 'ar' || text.isEmpty) return text;
    final trimmed = text.trim();
    final key = _arabicReverse[trimmed] ??
        _arabicReverse[trimmed.replaceAll('…', '...')] ??
        _arabicReverse[trimmed.replaceAll('...', '…')];
    if (key != null) {
      final translated = _catalog[key];
      if (translated != null && translated.isNotEmpty) return translated;
    }
    return text;
  }

  /// Concise alias for [localize]: translates an Arabic UI phrase using official locale JSONs.
  String tr(String arabicText, [String? enFallback]) {
    if (language.code == 'ar') return arabicText;
    final found = localize(arabicText);
    if (found != arabicText) return found;
    return enFallback ?? arabicText;
  }

  /// [tr] for a phrase with values: the template keeps `{name}` slots, so the catalogs hold one fixed
  /// phrase per language and each language places the values where its grammar needs them.
  /// `i18n.tf('بقي {n} يومًا', '{n} days left', {'n': days})`
  String tf(String arabicTemplate, String enTemplate, Map<String, Object?> values) {
    var s = tr(arabicTemplate, enTemplate);
    values.forEach((k, v) => s = s.replaceAll('{$k}', '${v ?? ''}'));
    return s;
  }

  String prayerName(String id, [String? fallback]) {
    final key = 'prayer.${id.toLowerCase()}';
    return t(key, fallback ?? id);
  }

  static const Map<String, List<String>> _weekdaysShort = {
    'ar': ['اثن', 'ثلا', 'أرب', 'خمي', 'جمع', 'سبت', 'أحد'],
    'en': ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'],
    'fr': ['Lun', 'Mar', 'Mer', 'Jeu', 'Ven', 'Sam', 'Dim'],
    'tr': ['Pzt', 'Sal', 'Çar', 'Per', 'Cum', 'Cmt', 'Paz'],
    'id': ['Sen', 'Sel', 'Rab', 'Kam', 'Jum', 'Sab', 'Min'],
    'ur': ['پیر', 'منگل', 'بدھ', 'جمعرات', 'جمعہ', 'ہفتہ', 'اتوار'],
    'bn': ['সোম', 'মঙ্গল', 'বুধ', 'বৃহ', 'শুক্র', 'শনি', 'রবি'],
  };

  static const Map<String, List<String>> _gregMonthsShort = {
    'ar': ['يناير', 'فبراير', 'مارس', 'أبريل', 'مايو', 'يونيو', 'يوليو', 'أغسطس', 'سبتمبر', 'أكتوبر', 'نوفمبر', 'ديسمبر'],
    'en': ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'],
    'fr': ['janv.', 'févr.', 'mars', 'avr.', 'mai', 'juin', 'juil.', 'août', 'sept.', 'oct.', 'nov.', 'déc.'],
    'tr': ['Oca', 'Şub', 'Mar', 'Nis', 'May', 'Haz', 'Tem', 'Ağu', 'Eyl', 'Eki', 'Kas', 'Ara'],
    'id': ['Jan', 'Feb', 'Mar', 'Apr', 'Mei', 'Jun', 'Jul', 'Agu', 'Sep', 'Okt', 'Nov', 'Des'],
    'ur': ['جنوری', 'فروری', 'مارچ', 'اپریل', 'مئی', 'جون', 'جولائی', 'اگست', 'ستمبر', 'اکتوبر', 'نومبر', 'دسمبر'],
    'bn': ['জানু', 'ফেব্রু', 'মার্চ', 'এপ্রিল', 'মে', 'জুন', 'জুলাই', 'আগস্ট', 'সেপ্টে', 'অক্টো', 'নভে', 'ডিসে'],
  };

  static const List<String> _hijriAr = [
    'محرم', 'صفر', 'ربيع الأول', 'ربيع الآخر', 'جمادى الأولى', 'جمادى الآخرة',
    'رجب', 'شعبان', 'رمضان', 'شوال', 'ذو القعدة', 'ذو الحجة',
  ];

  static const Map<String, Map<String, String>> _specialCities = {
    'مكة المكرمة': {'en': 'Makkah', 'fr': 'La Mecque', 'tr': 'Mekke', 'id': 'Mekah', 'ur': 'مکہ مکرمہ', 'bn': 'মক্কা'},
    'المدينة المنورة': {'en': 'Madinah', 'fr': 'Médine', 'tr': 'Medine', 'id': 'Madinah', 'ur': 'مدینہ منورہ', 'bn': 'মদিনা'},
  };

  String _lookupLang(Map? table, String key, String fallback) {
    if (language.code == 'ar' || table == null) return fallback;
    final entry = table[key];
    if (entry is Map) {
      final v = entry[language.code] ?? entry['en'];
      if (v is String && v.trim().isNotEmpty) return v.trim();
    }
    return fallback;
  }

  /// Short weekday name (1 = Monday .. 7 = Sunday) in the active UI language.
  String weekdayShort(int isoWeekday) {
    final list = _weekdaysShort[language.code] ?? _weekdaysShort['en']!;
    return list[(isoWeekday - 1).clamp(0, 6)];
  }

  /// Short Gregorian month name (1 = Jan .. 12 = Dec) in the active UI language.
  String gregMonthShort(int month) {
    final list = _gregMonthsShort[language.code] ?? _gregMonthsShort['en']!;
    return list[(month - 1).clamp(0, 11)];
  }

  /// Localized Hijri month name (1 = Muharram .. 12 = Dhul Hijjah).
  String hijriMonth(int month) {
    final m = month.clamp(1, 12);
    final ar = _hijriAr[m - 1];
    if (language.code == 'ar') return ar;
    return _lookupLang(_islamicNames?['hijriMonths'] as Map?, '$m', ar);
  }

  /// Phonetic transliteration of a Surah name by 1-based number.
  String surahName(int number, String arabicFallback) =>
      _lookupLang(_surahNames, '$number', arabicFallback);

  /// Phonetic transliteration of a Surah name given its Arabic name (e.g. 'الأنفال').
  String surahNameByArabic(String arabicName) {
    if (language.code == 'ar') return arabicName;
    final n = _surahArToNum?[arabicName.trim()];
    return n != null ? surahName(n, arabicName) : arabicName;
  }

  /// Localized lesson category/field name (e.g. 'aqeedah' -> 'Croyance' in FR).
  String lessonFieldName(String id, String arFallback, String enFallback) {
    if (language.code == 'ar') return arFallback;
    return _lookupLang(_islamicNames?['lessonFields'] as Map?, id, enFallback);
  }

  /// Localized Adhkar section title, description, and tag from `adhkar-sections.json`.
  String adhkarSectionTitle(String id, String arFallback, String enFallback) {
    if (language.code == 'ar') return arFallback;
    final entry = _adhkarSections?[id];
    if (entry is Map) return _lookupLang(entry, 'title', enFallback);
    return enFallback;
  }

  String adhkarSectionDesc(String id, String arFallback, String enFallback) {
    if (language.code == 'ar') return arFallback;
    final entry = _adhkarSections?[id];
    if (entry is Map) return _lookupLang(entry, 'desc', enFallback);
    return enFallback;
  }

  String adhkarSectionTag(String id, String arFallback, String enFallback) {
    if (language.code == 'ar') return arFallback;
    final entry = _adhkarSections?[id];
    if (entry is Map) return _lookupLang(entry, 'tag', enFallback);
    return enFallback;
  }

  /// Phonetic transliteration of a scholar's name (short or full).
  String scholarName(String arabicName) =>
      _lookupLang(_islamicNames?['scholars'] as Map?, arabicName.trim(), arabicName);

  /// Localized hadith grade (e.g. 'صحيح' -> 'Sahih').
  String hadithGrade(String arabicGrade) =>
      _lookupLang(_islamicNames?['hadithGrades'] as Map?, arabicGrade.trim(), arabicGrade);

  /// Phonetic transliteration of a hadith narrator (`rawi`).
  String narratorName(String arabicRawi) =>
      _lookupLang(_islamicNames?['narrators'] as Map?, arabicRawi.trim(), arabicRawi);

  /// Localized hadith Takhrij/source (e.g. 'رواه مسلم' -> 'Muslim' / 'Mouslim' / 'Müslim').
  String hadithBook(String arabicBook) {
    if (language.code == 'ar') return arabicBook;
    var s = arabicBook.trim();
    const books = {
      'متفق عليه': {'en': 'Al-Bukhari & Muslim', 'fr': 'Al-Boukhârî et Mouslim', 'tr': 'Buhârî ve Müslim', 'id': 'Bukhari & Muslim', 'ur': 'متفق علیہ', 'bn': 'বুখারি ও মুসলিম'},
      'رواه البخاري ومسلم': {'en': 'Al-Bukhari & Muslim', 'fr': 'Al-Boukhârî et Mouslim', 'tr': 'Buhârî ve Müslim', 'id': 'Bukhari & Muslim', 'ur': 'بخاری و مسلم', 'bn': 'বুখারি ও মুসলিম'},
      'رواه مسلم': {'en': 'Muslim', 'fr': 'Mouslim', 'tr': 'Müslim', 'id': 'Muslim', 'ur': 'مسلم', 'bn': 'মুসলিম'},
      'رواه البخاري': {'en': 'Al-Bukhari', 'fr': 'Al-Boukhârî', 'tr': 'Buhârî', 'id': 'Al-Bukhari', 'ur': 'بخاری', 'bn': 'বুখারি'},
      'رواه الترمذي': {'en': 'At-Tirmidhi', 'fr': 'At-Tirmidhî', 'tr': 'Tirmizî', 'id': 'At-Tirmidzi', 'ur': 'ترمذی', 'bn': 'তিরমিজি'},
      'رواه أبو داود': {'en': 'Abu Dawud', 'fr': 'Abou Dâwoud', 'tr': 'Ebû Dâvûd', 'id': 'Abu Dawud', 'ur': 'ابوداؤد', 'bn': 'আবু দাউদ'},
      'رواه النسائي': {'en': "An-Nasa'i", 'fr': "An-Nasâ'î", 'tr': 'Nesâî', 'id': "An-Nasa'i", 'ur': 'نسائی', 'bn': 'নাসায়ি'},
      'رواه ابن ماجه': {'en': 'Ibn Majah', 'fr': 'Ibn Mâjah', 'tr': 'İbn Mâce', 'id': 'Ibnu Majah', 'ur': 'ابن ماجہ', 'bn': 'ইবনু মাজাহ'},
      'رواه أحمد': {'en': 'Ahmad', 'fr': 'Ahmad', 'tr': 'Ahmed', 'id': 'Ahmad', 'ur': 'احمد', 'bn': 'আহমদ'},
    };
    final exact = books[s]?[language.code];
    if (exact != null) return exact;
    return s;
  }

  /// Formats a country record in the current UI language (uses official CLDR table first).
  String countryName(Map country) {
    final code = '${country['code'] ?? ''}'.trim().toUpperCase();
    if (code.isNotEmpty) {
      final entry = _countryNames?[code];
      if (entry is Map) {
        final v = entry[language.code];
        if (v is String && v.trim().isNotEmpty) return v.trim();
      }
    }
    if (language.code == 'ar') return '${country['name'] ?? ''}';
    final aliases = (country['aliases'] as List?)?.whereType<String>().toList() ?? const [];
    for (final a in aliases) {
      if (!containsArabicScript(a) && a.trim().isNotEmpty) return a.trim();
    }
    return '${country['name'] ?? country['code'] ?? ''}';
  }

  /// Formats a city record in the current UI language (e.g. "Rabat" in EN, "রাবাত" in BN, "رباط" in UR).
  String cityName(Map city) {
    final raw = '${city['city'] ?? ''}'.trim();
    if (language.code == 'ar') return raw;
    final special = _specialCities[raw]?[language.code];
    if (special != null) return special;
    final locNames = city['localizedNames'];
    if (locNames is Map) {
      final exact = locNames[language.code];
      if (exact is String && exact.trim().isNotEmpty) return exact.trim();
    }
    if (language.code == 'en') {
      final ascii = city['asciiName'];
      if (ascii is String && ascii.trim().isNotEmpty) return ascii.trim();
    }
    final native = city['nativeName'];
    if (native is String && native.trim().isNotEmpty) return native.trim();
    final ascii = city['asciiName'];
    if (ascii is String && ascii.trim().isNotEmpty) return ascii.trim();
    return _commonCityAscii[raw] ?? raw;
  }

  /// Formats the header location string (`الرباط، المملكة المغربية` in AR, `Rabat, Morocco` in EN).
  String formatPlace(
    Map<String, dynamic> location,
    List<dynamic> countries, {
    List<dynamic>? loadedCities,
  }) {
    final rawCity = '${location['city'] ?? ''}'.trim();
    final rawCountry = '${location['country'] ?? ''}'.trim();
    final code = '${location['countryCode'] ?? ''}'.trim().toUpperCase();

    if (language.code == 'ar') {
      // The current (short) Arabic name by code: saved locations may carry an older long name.
      final short = code.isEmpty
          ? null
          : countries.whereType<Map>().where((c) => '${c['code']}'.toUpperCase() == code).map((c) => '${c['name']}').firstOrNull;
      return [rawCity, short ?? rawCountry].where((s) => s.isNotEmpty).join('، ');
    }

    var countryOut = rawCountry;
    for (final c in countries.whereType<Map>()) {
      if ((code.isNotEmpty && '${c['code']}'.toUpperCase() == code) ||
          (rawCountry.isNotEmpty && '${c['name']}' == rawCountry)) {
        countryOut = countryName(c);
        break;
      }
    }

    var cityOut = rawCity;
    if (loadedCities != null) {
      for (final c in loadedCities.whereType<Map>()) {
        if ('${c['city']}' == rawCity || '${c['asciiName']}' == rawCity) {
          cityOut = cityName(c);
          break;
        }
      }
    }
    if (cityOut == rawCity && containsArabicScript(rawCity)) {
      cityOut = _specialCities[rawCity]?[language.code] ?? _commonCityAscii[rawCity] ?? rawCity;
    }

    final sep = isRtl ? '، ' : ', ';
    return [cityOut, countryOut].where((s) => s.isNotEmpty).join(sep);
  }

  static MihrabI18n of(BuildContext context) {
    final scope = context.dependOnInheritedWidgetOfExactType<MihrabI18nScope>();
    return scope?.i18n ?? fallbackAr();
  }
}

class MihrabI18nScope extends InheritedWidget {
  const MihrabI18nScope({
    super.key,
    required this.i18n,
    required super.child,
  });

  final MihrabI18n i18n;

  @override
  bool updateShouldNotify(covariant MihrabI18nScope oldWidget) =>
      oldWidget.i18n.language.code != i18n.language.code;
}

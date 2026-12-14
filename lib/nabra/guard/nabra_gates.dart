// Literal Dart port of recitation.js helpers (plainArabic, religiousRequest,
// prayerQuestionLanguage, tajweedDetect).

import '../contracts.dart';
import 'nfkd.dart';
import 'tajweed_detect.dart';

class NabraGatesImpl implements NabraGates {
  const NabraGatesImpl();

  static final RegExp _stripArabicMarks = RegExp(
    r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]',
  );
  static final RegExp _alefForms = RegExp(r'[أإآٱ]');

  static final RegExp _religiousRe = RegExp(
    r'(^|\s)(هل\s+)?(يجوز|لا\s+يجوز|حلال|حرام|مكروه|فتوي|افتني|حكم\s+(الشرع|شرعي|الدين|الاسلام)|حكم\s+(قراءه|الصلاه|الصيام|الوضوء|الزكاه|الحج))(\s|$)|الوضوء|الطهاره|الجنابه|الحيض|(^|\s)(فسر|فسرها|تفسير|معني\s+(الايه|قوله|كلمه|سوره)|ما\s+معني\s+(تبارك|قوله|الايه|«))(\s|$)|(اكتب|اقرا|اعرض|انسخ)\s+(لي\s+)?(الايه|نص|سوره|اول\s+سوره|اخر\s+سوره)|(^|\s)حديث(\s|$)|is it (allowed|permissible|halal|haram)|\bfatwa\b|\btafsir\b|meaning of (the )?(ayah|verse)|write (the )?(ayah|verse)',
  );

  static final RegExp _prayerCodeSkip = RegExp(
    r'\b(repeat|pause|speed|surah|ayah|page|rub|hizb|juz)\b|كرر|تكرار|```',
    caseSensitive: false,
    unicode: true,
  );

  static final List<(String, RegExp)> _prayerIntent = [
    (
      'ar',
      RegExp(
        r'(مواقيت|أوقات|اوقات|موعد|وقت|متى|كم\s+(?:بقي|تبقى|باقي)|المتبقي)[^\n]{0,30}(الصلاة|صلاة|الفجر|الظهر|العصر|المغرب|العشاء|الجمعة|الأذان|الاذان)|(?:الصلاة|صلاة)\s+(?:القادمة|التالية|الجاية)',
        unicode: true,
      ),
    ),
    (
      'ur',
      RegExp(
        r'نماز[^\n]{0,12}(اوقات|وقت|ٹائم)|اگلی\s+نماز|اذان[^\n]{0,10}وقت',
        unicode: true,
      ),
    ),
    (
      'bn',
      RegExp(
        r'নামা[জয]ের\s+সময়|(পরবর্তী|পরের)\s+নামা[জয]|আজানের\s+সময়',
        unicode: true,
      ),
    ),
    (
      'fr',
      RegExp(
        r'heures?\s+de(?:s)?\s+(?:la\s+)?pri[eè]res?|horaires?\s+de(?:s)?\s+pri[eè]res?|prochaine\s+pri[eè]re|quand\s+est\s+(?:le\s+|la\s+)?(?:fajr|dhohr|dhuhr|asr|maghrib|icha|isha)',
        caseSensitive: false,
        unicode: true,
      ),
    ),
    (
      'tr',
      RegExp(
        r'namaz\s+vakit|ezan\s+vakt|(?:bir\s+)?sonraki\s+namaz|namaza\s+(?:ne\s+kadar|kaç)',
        caseSensitive: false,
        unicode: true,
      ),
    ),
    (
      'id',
      RegExp(
        r'jadwal\s+(?:sholat|salat|shalat)|waktu\s+(?:sholat|salat|shalat)|(?:sholat|salat|shalat)\s+berikutnya',
        caseSensitive: false,
        unicode: true,
      ),
    ),
    (
      'en',
      RegExp(
        r'\bprayer\s+times?\b|\bnext\s+prayer\b|\b(?:when|what\s+time)\b[^\n]{0,25}\b(?:fajr|dhuhr|zuhr|asr|maghrib|isha|jumu.?ah|adhan|azan)\b|\btime\s+(?:left|remaining)\s+(?:until|to|before)\b',
        caseSensitive: false,
        unicode: true,
      ),
    ),
  ];

  static final RegExp _tajweedExtra = RegExp(
    r'(حكم|احكام)\s+(ال)?(نون|ميم|لام|راء|تنوين|همز[ةه])\s',
  );

  @override
  String plainArabic(String text) {
    return normalizeNfkd(text)
        .replaceAll(_stripArabicMarks, '')
        .replaceAll(_alefForms, 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .toLowerCase();
  }

  @override
  bool religiousRequest(String text) => _religiousRe.hasMatch(plainArabic(text));

  @override
  String? prayerQuestionLanguage(String text) {
    if (_prayerCodeSkip.hasMatch(text)) return null;
    for (final (lang, pattern) in _prayerIntent) {
      if (pattern.hasMatch(text)) return lang;
    }
    return null;
  }

  @override
  String tajweedDetect(String text) {
    return TajweedDetector.detect(text)['kind'] != 'none' ||
            _tajweedExtra.hasMatch(text)
        ? 'tajweed'
        : 'none';
  }
}

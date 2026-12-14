// Literal port of mihrab-phone/src/ui/nabra-intent.js ('nabra-intent-1', IR 'nabra-ir-1').

import 'dart:math' as math;

import '../contracts.dart';
import 'unicode_norm.dart';

class NabraIntentImpl implements NabraIntent {
  NabraIntentImpl();

  static const String version = NabraIntent.version;
  static const String irSchema = NabraIntent.irSchema;

  static const List<String> _units = [
    'ayah',
    'surah',
    'page',
    'rub',
    'hizb',
    'juz',
  ];

  static const List<String> _surahAr = [
    'الفاتحة', 'البقرة', 'آل عمران', 'النساء', 'المائدة', 'الأنعام', 'الأعراف',
    'الأنفال', 'التوبة', 'يونس', 'هود', 'يوسف', 'الرعد', 'إبراهيم', 'الحجر',
    'النحل', 'الإسراء', 'الكهف', 'مريم', 'طه', 'الأنبياء', 'الحج', 'المؤمنون',
    'النور', 'الفرقان', 'الشعراء', 'النمل', 'القصص', 'العنكبوت', 'الروم',
    'لقمان', 'السجدة', 'الأحزاب', 'سبأ', 'فاطر', 'يس', 'الصافات', 'ص', 'الزمر',
    'غافر', 'فصلت', 'الشورى', 'الزخرف', 'الدخان', 'الجاثية', 'الأحقاف', 'محمد',
    'الفتح', 'الحجرات', 'ق', 'الذاريات', 'الطور', 'النجم', 'القمر', 'الرحمن',
    'الواقعة', 'الحديد', 'المجادلة', 'الحشر', 'الممتحنة', 'الصف', 'الجمعة',
    'المنافقون', 'التغابن', 'الطلاق', 'التحريم', 'الملك', 'القلم', 'الحاقة',
    'المعارج', 'نوح', 'الجن', 'المزمل', 'المدثر', 'القيامة', 'الإنسان',
    'المرسلات', 'النبأ', 'النازعات', 'عبس', 'التكوير', 'الانفطار', 'المطففين',
    'الانشقاق', 'البروج', 'الطارق', 'الأعلى', 'الغاشية', 'الفجر', 'البلد',
    'الشمس', 'الليل', 'الضحى', 'الشرح', 'التين', 'العلق', 'القدر', 'البينة',
    'الزلزلة', 'العاديات', 'القارعة', 'التكاثر', 'العصر', 'الهمزة', 'الفيل',
    'قريش', 'الماعون', 'الكوثر', 'الكافرون', 'النصر', 'المسد', 'الإخلاص',
    'الفلق', 'الناس',
  ];

  // ---------- normalization ----------
  @override
  String normalize(String text) {
    return normalizeNfkc(text)
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ک', 'ك')
        .replaceAll(RegExp(r'[یىےۓ]'), 'ي')
        .replaceAll(RegExp(r'[ہۃ]'), 'ه')
        .replaceAll(RegExp(r'ة(?=\s|$|[^\p{L}])', unicode: true), 'ه')
        .replaceAllMapped(
          RegExp(r'[٠-٩]'),
          (m) => '${m.group(0)!.codeUnitAt(0) - 0x660}',
        )
        .replaceAllMapped(
          RegExp(r'[۰-۹]'),
          (m) => '${m.group(0)!.codeUnitAt(0) - 0x6F0}',
        )
        .replaceAllMapped(
          RegExp(r'[০-৯]'),
          (m) => '${m.group(0)!.codeUnitAt(0) - 0x9E6}',
        )
        .replaceAll(RegExp(r'[،؛]'), ',')
        .replaceAll(RegExp("[’‘`´]"), "'")
        .toLowerCase()
        .replaceAll(RegExp(r'\s+'), ' ')
        .trim();
  }

  String _nameKey(String s) {
    return normalize(s)
        .replaceFirst(
          RegExp(r"^(?:al|an|ar|as|at|ad|az|ash|adh)[-\s']+", unicode: true),
          '',
        )
        .replaceFirst(RegExp(r'^ال', unicode: true), '')
        .replaceAll(RegExp(r"[-\s'.]"), '')
        .replaceFirst(RegExp(r'ah$', unicode: true), 'a');
  }

  // ---------- lexicon (normalized forms) ----------
  static String _lexNorm(String p) => p
      .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
      .replaceAll('ک', 'ك')
      .replaceAll(RegExp(r'[یىےۓ]'), 'ي')
      .replaceAll(RegExp(r'[ہۃة]'), 'ه');

  static const String _l = r'(?<![\p{L}\p{N}])';
  static const String _r = r'(?![\p{L}])';

  static final Map<String, String> _unitWords = {
    'ayah': _lexNorm(
      r'ايات|ايه|اية|الايات|الايه|لايه|ayahs?|ayat|ayet\p{L}*|verses?|versets?|آیات|آیت|ایت|আয়াত\S*',
    ),
    'surah': _lexNorm(
      r'سوره|السوره|سورت|سورہ|সুরা\S*|suras?|surahs?|surat|sourates?|sure\p{L}*|chapter|সূরা\S*',
    ),
    'page': _lexNorm(
      r'صفحات|صفحه|الصفحه|الصفحات|صفحہ|pages?|sayfa\p{L}*|halaman|পৃষ্ঠা\S*',
    ),
    'rub': _lexNorm(
      r"ارباع|ربع|الربع|rub'?|roub'?|quarter|quart|seperempat|রুব\S*",
    ),
    'hizb': _lexNorm(r'احزاب|حزب|الحزب|hizb|hizib|হিযব\S*'),
    'juz': _lexNorm(
      r"اجزاء|جزء|الجزء|پاره|پارہ|juz'?|jouz'?|cüz\p{L}*|cuz\p{L}*|para|জুয\S*|পারা",
    ),
  };

  static final String _unitAlternation = _unitWords.values.join('|');

  static final RegExp _unitRe = RegExp(
    '$_l(?:[وفب]?لل|[وفبل])?(${_unitWords.entries.map((e) => '(?<${e.key}>${e.value})').join('|')})$_r',
    caseSensitive: false,
    unicode: true,
  );

  static final String _countNoun = _lexNorm(
    'مرات|مره|times?|x|fois|kez|kere|defa|kat|بار|دفعه|دفعہ|বার|kali',
  );

  static final Map<int, String> _wordNum = {
    1: _lexNorm('واحده|واحد|one|une|un|bir|ایک|এক|satu|sekali'),
    2: _lexNorm('اثنتين|اثنين|two|deux|iki|دو|দুই|dua'),
    3: _lexNorm('ثلاث|ثلاثه|three|trois|üç|uc|تین|তিন|tiga'),
    4: _lexNorm('اربع|اربعه|four|quatre|dört|dort|چار|চার|empat'),
    5: _lexNorm('خمس|خمسه|five|cinq|beş|bes|پانچ|পাঁচ|lima'),
    6: _lexNorm('ست|سته|six|altı|alti|چھ|ছয়|enam'),
    7: _lexNorm('سبع|سبعه|seven|sept|yedi|سات|সাত|tujuh'),
    8: _lexNorm('ثماني|ثمان|eight|huit|sekiz|آٹھ|আট|delapan'),
    9: _lexNorm('تسع|تسعه|nine|neuf|dokuz|نو|নয়|sembilan'),
    10: _lexNorm('عشر|عشره|ten|dix|on|دس|দশ|sepuluh'),
  };

  static final Map<int, String> _ordinal = {
    1: _lexNorm(
      'الاول|الاولي|اول|first|premier|premiere|première|ilk|birinci|پہلا|پہلی|পহলা|প্রথম|pertama',
    ),
    2: _lexNorm(
      'الثاني|الثانيه|التاني|التانيه|second|deuxieme|deuxième|ikinci|دوسرا|دوسری|দ্বিতীয়|kedua',
    ),
    3: _lexNorm(
      'الثالث|الثالثه|التالت|التالته|third|troisieme|troisième|üçüncü|ucuncu|تیسرا|تیسری|তৃতীয়|ketiga',
    ),
    4: _lexNorm(
      'الرابع|الرابعه|fourth|quatrieme|dördüncü|چوتھا|চতুর্থ|keempat',
    ),
    5: _lexNorm(
      'الخامس|الخامسه|fifth|cinquieme|cinquième|beşinci|پانچواں|পঞ্চম|kelima',
    ),
    6: _lexNorm(
      'السادس|السادسه|sixth|sixieme|sixième|altıncı|altinci|چھٹا|چھٹی|ষষ্ঠ|keenam',
    ),
    7: _lexNorm(
      'السابع|السابعه|seventh|septieme|septième|yedinci|ساتواں|ساتویں|সপ্তম|ketujuh',
    ),
    8: _lexNorm(
      'الثامن|الثامنه|eighth|huitieme|huitième|sekizinci|آٹھواں|آٹھویں|অষ্টম|kedelapan',
    ),
    9: _lexNorm(
      'التاسع|التاسعه|ninth|neuvieme|neuvième|dokuzuncu|نواں|نویں|নবম|kesembilan',
    ),
    10: _lexNorm(
      'العاشر|العاشره|tenth|dixieme|dixième|onuncu|دسواں|دسویں|দশম|kesepuluh',
    ),
  };

  static final String _rangeSep = _lexNorm(
    r"\s*(?:\.\.\.?|-|–|—|~|to|till|until|through|thru|ile|لحد|لغايه|لغايت|لين|ل(?=\s*\d)|الي|حتي|a|à|au|jusqu'?(?:a|à|au)|'?(?:den|dan|ten|tan)|سے|থেকে|sampai|hingga|s/d)\s*",
  );

  static final Map<String, String> _words = {
    'repeat': _lexNorm(
      r'كرر|تكرر|نكرر|اكرر|كرري|كرروا|يعيد|تعيد|اعد|عيدلي|عيد لي|عيد|اعاده|تكرار|يكرر|ردد|repeat|repeats|repeating|loop|replay|répète|repete|répéter|repeter|rejoue|tekrarla\p{L}*|tekrar|دہرائیں|دہراؤ|دوہرائیں|دہرا\S*|পুনরাবৃত্তি|রিপিট|ulangi|ulang|ulangkan',
    ),
    'each': _lexNorm(
      'كل|لكل|each|every|chaque|tous les|her|ہر|প্রতিটি|প্রত্যেক|setiap|masing',
    ),
    'block': _lexNorm(
      'المقطع|مقطع|كمقطع|ككتله|كتله|متتاليه|متتاليتين|together|as a block|as one|block|passage|ensemble|bloc|blok|birlikte|ایک ساتھ|একসাথে|bersama|sekaligus',
    ),
    'wird': _lexNorm('الورد|ورد|وردي|wird|vird|ورد|ওয়ার্দ|উইর্দ'),
    'all': _lexNorm(
      r'كل|كامل|كله|جميع|whole|entire|all|everything|tout|toute|entier|tüm|bütün|tamam\p{L}*|پورا|পুরো|সব|seluruh|semua',
    ),
    'only': _lexNorm(
      'فقط|only|just|uniquement|seulement|sadece|yalnız|صرف|শুধু|hanya|saja',
    ),
    'clip': _lexNorm(
      r'الجزء الذي|ما يقع|داخل حدود|only the part|the part (?:of it )?(?:that|inside)|inside only|uniquement la partie|la partie|içindeki kısm\p{L}*|کا حصہ|অংশটুকু|bagian yang',
    ),
    'automatic': _lexNorm(
      r'تلقائي\S*|تلقائيا|اليا|الاليه|بشكل الي|automatic\S*|automatique\S*|otomatik\S*|خودکار|স্বয়ংক্রিয়\S*|otomatis',
    ),
    'pause': _lexNorm(
      r'انتظر|توقف|وقفه|اسكت|صمت|pause|wait|stop for|attends|attendre|bekle\p{L}*|duraklat\p{L}*|رکیں|وقفہ|বিরতি|অপেক্ষা|jeda|tunggu',
    ),
    'between': _lexNorm(
      r'بين الايات|بعد كل|بين كل|before moving|between (?:each|every|the) (?:ayah|verse)s?|after each|entre (?:chaque|les) versets?|après chaque|her ayet\p{L}* (?:arasında|sonra)|ہر آیت کے بعد|প্রতিটি আয়াতের পর|setiap ayat',
    ),
    'reply': _lexNorm(
      r'بين التكرارات|بين الاعادات|ترديد|للترديد|between (?:the )?(?:repetitions|repeats|replays)|entre les répétitions|tekrarlar arasında|تکرار کے درمیان|পুনরাবৃত্তির মাঝে|antar pengulangan',
    ),
    'seconds': _lexNorm(
      'ثوان|ثواني|ثانيه|ثانيتين|seconds?|secs?|s|secondes?|saniye|سیکنڈ|সেকেন্ড|detik',
    ),
    'minutes': _lexNorm(
      'دقائق|دقيقه|دقيقتين|minutes?|mins?|minutes|dakika|منٹ|মিনিট|menit',
    ),
    'speed': _lexNorm('سرعه|السرعه|speed|vitesse|hız|hiz|رفتار|গতি|kecepatan'),
    'absolute': _lexNorm(
      'مطلق|في المصحف|من المصحف|absolute|global|in the mushaf|du mushaf|absolu|mutlak|mushaf|مصحف|মুসহাফ',
    ),
    'relative': _lexNorm(
      r'نسبي|من الورد|في الورد|relative|of the wird|in the wird|du wird|vird\p{L}* içinde|ورد کا|উইর্দের|dalam wird',
    ),
    'firstN': _lexNorm('اول|first|premiers?|premières?|ilk|پہلے|প্রথম|pertama'),
    'yes': _lexNorm(
      "نعم|اي|ايوه|اجل|موافق|تمام|حسنا|طيب|اكتب|اكتبه|نفذ|yes|yeah|yep|ok|okay|sure|go ahead|do it|write it|oui|d'accord|vas-?y|evet|tamam|olur|ہاں|جی|ٹھیک|হ্যাঁ|ঠিক আছে|ya|iya|oke|baik",
    ),
    'no': _lexNorm(
      'لا|كلا|الغ|الغي|no|nope|cancel|non|annule|hayır|hayir|iptal|نہیں|منسوخ|না|বাতিল|tidak|batal|jangan',
    ),
    'plan': _lexNorm(
      'خطه|خطة|plan|planning|rencana|program|programme|منصوبہ|پلان|পরিকল্পনা|পরিকল্পনা',
    ),
    'memorize': _lexNorm(
      r'حفظ|احفظ|للحفظ|memoriz\p{L}*|memoris\p{L}*|mémoris\p{L}*|hifz|ezber\p{L}*|حفظ|মুখস্থ|hafal\p{L}*|menghafal',
    ),
    'review': _lexNorm(
      r"مراجعه|المراجعه|للمراجعه|راجع|review|revision|revise|révision|reviser|réviser|tekrar\s*(?:için|planı)|murojaah|muraja'?ah|دہرائی|ریویژن|রিভিশন|পুনরালোচনা|mengulang hafalan",
    ),
    'light': _lexNorm(r'خفيف\S*|light|léger|legere|hafif|ہلکا|হালকা|ringan'),
    'focused': _lexNorm(
      r'مكثف\S*|مركز\S*|focused|intensive|intense|intensif|yoğun|yogun|گہرا|নিবিড়|fokus',
    ),
  };

  static final Map<String, RegExp> _hasReCache = {
    for (final e in _words.entries)
      e.key: RegExp(
        '$_l(?:[وفبل]|[وفبل]?ال)?(?:${e.value})$_r',
        caseSensitive: false,
        unicode: true,
      ),
  };

  static bool _has(String text, String key) => _hasReCache[key]!.hasMatch(text);

  List<String> _durationsNorm(String n) {
    final unit = '(?:${_words['seconds']}|${_words['minutes']})';
    final wordVals = _wordNum.values.join('|');
    final re = RegExp(
      '$_l(?:[وفبل])?(\\d+(?:[.,]\\d+)?|$wordVals)\\s*$unit$_r',
      caseSensitive: false,
      unicode: true,
    );
    final found = <String>[
      for (final m in re.allMatches(n)) m.group(1)!,
    ];
    final dualRe = RegExp(
      r'(?<![\p{L}])(?:[وفبل])?(ثانيتين|دقيقتين)(?![\p{L}])',
      unicode: true,
    );
    for (final m in dualRe.allMatches(n)) {
      found.add(m.group(1)!);
    }
    return found;
  }

  @override
  List<String> durations(String text) => _durationsNorm(normalize(text));

  // ---------- small parsers ----------
  ({int value, int index, int length})? _parseCount(String text) {
    final n = normalize(text);
    var m = RegExp(
      '$_l(\\d+)\\s*(?:$_countNoun)$_r',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(n);
    if (m != null) {
      return (
        value: int.parse(m.group(1)!),
        index: m.start,
        length: m.end - m.start,
      );
    }
    m = RegExp(r'(?<![\p{L}])(\d+)(?:বার)', unicode: true).firstMatch(n);
    if (m != null) {
      return (
        value: int.parse(m.group(1)!),
        index: m.start,
        length: m.end - m.start,
      );
    }
    m = RegExp(
      '$_l(مرتين|مرتان|twice|deux fois|iki kez|iki kere|دو بار|দুইবার|dua kali)$_r',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(n);
    if (m != null) return (value: 2, index: m.start, length: m.end - m.start);
    m = RegExp(
      '$_l(once|une fois|bir kez|bir kere|ایک بار|একবার|sekali)$_r',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(n);
    if (m != null) return (value: 1, index: m.start, length: m.end - m.start);
    m = RegExp('$_l(thrice)$_r', caseSensitive: false, unicode: true)
        .firstMatch(n);
    if (m != null) return (value: 3, index: m.start, length: m.end - m.start);

    for (final entry in _wordNum.entries) {
      m = RegExp(
        '$_l(?:${entry.value})\\s*(?:$_countNoun)$_r',
        caseSensitive: false,
        unicode: true,
      ).firstMatch(n);
      if (m != null) {
        return (value: entry.key, index: m.start, length: m.end - m.start);
      }
      m = RegExp(
        '$_l(?:${entry.value})(?:বার)',
        caseSensitive: false,
        unicode: true,
      ).firstMatch(n);
      if (m != null) {
        return (value: entry.key, index: m.start, length: m.end - m.start);
      }
    }
    m = RegExp(
      '$_l(?:$_countNoun)\\s*(\\d+)$_r',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(n);
    if (m != null) {
      return (
        value: int.parse(m.group(1)!),
        index: m.start,
        length: m.end - m.start,
      );
    }
    m = RegExp(r'=\s*(\d+)(?!\s*[.\d]*\s*s\b)', unicode: true).firstMatch(n);
    if (m != null) {
      return (
        value: int.parse(m.group(1)!),
        index: m.start,
        length: m.end - m.start,
      );
    }
    m = RegExp(
      '$_l(مره واحده|مره فقط)$_r',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(n);
    if (m != null) return (value: 1, index: m.start, length: m.end - m.start);
    return null;
  }

  ({num seconds, int? index, int? length})? _parseDuration(String n) {
    final m = RegExp(
      '$_l(\\d+(?:[.,]\\d+)?)\\s*(${_words['seconds']}|${_words['minutes']})$_r',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(n);
    if (m == null) {
      if (n.contains('ثانيتين')) return (seconds: 2, index: null, length: null);
      if (n.contains('دقيقتين')) {
        return (seconds: 120, index: null, length: null);
      }
      return null;
    }
    final value = tryParseJsNumber(m.group(1)!.replaceAll(',', '.'))!;
    final isMin = RegExp(
      '^(?:${_words['minutes']})\$',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(m.group(2)!);
    final secs = isMin ? _mulNum(value, 60) : value;
    return (seconds: secs, index: m.start, length: m.end - m.start);
  }

  static num _mulNum(num a, int b) {
    final prod = a * b;
    if (prod is int) return prod;
    final t = prod.truncate();
    return prod == t.toDouble() ? t : prod;
  }

  num? _parseSpeed(String n) {
    final m = RegExp(
          '$_l(?:${_words['speed']})\\s*(?:=|:|الي|to|à|a|ke|কে)?\\s*(\\d+(?:[.,]\\d+)?)',
          caseSensitive: false,
          unicode: true,
        ).firstMatch(n) ??
        RegExp(
          r'(\d+(?:[.,]\d+)?)\s*x\s*(?:speed|سرعه|vitesse)',
          caseSensitive: false,
          unicode: true,
        ).firstMatch(n);
    return m != null ? tryParseJsNumber(m.group(1)!.replaceAll(',', '.')) : null;
  }

  static final String _filler = _lexNorm(
    r'(?:(?:رقم|number|no\.?|n°|numéro|numero|numara\p{L}*|نمبر|নম্বর|nomor|ke-?)\s*)?(?:(?:from|من|de|des|du|dari|থেকে|starting at)\s+)?',
  );

  static final String _last = _lexNorm(
    'الاخير|الاخيره|last|dernier|derniere|dernière|sonuncu|son|آخری|শেষ|terakhir',
  );

  ({int from, int? to, int consumed, bool ordinal, bool firstN})? _numbersAfter(
    String n,
    int end,
  ) {
    final tail = n.substring(end, math.min(n.length, end + 48));
    if (RegExp(
      '^\\s*$_filler\\d+(?:$_rangeSep\\d+)?\\s*\\.?\\s*(?:[وفبل])?(?:$_unitAlternation)(?![\\p{L}])',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(tail)) {
      return null;
    }

    var m = RegExp(
      '^\\s*$_filler(\\d+(?:\\s*(?:و|,|and)\\s*\\d+)+)(?![\\d.])(?!\\s*(?:$_countNoun)(?![\\p{L}]))',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(tail);
    if (m != null) {
      final nums = m
          .group(1)!
          .split(RegExp(r'\s*(?:و|,|and)\s*', caseSensitive: false))
          .map(int.parse)
          .toList();
      var contiguous = nums.length >= 2;
      for (var idx = 1; idx < nums.length && contiguous; idx++) {
        if (nums[idx] != nums[idx - 1] + 1) contiguous = false;
      }
      if (contiguous) {
        return (
          from: nums.first,
          to: nums.last,
          consumed: m.end,
          ordinal: false,
          firstN: false,
        );
      }
    }

    m = RegExp(
      '^\\s*$_filler(\\d+)(?:$_rangeSep(?:(?:$_unitAlternation)\\s*)?(\\d+))?(?![\\d.])(?!\\s*(?:$_countNoun)(?![\\p{L}]))',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(tail);
    if (m != null &&
        RegExp(
          '^\\s*(?:[وفبل])?(?:$_unitAlternation)(?![\\p{L}])',
          caseSensitive: false,
          unicode: true,
        ).hasMatch(tail.substring(m.end))) {
      m = null;
    }
    if (m != null) {
      return (
        from: int.parse(m.group(1)!),
        to: m.group(2) != null ? int.parse(m.group(2)!) : null,
        consumed: m.end,
        ordinal: false,
        firstN: false,
      );
    }

    m = RegExp(
      '^\\s*(?:$_last)$_r',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(tail);
    if (m != null) {
      return (
        from: -1,
        to: null,
        consumed: m.end,
        ordinal: true,
        firstN: false,
      );
    }

    for (final entry in _ordinal.entries) {
      m = RegExp(
        '^\\s*(?:${entry.value})$_r',
        caseSensitive: false,
        unicode: true,
      ).firstMatch(tail);
      if (m == null) continue;
      final rest = tail.substring(m.end);
      for (final toEntry in _ordinal.entries) {
        final r2 = RegExp(
          '^$_rangeSep(?:(?:$_unitAlternation)\\s*)?(?:the\\s+|le\\s+|la\\s+)?(?:${toEntry.value})$_r',
          caseSensitive: false,
          unicode: true,
        ).firstMatch(rest);
        if (r2 != null && toEntry.key > entry.key) {
          return (
            from: entry.key,
            to: toEntry.key,
            consumed: m.end + r2.end,
            ordinal: true,
            firstN: false,
          );
        }
      }
      return (
        from: entry.key,
        to: null,
        consumed: m.end,
        ordinal: true,
        firstN: false,
      );
    }
    return null;
  }

  ({int from, int? to, int consumed, bool ordinal, bool firstN})?
      _numbersBefore(String n, int start) {
    final head = n.substring(math.max(0, start - 40), start);
    var m = RegExp(r'(\d+)\s*[-–]\s*(\d+)\s*\.?\s*$', unicode: true)
        .firstMatch(head);
    if (m != null) {
      return (
        from: int.parse(m.group(1)!),
        to: int.parse(m.group(2)!),
        consumed: 0,
        ordinal: false,
        firstN: false,
      );
    }
    m = RegExp(r'(\d+)\s*\.\s*$', unicode: true).firstMatch(head);
    if (m != null) {
      return (
        from: int.parse(m.group(1)!),
        to: null,
        consumed: 0,
        ordinal: false,
        firstN: false,
      );
    }
    m = RegExp(
      '(?:${_words['firstN']})\\s*(\\d+)\\s*\$',
      caseSensitive: false,
      unicode: true,
    ).firstMatch(head);
    if (m != null) {
      return (
        from: 1,
        to: int.parse(m.group(1)!),
        consumed: 0,
        ordinal: false,
        firstN: true,
      );
    }
    for (final entry in _wordNum.entries) {
      if (entry.key < 2) continue;
      if (RegExp(
        '(?:${_words['firstN']})\\s*(?:${entry.value})\\s*\$',
        caseSensitive: false,
        unicode: true,
      ).hasMatch(head)) {
        return (
          from: 1,
          to: entry.key,
          consumed: 0,
          ordinal: false,
          firstN: true,
        );
      }
    }
    if (RegExp(
      '(?:$_last)\\s*\$',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(head)) {
      return (from: -1, to: null, consumed: 0, ordinal: true, firstN: false);
    }
    for (final entry in _ordinal.entries) {
      for (final toEntry in _ordinal.entries) {
        if (toEntry.key > entry.key &&
            RegExp(
              '(?:${entry.value})$_rangeSep(?:the\\s+|le\\s+|la\\s+)?(?:${toEntry.value})\\s*\$',
              caseSensitive: false,
              unicode: true,
            ).hasMatch(head)) {
          return (
            from: entry.key,
            to: toEntry.key,
            consumed: 0,
            ordinal: true,
            firstN: false,
          );
        }
      }
    }
    for (final entry in _ordinal.entries) {
      if (RegExp(
        '(?:${entry.value})\\s*\$',
        caseSensitive: false,
        unicode: true,
      ).hasMatch(head)) {
        return (
          from: entry.key,
          to: null,
          consumed: 0,
          ordinal: true,
          firstN: false,
        );
      }
    }
    return null;
  }

  int? _surahByName(String n, Json? scope, {bool afterKeyword = false}) {
    final names = (scope?['surahNames'] as Map?) ?? const {};
    final candidates = <(int, String)>[];
    for (final entry in names.entries) {
      final name = entry.value;
      if (name is String && name.isNotEmpty) {
        candidates.add((
          int.parse('${entry.key}'),
          stripLatinDiacritics(_nameKey(name)),
        ));
      }
    }
    for (var i = 0; i < _surahAr.length; i++) {
      candidates.add((i + 1, _nameKey(_surahAr[i])));
    }
    final plain = stripLatinDiacritics(n);
    final tokens = plain
        .split(RegExp(r'[\s,?!؟.]+'))
        .map((t) => stripLatinDiacritics(_nameKey(t)))
        .toList();
    final compactTokens = [
      for (var i = 0; i < tokens.length; i++) tokens.sublist(i).join(''),
    ];

    ({int abs, String key, int at})? best;
    final suffixRe = RegExp(
      r'^(?:suresi\p{L}*|un|ün|in|ın|ku|ko)$',
      unicode: true,
    );
    for (final (abs, key) in candidates) {
      if (key.length < 2 || (key.length <= 3 && !afterKeyword)) continue;
      int at;
      if (key.length <= 3) {
        at = -1;
        for (var i = 0; i < tokens.length && i <= 1; i++) {
          final t = tokens[i];
          if (t == key ||
              (t.startsWith(key) && suffixRe.hasMatch(t.substring(key.length)))) {
            at = i;
            break;
          }
        }
      } else {
        at = compactTokens.indexWhere((t) => t.startsWith(key));
      }
      if (at < 0) continue;
      if (best == null ||
          at < best.at ||
          (at == best.at && key.length > best.key.length)) {
        best = (abs: abs, key: key, at: at);
      }
    }
    return best?.abs;
  }

  // ---------- extraction ----------
  List<_Mention> _mentions(String n, Json? scope) {
    final out = <_Mention>[];
    for (final m in _unitRe.allMatches(n)) {
      final unit = _units.firstWhere((u) => m.namedGroup(u) != null);
      final end = m.end;
      var nums = _numbersAfter(n, end);
      int? name;
      if (unit == 'surah' && (nums == null || nums.ordinal)) {
        final abs = _surahByName(
          n.substring(end, math.min(n.length, end + 40)),
          scope,
          afterKeyword: true,
        );
        if (abs != null) {
          name = abs;
          nums = null;
        }
      }
      nums ??= _numbersBefore(n, m.start);
      if (unit == 'surah' && nums == null && name == null) {
        final beforeTokens = n
            .substring(0, m.start)
            .trim()
            .split(RegExp(r'\s+'))
            .where((s) => s.isNotEmpty)
            .toList();
        final lastTwo = beforeTokens.length <= 2
            ? beforeTokens
            : beforeTokens.sublist(beforeTokens.length - 2);
        final before = lastTwo.join(' ');
        if (before.isNotEmpty) {
          final abs = _surahByName(lastTwo.last, scope, afterKeyword: true) ??
              _surahByName(before, scope, afterKeyword: true);
          if (abs != null) name = abs;
        }
      }
      out.add(_Mention(
        unit: unit,
        index: m.start,
        end: end + (nums?.consumed ?? 0),
        from: nums?.from,
        to: nums?.to,
        firstN: nums?.firstN ?? false,
        surahAbs: name,
      ));
    }
    if (!out.any((x) => x.unit == 'surah')) {
      final abs = _surahByName(n, scope);
      if (abs != null) {
        out.add(_Mention(
          unit: 'surah',
          index: n.length,
          end: n.length,
          surahAbs: abs,
          implicit: true,
        ));
      }
    }
    out.sort((a, b) => a.index.compareTo(b.index));
    return out;
  }

  ({int from, int to})? _looseRange(String n, List<_Mention> ms) {
    final re = RegExp(
      '(?<![\\d.])(\\d+)$_rangeSep(\\d+)(?![\\d.])',
      caseSensitive: false,
      unicode: true,
    );
    for (final m in re.allMatches(n)) {
      if (ms.any((x) => m.start >= x.index && m.start < x.end)) continue;
      return (from: int.parse(m.group(1)!), to: int.parse(m.group(2)!));
    }
    return null;
  }

  static final RegExp _clauseSplit = RegExp(
    _lexNorm(
      r"\s*(?:[,;]|\s(?:and then|and|then|et puis|puis|et|ve|sonra|اور|پھر|এবং|তারপর|dan|lalu|kemudian|ثم)\s)\s*|\s+(?=و(?:يكرر|كرر|اعد|كذلك|ايضا|توقف|انتظر|اجعل|اضف))",
    ),
    caseSensitive: false,
    unicode: true,
  );

  List<String> _clauses(String n) {
    final parts =
        n.split(_clauseSplit).map((p) => p.trim()).where((p) => p.isNotEmpty).toList();
    final withUnit = parts.where((p) => _unitRe.hasMatch(p)).toList();
    if (withUnit.length >= 2 &&
        withUnit.every(
          (p) => _parseCount(p) != null || (_has(p, 'pause') && _parseDuration(p) != null),
        )) {
      return parts;
    }
    return [n];
  }

  static final String _eachAdverb = _lexNorm(
    'على حده|كل واحده على حده|واحده واحده|وحده وحده|الواحده تلو الاخري|منفرده|one by one|separately|individually|verse by verse|ayah by ayah|times each|each time|un par un|une par une|verset par verset|séparément|separement|individuellement|chacun des|chacune des|chacun|teker teker|ayrı ayrı|ayri ayri|tek tek|her biri|her birini|ایک ایک کر کے|الگ الگ|ہر ایک|আলাদা আলাদা|একে একে|প্রত্যেকটি|প্রতিটি|প্রত্যেক|satu per satu|satu-satu|per ayat|tiap-tiap|tiap|masing-masing|setiap ayat',
  );

  bool _eachApplies(String n) {
    if (_has(n, 'block')) return false;
    if (RegExp('$_l(?:$_eachAdverb)$_r', caseSensitive: false, unicode: true)
        .hasMatch(n)) {
      return true;
    }
    final each = '(?:${_words['each']})';
    if (RegExp(
      '$_l(?:[وفبل])?$each\\s+(?:\\p{L}+\\s+)?(?:$_unitAlternation)$_r',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(n)) {
      return true;
    }
    return RegExp(
      '$_l$each(?:\\s+(?:one|of them|منها|واحده|biri|un|ek|satu))?\\s*(?:\\d+|${_wordNum.values.join('|')}|مرتين|twice|thrice|once)',
      caseSensitive: false,
      unicode: true,
    ).hasMatch(n);
  }

  static final String _fragment = _lexNorm(
    r'كلمات|كلمه|الكلمات|الكلمه|كلمتين|حروف|حرف|words?|letters?|mots?|lettres?|kelime\p{L}*|harf\p{L}*|الفاظ|لفظ|শব্দ\S*|অক্ষর\S*|kata|huruf',
  );

  Json? extract(String text, Json? scope) {
    final n = normalize(text);
    final isRepeat = _has(n, 'repeat');
    final isPause = _has(n, 'pause');
    final speed = _parseSpeed(n);
    if (!isRepeat && !isPause && speed == null) return null;
    if (isRepeat &&
        RegExp('$_l(?:$_fragment)$_r', caseSensitive: false, unicode: true)
            .hasMatch(n)) {
      return {'understood': false, 'reason': 'unsupported_fragment', 'n': n};
    }

    final ir = <String, dynamic>{
      'schema': 'nabra-ir-1',
      'intent': 'code_new',
      'rules': <Json>[],
      'speed': speed,
      'speedTarget': null,
      'automatic': _has(n, 'automatic'),
      'bounds': null,
      'missing': <String>[],
      'numbering': _has(n, 'absolute')
          ? 'absolute'
          : _has(n, 'relative')
              ? 'relative'
              : 'auto',
    };

    final all = _mentions(n, scope);
    final count = _parseCount(n);
    final wantsEach = _eachApplies(n);

    if (speed != null &&
        !isRepeat &&
        !isPause &&
        all.length == 1 &&
        (all[0].from != null || all[0].surahAbs != null)) {
      ir['speedTarget'] = {
        'unit': all[0].unit,
        'from': all[0].from,
        'to': all[0].to,
        'surahAbs': all[0].surahAbs,
      };
      if (_unusedNumbersNorm(n, ir).isNotEmpty) {
        return {'understood': false, 'reason': 'unused_number', 'n': n};
      }
      return _finish(ir);
    }

    final ayahAll = all
        .where((x) => x.unit == 'ayah' && x.from != null && x.to != null)
        .firstOrNull;
    if (_has(n, 'only') &&
        ayahAll != null &&
        wantsEach &&
        all.any((x) => x.unit == 'surah' && !identical(x, ayahAll)) &&
        !all.any(
          (x) => x.unit != 'ayah' && x.unit != 'surah' && x.from != null,
        )) {
      final s = all.firstWhere((x) => x.unit == 'surah');
      ir['bounds'] = {
        'surah': s.surahAbs != null ? {'abs': s.surahAbs} : {'num': s.from},
        'from': ayahAll.from,
        'to': ayahAll.to,
      };
      (ir['rules'] as List<Json>).add({
        'op': 'repeat',
        'each': true,
        'all': true,
        'unit': 'ayah',
        'count': count?.value,
      });
      if (_unusedNumbersNorm(n, ir).isNotEmpty) {
        return {'understood': false, 'reason': 'unused_number', 'n': n};
      }
      return _finish(ir);
    }

    for (final part in _clauses(n)) {
      final result = _clause(part, scope, ir, isRepeat, isPause);
      if (result != null) return result;
    }

    final rules = ir['rules'] as List<Json>;
    if (rules.isEmpty && speed == null) {
      return {'understood': false, 'reason': 'no_target', 'n': n};
    }
    if (_unusedNumbersNorm(n, ir).isNotEmpty) {
      return {'understood': false, 'reason': 'unused_number', 'n': n};
    }

    final ds = _durationsNorm(n);
    final pauses = rules.where((r) => r['op'] != 'repeat').length;
    if (ds.toSet().length > 1 || ((ds.isNotEmpty || _has(n, 'pause')) && pauses == 0)) {
      return {'understood': false, 'reason': 'unused_pause', 'n': n};
    }
    return _finish(ir);
  }

  Json? _clause(
    String n,
    Json? scope,
    Json ir,
    bool textIsRepeat,
    bool textIsPause,
  ) {
    final ms = _mentions(n, scope);
    final count = _parseCount(n);
    final d = _parseDuration(n);
    final isPause = _has(n, 'pause') && d != null;
    final isRepeat = (_has(n, 'repeat') ||
            (textIsRepeat && (count != null || ms.isNotEmpty))) &&
        (count != null || !isPause || _has(n, 'repeat'));
    final wantsEach = _eachApplies(n);
    final wantsAll =
        _has(n, 'wird') || (ms.isEmpty && (_has(n, 'all') || wantsEach));
    final clip = _has(n, 'clip');
    final loose = _looseRange(n, ms);

    _Mention? target;
    _Mention? container;
    if (clip && ms.length >= 2) {
      container = ms.reversed
          .where((x) => x.from != null && x.unit != 'ayah')
          .firstOrNull;
      target = ms
              .where(
                (x) => !identical(x, container) && x.unit != container?.unit,
              )
              .firstOrNull ??
          ms.where((x) => !identical(x, container)).firstOrNull;
    } else {
      target = ms
              .where((x) => x.unit == 'ayah' && x.from != null)
              .firstOrNull ??
          ms.where((x) => x.unit == 'ayah').firstOrNull ??
          ms.where((x) => x.from != null || x.surahAbs != null).firstOrNull ??
          (ms.isNotEmpty ? ms.first : null);
    }

    if (target != null && target.unit == 'ayah' && target.from == null && loose != null) {
      target.from = loose.from;
      target.to = loose.to;
    }

    _Mention? pickContainer(_Mention t) =>
        container ??
        ms
            .where(
              (x) =>
                  !identical(x, t) &&
                  x.unit != 'ayah' &&
                  (x.from != null || x.surahAbs != null) &&
                  !x.used,
            )
            .firstOrNull;

    final rules = ir['rules'] as List<Json>;
    final automatic = ir['automatic'] == true;

    if (isRepeat && !(isPause && count == null && ms.isEmpty)) {
      if (target == null && (wantsAll || automatic)) {
        target = _Mention(unit: 'ayah', index: 0, end: 0, all: true);
      }
      if (target == null) {
        return textIsPause ? null : {'understood': false, 'reason': 'no_target', 'n': n};
      }
      if (target.unit == 'ayah' && target.from == null) {
        if (wantsAll || wantsEach || automatic || target.all) {
          target.all = true;
        } else {
          return {
            'understood': false,
            'reason': 'unit_number',
            'unit': 'ayah',
            'n': n,
          };
        }
      }
      if (target.unit != 'ayah' &&
          target.from == null &&
          target.surahAbs == null &&
          !clip) {
        final quantified = target.hasPosition &&
            RegExp(
              '(?:${_words['each']}|${_words['all']})\\s*\$',
              caseSensitive: false,
              unicode: true,
            ).hasMatch(
              n.substring(math.max(0, target.index - 16), target.index),
            );
        if (wantsAll || quantified) {
          target.used = true;
          target = _Mention(
            unit: target.unit,
            index: 0,
            end: 0,
            all: true,
            hasPosition: false,
          );
        } else {
          return {
            'understood': false,
            'reason': 'unit_number',
            'unit': target.unit,
            'n': n,
          };
        }
      }
      target.used = true;
      var c = (target.unit == 'ayah' || clip) ? pickContainer(target) : null;
      if (c != null) c.used = true;

      Json? containerJson = c != null
          ? {'unit': c.unit, 'from': c.from, 'surahAbs': c.surahAbs}
          : null;

      if (containerJson == null &&
          target.unit == 'ayah' &&
          target.from != null &&
          rules.isNotEmpty) {
        for (final r in rules) {
          final rc = r['container'];
          if (rc is Map && rc['unit'] == 'surah') {
            containerJson = Map<String, dynamic>.from(rc);
            break;
          }
        }
      }

      final isRelativeAyah = target.unit == 'ayah' &&
          target.firstN &&
          containerJson != null &&
          containerJson['unit'] != 'surah';

      final rule = <String, dynamic>{
        'op': 'repeat',
        'unit': target.unit,
        'from': target.from,
        'to': target.to,
        'surahAbs': target.surahAbs,
        'all': target.all,
        'relative': isRelativeAyah,
        'each': wantsEach && !automatic,
        'container': containerJson,
        'clip': clip && containerJson != null,
        'count': count?.value,
      };
      if (rule['clip'] == true && rule['from'] == null) {
        rule['from'] = 1;
      }

      if (ms.any(
        (x) =>
            !x.used &&
            !identical(x, target) &&
            x.from == null &&
            x.surahAbs == null &&
            !x.implicit &&
            x.unit != target!.unit,
      )) {
        return {'understood': false, 'reason': 'unused_mention', 'n': n};
      }
      rules.add(rule);
      if (isPause) {
        rules.add({
          'op': _has(n, 'between') && !_has(n, 'reply')
              ? 'pause_between'
              : 'pause_reply',
          'of': rules.length - 1,
          'seconds': d.seconds,
        });
      }
      return null;
    }

    if (_has(n, 'pause')) {
      if (d == null) {
        return {'understood': false, 'reason': 'pause_length', 'n': n};
      }
      final t = ms
              .where((x) => x.unit == 'ayah' && x.from != null)
              .firstOrNull ??
          ms.where((x) => x.unit == 'ayah').firstOrNull ??
          target;
      if (t == null && rules.isNotEmpty) {
        rules.add({
          'op': _has(n, 'between') && !_has(n, 'reply')
              ? 'pause_between'
              : 'pause_reply',
          'of': rules.length - 1,
          'seconds': d.seconds,
        });
        return null;
      }
      if (t != null && t.unit == 'ayah' && t.from == null && loose != null) {
        t.from = loose.from;
        t.to = loose.to;
      }
      final c = t != null ? pickContainer(t) : null;
      final tUnit = t?.unit ?? 'ayah';
      rules.add({
        'op': _has(n, 'reply') ? 'pause_reply' : 'pause_between',
        'unit': tUnit,
        'from': t?.from,
        'to': t?.to,
        'each': tUnit == 'ayah' && (wantsEach || _has(n, 'between')),
        'all': t == null || t.from == null,
        'container': c != null
            ? {'unit': c.unit, 'from': c.from, 'surahAbs': c.surahAbs}
            : null,
        'seconds': d.seconds,
      });
    }
    return null;
  }

  List<num> _unusedNumbersNorm(String n, Json ir) {
    final left = <num>[
      for (final m in RegExp(r'(?<![\d.])\d+(?:[.,]\d+)?(?![\d])').allMatches(n))
        tryParseJsNumber(m.group(0)!.replaceAll(',', '.'))!,
    ];

    bool take(dynamic v) {
      if (v is! num || !v.isFinite) return false;
      final i = left.indexWhere((x) => x == v);
      if (i >= 0) {
        left.removeAt(i);
        return true;
      }
      return false;
    }

    final rules = ir['rules'] as List;
    for (final r in rules) {
      final rm = r as Map;
      final c = rm['container'] as Map?;
      for (final v in [rm['from'], rm['to'], c?['from'], rm['count']]) {
        if (v is num && v.isFinite && v > 0) take(v);
      }
      final secs = rm['seconds'];
      if (secs is num && secs.isFinite) {
        if (!take(secs)) take(secs / 60);
      }
    }
    final speed = ir['speed'];
    if (speed is num && speed.isFinite) take(speed);
    final st = ir['speedTarget'] as Map?;
    if (st != null) {
      for (final v in [st['from'], st['to']]) {
        if (v is num && v.isFinite && v > 0) take(v);
      }
    }
    final bounds = ir['bounds'] as Map?;
    if (bounds != null) {
      final bs = bounds['surah'] as Map?;
      for (final v in [bounds['from'], bounds['to'], bs?['num']]) {
        if (v is num && v.isFinite) take(v);
      }
    }

    final used = <num>{};
    for (final r in rules) {
      final rm = r as Map;
      final c = rm['container'] as Map?;
      for (final v in [rm['from'], rm['to'], c?['from']]) {
        if (v is num && v.isFinite) used.add(v);
      }
    }

    return [
      for (final v in left)
        if (!(used.contains(v) &&
            RegExp(
              '(?:$_unitAlternation)\\s*$v(?![\\d])',
              caseSensitive: false,
              unicode: true,
            ).hasMatch(n)))
          v,
    ];
  }

  Json _finish(Json ir) {
    final missing = ir['missing'] as List<String>;
    for (final r in ir['rules'] as List<Json>) {
      if (r['op'] == 'repeat' && r['count'] == null) {
        missing.add('count');
      }
    }
    return {'understood': true, 'ir': ir};
  }

  // ---------- resolution against the live Wird ----------
  List<List<dynamic>> _rowsOf(Json? scope, String unit) {
    final tables = scope?['tables'];
    if (tables is! Map) return const [];
    final rows = tables[unit];
    if (rows is! List) return const [];
    return [for (final r in rows) r as List<dynamic>];
  }

  Json? _resolveUnit(Json? scope, String unit, int? number, String numbering) {
    final rows = _rowsOf(scope, unit);
    if (number == -1) {
      return rows.isNotEmpty
          ? {'rel': rows.last[0], 'via': 'relative', 'abs': rows.last[1]}
          : null;
    }
    List<dynamic>? rel;
    List<dynamic>? abs;
    for (final r in rows) {
      if (rel == null && r[0] == number) rel = r;
      if (abs == null && r[1] == number) abs = r;
    }
    if (numbering == 'relative') {
      return rel != null ? {'rel': rel[0], 'via': 'relative'} : null;
    }
    if (numbering == 'absolute') {
      return abs != null
          ? {'rel': abs[0], 'via': 'absolute', 'abs': abs[1]}
          : null;
    }
    if (rel != null && abs != null && !identical(rel, abs)) {
      return {'ambiguous': true, 'relRow': rel, 'absRow': abs};
    }
    if (abs != null && rel == null) {
      return {'rel': abs[0], 'via': 'absolute', 'abs': abs[1]};
    }
    if (rel != null) {
      return {'rel': rel[0], 'via': 'relative', 'abs': rel[1]};
    }
    return null;
  }

  Json? _surahRel(Json? scope, Map<String, dynamic> ref, String numbering) {
    final surahAbs = ref['surahAbs'];
    if (surahAbs != null) {
      final rows = _rowsOf(scope, 'surah');
      for (final r in rows) {
        if (r[1] == surahAbs) {
          return {'rel': r[0], 'via': 'name', 'abs': r[1]};
        }
      }
      return {'outside': true, 'abs': surahAbs};
    }
    return _resolveUnit(scope, 'surah', ref['from'] as int?, numbering);
  }

  static String _range(dynamic a, dynamic b) =>
      b != null && b != a ? '$a..$b' : '$a';

  Json build(Json ir, Json? scope) {
    final lines = <String>[];
    final notes = <Json>[];
    final numbering = (ir['numbering'] as String?) ?? 'auto';

    final speed = ir['speed'];
    if (speed != null) {
      if (speed is! num || !(speed >= 0.75 && speed <= 1.5)) {
        return {'error': 'speed_range', 'value': speed};
      }
      final st = ir['speedTarget'] as Map<String, dynamic>?;
      if (st != null) {
        final stUnit = st['unit'] as String;
        final a = stUnit == 'surah' && st['surahAbs'] != null
            ? _surahRel(scope, st, numbering)
            : _resolveUnit(scope, stUnit, st['from'] as int?, numbering);
        final b = st['to'] != null
            ? _resolveUnit(scope, stUnit, st['to'] as int?, numbering)
            : a;
        if (a == null ||
            a['outside'] == true ||
            b == null ||
            b['outside'] == true) {
          return {
            'error': 'outside',
            'unit': stUnit,
            'value': st['surahAbs'] ?? st['from'],
          };
        }
        if (a['ambiguous'] == true) {
          return {
            'error': 'ambiguous',
            'unit': stUnit,
            'value': st['from'],
            'rows': [a['relRow'], a['absRow']],
          };
        }
        lines.add('set $stUnit ${_range(a['rel'], b['rel'])} speed = $speed');
      } else {
        lines.add('set speed = $speed');
      }
    }

    final bounds = ir['bounds'] as Map<String, dynamic>?;
    if (bounds != null) {
      final bs = bounds['surah'] as Map<String, dynamic>;
      final s = _surahRel(
        scope,
        bs['abs'] != null ? {'surahAbs': bs['abs']} : {'from': bs['num']},
        numbering,
      );
      if (s == null || s['outside'] == true) {
        return {
          'error': 'outside',
          'unit': 'surah',
          'value': bs['abs'] ?? bs['num'],
        };
      }
      if (s['ambiguous'] == true) {
        return {
          'error': 'ambiguous',
          'unit': 'surah',
          'value': bs['num'],
          'rows': [s['relRow'], s['absRow']],
        };
      }
      lines.add('start surah ${s['rel']} ayah ${bounds['from']}');
      lines.add('end surah ${s['rel']} ayah ${bounds['to']}');
    }

    final rules = (ir['rules'] as List).cast<Map<String, dynamic>>();
    var autoEmitted = false;
    if (ir['automatic'] == true) {
      final autoRule = rules
          .where(
            (r) =>
                r['op'] == 'repeat' &&
                r['unit'] == 'ayah' &&
                r['all'] == true &&
                r['each'] != true &&
                r['count'] is int,
          )
          .firstOrNull;
      if (autoRule != null) {
        final cnt = autoRule['count'] as int;
        if (!(cnt >= 1 && cnt <= 10)) {
          return {'error': 'count_range', 'value': cnt};
        }
        lines.add('automatic repeat ayah $cnt times');
        autoEmitted = true;
      }
    }

    final targets = <int, String>{};
    for (var ruleIdx = 0; ruleIdx < rules.length; ruleIdx++) {
      final r = rules[ruleIdx];
      if (autoEmitted &&
          r['op'] == 'repeat' &&
          r['unit'] == 'ayah' &&
          r['all'] == true &&
          r['each'] != true) {
        continue;
      }
      if (r['op'] == 'repeat') {
        final cnt = r['count'];
        if (cnt is! int || !(cnt >= 1 && cnt <= 10)) {
          return {
            'error': cnt == null ? 'count_missing' : 'count_range',
            'value': cnt,
          };
        }
      }

      late String target;
      var container = '';
      final linked = r['op'] != 'repeat' && r['of'] is int
          ? targets[r['of'] as int]
          : null;

      if (linked != null) {
        target = linked;
      } else if (r['unit'] == 'ayah') {
        target = 'ayah${r['from'] != null ? ' ${_range(r['from'], r['to'])}' : ''}';
        final rc = r['container'] as Map<String, dynamic>?;
        if (rc != null) {
          final cUnit = rc['unit'] as String;
          final c = cUnit == 'surah'
              ? _surahRel(scope, rc, numbering)
              : _resolveUnit(scope, cUnit, rc['from'] as int?, numbering);
          if (c == null || c['outside'] == true) {
            return {
              'error': 'outside',
              'unit': cUnit,
              'value': rc['surahAbs'] ?? rc['from'],
            };
          }
          if (c['ambiguous'] == true) {
            return {
              'error': 'ambiguous',
              'unit': cUnit,
              'value': rc['from'],
              'rows': [c['relRow'], c['absRow']],
            };
          }
          if (c['via'] == 'absolute' || c['via'] == 'name') {
            notes.add({
              'unit': cUnit,
              'given': rc['surahAbs'] ?? rc['from'],
              'rel': c['rel'],
              'via': c['via'],
            });
          }
          container = ' in $cUnit ${c['rel']}${r['clip'] == true ? ' clip' : ''}';
        }
      } else if (r['all'] == true) {
        target = r['unit'] as String;
      } else {
        final rUnit = r['unit'] as String;
        Json? one(int? numVal) => rUnit == 'surah' && r['surahAbs'] != null
            ? _surahRel(scope, r, numbering)
            : _resolveUnit(scope, rUnit, numVal, numbering);
        final a = one(r['from'] as int?);
        final b = r['to'] != null ? one(r['to'] as int?) : a;
        for (final x in [a, b]) {
          if (x == null || x['outside'] == true) {
            return {
              'error': 'outside',
              'unit': rUnit,
              'value': r['surahAbs'] ?? r['from'],
            };
          }
          if (x['ambiguous'] == true) {
            return {
              'error': 'ambiguous',
              'unit': rUnit,
              'value': r['from'],
              'rows': [x['relRow'], x['absRow']],
            };
          }
        }
        if (a!['via'] != 'relative') {
          notes.add({
            'unit': rUnit,
            'given': r['surahAbs'] ?? r['from'],
            'rel': a['rel'],
            'via': a['via'],
          });
        }
        target = '$rUnit ${_range(a['rel'], b!['rel'])}';
        final rc = r['container'] as Map<String, dynamic>?;
        if (rc != null) {
          final cUnit = rc['unit'] as String;
          final c = _resolveUnit(scope, cUnit, rc['from'] as int?, numbering);
          if (c == null || c['ambiguous'] == true) {
            return {
              'error': c != null ? 'ambiguous' : 'outside',
              'unit': cUnit,
              'value': rc['from'],
            };
          }
          container = ' in $cUnit ${c['rel']}${r['clip'] == true ? ' clip' : ''}';
        }
      }

      final mods = '${r['each'] == true ? 'each ' : ''}'
          '${r['all'] == true ? 'all ' : r['relative'] == true ? 'relative ' : ''}';

      if (r['op'] == 'repeat') {
        lines.add('repeat $mods$target$container = ${r['count']}');
        targets[ruleIdx] = '$mods$target$container';
      } else {
        final s = r['seconds'];
        if (s is! num || !(s >= 0 && s <= 3600)) {
          return {'error': 'pause_range', 'value': s};
        }
        final head = r['op'] == 'pause_reply' ? 'pause reply ' : 'pause between ';
        final sFmt = (s is int || s == s.truncateToDouble())
            ? '${s.toInt()}s'
            : '${s.toStringAsFixed(1)}s';
        lines.add('$head${linked ?? '$mods$target$container'} = $sFmt');
      }
    }

    if (lines.isEmpty) return {'error': 'empty'};
    return {'code': lines.join('\n'), 'notes': notes};
  }

  // ---------- plans ----------
  Json? _planRequest(String n) {
    if (!_has(n, 'plan')) return null;
    final mode = _has(n, 'memorize')
        ? 'memorization'
        : _has(n, 'review')
            ? 'review'
            : null;
    final intensity = _has(n, 'light')
        ? 'light'
        : _has(n, 'focused')
            ? 'focused'
            : 'balanced';
    final args = <String, dynamic>{'intensity': intensity};
    if (mode != null) args['mode'] = mode;
    final count = _parseCount(n);
    if (count != null && count.value >= 1 && count.value <= 10) {
      args['ayahRepeats'] = count.value;
    }
    final speed = _parseSpeed(n);
    if (speed != null) args['speed'] = speed;
    return {
      'kind': 'plan',
      'args': args,
      'missing': mode != null ? <String>[] : <String>['mode'],
    };
  }

  // ---------- replies (fixed templates, 7 languages) ----------
  static const Map<String, Map<String, String>> _templates = {
    'ar': {
      'whichSurah': 'الآية {ayah} موجودة في أكثر من سورة في وردك. اذكر السورة، مثل: «كرر الآية {ayah} من السورة الأولى 3 مرات».',
      'fragment': 'أصغر وحدة تشغيل في محراب هي الآية الكاملة؛ لا يمكن تكرار كلمات أو أجزاء من آية. يمكنك تكرار الآية كاملة بذكر رقمها.',
      'code': 'هذا كود مقترح للورد الحالي، وقد اجتاز فحص المحلل:',
      'block': 'الآيات {range} تُكرَّر كمقطع واحد متتابع.',
      'mapped': '{unit} {given} في المصحف هي {unit} {rel} في وردك.',
      'named': 'سورة {name} هي السورة {rel} في وردك.',
      'askCount': 'كم مرة تريد التكرار؟ (من 1 إلى 10)',
      'countRange': 'عدد التكرار يجب أن يكون من 1 إلى 10؛ ذكرتَ {value}.',
      'speedRange': 'السرعة المتاحة من 0.75 إلى 1.5؛ ذكرتَ {value}.',
      'outside': '{unit} {value} ليست ضمن وردك الحالي.',
      'ambiguous': 'الرقم {value} يحتمل {unit} {rel} من وردك أو {unit} {abs} في المصحف. أيهما تقصد؟',
      'notUnderstood': 'لم أتمكن من تحديد المطلوب بدقة. اذكر الوحدة ورقمها وعدد التكرار، مثل: «كرر الصفحة 3 مرتين» أو «كرر الآيات 1 إلى 5 من سورة الملك 3 مرات».',
      'unitNumber': 'أي {unit} تقصد؟ اذكر رقمها.',
      'invalid': 'لم يجتز الكود المقترح فحص المحلل: {diagnostic}',
      'planMode': 'هل الخطة للحفظ الجديد أم للمراجعة؟',
      'plan': 'هذه خطة مبدئية قابلة للتعديل للورد الحالي، وليست تقييمًا للحفظ:',
      'cancelled': 'حسنًا، ألغيتُ المقترح.',
      'eachInstead': 'كل آية على حدة',
      'blockInstead': 'كمقطع واحد',
      'relPick': '{unit} {rel} من الوردي',
      'absPick': '{unit} {abs} في المصحف',
      'memorization': 'للحفظ',
      'review': 'للمراجعة',
      'pauseLength': 'كم ثانية تريد أن تكون الوقفة؟',
    },
    'en': {
      'whichSurah': 'Ayah {ayah} exists in more than one surah of your Wird. Name the surah, e.g. “repeat ayah {ayah} of the first surah 3 times”.',
      'fragment': 'The smallest playback unit in Mihrab is a whole ayah; words or parts of an ayah cannot be repeated. You can repeat the whole ayah by giving its number.',
      'code': 'Here is proposed code for the current Wird; it passed the parser:',
      'block': 'Ayahs {range} repeat as one continuous passage.',
      'mapped': '{unit} {given} in the Mushaf is {unit} {rel} in your Wird.',
      'named': 'Surah {name} is surah {rel} in your Wird.',
      'askCount': 'How many times should it repeat? (1 to 10)',
      'countRange': 'Repeat counts must be 1 to 10; you asked for {value}.',
      'speedRange': 'Speed must be 0.75 to 1.5; you asked for {value}.',
      'outside': '{unit} {value} is not inside your current Wird.',
      'ambiguous': 'Number {value} could mean {unit} {rel} of your Wird or {unit} {abs} of the Mushaf. Which one?',
      'notUnderstood': 'I could not determine the request precisely. Name the unit, its number and the count, e.g. “repeat page 3 twice” or “repeat ayahs 1 to 5 of Al-Mulk 3 times”.',
      'unitNumber': 'Which {unit} do you mean? Please give its number.',
      'invalid': 'The proposed code did not pass the parser: {diagnostic}',
      'planMode': 'Is the plan for new memorization or for review?',
      'plan': 'Here is an editable starting plan for the current Wird (not a memory assessment):',
      'cancelled': 'OK, I dropped that proposal.',
      'eachInstead': 'Each ayah separately',
      'blockInstead': 'As one passage',
      'relPick': '{unit} {rel} of my Wird',
      'absPick': '{unit} {abs} of the Mushaf',
      'memorization': 'Memorization',
      'review': 'Review',
      'pauseLength': 'How many seconds should the pause be?',
    },
    'fr': {
      'whichSurah': 'Le verset {ayah} existe dans plus d’une sourate de votre wird. Précisez la sourate, par ex. « répète le verset {ayah} de la première sourate 3 fois ».',
      'fragment': 'La plus petite unité de lecture dans Mihrab est le verset entier ; on ne peut pas répéter des mots ou une partie de verset. Vous pouvez répéter le verset entier en indiquant son numéro.',
      'code': 'Voici un code proposé pour le Wird actuel ; il a passé l’analyseur :',
      'block': 'Les versets {range} se répètent comme un seul passage continu.',
      'mapped': '{unit} {given} du Mushaf correspond à {unit} {rel} de votre Wird.',
      'named': 'La sourate {name} est la sourate {rel} de votre Wird.',
      'askCount': 'Combien de fois répéter ? (de 1 à 10)',
      'countRange': 'Le nombre de répétitions doit être de 1 à 10 ; vous avez demandé {value}.',
      'speedRange': 'La vitesse doit être entre 0,75 et 1,5 ; vous avez demandé {value}.',
      'outside': '{unit} {value} n’est pas dans votre Wird actuel.',
      'ambiguous': 'Le nombre {value} peut désigner {unit} {rel} de votre Wird ou {unit} {abs} du Mushaf. Lequel ?',
      'notUnderstood': 'Je n’ai pas pu déterminer la demande avec précision. Indiquez l’unité, son numéro et le nombre de répétitions, par ex. « répète la page 3 deux fois ».',
      'unitNumber': 'Quelle {unit} voulez-vous ? Indiquez son numéro.',
      'invalid': 'Le code proposé n’a pas passé l’analyseur : {diagnostic}',
      'planMode': 'Le plan est-il pour la mémorisation ou la révision ?',
      'plan': 'Voici un plan de départ modifiable pour le Wird actuel (ce n’est pas une évaluation) :',
      'cancelled': 'D’accord, j’ai annulé la proposition.',
      'eachInstead': 'Chaque verset séparément',
      'blockInstead': 'Comme un seul passage',
      'relPick': '{unit} {rel} de mon Wird',
      'absPick': '{unit} {abs} du Mushaf',
      'memorization': 'Mémorisation',
      'review': 'Révision',
      'pauseLength': 'Combien de secondes de pause ?',
    },
    'tr': {
      'whichSurah': '{ayah}. ayet virdinizde birden fazla surede var. Sureyi belirtin, örn. “ilk surenin {ayah}. ayetini 3 kez tekrarla”.',
      'fragment': 'Mihrab’da en küçük oynatma birimi tam ayettir; kelimeler veya ayetin bir kısmı tekrarlanamaz. Numarasını yazarak ayetin tamamını tekrarlayabilirsiniz.',
      'code': 'Mevcut vird için önerilen kod; ayrıştırıcıdan geçti:',
      'block': '{range} ayetleri tek bir kesintisiz bölüm olarak tekrarlanır.',
      'mapped': 'Mushaftaki {unit} {given}, virdinizde {unit} {rel} oluyor.',
      'named': '{name} suresi virdinizdeki {rel}. suredir.',
      'askCount': 'Kaç kez tekrarlansın? (1–10)',
      'countRange': 'Tekrar sayısı 1–10 olmalı; siz {value} dediniz.',
      'speedRange': 'Hız 0,75–1,5 olmalı; siz {value} dediniz.',
      'outside': '{unit} {value} mevcut virdinizde değil.',
      'ambiguous': '{value} sayısı virdinizdeki {unit} {rel} ya da Mushaftaki {unit} {abs} olabilir. Hangisi?',
      'notUnderstood': 'İsteği tam belirleyemedim. Birimi, numarasını ve tekrar sayısını yazın; örn. “3. sayfayı 2 kez tekrarla”.',
      'unitNumber': 'Hangi {unit}? Lütfen numarasını yazın.',
      'invalid': 'Önerilen kod ayrıştırıcıdan geçmedi: {diagnostic}',
      'planMode': 'Plan yeni ezber için mi, tekrar (revizyon) için mi?',
      'plan': 'Mevcut vird için düzenlenebilir bir başlangıç planı (ezber değerlendirmesi değildir):',
      'cancelled': 'Tamam, öneriyi iptal ettim.',
      'eachInstead': 'Her ayet ayrı ayrı',
      'blockInstead': 'Tek bölüm olarak',
      'relPick': 'Virdimdeki {unit} {rel}',
      'absPick': 'Mushaftaki {unit} {abs}',
      'memorization': 'Ezber',
      'review': 'Tekrar',
      'pauseLength': 'Duraklama kaç saniye olsun?',
    },
    'ur': {
      'whichSurah': 'آیت {ayah} آپ کے ورد میں ایک سے زیادہ سورتوں میں ہے۔ سورت بتائیں، مثلاً: «پہلی سورت کی آیت {ayah} تین بار دہرائیں»۔',
      'fragment': 'محراب میں سب سے چھوٹی اکائی پوری آیت ہے؛ الفاظ یا آیت کا حصہ دہرایا نہیں جا سکتا۔ نمبر بتا کر پوری آیت دہرا سکتے ہیں۔',
      'code': 'موجودہ ورد کے لیے مجوزہ کوڈ، جو پارسر سے پاس ہو گیا:',
      'block': 'آیات {range} ایک مسلسل حصے کے طور پر دہرائی جائیں گی۔',
      'mapped': 'مصحف میں {unit} {given} آپ کے ورد میں {unit} {rel} ہے۔',
      'named': 'سورہ {name} آپ کے ورد میں سورہ {rel} ہے۔',
      'askCount': 'کتنی بار دہرانا ہے؟ (1 سے 10)',
      'countRange': 'تکرار 1 سے 10 تک ہونی چاہیے؛ آپ نے {value} کہا۔',
      'speedRange': 'رفتار 0.75 سے 1.5 تک ہونی چاہیے؛ آپ نے {value} کہا۔',
      'outside': '{unit} {value} آپ کے موجودہ ورد میں نہیں۔',
      'ambiguous': 'نمبر {value} آپ کے ورد کا {unit} {rel} یا مصحف کا {unit} {abs} ہو سکتا ہے۔ کون سا؟',
      'notUnderstood': 'درخواست واضح طور پر متعین نہیں ہو سکی۔ اکائی، اس کا نمبر اور تکرار بتائیں، جیسے «صفحہ 3 دو بار دہرائیں»۔',
      'unitNumber': 'کون سا {unit}؟ اس کا نمبر بتائیں۔',
      'invalid': 'مجوزہ کوڈ پارسر سے پاس نہیں ہوا: {diagnostic}',
      'planMode': 'منصوبہ نئے حفظ کے لیے ہے یا دہرائی کے لیے؟',
      'plan': 'موجودہ ورد کے لیے قابلِ ترمیم ابتدائی منصوبہ (حفظ کا جائزہ نہیں):',
      'cancelled': 'ٹھیک ہے، تجویز منسوخ کر دی۔',
      'eachInstead': 'ہر آیت الگ',
      'blockInstead': 'ایک حصے کے طور پر',
      'relPick': 'میرے ورد کا {unit} {rel}',
      'absPick': 'مصحف کا {unit} {abs}',
      'memorization': 'حفظ',
      'review': 'دہرائی',
      'pauseLength': 'وقفہ کتنے سیکنڈ کا ہو؟',
    },
    'bn': {
      'whichSurah': 'আয়াত {ayah} আপনার উইরদের একাধিক সূরায় আছে। সূরাটি উল্লেখ করুন, যেমন: “প্রথম সূরার আয়াত {ayah} ৩ বার পুনরাবৃত্তি করো”।',
      'fragment': 'মিহরাবে সবচেয়ে ছোট একক হলো পূর্ণ আয়াত; শব্দ বা আয়াতের অংশ পুনরাবৃত্তি করা যায় না। নম্বর দিয়ে পুরো আয়াত পুনরাবৃত্তি করতে পারেন।',
      'code': 'বর্তমান উইর্দের জন্য প্রস্তাবিত কোড; এটি পার্সার পাস করেছে:',
      'block': 'আয়াত {range} একটি ধারাবাহিক অংশ হিসেবে পুনরাবৃত্তি হবে।',
      'mapped': 'মুসহাফের {unit} {given} আপনার উইর্দে {unit} {rel}।',
      'named': 'সূরা {name} আপনার উইর্দে সূরা {rel}।',
      'askCount': 'কতবার পুনরাবৃত্তি হবে? (১ থেকে ১০)',
      'countRange': 'পুনরাবৃত্তি ১ থেকে ১০ হতে হবে; আপনি {value} বলেছেন।',
      'speedRange': 'গতি ০.৭৫ থেকে ১.৫ হতে হবে; আপনি {value} বলেছেন।',
      'outside': '{unit} {value} আপনার বর্তমান উইর্দে নেই।',
      'ambiguous': '{value} সংখ্যাটি আপনার উইর্দের {unit} {rel} বা মুসহাফের {unit} {abs} হতে পারে। কোনটি?',
      'notUnderstood': 'অনুরোধটি নির্দিষ্টভাবে বুঝতে পারিনি। একক, তার নম্বর ও পুনরাবৃত্তির সংখ্যা লিখুন, যেমন «পৃষ্ঠা ৩ দুইবার পুনরাবৃত্তি করো»।',
      'unitNumber': 'কোন {unit}? নম্বরটি লিখুন।',
      'invalid': 'প্রস্তাবিত কোড পার্সার পাস করেনি: {diagnostic}',
      'planMode': 'পরিকল্পনাটি নতুন মুখস্থের জন্য, নাকি রিভিশনের জন্য?',
      'plan': 'বর্তমান উইর্দের জন্য সম্পাদনযোগ্য প্রাথমিক পরিকল্পনা (মুখস্থের মূল্যায়ন নয়):',
      'cancelled': 'ঠিক আছে, প্রস্তাবটি বাতিল করেছি।',
      'eachInstead': 'প্রতিটি আয়াত আলাদা',
      'blockInstead': 'একটি অংশ হিসেবে',
      'relPick': 'আমার উইর্দের {unit} {rel}',
      'absPick': 'মুসহাফের {unit} {abs}',
      'memorization': 'মুখস্থ',
      'review': 'রিভিশন',
      'pauseLength': 'বিরতি কত সেকেন্ড হবে?',
    },
    'id': {
      'whichSurah': 'Ayat {ayah} ada di lebih dari satu surah dalam wirid Anda. Sebutkan surahnya, misalnya “ulangi ayat {ayah} dari surah pertama 3 kali”.',
      'fragment': 'Unit terkecil di Mihrab adalah satu ayat utuh; kata atau bagian ayat tidak dapat diulang. Anda bisa mengulang ayat utuh dengan menyebut nomornya.',
      'code': 'Berikut kode usulan untuk wird saat ini; sudah lolos parser:',
      'block': 'Ayat {range} diulang sebagai satu bagian berurutan.',
      'mapped': '{unit} {given} di mushaf adalah {unit} {rel} di wird Anda.',
      'named': 'Surah {name} adalah surah ke-{rel} di wird Anda.',
      'askCount': 'Berapa kali diulang? (1 sampai 10)',
      'countRange': 'Jumlah ulangan harus 1 sampai 10; Anda meminta {value}.',
      'speedRange': 'Kecepatan harus 0,75 sampai 1,5; Anda meminta {value}.',
      'outside': '{unit} {value} tidak ada di wird Anda saat ini.',
      'ambiguous': 'Angka {value} bisa berarti {unit} {rel} di wird Anda atau {unit} {abs} di mushaf. Yang mana?',
      'notUnderstood': 'Saya belum bisa menentukan permintaan dengan tepat. Sebutkan unit, nomornya, dan jumlah ulangan, mis. “ulangi halaman 3 dua kali”.',
      'unitNumber': '{unit} yang mana? Sebutkan nomornya.',
      'invalid': 'Kode usulan tidak lolos parser: {diagnostic}',
      'planMode': 'Rencana untuk hafalan baru atau murajaah?',
      'plan': 'Rencana awal yang bisa diubah untuk wird saat ini (bukan penilaian hafalan):',
      'cancelled': 'Baik, usulan dibatalkan.',
      'eachInstead': 'Setiap ayat terpisah',
      'blockInstead': 'Sebagai satu bagian',
      'relPick': '{unit} {rel} di wird saya',
      'absPick': '{unit} {abs} di mushaf',
      'memorization': 'Hafalan',
      'review': 'Murajaah',
      'pauseLength': 'Berapa detik jedanya?',
    },
  };

  static const Map<String, Map<String, String>> _unitNames = {
    'ar': {
      'ayah': 'الآية',
      'surah': 'السورة',
      'page': 'الصفحة',
      'rub': 'الربع',
      'hizb': 'الحزب',
      'juz': 'الجزء',
    },
    'en': {
      'ayah': 'ayah',
      'surah': 'surah',
      'page': 'page',
      'rub': 'rub',
      'hizb': 'hizb',
      'juz': 'juz',
    },
    'fr': {
      'ayah': 'verset',
      'surah': 'sourate',
      'page': 'page',
      'rub': 'roub',
      'hizb': 'hizb',
      'juz': 'jouz',
    },
    'tr': {
      'ayah': 'ayet',
      'surah': 'sure',
      'page': 'sayfa',
      'rub': 'rub',
      'hizb': 'hizb',
      'juz': 'cüz',
    },
    'ur': {
      'ayah': 'آیت',
      'surah': 'سورہ',
      'page': 'صفحہ',
      'rub': 'ربع',
      'hizb': 'حزب',
      'juz': 'جزء',
    },
    'bn': {
      'ayah': 'আয়াত',
      'surah': 'সূরা',
      'page': 'পৃষ্ঠা',
      'rub': 'রুব',
      'hizb': 'হিযব',
      'juz': 'জুয',
    },
    'id': {
      'ayah': 'ayat',
      'surah': 'surah',
      'page': 'halaman',
      'rub': 'rub',
      'hizb': 'hizb',
      'juz': 'juz',
    },
  };

  String say(String lang, String key, [Map<String, dynamic> values = const {}]) {
    final table = _templates[lang] ?? _templates['en']!;
    return table[key]!.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) {
      final k = m.group(1)!;
      final v = values[k];
      return v != null ? '$v' : m.group(0)!;
    });
  }

  @override
  String detectLanguage(String text, [String? fallback]) {
    if (RegExp(r'[\u0980-\u09FF]').hasMatch(text)) return 'bn';
    if (RegExp(r'[ٹڈڑںےۓہھکگی]').hasMatch(text)) return 'ur';
    if (RegExp(r'[\u0600-\u06FF]').hasMatch(text)) return 'ar';
    final n = normalize(text);
    // Match JS non-unicode regex semantics for Turkish keywords verbatim.
    if (RegExp(r'[çğışöü]').hasMatch(n) ||
        RegExp(r'\b(tekrarla|sayfa|kez|kere|ayet|sure\p{L}*|vird)\b')
            .hasMatch(n)) {
      return 'tr';
    }
    if (RegExp(r'\b(ulangi|halaman|kali|setiap|ayat|dalam|sampai)\b')
        .hasMatch(n)) {
      return 'id';
    }
    if (RegExp(r'[éèêàùâîôç]').hasMatch(n) ||
        RegExp(r'\b(répète|repete|fois|verset|sourate|chaque|la page)\b')
            .hasMatch(n)) {
      return 'fr';
    }
    if (RegExp(r'[a-z]').hasMatch(n)) return 'en';
    return (fallback != null && fallback.isNotEmpty) ? fallback : 'ar';
  }

  static dynamic _deepClone(dynamic v) {
    if (v is Map) {
      return <String, dynamic>{
        for (final e in v.entries) '${e.key}': _deepClone(e.value),
      };
    }
    if (v is List) {
      return [for (final item in v) _deepClone(item)];
    }
    return v;
  }

  // ---------- public entry ----------
  @override
  Future<NabraReply?> respond(String text, NabraIntentContext ctx) async {
    final scope = ctx.scope;
    final n = normalize(text);
    final lang = detectLanguage(text, ctx.uiLanguage);
    String unitName(String u) => (_unitNames[lang] ?? _unitNames['en']!)[u] ?? u;
    if (scope['available'] != true) return null;

    final pending = (ctx.pending != null &&
            ctx.pending!['scopeId'] == scope['id'])
        ? ctx.pending
        : null;
    final short = n.replaceFirst(RegExp(r'[.!?؟,،\s]+$', unicode: true), '');

    if (pending != null) {
      if (short.length <= 24 &&
          RegExp('^(?:${_words['no']})$_r', caseSensitive: false, unicode: true)
              .hasMatch(short)) {
        return NabraReply({
          'kind': 'cancelled',
          'lang': lang,
          'message': say(lang, 'cancelled'),
          'pending': null,
        });
      }
      if (pending['type'] == 'confirm' &&
          short.length <= 30 &&
          RegExp(
            '^(?:${_words['yes']})$_r',
            caseSensitive: false,
            unicode: true,
          ).hasMatch(short)) {
        return _finalizeWith(
          pending['ir'] as Json,
          lang,
          ctx,
          unitName,
        );
      }
      if (pending['type'] == 'count') {
        int? cVal = _parseCount(text)?.value;
        if (cVal == null && RegExp(r'^\d+$').hasMatch(short)) {
          cVal = int.parse(short);
        }
        if (cVal == null) {
          for (final entry in _wordNum.entries) {
            if (RegExp(
              '^(?:${entry.value})\$',
              caseSensitive: false,
              unicode: true,
            ).hasMatch(short)) {
              cVal = entry.key;
              break;
            }
          }
        }
        if (cVal != null) {
          final ir = _deepClone(pending['ir']) as Json;
          for (final r in (ir['rules'] as List).cast<Json>()) {
            if (r['op'] == 'repeat' && r['count'] == null) {
              r['count'] = cVal;
            }
          }
          ir['missing'] = <String>[];
          return _finalizeWith(ir, lang, ctx, unitName);
        }
      }
      if (pending['type'] == 'numbering') {
        final choice = _has(n, 'absolute')
            ? 'absolute'
            : _has(n, 'relative')
                ? 'relative'
                : null;
        if (choice != null) {
          final ir = _deepClone(pending['ir']) as Json;
          ir['numbering'] = choice;
          return _finalizeWith(ir, lang, ctx, unitName);
        }
      }
      if (pending['type'] == 'plan_mode') {
        final mode = _has(n, 'memorize')
            ? 'memorization'
            : _has(n, 'review')
                ? 'review'
                : null;
        if (mode != null) {
          return NabraReply({
            'kind': 'plan',
            'lang': lang,
            'args': {
              ...(pending['args'] as Map<String, dynamic>),
              'mode': mode,
            },
            'header': say(lang, 'plan'),
            'pending': null,
          });
        }
      }
    }

    final plan = _planRequest(n);
    if (plan != null) {
      final missing = plan['missing'] as List;
      if (missing.isNotEmpty) {
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'planMode'),
          'pending': {
            'type': 'plan_mode',
            'scopeId': scope['id'],
            'args': plan['args'],
          },
          'suggestions': [
            {
              'label': say(lang, 'memorization'),
              'prompt': say(lang, 'memorization'),
            },
            {
              'label': say(lang, 'review'),
              'prompt': say(lang, 'review'),
            },
          ],
        });
      }
      return NabraReply({
        'kind': 'plan',
        'lang': lang,
        'args': plan['args'],
        'header': say(lang, 'plan'),
        'pending': null,
      });
    }

    final x = extract(text, scope);
    if (x == null) return null;
    if (x['understood'] != true) {
      final reason = x['reason'];
      if (reason == 'unit_number') {
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'unitNumber', {'unit': unitName(x['unit'] as String)}),
          'pending': null,
        });
      }
      if (reason == 'unsupported_fragment') {
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'fragment'),
          'pending': null,
        });
      }
      if (reason == 'pause_length') {
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'pauseLength'),
          'pending': null,
        });
      }
      return NabraReply({
        'kind': 'clarify',
        'lang': lang,
        'message': say(lang, 'notUnderstood'),
        'pending': null,
      });
    }
    return _finalizeWith(x['ir'] as Json, lang, ctx, unitName);
  }

  Future<NabraReply> _finalizeWith(
    Json ir,
    String lang,
    NabraIntentContext ctx,
    String Function(String) unitName,
  ) async {
    final scope = ctx.scope;
    final missing = ir['missing'];
    if (missing is List && missing.contains('count')) {
      return NabraReply({
        'kind': 'clarify',
        'lang': lang,
        'message': say(lang, 'askCount'),
        'pending': {'type': 'count', 'scopeId': scope['id'], 'ir': ir},
      });
    }
    final built = build(ir, scope);
    if (built['error'] != null) {
      final err = built['error'];
      if (err == 'count_range') {
        final clearedRules = [
          for (final r in (ir['rules'] as List).cast<Json>())
            r['op'] == 'repeat' ? {...r, 'count': null} : r,
        ];
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'countRange', {'value': built['value']}),
          'pending': {
            'type': 'count',
            'scopeId': scope['id'],
            'ir': {...ir, 'rules': clearedRules},
          },
        });
      }
      if (err == 'count_missing') {
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'askCount'),
          'pending': {'type': 'count', 'scopeId': scope['id'], 'ir': ir},
        });
      }
      if (err == 'speed_range') {
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'speedRange', {'value': built['value']}),
          'pending': null,
        });
      }
      if (err == 'outside') {
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'outside', {
            'unit': unitName(built['unit'] as String),
            'value': built['value'],
          }),
          'pending': null,
        });
      }
      if (err == 'ambiguous') {
        final rows = built['rows'] as List;
        final rel = rows[0] as List;
        final abs = rows[1] as List;
        final uName = unitName(built['unit'] as String);
        final relLabel = say(lang, 'relPick', {'unit': uName, 'rel': rel[0]});
        final absLabel = say(lang, 'absPick', {'unit': uName, 'abs': abs[1]});
        return NabraReply({
          'kind': 'clarify',
          'lang': lang,
          'message': say(lang, 'ambiguous', {
            'value': built['value'],
            'unit': uName,
            'rel': rel[0],
            'abs': abs[1],
          }),
          'pending': {'type': 'numbering', 'scopeId': scope['id'], 'ir': ir},
          'suggestions': [
            {'label': relLabel, 'prompt': '$relLabel (relative)'},
            {'label': absLabel, 'prompt': '$absLabel (absolute)'},
          ],
        });
      }
      return NabraReply({
        'kind': 'clarify',
        'lang': lang,
        'message': say(lang, 'notUnderstood'),
        'pending': null,
      });
    }

    final code = built['code'] as String;
    final check = await ctx.validate(code);
    final diag = check.diagnostic ?? '';
    if (!check.valid && RegExp(r'\[Ambiguity Error\b').hasMatch(diag)) {
      final ayahMatch = RegExp(r'Ayah (\S+)').firstMatch(diag);
      return NabraReply({
        'kind': 'clarify',
        'lang': lang,
        'message': say(lang, 'whichSurah', {'ayah': ayahMatch?.group(1) ?? ''}),
        'pending': null,
      });
    }
    if (!check.valid) {
      return NabraReply({
        'kind': 'invalid',
        'lang': lang,
        'code': code,
        'message': say(lang, 'invalid', {'diagnostic': diag}),
        'pending': null,
        'ir': ir,
      });
    }

    final lines = <String>[say(lang, 'code')];
    final scopeNames = (scope['surahNames'] as Map?) ?? const {};
    for (final note in (built['notes'] as List).cast<Json>()) {
      if (note['via'] == 'name') {
        final given = note['given'] as int;
        final arName =
            (given >= 1 && given <= _surahAr.length) ? _surahAr[given - 1] : null;
        final name = ((lang == 'ar' || lang == 'ur') && arName != null)
            ? arName
            : (scopeNames['$given'] ?? arName ?? given);
        lines.add(say(lang, 'named', {'name': name, 'rel': note['rel']}));
      } else {
        lines.add(say(lang, 'mapped', {
          'unit': unitName(note['unit'] as String),
          'given': note['given'],
          'rel': note['rel'],
        }));
      }
    }

    final rules = (ir['rules'] as List).cast<Json>();
    final blockRule = rules
        .where(
          (r) =>
              r['op'] == 'repeat' &&
              r['unit'] == 'ayah' &&
              r['each'] != true &&
              r['all'] != true &&
              r['to'] != null &&
              r['to'] != r['from'],
        )
        .firstOrNull;
    final suggestions = <Json>[];
    if (blockRule != null) {
      lines.add(say(lang, 'block', {
        'range': '${blockRule['from']}–${blockRule['to']}',
      }));
      final alt = _deepClone(ir) as Json;
      for (final r in (alt['rules'] as List).cast<Json>()) {
        if (r['op'] == 'repeat' &&
            r['unit'] == 'ayah' &&
            r['from'] == blockRule['from'] &&
            r['to'] == blockRule['to']) {
          r['each'] = true;
        }
      }
      suggestions.add({
        'label': say(lang, 'eachInstead'),
        'alternative': alt,
      });
    }

    return NabraReply({
      'kind': 'code',
      'lang': lang,
      'code': code,
      'message': lines.join('\n\n'),
      'ir': ir,
      'suggestions': suggestions,
      'pending': null,
    });
  }

  @override
  Future<NabraReply?> finalize(
    Json ir,
    String lang,
    NabraIntentContext ctx,
    String? unitName,
  ) {
    String lookup(String u) =>
        (unitName != null && unitName.isNotEmpty)
            ? unitName
            : ((_unitNames[lang] ?? _unitNames['en']!)[u] ?? u);
    return _finalizeWith(ir, lang, ctx, lookup);
  }

  @override
  Future<NabraReply?> fromIR(
    Json ir,
    NabraIntentContext ctx, {
    String lang = 'ar',
  }) {
    String lookup(String u) => (_unitNames[lang] ?? _unitNames['en']!)[u] ?? u;
    return _finalizeWith(_deepClone(ir) as Json, lang, ctx, lookup);
  }

  @override
  Json? toIR(String text, Json scope) {
    final plan = _planRequest(normalize(text));
    if (plan != null) {
      final args = plan['args'] as Map<String, dynamic>;
      return {
        'schema': 'nabra-ir-1',
        'intent': 'plan',
        'rules': <Json>[],
        'plan': {
          'mode': args['mode'],
          'intensity': args['intensity'],
        },
        'missing': plan['missing'],
      };
    }
    final x = extract(text, scope);
    if (x == null) return null;
    if (x['understood'] != true) {
      final reason = x['reason'];
      return {
        'schema': 'nabra-ir-1',
        'intent': 'code_new',
        'rules': <Json>[],
        'missing': [
          reason == 'unit_number'
              ? 'unit_number'
              : reason == 'pause_length'
                  ? 'pause_length'
                  : 'count',
        ],
      };
    }
    return x['ir'] as Json;
  }

  @override
  num? readNumber(String text, {bool isCount = false}) {
    final n = normalize(text);
    if (isCount) {
      final c = _parseCount(n) ?? _parseCount('$n times');
      if (c != null) return c.value;
    }
    final d = RegExp(r'\d+(?:[.,]\d+)?').firstMatch(n);
    if (d != null) return tryParseJsNumber(d.group(0)!.replaceAll(',', '.'));
    if (RegExp('^(?:$_last)\$', caseSensitive: false, unicode: true)
        .hasMatch(n.trim())) {
      return -1;
    }
    for (final entry in _ordinal.entries) {
      if (RegExp(
        '$_l(?:${entry.value})$_r',
        caseSensitive: false,
        unicode: true,
      ).hasMatch(n)) {
        return entry.key;
      }
    }
    for (final entry in _wordNum.entries) {
      if (RegExp(
        '$_l(?:${entry.value})$_r',
        caseSensitive: false,
        unicode: true,
      ).hasMatch(n)) {
        return entry.key;
      }
    }
    if (RegExp(r'مرتين|twice|deux fois|iki').hasMatch(n)) return 2;
    return null;
  }

  @override
  int? resolveSurahName(String text, Json scope) =>
      _surahByName(normalize(text), scope, afterKeyword: true);
}

class _Mention {
  _Mention({
    required this.unit,
    required this.index,
    required this.end,
    this.from,
    this.to,
    this.firstN = false,
    this.surahAbs,
    this.implicit = false,
    this.all = false,
    this.hasPosition = true,
  });

  final String unit;
  final int index;
  final int end;
  int? from;
  int? to;
  final bool firstN;
  final int? surahAbs;
  final bool implicit;
  bool all;
  bool used = false;
  final bool hasPosition;
}

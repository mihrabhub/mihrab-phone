// Literal port of mihrab-phone/src/ui/nabra-surah-check.js ('surah-check-2').

import 'dart:math' as math;

import '../contracts.dart';
import 'unicode_norm.dart';

class SurahCheckImpl implements SurahCheck {
  SurahCheckImpl({
    this.readNumber,
    this.names,
  });

  final num? Function(String text)? readNumber;
  final List<String>? names;

  static const String version = SurahCheck.version;

  static const QuranLimits hafsLimits = QuranLimits(
    juz: 30,
    hizb: 60,
    rub: 240,
    page: 604,
    surah: 114,
    ayahs: [
      7, 286, 200, 176, 120, 165, 206, 75, 129, 109, 123, 111, 43, 52, 99, 128,
      111, 110, 98, 135, 112, 78, 118, 64, 77, 227, 93, 88, 69, 60, 34, 30, 73,
      54, 45, 83, 182, 88, 75, 85, 54, 53, 89, 59, 37, 35, 38, 29, 18, 45, 60,
      49, 62, 55, 78, 96, 29, 22, 24, 13, 14, 11, 11, 18, 12, 12, 30, 52, 52,
      44, 28, 28, 20, 56, 40, 31, 50, 40, 46, 42, 29, 19, 36, 25, 22, 17, 19,
      26, 30, 20, 15, 21, 11, 8, 8, 19, 5, 8, 8, 11, 11, 8, 3, 9, 5, 4, 7, 3,
      6, 3, 5, 4, 5, 6,
    ],
  );

  static Json get limitsJson => {
        'juz': hafsLimits.juz,
        'hizb': hafsLimits.hizb,
        'rub': hafsLimits.rub,
        'page': hafsLimits.page,
        'surah': hafsLimits.surah,
        'ayahs': hafsLimits.ayahs,
      };

  static final RegExp _keyRe = RegExp(
    r'(?:^|[\s،,.(])(?:ال)?(?:سور[ةه]|surah|surat|sura|sourate|sourat)\s+',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _stopRe = RegExp(
    r'^(?:سور[ةه]?|واحد[ةه]?|تلو|بعد|قبل|كامل[ةه]?|بأكملها|باكملها|الحالي[ةه]?|هذه|هذي|هاذي|هادي|دي|كله?ا?|من|في|ف|و|مع|بكاملها|المفتوح[ةه]|this|the|current|whole|full|entire|cette|la|le|ini|itu|penuh|طويل[ةه]?|قصير[ةه]?|جديد[ةه]?|اخر[ىي]|أخرى|معين[ةه]|المحفوظ[ةه]|المختار[ةه]|التالي[ةه]|السابق[ةه]|اليوم|بلوك\S*|كبلوك\S*|كتل[ةه]?)$',
    caseSensitive: false,
    unicode: true,
  );

  static const List<String> defaultNames = [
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

  static const List<String> _aliases = [
    'الانشراح', 'ألم نشرح', 'براءة', 'بني إسرائيل', 'سبحان', 'الدهر', 'هل أتى',
    'المؤمن', 'الطول', 'حم السجدة', 'السجدة', 'تبارك', 'عم', 'عم يتساءلون',
    'الملائكة', 'اقرأ', 'الحمد', 'أم الكتاب', 'السبع المثاني', 'الكافرين',
    'تبت', 'اللهب', 'الصمد', 'التوحيد', 'المعوذتين', 'المعوذات', 'قل أعوذ',
    'الواقعه', 'القتال', 'الأحقاف', 'النعم', 'المنافقين', 'الكهف', 'آل عمران',
  ];

  static String _norm(String s) {
    return normalizeNfkc(s)
        .replaceAll(RegExp(r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640]'), '')
        .replaceAll(RegExp(r'[أإآٱ]'), 'ا')
        .replaceAll('ى', 'ي')
        .replaceAll('ة', 'ه')
        .replaceAll('ؤ', 'و')
        .replaceAll('ئ', 'ي')
        .trim();
  }

  static String _bare(String s) => _norm(s).replaceFirst(RegExp(r'^ال'), '');
  static String _vowelless(String s) => s.replaceAll(RegExp(r'[اوي]'), '');

  static int _lev(String a, String b) {
    final d = List.generate(
      a.length + 1,
      (i) => List<int>.filled(b.length + 1, 0),
    );
    for (var i = 0; i <= a.length; i++) {
      d[i][0] = i;
    }
    for (var j = 1; j <= b.length; j++) {
      d[0][j] = j;
    }
    for (var i = 1; i <= a.length; i++) {
      for (var j = 1; j <= b.length; j++) {
        final cost = a.codeUnitAt(i - 1) == b.codeUnitAt(j - 1) ? 0 : 1;
        d[i][j] = math.min(
          math.min(d[i - 1][j] + 1, d[i][j - 1] + 1),
          d[i - 1][j - 1] + cost,
        );
      }
    }
    return d[a.length][b.length];
  }

  static const Map<String, Map<String, String>> _text = {
    'missing': {
      'ar': 'هذه السورة غير موجودة في المصحف الكريم. يرجى تحديد سورة صحيحة.',
      'en': 'This surah does not exist in the Quran. Please name a valid surah.',
      'fr': 'Cette sourate n’existe pas dans le Coran. Veuillez indiquer une sourate valide.',
      'id': 'Surah ini tidak ada dalam Al-Qur’an. Silakan sebutkan surah yang benar.',
    },
    'number': {
      'ar': 'لا توجد سورة بالرقم {n} في المصحف الكريم؛ السور مرقمة من 1 إلى 114.',
      'en': 'There is no surah number {n} in the Quran; surahs are numbered 1 to 114.',
      'fr': 'Il n’existe pas de sourate numéro {n} dans le Coran ; les sourates vont de 1 à 114.',
      'id': 'Tidak ada surah nomor {n} dalam Al-Qur’an; surah bernomor 1 sampai 114.',
    },
    'near': {
      'ar': 'لا توجد سورة باسم «{w}» في المصحف الكريم. هل تقصد: {s}؟',
      'en': 'There is no surah named “{w}” in the Quran. Did you mean: {s}?',
      'fr': 'Aucune sourate ne s’appelle « {w} » dans le Coran. Vouliez-vous dire : {s} ?',
      'id': 'Tidak ada surah bernama “{w}” dalam Al-Qur’an. Apakah maksud Anda: {s}?',
    },
  };

  static const String _p = r'(?:^|[\s،,.(])(?:[وفب]?ال|لل|[وفب])?';
  static const Map<String, List<String>> _unitWords = {
    'juz': ['جزء', 'جز', 'اجزاء', 'أجزاء', 'juz', 'juzz', 'para', 'parah'],
    'hizb': ['حزب', 'احزاب', 'أحزاب', 'hizb', 'hizib'],
    'rub': ['ربع', 'ارباع', 'أرباع', 'rub', 'rubu'],
    'page': ['صفح[ةه]', 'صفحات', 'pages?', 'halaman'],
    'ayah': [
      'آي[ةه]', 'اي[ةه]', 'آيات', 'ايات', 'ayahs?', 'ayat', 'aya', 'ayet',
      'verses?', 'versets?',
    ],
  };
  static const String _num = r'([0-9\u0660-\u0669]+)';
  static const String _sep =
      r'\s*(?:\.\.|[-–—]|الى|إلى|لين|حتى|to|until|à|au|sampai|hingga)\s*';

  static final Map<String, RegExp> _unitRe = {
    for (final entry in _unitWords.entries)
      entry.key: RegExp(
        '$_p(?:${entry.value.join('|')})\\s*(?:رقم|number|no\\.?|nomor|ke-?)?\\s*$_num(?:$_sep$_num)?(?![0-9.,]\\d)',
        caseSensitive: false,
        unicode: true,
      ),
  };

  static int _toInt(String d) {
    final ascii = d.replaceAllMapped(
      RegExp(r'[\u0660-\u0669]'),
      (m) => '${m.group(0)!.codeUnitAt(0) - 0x0660}',
    );
    return int.parse(ascii);
  }

  static const Map<String, Map<String, String>> _unitName = {
    'juz': {'ar': 'جزء', 'en': 'juz', 'fr': 'juz', 'id': 'juz'},
    'hizb': {'ar': 'حزب', 'en': 'hizb', 'fr': 'hizb', 'id': 'hizb'},
    'rub': {'ar': 'ربع', 'en': 'rub', 'fr': 'rub', 'id': 'rub'},
    'page': {'ar': 'صفحة', 'en': 'page', 'fr': 'page', 'id': 'halaman'},
  };

  static const Map<String, Map<String, String>> _unitText = {
    'unit': {
      'ar': 'لا يوجد {u} بالرقم {n} في المصحف؛ الحد من 1 إلى {max}.',
      'en': 'There is no {u} {n} in the Mushaf; the limit is 1 to {max}.',
      'fr': 'Il n’existe pas de {u} {n} dans le Mushaf ; la limite est de 1 à {max}.',
      'id': 'Tidak ada {u} {n} dalam mushaf; batasnya 1 sampai {max}.',
    },
    'ayahIn': {
      'ar': 'سورة {s} فيها {max} {aw} فقط، فلا توجد الآية {n}.',
      'en': 'Surah {s} has only {max} ayahs, so there is no ayah {n}.',
      'fr': 'La sourate {s} ne compte que {max} versets ; le verset {n} n’existe pas.',
      'id': 'Surah {s} hanya berisi {max} ayat, jadi tidak ada ayat {n}.',
    },
    'ayah': {
      'ar': 'لا توجد آية بالرقم {n}؛ أطول سورة فيها {max} آية.',
      'en': 'There is no ayah {n}; the longest surah has {max} ayahs.',
      'fr': 'Il n’existe pas de verset {n} ; la plus longue sourate en compte {max}.',
      'id': 'Tidak ada ayat {n}; surah terpanjang berisi {max} ayat.',
    },
  };

  Json? _checkSurah(
    String text,
    List<String> surahNames,
    String lang,
    num? Function(String)? readNum,
  ) {
    final m = _keyRe.firstMatch(text);
    if (m == null) return null;
    final l = _text['missing']!.containsKey(lang) ? lang : 'en';
    final rest = text.substring(m.end).trim();
    final toks = rest
        .split(RegExp(r'[\s،,.؟?!:;()]+'))
        .where((s) => s.isNotEmpty)
        .toList();
    if (toks.isEmpty) return null;
    final first = toks[0];
    final digits = first.replaceAllMapped(
      RegExp(r'[٠-٩]'),
      (match) => '${'٠١٢٣٤٥٦٧٨٩'.indexOf(match.group(0)!)}',
    );
    if (RegExp(r'^\d+$').hasMatch(digits)) {
      final n = int.parse(digits);
      return n >= 1 && n <= 114
          ? {'ok': true, 'surah': null}
          : {
              'reason': 'number',
              'number': n,
              'message': _text['number']![l]!.replaceFirst('{n}', '$n'),
            };
    }
    if (!RegExp(r'[\u0600-\u06FF]').hasMatch(first)) return null;
    if (_stopRe.hasMatch(_norm(first)) ||
        (readNum != null && readNum(first) != null)) {
      return null;
    }
    final keys = [
      ...surahNames.map(_bare),
      ..._aliases.map(_bare),
    ];
    final cands = <String>[
      _bare(first),
      if (toks.length > 1) _bare('$first ${toks[1]}'),
      if (toks.length > 1) _bare('$first${toks[1]}'),
    ].where((s) => s.isNotEmpty).toList();

    for (final c in cands) {
      final i = keys.indexWhere(
        (k) =>
            k == c ||
            ((k.length - c.length).abs() <= 1 &&
                _vowelless(k) == _vowelless(c) &&
                _lev(k, c) <= 1),
      );
      if (i >= 0) {
        return {'ok': true, 'surah': i < surahNames.length ? i + 1 : null};
      }
    }

    final c0 = _bare(first.replaceFirst(RegExp(r'^(?:و|ف|ب|ل|ك)(?=ال)'), ''));
    final c0Idx = keys.indexOf(c0);
    if (c0Idx >= 0) {
      return {'ok': true, 'surah': c0Idx < surahNames.length ? c0Idx + 1 : null};
    }

    final scored = <(String, int)>[
      for (final n in surahNames) (n, _lev(_bare(n), c0)),
    ].where((pair) => pair.$2 <= 2).toList()
      ..sort((a, b) => a.$2.compareTo(b.$2));
    final near = scored.take(3).map((pair) => pair.$1).toList();
    if (near.isNotEmpty) {
      return {
        'reason': 'near',
        'word': first,
        'suggestions': near,
        'message': _text['near']![l]!
            .replaceFirst('{w}', first)
            .replaceFirst('{s}', near.join(lang == 'ar' ? '، ' : ', ')),
      };
    }
    return {
      'reason': 'missing',
      'word': first,
      'message': _text['missing']![l]!,
    };
  }

  Json? _checkUnits(
    String text,
    String lang,
    QuranLimits lim,
    int? surah,
    List<String> surahNames,
  ) {
    final l = _unitText['unit']!.containsKey(lang) ? lang : 'en';
    final limitByUnit = {
      'juz': lim.juz,
      'hizb': lim.hizb,
      'rub': lim.rub,
      'page': lim.page,
    };

    for (final entry in _unitRe.entries) {
      final u = entry.key;
      final re = entry.value;
      for (final m in re.allMatches(text)) {
        final raws = [
          if (m.group(1) != null && m.group(1)!.isNotEmpty) m.group(1)!,
          if (m.group(2) != null && m.group(2)!.isNotEmpty) m.group(2)!,
        ];
        for (final raw in raws) {
          final n = _toInt(raw);
          if (u == 'ayah') {
            final known =
                surah != null && surah >= 1 && surah <= lim.ayahs.length;
            final maxAyah = known
                ? lim.ayahs[surah - 1]
                : lim.ayahs.reduce(math.max);
            if (n >= 1 && n <= maxAyah) continue;
            if (known) {
              return {
                'reason': 'ayah',
                'unit': u,
                'number': n,
                'max': maxAyah,
                'surah': surah,
                'message': _unitText['ayahIn']![l]!
                    .replaceFirst('{s}', surahNames[surah - 1])
                    .replaceFirst('{max}', '$maxAyah')
                    .replaceFirst(
                      '{aw}',
                      maxAyah >= 3 && maxAyah <= 10 ? 'آيات' : 'آية',
                    )
                    .replaceFirst('{n}', '$n'),
              };
            }
            return {
              'reason': 'ayah',
              'unit': u,
              'number': n,
              'max': maxAyah,
              'message': _unitText['ayah']![l]!
                  .replaceFirst('{max}', '$maxAyah')
                  .replaceFirst('{n}', '$n'),
            };
          }
          final maxUnit = limitByUnit[u]!;
          if (n >= 1 && n <= maxUnit) continue;
          return {
            'reason': 'unit',
            'unit': u,
            'number': n,
            'max': maxUnit,
            'message': _unitText['unit']![l]!
                .replaceFirst('{u}', _unitName[u]![l]!)
                .replaceFirst('{n}', '$n')
                .replaceFirst('{max}', '$maxUnit'),
          };
        }
      }
    }
    return null;
  }

  @override
  Json? check(String text, String lang, {QuranLimits? limits}) {
    final surahNames = names ?? defaultNames;
    final lim = limits ?? hafsLimits;
    final s = _checkSurah(text, surahNames, lang, readNumber);
    if (s != null && s['ok'] != true) return s;
    final surah = (s != null && s['ok'] == true) ? s['surah'] as int? : null;
    return _checkUnits(text, lang, lim, surah, surahNames);
  }
}

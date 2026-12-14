// Literal Dart port of tajweed-engine.js detect() + normalize().

import '../contracts.dart';
import 'nfkd.dart';

class _TajweedConcept {
  const _TajweedConcept({
    required this.id,
    required this.family,
    required this.nameAr,
    required this.aliases,
  });

  final String id;
  final String family;
  final String nameAr;
  final List<String> aliases;
}

/// Deterministic tajweed question detector ported from `tajweed-engine.js`.
class TajweedDetector {
  static const List<_TajweedConcept> _concepts = [
    _TajweedConcept(
      id: 'izhar_mutlaq',
      family: 'noon',
      nameAr: 'الإظهار المطلق',
      aliases: ['اظهار مطلق', 'الاظهار المطلق', 'izhar mutlaq', 'absolute izhar', 'izhar mutlak', 'mutlak izhar'],
    ),
    _TajweedConcept(
      id: 'izhar_halqi',
      family: 'noon',
      nameAr: 'الإظهار الحلقي',
      aliases: ['اظهار حلقي', 'الاظهار الحلقي', 'اظهار النون', 'اظهار التنوين', 'izhar halqi', 'izhar', 'izhar halki', 'izhaar', 'ইযহার', 'اظہار'],
    ),
    _TajweedConcept(
      id: 'idgham_ghunna',
      family: 'noon',
      nameAr: 'الإدغام بغنة',
      aliases: ['ادغام بغنه', 'الادغام بغنه', 'ينمو', 'idgham bi ghunnah', 'idgham with ghunnah', 'idgham bighunnah', 'gunneli idgam'],
    ),
    _TajweedConcept(
      id: 'idgham_bila',
      family: 'noon',
      nameAr: 'الإدغام بغير غنة',
      aliases: ['ادغام بغير غنه', 'ادغام بلا غنه', 'الادغام بغير غنه', 'idgham without ghunnah', 'idgham bila ghunnah', 'gunnesiz idgam'],
    ),
    _TajweedConcept(
      id: 'iqlab',
      family: 'noon',
      nameAr: 'الإقلاب',
      aliases: ['اقلاب', 'الاقلاب', 'قلب النون', 'قلب التنوين', 'iqlab', 'iklab', 'iqlaab', 'ইকলাব', 'اقلاب'],
    ),
    _TajweedConcept(
      id: 'ikhfa',
      family: 'noon',
      nameAr: 'الإخفاء الحقيقي',
      aliases: ['اخفاء حقيقي', 'الاخفاء الحقيقي', 'اخفاء', 'الاخفاء', 'ikhfa', 'ikhfaa', 'ikhfa haqiqi', 'ihfa', 'ইখফা', 'اخفا'],
    ),
    _TajweedConcept(
      id: 'idgham_shafawi',
      family: 'meem',
      nameAr: 'الإدغام الشفوي',
      aliases: ['ادغام شفوي', 'الادغام الشفوي', 'ادغام الميم', 'idgham shafawi', 'labial idgham', 'idgham mithlayn saghir'],
    ),
    _TajweedConcept(
      id: 'ikhfa_shafawi',
      family: 'meem',
      nameAr: 'الإخفاء الشفوي',
      aliases: ['اخفاء شفوي', 'الاخفاء الشفوي', 'اخفاء الميم', 'ikhfa shafawi', 'labial ikhfa', 'ihfa sefevi'],
    ),
    _TajweedConcept(
      id: 'izhar_shafawi',
      family: 'meem',
      nameAr: 'الإظهار الشفوي',
      aliases: ['اظهار شفوي', 'الاظهار الشفوي', 'اظهار الميم', 'izhar shafawi', 'labial izhar'],
    ),
    _TajweedConcept(
      id: 'ghunna_mushaddad',
      family: 'ghunna',
      nameAr: 'النون والميم المشددتان',
      aliases: ['نون مشدده', 'ميم مشدده', 'النون المشدده', 'الميم المشدده', 'غنه مشدد', 'ghunnah mushaddad', 'mushaddad', 'doubled noon', 'doubled meem'],
    ),
    _TajweedConcept(
      id: 'qalqala',
      family: 'qalqala',
      nameAr: 'القلقلة',
      aliases: ['قلقله', 'القلقله', 'قطب جد', 'qalqalah', 'qalqala', 'kalkale', 'qalqalah sughra', 'কলকলা', 'قلقلہ'],
    ),
    _TajweedConcept(
      id: 'madd_tabii',
      family: 'madd',
      nameAr: 'المد الطبيعي',
      aliases: ['مد طبيعي', 'المد الطبيعي', 'madd tabii', 'natural madd', 'madd asli', 'tabii med', 'মাদ্দে তবয়ী'],
    ),
    _TajweedConcept(
      id: 'madd_muttasil',
      family: 'madd',
      nameAr: 'المد الواجب المتصل',
      aliases: ['مد متصل', 'المد المتصل', 'مد واجب', 'madd muttasil', 'connected madd', 'muttasil', 'muttasıl med'],
    ),
    _TajweedConcept(
      id: 'madd_munfasil',
      family: 'madd',
      nameAr: 'المد الجائز المنفصل',
      aliases: ['مد منفصل', 'المد المنفصل', 'مد جائز', 'madd munfasil', 'separated madd', 'munfasil', 'munfasıl med'],
    ),
    _TajweedConcept(
      id: 'madd_lazim',
      family: 'madd',
      nameAr: 'المد اللازم',
      aliases: ['مد لازم', 'المد اللازم', 'madd lazim', 'necessary madd', 'lazim med', 'نقص عسلكم', 'حي طهر', 'فواتح السور', 'الحروف المقطعه', 'muqattaat', 'كهيعص', 'عسق'],
    ),
    _TajweedConcept(
      id: 'madd_arid',
      family: 'madd',
      nameAr: 'المد العارض للسكون',
      aliases: ['مد عارض', 'مد العارض', 'المد العارض', 'عارض للسكون', 'العارض للسكون', 'madd arid', 'arid lissukun', 'arız med'],
    ),
    _TajweedConcept(
      id: 'madd_lin',
      family: 'madd',
      nameAr: 'مد اللين',
      aliases: ['مد اللين', 'مد لين', 'اللين', 'madd lin', 'madd leen', 'leen', 'lin med'],
    ),
    _TajweedConcept(
      id: 'madd_badal',
      family: 'madd',
      nameAr: 'مد البدل',
      aliases: ['مد بدل', 'مد البدل', 'madd badal', 'badal', 'bedel med'],
    ),
    _TajweedConcept(
      id: 'madd_iwad',
      family: 'madd',
      nameAr: 'مد العوض',
      aliases: ['مد العوض', 'مد عوض', 'madd iwad', 'iwad'],
    ),
    _TajweedConcept(
      id: 'madd_sila',
      family: 'madd',
      nameAr: 'مد الصلة',
      aliases: ['مد الصله', 'صله صغري', 'صله كبري', 'مد الصله الصغري', 'مد الصله الكبري', 'madd silah', 'silah', 'sila'],
    ),
    _TajweedConcept(
      id: 'ra',
      family: 'ra',
      nameAr: 'تفخيم الراء وترقيقها',
      aliases: ['الراء', 'تفخيم الراء', 'ترقيق الراء', 'raa', 'ra tafkhim', 'ra tarqiq', 'heavy ra', 'light ra'],
    ),
    _TajweedConcept(
      id: 'tafkhim',
      family: 'tafkhim',
      nameAr: 'التفخيم (حروف الاستعلاء)',
      aliases: ['تفخيم', 'التفخيم', 'استعلاء', 'حروف الاستعلاء', 'خص ضغط قظ', 'tafkhim', 'heavy letters', 'isti la'],
    ),
    _TajweedConcept(
      id: 'idgham_huruf',
      family: 'letters',
      nameAr: 'إدغام الحروف (المتماثلان والمتجانسان والمتقاربان)',
      aliases: ['متماثلين', 'متجانسين', 'متقاربين', 'المتماثلين', 'المتجانسين', 'المتقاربين', 'mutamathilayn', 'mutajanisayn', 'mutaqaribayn'],
    ),
    _TajweedConcept(
      id: 'alifat',
      family: 'madd',
      nameAr: 'الألفات السبع',
      aliases: ['الالفات السبع', 'لكنا', 'الظنونا', 'الرسولا', 'السبيلا', 'قواريرا', 'سلاسلا'],
    ),
    _TajweedConcept(
      id: 'sakt',
      family: 'hafs',
      nameAr: 'السكت',
      aliases: ['سكت', 'السكت', 'سكته', 'sakt', 'saktah', 'sekte'],
    ),
    _TajweedConcept(
      id: 'imala',
      family: 'hafs',
      nameAr: 'الإمالة',
      aliases: ['اماله', 'الاماله', 'مجريها', 'imalah', 'imala'],
    ),
    _TajweedConcept(
      id: 'ishmam',
      family: 'hafs',
      nameAr: 'الإشمام والروم في «تأمنا»',
      aliases: ['اشمام', 'الاشمام', 'روم', 'تامنا', 'ishmam', 'rawm'],
    ),
    _TajweedConcept(
      id: 'tashil',
      family: 'hafs',
      nameAr: 'التسهيل',
      aliases: ['تسهيل', 'التسهيل', 'ءاعجمي', 'اعجمي', 'tashil', 'tasheel'],
    ),
    _TajweedConcept(
      id: 'lam_shamsiyya',
      family: 'lam',
      nameAr: 'اللام الشمسية',
      aliases: ['لام شمسيه', 'اللام الشمسيه', 'الشمسيه', 'sun letters', 'lam shamsiyyah', 'shamsiyyah'],
    ),
    _TajweedConcept(
      id: 'lam_qamariyya',
      family: 'lam',
      nameAr: 'اللام القمرية',
      aliases: ['لام قمريه', 'اللام القمريه', 'القمريه', 'moon letters', 'lam qamariyyah', 'qamariyyah', 'ابغ حجك وخف عقيمه'],
    ),
    _TajweedConcept(
      id: 'lam_jalala',
      family: 'lam',
      nameAr: 'لام لفظ الجلالة',
      aliases: ['لام لفظ الجلاله', 'لفظ الجلاله', 'لام الجلاله', 'lam of allah', 'lafz al jalalah'],
    ),
    _TajweedConcept(
      id: 'izhar_huruf',
      family: 'letters',
      nameAr: 'بيان الحروف المتقاربة (الإظهار)',
      aliases: ['بيان الحروف', 'اظهار الحروف', 'izhar al huruf'],
    ),
  ];

  static const Map<String, List<String>> _families = {
    'madd': ['مد', 'المد', 'مدود', 'المدود', 'madd', 'mad', 'med', 'মাদ'],
    'noon': ['النون الساكنه', 'نون ساكنه', 'التنوين', 'noon sakinah', 'tanween', 'nun sakin'],
    'meem': ['الميم الساكنه', 'ميم ساكنه', 'meem sakinah', 'mim sakin'],
    'ghunna': ['غنه', 'الغنه', 'ghunnah', 'ghunna', 'gunne', 'গুন্নাহ', 'غنہ'],
    'idgham': ['ادغام', 'الادغام', 'idgham', 'idgam', 'ইদগাম', 'ادغام'],
  };

  static final Map<String, List<String>> _familyMembers = {
    'madd': [for (final c in _concepts) if (c.family == 'madd') c.id],
    'noon': [for (final c in _concepts) if (c.family == 'noon') c.id],
    'meem': [for (final c in _concepts) if (c.family == 'meem') c.id],
    'ghunna': ['ghunna_mushaddad', 'idgham_ghunna', 'ikhfa', 'iqlab', 'idgham_shafawi', 'ikhfa_shafawi'],
    'idgham': ['idgham_ghunna', 'idgham_bila', 'idgham_shafawi', 'idgham_huruf'],
  };

  static final RegExp _strongCue = RegExp(r'تجويد|tajweed|tajwid|tecvid|tecvit|তাজবীদ');
  static final RegExp _cues = RegExp(
    r'تجويد|حكم|احكام|قاعده|قواعد|حروف|مقدار|حركه|حركات|انواع|نوع|اقسام|يمد|تمد|types|kinds|tajweed|tajwid|tecvid|tecvit|rule|regle|hukum|kaidah|qaida|harakat|counts|قاعدہ|তাজবীদ|নিয়ম',
  );

  static final RegExp _stripMarks = RegExp(
    r'[\u0300-\u036F\u064B-\u065F\u0670\u06D6-\u06ED\u0640\u08D3-\u08FF]',
  );
  static final RegExp _alef = RegExp(r'[أإآٱ]');
  static final RegExp _ya = RegExp(r'[یىےۓ]');
  static final RegExp _ha = RegExp(r'[ہۃ]');
  static final RegExp _arabicDigits = RegExp(r'[٠-٩]');
  static final RegExp _colonBetweenDigits = RegExp(r'(\d)\s*:\s*(\d)');
  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}§]+', unicode: true);
  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _quotedRe = RegExp(r'[«"“]([^»"”]{2,60})[»"”]');
  static final RegExp _arabicScript = RegExp(r'\p{Script=Arabic}', unicode: true);
  static final RegExp _wordCue = RegExp(r'(^| )(اللام|لام|النون|نون|الميم|ميم|مد|المد|حرف|الحرف)( |$)');
  static final RegExp _arabicDefAdj = RegExp(r'^ال\p{Script=Arabic}{2,}$', unicode: true);
  static final RegExp _latinWord3 = RegExp(r'^[a-z]{3,}$');
  static final RegExp _latinAlias = RegExp(r'^[a-z ]+$');
  static final RegExp _startsDigit = RegExp(r'^\d');
  static final RegExp _leadConj = RegExp(r'^(و|ف|ب|ل)');
  static final RegExp _leadConjAl = RegExp(r'^(و|ف|ب|ل)?(ال)?');
  static final RegExp _leadAlHarf = RegExp(r'^(ال|حرف |حروف )');

  static const Set<String> _qualifiers = {
    'الواجب', 'الجائز', 'اللازم', 'الكبري', 'الصغري', 'الاربعه', 'الاربع', 'السته',
    'الحرفي', 'الكلمي', 'المثقل', 'المخفف', 'الحقيقي', 'الشفوي', 'الحلقي', 'المطلق',
    'الكامل', 'الناقص', 'المتصل', 'المنفصل', 'الطبيعي', 'العارض', 'الساكنه', 'المشدده',
    'السبع', 'الثلاث', 'الخمسه', 'الستة', 'المتطرفه', 'المراتب', 'الشمسيه', 'القمريه',
  };

  static final Set<String> _stop = (
    'ما هو هي في عن من الي على علي و او ام ثم هل كم كيف لماذا متى اين اذا هذا هذه ذلك تلك عند بعد قبل مع اشرح عرف لي حفص ورش التجويد تجويد '
    'the a an of in on is are what how why when which rule rules tajweed explain define about tell me please for long '
    'le la les de du des est quel quelle comment que qu ce bir nedir ne nasil apa itu bagaimana jelaskan kya hai ka ki ke كيا কি'
  ).split(' ').toSet();

  static final Set<String> _ruleWords = _buildRuleWords();
  static final Set<String> _aliasWords = {
    for (final c in _concepts)
      for (final a in c.aliases) ...normalize(a).split(' '),
  };
  static final Set<String> _familyWords = {
    for (final list in _families.values)
      for (final f in list) ...normalize(f).split(' '),
  };

  static Set<String> _buildRuleWords() {
    const excluded = {'في', 'من', 'الحروف', 'حروف', 'لام', 'اللام', 'لفظ'};
    final base = <String>[
      for (final c in _concepts) ...normalize(c.nameAr).split(' '),
      for (final list in _families.values)
        for (final f in list) ...normalize(f).split(' '),
      'مد', 'غنه', 'ادغام', 'اخفاء', 'اظهار', 'اقلاب', 'قلقله', 'سكت',
      'تفخيم', 'ترقيق', 'اماله', 'تسهيل', 'اشمام', 'مقلقله', 'مدغم', 'مدغمه',
      'مخفاه', 'مظهره', 'مقلوبه', 'مفخم', 'مفخمه', 'مرقق', 'مرققه', 'ممدود', 'مغنن',
    ];
    final out = <String>{};
    for (final w in base) {
      final bare = w.startsWith('ال') ? w.substring(2) : w;
      for (final candidate in [w, bare, 'ال$bare']) {
        if (candidate.length > 2 && !excluded.contains(candidate)) {
          out.add(candidate);
        }
      }
    }
    return out;
  }

  static String normalize(String text) {
    return normalizeNfkd(text)
        .replaceAll(_stripMarks, '')
        .replaceAll(_alef, 'ا')
        .replaceAll('ک', 'ك')
        .replaceAll(_ya, 'ي')
        .replaceAll(_ha, 'ه')
        .replaceAll('ة', 'ه')
        .replaceAllMapped(_arabicDigits, (m) => '${m.group(0)!.codeUnitAt(0) - 0x660}')
        .toLowerCase()
        .replaceAll('\u0307', '')
        .replaceAllMapped(_colonBetweenDigits, (m) => '${m.group(1)}§${m.group(2)}')
        .replaceAll(_nonWord, ' ')
        .replaceAll('§', ':')
        .replaceAll(_whitespace, ' ')
        .trim();
  }

  static bool _knownWord(String w) =>
      _stop.contains(w) ||
      _startsDigit.hasMatch(w) ||
      _aliasWords.contains(w) ||
      _aliasWords.contains(w.replaceFirst(_leadConj, '')) ||
      _aliasWords.contains('ال${w.replaceFirst(_leadConjAl, '')}');

  static bool _knownFamilyWord(String w) =>
      _stop.contains(w) ||
      _startsDigit.hasMatch(w) ||
      _familyWords.contains(w) ||
      _familyWords.contains(w.startsWith('و') ? w.substring(1) : w);

  static Json detect(String text) {
    final n = ' ${normalize(text)} ';
    final quoted = [
      for (final m in _quotedRe.allMatches(text)) normalize(m.group(1)!),
    ];

    final hits = <({String id, String alias, int at, int len})>[];
    for (final c in _concepts) {
      for (final a in c.aliases) {
        final an = normalize(a);
        final re = RegExp(
          '(^|\\s)((?:ل|ب|و|ف|وال|بال|فال)?)${RegExp.escape(an)}(?=\\s|\$)',
          unicode: true,
        );
        final m = re.firstMatch(n);
        if (m != null) {
          final g1 = m.group(1) ?? '';
          hits.add((
            id: c.id,
            alias: an,
            at: m.start + g1.length,
            len: (m.end - m.start) - g1.length,
          ));
        }
      }
    }
    hits.sort((a, b) => b.len.compareTo(a.len));

    final chosen = <({String id, String alias, int at, int len})>[];
    for (final h in hits) {
      final overlaps = chosen.any(
        (c) => h.at < c.at + c.len && c.at < h.at + h.len,
      );
      if (!overlaps) chosen.add(h);
    }

    final isQuestion = _strongCue.hasMatch(n) || chosen.isNotEmpty;

    for (final q in quoted) {
      final ok = _concepts.any(
        (c) => c.aliases.any((a) {
          final an = normalize(a);
          return q == an ||
              q.replaceFirst(_leadAlHarf, '') ==
                  (an.startsWith('ال') ? an.substring(2) : an);
        }),
      );
      final qWords = q.split(' ');
      final related = qWords.any(
        (w) =>
            _ruleWords.contains(w) ||
            _ruleWords.contains(w.replaceFirst(_leadConj, '')),
      );
      if (!ok && related) return {'kind': 'unknown', 'term': q};
      if (!ok &&
          _arabicScript.hasMatch(q) &&
          (_cues.hasMatch(n) || _wordCue.hasMatch(n))) {
        return {'kind': 'word', 'word': q};
      }
    }

    bool qualifier(String w) =>
        _arabicDefAdj.hasMatch(w) && !_knownWord(w) && !_qualifiers.contains(w);

    for (final h in chosen) {
      final before = n
          .substring(0, h.at)
          .trim()
          .split(' ')
          .where((w) => w.isNotEmpty)
          .toList();
      final after = n
          .substring(h.at + h.len)
          .trim()
          .split(' ')
          .where((w) => w.isNotEmpty)
          .toList();
      final next = after.isNotEmpty ? after.first : null;
      final prev = before.isNotEmpty ? before.last : null;
      if (next != null && qualifier(next)) {
        return {'kind': 'unknown', 'term': '${h.alias} $next'};
      }
      if (prev != null &&
          _latinWord3.hasMatch(prev) &&
          _latinAlias.hasMatch(h.alias) &&
          !_knownWord(prev)) {
        return {'kind': 'unknown', 'term': '$prev ${h.alias}'};
      }
    }

    for (final entry in _families.entries) {
      final fam = entry.key;
      for (final f in entry.value) {
        final fn = normalize(f);
        final re = RegExp(
          '(?:(\\S+)\\s+)?${RegExp.escape(fn)}(?:\\s+(\\S+))?\\s',
          unicode: true,
        );
        final m = re.firstMatch(n);
        if (m == null ||
            !n.contains(' $fn ') ||
            chosen.any((c) => c.alias.contains(fn))) {
          continue;
        }
        final prev = m.group(1);
        final next = m.group(2);
        if (fam == 'madd' && !_cues.hasMatch(n)) continue;
        if (next != null &&
            _arabicDefAdj.hasMatch(next) &&
            !_knownFamilyWord(next) &&
            !_knownWord(next) &&
            !_qualifiers.contains(next)) {
          return {'kind': 'unknown', 'term': '$fn $next'};
        }
        if (prev != null &&
            _latinWord3.hasMatch(prev) &&
            !_knownFamilyWord(prev)) {
          return {'kind': 'unknown', 'term': '$prev $fn'};
        }
        return {
          'kind': 'family',
          'family': fam,
          'rules': List<String>.from(_familyMembers[fam]!),
        };
      }
    }

    if (chosen.isNotEmpty) {
      chosen.sort((a, b) => a.at.compareTo(b.at));
      final seen = <String>{};
      final rules = <String>[];
      for (final h in chosen) {
        if (seen.add(h.id)) rules.add(h.id);
      }
      return {'kind': 'rules', 'rules': rules};
    }

    for (final entry in _families.entries) {
      final fam = entry.key;
      if ((fam != 'madd' || _cues.hasMatch(n)) &&
          entry.value.any((f) => ' $n '.contains(' ${normalize(f)} '))) {
        return {
          'kind': 'family',
          'family': fam,
          'rules': List<String>.from(_familyMembers[fam]!),
        };
      }
    }

    return isQuestion ? {'kind': 'unknown', 'term': null} : {'kind': 'none'};
  }
}

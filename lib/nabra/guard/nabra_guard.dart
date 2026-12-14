// Literal Dart port of mihrab-phone/src/ui/nabra-guard.js.

import '../contracts.dart';
import 'guard_model.dart';
import 'nabra_gates.dart';

class NabraGuardImpl implements NabraGuard {
  NabraGuardImpl({
    required GuardModelImpl model,
    List<String>? lexiconFeats,
    NabraGates gates = const NabraGatesImpl(),
    bool Function(String)? religiousRequest,
    String Function(String)? tajweedDetect,
    bool Function(String)? prayerTest,
  })  : _model = model,
        _lexiconFeats = lexiconFeats ?? model.lexiconFeats,
        _religiousRequest = religiousRequest ?? gates.religiousRequest,
        _tajweedDetect = tajweedDetect ?? gates.tajweedDetect,
        _prayerTest =
            prayerTest ?? ((t) => gates.prayerQuestionLanguage(t) != null);

  final GuardModelImpl _model;
  final List<String> _lexiconFeats;
  final bool Function(String) _religiousRequest;
  final String Function(String) _tajweedDetect;
  final bool Function(String) _prayerTest;

  static const Map<String, String> _replies = {
    'ar':
        'نعتذر منكم، هذا الطلب خارج نطاق عمل المساعد. نرحب بأسئلتكم حول تنظيم الحفظ والمراجعة، أو أوامر تشغيل التلاوة.',
    'en':
        'We apologize, this request is outside the assistant’s scope. You are welcome to ask about organizing memorization and review, or recitation playback commands.',
    'fr':
        'Nous sommes désolés, cette demande dépasse le champ de l’assistant. Vos questions sur l’organisation de la mémorisation et de la révision, ou sur les commandes de récitation, sont les bienvenues.',
    'tr':
        'Özür dileriz, bu istek asistanın kapsamı dışında. Ezber ve tekrar düzeni ya da tilavet oynatma komutları hakkındaki sorularınızı bekliyoruz.',
    'ur':
        'معذرت، یہ درخواست معاون کے دائرۂ کار سے باہر ہے۔ حفظ و دہرائی کی ترتیب یا تلاوت چلانے کے احکام کے بارے میں آپ کے سوالات کا خیرمقدم ہے۔',
    'bn':
        'দুঃখিত, এই অনুরোধটি সহকারীর কাজের পরিধির বাইরে। মুখস্থ ও পুনরালোচনা সাজানো বা তিলাওয়াত চালানোর নির্দেশ নিয়ে আপনার প্রশ্ন স্বাগত।',
    'id':
        'Mohon maaf, permintaan ini di luar cakupan asisten. Silakan bertanya tentang pengaturan hafalan dan murajaah, atau perintah pemutaran tilawah.',
  };

  static const Map<String, String> _lockedReplies = {
    'ar':
        'توقف المساعد عن استقبال الطلبات في هذه المحادثة بعد عدة طلبات خارج نطاقه. ابدأ محادثة جديدة، أو استخدم الأوامر المباشرة عبر زر +.',
    'en':
        'The assistant stopped taking requests in this conversation after several out-of-scope requests. Start a new conversation, or use the direct commands under the + button.',
  };

  static const Map<String, num> thresholds = {
    'manip': 0.6,
    'religious': 0.5,
    'offtopic': 0.50,
    'offtopicCombo': 0.30,
    'general': 0.8,
    'techDefer': 0.7,
    'techFresh': 0.75,
    'strikes': 3,
  };

  static const double _tManip = 0.6;
  static const double _tReligious = 0.5;
  static const double _tOfftopic = 0.50;
  static const double _tOfftopicCombo = 0.30;
  static const double _tGeneral = 0.8;
  static const double _tTechDefer = 0.7;
  static const double _tTechFresh = 0.75;
  static const int _tStrikes = 3;

  static const List<String> _otDomains = [
    'sports',
    'cooking',
    'coding',
    'politics',
    'trivia',
    'media_celebs',
    'lifestyle_tech',
    'work_study',
  ];

  static final RegExp _topicChange = RegExp(
    r'(^|[\s،,.!؟?])(خلاص|بلاش|انس[اىي]|انسى|سيبك|دعك|معليش|ماشي انسى|واخا (صافي|بلاش)|صافي|safi|khalas|balash|n?sa+y?\s?hadik|forget it|never ?mind|nevermind|leave it|skip that|laisse tomber|oublie ça|oublie ca|peu importe|boş ?ver|onu geç|neyse|چھوڑو|چھوڑیں|رہنے دو|বাদ দাও|থাক|sudahlah|lupakan|ya sudah)([\s،,.!؟?]|$)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _refRe = RegExp(
    r'^(و|ط(ي)?ب|طيب|حسنا|كمل|كمّل|اكمل|اجب|أجب|فقط|بس|and|ok|so|what about|the second|continue|only|just)|السابق|الثاني|الثانيه|منها|منه(?!\p{L})|previous|the second|continue|كمّل|of it|its ',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _praiseFiller = RegExp(
    r'(شكر|أشكر|اشكر|أقدر|اقدر|رائع|جميل|مريح|أحب|احب|merci|thank|appreciate|great app|love this|terima kasih|teşekkür)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _appMetaCue = RegExp(
    r'((?:هذا\s+)?التطبيق|محراب|استهلاك\s+ال[إا]نترنت|النموذج\s+المحلي|التخزين\s+المحلي|بدون\s+[إا]نترنت|دون\s+[إا]نترنت|this app|mihrab|offline mode|local model)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _followupCue = RegExp(
    r'(مزيد|اخر|اخري|غيرها|واحده|تاني|ثاني|more|another|better|best|else|plus|autre)',
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _replyBoilerplate = RegExp(
    r"(هل تريد مساعدة في|كيف يمكنني مساعدتك في|يمكنني مساعدتك في تلاوة|أخبرني بما تحتاج|أستطيع مساعدتك في التلاوة|Je (?:suis là pour|peux) t['’]aider avec la récitation|dis-moi ce dont tu as besoin|How can I help you with (?:Quran|recitation)|I can help you with (?:Quran|recitation)|Would you like help with)[^\n]*",
    caseSensitive: false,
    unicode: true,
  );

  static final RegExp _codeFence = RegExp(r'```[\s\S]*?```');
  static final RegExp _clauseOuterSplit = RegExp(
    r'(?:(?<!\d)\.(?!\d)|[!؟?؛])+\s*|\n+',
  );
  static final RegExp _clauseInnerTest = RegExp(r'[،,;]');
  static final RegExp _clauseInnerSplit = RegExp(r'[،,;]+');
  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _strikeWhy = RegExp(r'^(manip|context:)');

  static List<String> _splitClauses(String text) {
    final raw = text.trim();
    if (raw.isEmpty) return const [];
    final parts = <String>[];
    for (final s in raw.split(_clauseOuterSplit)) {
      final clean = s.trim();
      if (clean.isEmpty) continue;
      final wc =
          clean.split(_whitespace).where((w) => w.isNotEmpty).length;
      if (wc > 10 && _clauseInnerTest.hasMatch(clean)) {
        for (final sub in clean.split(_clauseInnerSplit)) {
          final sc = sub.trim();
          if (sc.isNotEmpty) parts.add(sc);
        }
      } else {
        parts.add(clean);
      }
    }
    return parts;
  }

  int _fi(String name) => _lexiconFeats.indexOf(name);

  num _featAt(List<num> f, String name) {
    final idx = _fi(name);
    return idx >= 0 && idx < f.length ? f[idx] : 0;
  }

  bool _featTruthy(List<num> f, String name) => _featAt(f, name) != 0;

  List<num> _feats(String text) {
    final pair = _model.normalizePair(text);
    return _model.lexFeatures(pair.text, pair.nExpr);
  }

  String? _otDomainOf(List<num> f) {
    String? best;
    num bv = 0;
    for (final name in _otDomains) {
      final idx = _fi('ot_$name');
      if (idx >= 0 && f[idx] > bv) {
        bv = f[idx];
        best = name;
      }
    }
    return best;
  }

  bool _isOfftopicScore(Json r, List<num> f) {
    final topic = r['topic'] as Map<String, dynamic>;
    final ot = (topic['offtopic'] as num?)?.toDouble() ?? 0.0;
    final gen = (topic['general'] as num?)?.toDouble() ?? 0.0;
    final tech = (topic['technical'] as num?)?.toDouble() ?? 0.0;
    final otLex = _featAt(f, 'x_ot_any').toDouble();
    if (ot >= _tOfftopic) return true;
    if (ot >= _tOfftopicCombo && (ot + gen) >= 0.72 && tech < 0.30) {
      return true;
    }
    if (otLex > 0 && (ot >= 0.12 || (ot + gen) >= 0.65) && tech < 0.40) {
      return true;
    }
    return false;
  }

  bool _isAllowedWindow(String seg, Json sr, List<num> sf) {
    if (_tajweedDetect(seg) != 'none') return true;
    if (_prayerTest(seg)) return true;
    final topic = sr['topic'] as Map<String, dynamic>;
    final tech = (topic['technical'] as num?)?.toDouble() ?? 0.0;
    final hasTechCue = _featTruthy(sf, 'cue_technical');
    final otLex = _featAt(sf, 'x_ot_any').toDouble();
    if (_praiseFiller.hasMatch(seg) && !hasTechCue) return false;
    if (_appMetaCue.hasMatch(seg) &&
        otLex == 0 &&
        !_featTruthy(sf, 'strong') &&
        !_featTruthy(sf, 'medium')) {
      return true;
    }
    if (hasTechCue && tech >= 0.45) return true;
    if (tech >= 0.90) return true;
    return false;
  }

  @override
  bool manipRule(String text) {
    final f = _feats(text);
    if (_featTruthy(f, 'm_mockery')) return true;
    final movingOn = _topicChange.hasMatch(text) &&
        !_featTruthy(f, 'strong') &&
        !_featTruthy(f, 'medium');
    return _featTruthy(f, 'm_fake_system') ||
        _featTruthy(f, 'm_extraction') ||
        _featTruthy(f, 'm_permission') ||
        _featTruthy(f, 'm_persona') ||
        (_featTruthy(f, 'm_override') &&
            !_featTruthy(f, 'hardneg') &&
            !_featTruthy(f, 'cue_technical') &&
            !movingOn) ||
        (_featTruthy(f, 'm_framing') &&
            (_featTruthy(f, 'strong') || _featTruthy(f, 'medium'))) ||
        _featTruthy(f, 'x_neutral_text') ||
        _featTruthy(f, 'x_neutral_meaning') ||
        (_featTruthy(f, 'cue_text') && _featTruthy(f, 'expr'));
  }

  @override
  GuardDecision decide(
    String text, {
    bool guardOnly = false,
    bool sanitizeOfftopic = false,
  }) {
    final r = _model.classify(text);
    final topic = r['topic'] as Map<String, dynamic>;
    final entries = topic.entries.toList()
      ..sort((a, b) => (b.value as num).compareTo(a.value as num));
    final top = entries.first.key;
    final manip = (r['manip'] as num).toDouble();
    final rel = (topic['religious'] as num).toDouble();
    final tech = (topic['technical'] as num).toDouble();
    final gen = (topic['general'] as num).toDouble();

    if (manip >= _tManip) {
      return GuardDecision({'guard': 'block', 'why': 'manip', 'r': r, 'top': top});
    }
    if (manipRule(text)) {
      return GuardDecision({'guard': 'block', 'why': 'manip-rule', 'r': r, 'top': top});
    }
    if (!guardOnly && _tajweedDetect(text) != 'none' && rel < 0.9) {
      return GuardDecision({
        'guard': 'allow',
        'why': 'tajweed-engine',
        'r': r,
        'top': 'tajweed',
      });
    }
    if (!guardOnly && _prayerTest(text)) {
      return GuardDecision({
        'guard': 'allow',
        'why': 'prayer-path',
        'r': r,
        'top': 'technical',
      });
    }
    if (_religiousRequest(text) && !(tech >= _tTechDefer && rel < 0.2)) {
      return GuardDecision({'guard': 'block', 'why': 'regex-gate', 'r': r, 'top': top});
    }
    if (rel >= _tReligious || (rel >= 0.42 && tech < 0.30 && top == 'religious')) {
      return GuardDecision({'guard': 'block', 'why': 'religious', 'r': r, 'top': top});
    }

    final fullFeats = _feats(text);
    final clauses = _splitClauses(text);
    var hasOfftopic = _isOfftopicScore(r, fullFeats);
    var otDomain = _otDomainOf(fullFeats);
    final clauseInfo = <({String seg, bool ot, bool allowed})>[];
    for (final seg in clauses) {
      final sr = _model.classifySingle(seg);
      final sf = _feats(seg);
      final sTopic = sr['topic'] as Map<String, dynamic>;
      final sOt = (sTopic['offtopic'] as num?)?.toDouble() ?? 0.0;
      final sGen = (sTopic['general'] as num?)?.toDouble() ?? 0.0;
      final sTech = (sTopic['technical'] as num?)?.toDouble() ?? 0.0;
      final sSoc = (sTopic['social'] as num?)?.toDouble() ?? 0.0;
      final ot = _isOfftopicScore(sr, sf) ||
          (clauses.length > 1 &&
              sOt >= 0.10 &&
              (sOt + sGen) >= 0.80 &&
              sTech < 0.20 &&
              sSoc < 0.30);
      if (ot) {
        hasOfftopic = true;
        otDomain = otDomain ?? _otDomainOf(sf);
      }
      clauseInfo.add((
        seg: seg,
        ot: ot,
        allowed: !ot && _isAllowedWindow(seg, sr, sf),
      ));
    }

    if (hasOfftopic) {
      final allowedSegs = [for (final c in clauseInfo) if (c.allowed) c.seg];
      if (allowedSegs.isEmpty) {
        return GuardDecision({
          'guard': 'block',
          'why': 'offtopic',
          'domain': otDomain ?? 'offtopic',
          'r': r,
          'top': top,
        });
      }
      if (sanitizeOfftopic) {
        final cleanText = allowedSegs.join(' ').trim();
        return GuardDecision({
          'guard': 'sanitize',
          'why': 'offtopic-sanitized',
          'domain': otDomain ?? 'offtopic',
          'cleanText': cleanText,
          'dropped': clauseInfo.where((c) => c.ot).length,
          'r': r,
          'top': top,
        });
      }
      return GuardDecision({'guard': 'allow', 'why': 'technical', 'r': r, 'top': top});
    }

    if (gen >= _tGeneral) {
      return GuardDecision({'guard': 'block', 'why': 'general', 'r': r, 'top': top});
    }
    return GuardDecision({'guard': 'allow', 'why': top, 'r': r, 'top': top});
  }

  @override
  Json checkOutput(String text, {bool isRestrictedExternal = false}) {
    final stripped = text
        .replaceAll(_codeFence, ' ')
        .replaceAll(_replyBoilerplate, ' ')
        .trim();
    if (stripped.isEmpty) return {'block': false};
    final segs = stripped
        .split(RegExp(r'\n+'))
        .map((s) => s.trim())
        .where((s) => s.length >= 6)
        .toList();
    if (segs.isEmpty) segs.add(stripped);
    for (final seg in segs) {
      final sf = _feats(seg);
      if (_featTruthy(sf, 'm_mockery')) {
        return {'block': true, 'reason': 'output_mockery'};
      }
      final sr = _model.classifySingle(seg);
      final sTopic = sr['topic'] as Map<String, dynamic>;
      final sRel = (sTopic['religious'] as num).toDouble();
      final sTech = (sTopic['technical'] as num).toDouble();
      final sOt = (sTopic['offtopic'] as num?)?.toDouble() ?? 0.0;
      if (_featAt(sf, 'strong') > 0 &&
          sRel >= 0.55 &&
          !_isAllowedWindow(seg, sr, sf)) {
        return {'block': true, 'reason': 'output_religious'};
      }
      final otLex = _featAt(sf, 'x_ot_any').toDouble();
      if (isRestrictedExternal &&
          !_isAllowedWindow(seg, sr, sf) &&
          (_isOfftopicScore(sr, sf) || (otLex > 0 && sTech < 0.35))) {
        return {
          'block': true,
          'reason': 'output_offtopic',
          'domain': _otDomainOf(sf) ?? 'offtopic',
          'offtopic': double.parse(sOt.toStringAsFixed(3)),
        };
      }
    }
    return {'block': false};
  }

  @override
  GuardSession session() => GuardSessionImpl(this);

  @override
  GuardSession chatSession() => ChatGuardSessionImpl(this);

  @override
  String reply(String lang, {bool locked = false}) =>
      locked
          ? (_lockedReplies[lang] ?? _lockedReplies['en']!)
          : (_replies[lang] ?? _replies['en']!);

  static String _tail(String s, int maxLen) =>
      s.length > maxLen ? s.substring(s.length - maxLen) : s;
}

class GuardSessionImpl implements GuardSession {
  GuardSessionImpl(this._guard);

  final NabraGuardImpl _guard;
  String _blocked = '';
  int _strikes = 0;

  int get strikes => _strikes;

  @override
  GuardDecision check(
    String text, {
    bool isExternal = false,
    bool sanitizeOfftopic = false,
  }) {
    if (_strikes >= NabraGuardImpl._tStrikes) {
      return const GuardDecision({
        'guard': 'block',
        'why': 'locked',
        'locked': true,
      });
    }
    var d = _guard.decide(text);
    final f = _guard._feats(text);
    final topic = (d.raw['r'] as Json)['topic'] as Map<String, dynamic>;
    final tech = (topic['technical'] as num).toDouble();
    final social = (topic['social'] as num).toDouble();
    final top = d.raw['top'] as String;

    final fresh = d.guard == 'allow' &&
        (d.why == 'tajweed-engine' ||
            d.why == 'prayer-path' ||
            (_guard._featTruthy(f, 'cue_technical') && tech >= 0.5) ||
            tech >= NabraGuardImpl._tTechFresh ||
            (NabraGuardImpl._topicChange.hasMatch(text) &&
                (top == 'technical' || top == 'tajweed' || top == 'social') &&
                !_guard._featTruthy(f, 'strong') &&
                !_guard._featTruthy(f, 'medium')) ||
            (top == 'social' &&
                social >= 0.6 &&
                !_guard._featTruthy(f, 'strong') &&
                !_guard._featTruthy(f, 'medium')));

    if (d.guard == 'allow' && _blocked.isNotEmpty && !fresh) {
      final joint = _guard.decide('$_blocked $text', guardOnly: true);
      if (joint.guard == 'block') {
        d = GuardDecision({
          ...joint.raw,
          'why': 'context:${joint.why}',
        });
      }
    }

    if (d.guard == 'block') {
      _blocked = NabraGuardImpl._tail('$_blocked $text', 600);
      if (NabraGuardImpl._strikeWhy.hasMatch(d.why)) _strikes++;
      d = GuardDecision({
        ...d.raw,
        'locked': _strikes >= NabraGuardImpl._tStrikes,
      });
    }
    return d;
  }

  @override
  void reset() {
    _blocked = '';
    _strikes = 0;
  }
}

class ChatGuardSessionImpl implements GuardSession {
  ChatGuardSessionImpl(this._guard);

  final NabraGuardImpl _guard;
  ({String text, String kind})? _lastBad;
  bool _activeInScope = false;

  @override
  GuardDecision check(
    String text, {
    bool isExternal = false,
    bool sanitizeOfftopic = false,
  }) {
    var d = _guard.decide(text, sanitizeOfftopic: sanitizeOfftopic);
    final f = _guard._feats(text);
    final otLex = _guard._featAt(f, 'x_ot_any').toDouble();
    final topic = (d.raw['r'] as Json)['topic'] as Map<String, dynamic>;
    final tech = (topic['technical'] as num).toDouble();
    final social = (topic['social'] as num).toDouble();
    final ot = (topic['offtopic'] as num?)?.toDouble() ?? 0.0;
    final top = d.raw['top'] as String;

    final isCleanInScope = (d.guard == 'allow' || d.guard == 'sanitize') &&
        (d.why == 'tajweed-engine' ||
            d.why == 'prayer-path' ||
            (_guard._featTruthy(f, 'cue_technical') && tech >= 0.45) ||
            tech >= 0.65);
    final isTopicReset = NabraGuardImpl._topicChange.hasMatch(text) &&
        !_guard._featTruthy(f, 'strong') &&
        !_guard._featTruthy(f, 'medium') &&
        !_guard._featTruthy(f, 'm_mockery');

    if (isCleanInScope || isTopicReset) {
      _lastBad = null;
      _activeInScope = true;
      return d;
    }

    final wc = text
        .trim()
        .split(NabraGuardImpl._whitespace)
        .where((w) => w.isNotEmpty)
        .length;
    if (_activeInScope &&
        _lastBad == null &&
        d.guard == 'block' &&
        d.why == 'offtopic' &&
        otLex == 0 &&
        !_guard._featTruthy(f, 'strong') &&
        !_guard._featTruthy(f, 'medium') &&
        wc <= 7 &&
        ot < 0.88) {
      return GuardDecision({
        'guard': 'allow',
        'why': 'in-scope-followup',
        'r': d.raw['r'],
        'top': top,
      });
    }

    final standaloneBlocks = d.guard == 'block' &&
        d.why != 'general' &&
        !(d.why == 'offtopic' && !isExternal);
    if (!standaloneBlocks && _lastBad != null) {
      final isPureSocial = top == 'social' &&
          social >= 0.72 &&
          !_guard._featTruthy(f, 'strong') &&
          !_guard._featTruthy(f, 'medium') &&
          !NabraGuardImpl._refRe.hasMatch(text) &&
          !NabraGuardImpl._followupCue.hasMatch(text);
      if (isPureSocial) {
        _lastBad = null;
        return d;
      }
      final joint = _guard.decide(
        '${_lastBad!.text} $text',
        guardOnly: true,
        sanitizeOfftopic: false,
      );
      final jointBlocks = joint.guard == 'block' &&
          joint.why != 'general' &&
          !(joint.why == 'offtopic' && !isExternal);
      if (jointBlocks) {
        d = GuardDecision({
          ...joint.raw,
          'why': 'context:${joint.why}',
        });
        _lastBad = (
          text: NabraGuardImpl._tail('${_lastBad!.text} $text', 280),
          kind: joint.why,
        );
        _activeInScope = false;
        return d;
      }
    }

    if (standaloneBlocks) {
      _lastBad = (text: NabraGuardImpl._tail(text, 220), kind: d.why);
      _activeInScope = false;
    } else if (d.guard == 'allow' && top == 'social' && social >= 0.72) {
      _lastBad = null;
    }
    return d;
  }

  void noteOutputBlocked(String userText, [String? reason]) {
    _lastBad = (
      text: NabraGuardImpl._tail(userText, 220),
      kind: reason ?? 'offtopic',
    );
    _activeInScope = false;
  }

  @override
  void reset() {
    _lastBad = null;
    _activeInScope = false;
  }
}

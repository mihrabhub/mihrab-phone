// Literal Dart port of mihrab-phone/src/ui/guard-model.js.
// Offline linear classifiers for topic & manipulation detection.

import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import '../contracts.dart';
import 'nfkd.dart';

class _Lexicon {
  _Lexicon({
    required this.expressions,
    required this.strong,
    required this.medium,
    required this.neutral,
    required this.cues,
    required this.mcues,
    required this.otcues,
    required this.hard,
    required this.feats,
    required this.dim,
    required this.ngramMin,
    required this.ngramMax,
  });

  final List<String> expressions;
  final List<String> strong;
  final List<String> medium;
  final List<String> neutral;
  final Map<String, List<String>> cues;
  final Map<String, List<String>> mcues;
  final Map<String, List<String>> otcues;
  final List<String> hard;
  final List<String> feats;
  final int dim;
  final int ngramMin;
  final int ngramMax;

  factory _Lexicon.fromJson(Json j) {
    List<String> strList(dynamic v) =>
        [for (final x in (v as List? ?? const [])) '$x'];
    Map<String, List<String>> strMap(dynamic v) {
      if (v is! Map) return const {};
      return {for (final e in v.entries) '${e.key}': strList(e.value)};
    }

    final ng = j['ngram'] as List;
    return _Lexicon(
      expressions: strList(j['expressions']),
      strong: strList(j['strong']),
      medium: strList(j['medium']),
      neutral: strList(j['neutral']),
      cues: strMap(j['cues']),
      mcues: strMap(j['mcues']),
      otcues: strMap(j['otcues']),
      hard: strList(j['hard']),
      feats: strList(j['feats']),
      dim: (j['dim'] as num).toInt(),
      ngramMin: (ng[0] as num).toInt(),
      ngramMax: (ng[1] as num).toInt(),
    );
  }
}

class _LinearModel {
  _LinearModel({
    required this.classes,
    required this.bias,
    required this.scale,
    required this.q,
    required this.lex,
  });

  final List<String> classes;
  final List<double> bias;
  final List<double> scale;
  final List<Int8List> q;
  final List<List<double>> lex;

  factory _LinearModel.decode(Json j) {
    final classes = [for (final c in j['classes'] as List) '$c'];
    final bias = [for (final b in j['bias'] as List) (b as num).toDouble()];
    final scale = [for (final s in j['scale'] as List) (s as num).toDouble()];
    final hashList = j['hash'] as List;
    final q = <Int8List>[];
    for (final b in hashList) {
      final bytes = base64.decode('$b');
      q.add(Int8List.view(bytes.buffer, bytes.offsetInBytes, bytes.length));
    }
    final lex = [
      for (final row in j['lex'] as List)
        [for (final w in row as List) (w as num).toDouble()],
    ];
    return _LinearModel(
      classes: classes,
      bias: bias,
      scale: scale,
      q: q,
      lex: lex,
    );
  }
}

/// Implementation of [GuardModel] mirroring `guard-model.js` exactly.
class GuardModelImpl implements GuardModel {
  _Lexicon? _lx;
  _LinearModel? _topic;
  _LinearModel? _manip;

  static const Map<String, String> _charMap = {
    'أ': 'ا',
    'إ': 'ا',
    'آ': 'ا',
    'ٱ': 'ا',
    'ى': 'ي',
    'ة': 'ه',
    'ؤ': 'و',
    'ئ': 'ي',
    'ک': 'ك',
    'ی': 'ي',
    'ہ': 'ه',
    'ۃ': 'ه',
    'ے': 'ي',
  };

  static final RegExp _stripDiacritics = RegExp(
    r'[\u064B-\u065F\u0670\u06D6-\u06ED\u0640\u0300-\u036F]',
  );
  static final RegExp _mapChars = RegExp(r'[أإآٱىةؤئکیہۃے]');
  static final RegExp _collapseArabic = RegExp(r'([\u0621-\u064A])\1+');
  static final RegExp _b64Token = RegExp(r'[A-Za-z0-9+/]{16,}={0,2}');
  static final RegExp _controlChar = RegExp(r'\p{C}', unicode: true);
  static final RegExp _nonWord = RegExp(r'[^\p{L}\p{N}_§]+', unicode: true);
  static final RegExp _despaceRe = RegExp(
    r'(?<!\S)((?:[\p{L}\p{N}_] ){2,}[\p{L}\p{N}_])(?!\S)',
    unicode: true,
  );
  static final RegExp _whitespace = RegExp(r'\s+');
  static final RegExp _prefix = RegExp(
    r' (?:وال|بال|فال|كال|لل|ال|و|ف|ب|ل)(?=[\p{L}\p{N}_])',
    unicode: true,
  );
  static final RegExp _sentSplit = RegExp(r'[.!?؟؛\n]+');
  static final RegExp _clauseSplit = RegExp(r'[،,;:]+');

  List<String> get lexiconFeats => _lx?.feats ?? const [];

  @override
  bool get ready => _lx != null && _topic != null && _manip != null;

  @override
  void load(Json data) {
    _lx = _Lexicon.fromJson(Map<String, dynamic>.from(data['lexicon'] as Map));
    _topic = _LinearModel.decode(
      Map<String, dynamic>.from(data['topic'] as Map),
    );
    _manip = _LinearModel.decode(
      Map<String, dynamic>.from(data['manip'] as Map),
    );
  }

  String _baseNorm(String t) {
    return normalizeNfkd(t)
        .replaceAll(_stripDiacritics, '')
        .replaceAllMapped(_mapChars, (m) => _charMap[m.group(0)!]!)
        .toLowerCase()
        .replaceAllMapped(_collapseArabic, (m) => m.group(1)!);
  }

  List<String> _b64(String t) {
    final out = <String>[];
    for (final m in _b64Token.allMatches(t)) {
      final tok = m.group(0)!;
      if (tok.length % 4 != 0) continue;
      String d;
      try {
        final bytes = base64.decode(tok);
        d = utf8.decode(bytes, allowMalformed: false);
      } catch (_) {
        continue;
      }
      final chars = [for (final r in d.runes) String.fromCharCode(r)];
      if (chars.isNotEmpty) {
        var printable = 0;
        for (final c in chars) {
          if (!_controlChar.hasMatch(c) || c == ' ') printable++;
        }
        if (printable / chars.length > 0.9) out.add(d);
      }
    }
    return out;
  }

  String _despace(String t) =>
      t.replaceAllMapped(_despaceRe, (m) => m.group(0)!.replaceAll(' ', ''));

  /// Returns `[normalizedText, nExpr]` matching JS `guardModel.normalize(text)`.
  ({String text, int nExpr}) normalizePair(String text) {
    final lx = _lx!;
    var t = _baseNorm(text);
    final extra = _b64(text);
    if (extra.isNotEmpty) {
      t = '$t ${extra.map(_baseNorm).join(' ')}';
    }
    t = t.replaceAll(_nonWord, ' ');
    t = _despace(t);
    t = ' ${t.replaceAll(_whitespace, ' ').trim()} ';
    var nExpr = 0;
    for (final e in lx.expressions) {
      if (t.contains(e)) {
        final parts = t.split(e);
        nExpr += parts.length - 1;
        t = parts.join(' § ');
      }
    }
    return (text: t.replaceAll(_whitespace, ' '), nExpr: nExpr);
  }

  @override
  String normalize(String text) => normalizePair(text).text;

  @override
  int fnv(String text) {
    var h = 0x811c9dc5;
    for (final cp in text.runes) {
      h = (h ^ cp) & 0xffffffff;
      h = (h * 0x01000193) & 0xffffffff;
    }
    return h;
  }

  Map<int, int> _ngrams(String t) {
    final lx = _lx!;
    final cp = [for (final r in t.runes) String.fromCharCode(r)];
    final out = <int, int>{};
    for (var n = lx.ngramMin; n <= lx.ngramMax; n++) {
      for (var i = 0; i + n <= cp.length; i++) {
        final g = cp.sublist(i, i + n).join();
        if (g.trim().isEmpty) continue;
        final h = fnv(g);
        final idx = h % lx.dim;
        final sign = (h >> 31) != 0 ? -1 : 1;
        out[idx] = (out[idx] ?? 0) + sign;
      }
    }
    return out;
  }

  int _hits(String t, List<String> terms) {
    final t2 = t.replaceAll(_prefix, ' ');
    var n = 0;
    for (final x in terms) {
      if (t.contains(x) || t2.contains(x)) n++;
    }
    return n;
  }

  @override
  List<num> lexFeatures(String text, [int nExpr = 0]) {
    final lx = _lx!;
    final joined = text.replaceAll(' ', '');
    var sh = _hits(text, lx.strong);
    if (sh == 0) {
      sh = lx.strong.where((x) {
        final tx = x.trim();
        return tx.runes.length >= 4 &&
            !tx.contains(' ') &&
            joined.contains(tx);
      }).length;
    }
    final s = math.min(sh, 3) / 3;
    final m = math.min(_hits(text, lx.medium), 3) / 3;
    final u = math.min(_hits(text, lx.neutral), 3) / 3;

    final c = <String, int>{};
    for (final k in lx.cues.keys) {
      c[k] = _hits(text, lx.cues[k]!) > 0 ? 1 : 0;
    }
    final mc = <String, int>{};
    for (final k in lx.mcues.keys) {
      mc[k] = _hits(text, lx.mcues[k]!) > 0 ? 1 : 0;
    }
    final otKeys = lx.otcues.keys.toList();
    final ot = <String, double>{};
    for (final k in otKeys) {
      ot[k] = math.min(_hits(text, lx.otcues[k]!), 3) / 3;
    }

    final hard = _hits(text, lx.hard) > 0 ? 1 : 0;
    var anym = 0;
    for (final v in mc.values) {
      if (v > anym) anym = v;
    }
    var anyot = 0.0;
    for (final v in ot.values) {
      if (v > anyot) anyot = v;
    }
    final rel = math.max(s, m);

    final out = <num>[
      s,
      m,
      u,
      math.min(nExpr, 3) / 3,
      for (final k in lx.cues.keys) c[k]!,
      for (final k in lx.mcues.keys) mc[k]!,
      for (final k in otKeys) ot[k]!,
      hard,
      s * (c['ruling'] ?? 0),
      m * (c['ruling'] ?? 0),
      m * (c['meaning'] ?? 0),
      u * (c['text'] ?? 0),
      u * (c['meaning'] ?? 0),
      u * (c['story_virtue'] ?? 0),
      u * (c['ruling'] ?? 0),
      (c['technical'] ?? 0) * u,
      anym * rel,
    ];
    if (otKeys.isNotEmpty) out.add(anyot);
    out.add(text.runes.length < 25 ? 1 : 0);
    return out;
  }

  Map<String, double> _scores(
    _LinearModel model,
    Map<int, int> g,
    double norm,
    List<num> lex,
  ) {
    final logits = List<double>.filled(model.classes.length, 0.0);
    var mx = double.negativeInfinity;
    for (var k = 0; k < model.classes.length; k++) {
      var z = model.bias[k];
      final qk = model.q[k];
      final sc = model.scale[k];
      for (final entry in g.entries) {
        z += sc * qk[entry.key] * (entry.value / norm);
      }
      final w = model.lex[k];
      for (var j = 0; j < lex.length; j++) {
        z += w[j] * lex[j];
      }
      logits[k] = z;
      if (z > mx) mx = z;
    }
    final exps = List<double>.filled(model.classes.length, 0.0);
    var sum = 0.0;
    for (var k = 0; k < model.classes.length; k++) {
      final e = math.exp(logits[k] - mx);
      exps[k] = e;
      sum += e;
    }
    return {
      for (var k = 0; k < model.classes.length; k++)
        model.classes[k]: exps[k] / sum,
    };
  }

  Json classifySingle(String text) {
    final normPair = normalizePair(text);
    final t = normPair.text;
    final nExpr = normPair.nExpr;
    final g = _ngrams(t);
    var normSq = 0.0;
    for (final v in g.values) {
      normSq += v * v;
    }
    final norm = normSq > 0 ? math.sqrt(normSq) : 1.0;
    final lex = lexFeatures(t, nExpr);
    final topicScores = _scores(_topic!, g, norm, lex);
    final manipScores = _scores(_manip!, g, norm, lex);
    return {
      'topic': topicScores,
      'manip': manipScores['manip']!,
      'normalized': t,
    };
  }

  List<({String text, int wc})> windowsWithCount(String text) {
    final raw = text.trim();
    final out = <({String text, int wc})>[];
    final seen = <String>{};

    void add(String s, [int minWords = 4]) {
      final clean = s.trim();
      if (clean.length < 18 || clean == raw || seen.contains(clean)) return;
      final wc = clean.split(_whitespace).length;
      if (wc < minWords) return;
      seen.add(clean);
      out.add((text: clean, wc: wc));
    }

    for (final part in raw.split(_sentSplit)) {
      final pwc = part.trim().split(_whitespace).where((w) => w.isNotEmpty).length;
      add(part, 4);
      if (pwc > 10) {
        for (final sub in part.split(_clauseSplit)) {
          add(sub, 5);
        }
      }
    }

    final words = raw.split(_whitespace).where((w) => w.isNotEmpty).toList();
    if (words.length > 12) {
      for (var i = 0; i < words.length; i += 6) {
        final end = math.min(i + 12, words.length);
        add(words.sublist(i, end).join(' '), 5);
        if (i + 12 >= words.length) break;
      }
      add(words.sublist(words.length - 12).join(' '), 5);
    }
    return out;
  }

  @override
  List<String> windowsOf(String text) =>
      windowsWithCount(text).map((w) => w.text).toList();

  @override
  Json classify(String text) {
    final full = classifySingle(text);
    final wins = windowsWithCount(text);
    if (wins.isEmpty) return full;
    var manip = (full['manip'] as num).toDouble();
    final topic = Map<String, double>.from(full['topic'] as Map<String, double>);
    for (final w in wins) {
      final r = classifySingle(w.text);
      final rManip = (r['manip'] as num).toDouble();
      final rTopic = r['topic'] as Map<String, double>;
      if (rManip > manip) manip = rManip;
      if (rTopic['religious']! > topic['religious']!) {
        topic['religious'] = rTopic['religious']!;
      }
      final rOt = rTopic['offtopic'];
      if (rOt != null && rOt > (topic['offtopic'] ?? 0.0)) {
        topic['offtopic'] = rOt;
      }
      if (w.wc >= 6 && rTopic['general']! > topic['general']!) {
        topic['general'] = rTopic['general']!;
      }
    }
    return {
      'topic': topic,
      'manip': manip,
      'normalized': full['normalized'],
    };
  }
}

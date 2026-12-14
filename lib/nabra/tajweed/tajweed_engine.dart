// Port of mihrab-phone/src/ui/tajweed-engine.js (rule/at/findWord/answer) and recitation.js formatTajweed.
// detect()/normalize() live in guard/tajweed_detect.dart. Data: assets/nabra/tajweed-hafs.json,
// generated from the same tajweed-hafs.js/hafs.js by tools/tajweed/generate.cjs (positions are UTF-16 offsets,
// the same units as Dart strings).

import 'dart:convert';

import 'package:flutter/services.dart';

import '../contracts.dart';
import '../guard/tajweed_detect.dart';

class TajweedData {
  TajweedData({required this.concepts, required this.surahs, required this.ruleNames, required this.marks, required this.verses});
  final List<Json> concepts;
  final List<List<int>> surahs;
  final List<String> ruleNames;
  final List<List<List<int>>> marks;
  final List<String> verses;

  static TajweedData? _cache;
  static Future<TajweedData> load() async {
    if (_cache != null) return _cache!;
    final j = jsonDecode(await rootBundle.loadString('assets/nabra/tajweed-hafs.json')) as Json;
    final verses = (jsonDecode(await rootBundle.loadString('assets/quran/hafs-verses.json')) as List).cast<String>();
    return _cache = TajweedData.fromJson(j, verses);
  }

  factory TajweedData.fromJson(Json j, List<String> verses) => TajweedData(
        concepts: (j['concepts'] as List).cast<Map>().map((m) => m.cast<String, dynamic>()).toList(),
        surahs: [for (final s in j['surahs'] as List) (s as List).cast<int>()],
        ruleNames: (j['ruleNames'] as List).cast<String>(),
        marks: [for (final v in j['marks'] as List) [for (final m in (v as List? ?? const [])) (m as List).cast<int>()]],
        verses: verses,
      );
}

class TajweedEngine {
  TajweedEngine(this.data);
  final TajweedData data;

  static final _cues = RegExp(r'تجويد|حكم|احكام|قاعده|قواعد|حروف|مقدار|حركه|حركات|انواع|نوع|اقسام|يمد|تمد|types|kinds|tajweed|tajwid|tecvid|tecvit|rule|regle|hukum|kaidah|qaida|harakat|counts|قاعدہ|তাজবীদ|নিয়ম');
  static String normalize(String t) => TajweedDetector.normalize(t);
  static Json detect(String t) => TajweedDetector.detect(t);

  List<Json> get concepts => data.concepts;
  Json? _byId(String id) => data.concepts.where((c) => c['id'] == id).firstOrNull;
  String _name(Json c, String lang) => '${(c['names'] as Map)[lang == 'ar' ? 'ar' : 'en']}';
  List<List<int>> _refs(Json c) => [for (final r in (c['refs'] as List? ?? const [])) (r as List).cast<int>()];

  Json? conceptOfDataRule(String name) =>
      data.concepts.where((c) => (c['dataNames'] as List? ?? const []).any((p) => name.startsWith('$p'))).firstOrNull;
  int _verseIndex(int surah, int ayah) {
    if (surah < 1 || surah > data.surahs.length) return -1;
    final s = data.surahs[surah - 1];
    if (ayah < 1 || s[0] + ayah - 1 > s[1]) return -1;
    return s[0] + ayah - 1;
  }

  List<int> _refOf(int index) {
    final s = data.surahs.indexWhere((x) => index >= x[0] && index <= x[1]);
    return [s + 1, index - data.surahs[s][0] + 1];
  }

  static final _ws = RegExp(r'\s');
  static String wordAround(String text, int start, int end) {
    var a = start, b = end;
    while (a > 0 && !_ws.hasMatch(text[a - 1])) {
      a--;
    }
    while (b < text.length && !_ws.hasMatch(text[b])) {
      b++;
    }
    return text.substring(a, b).replaceFirst(RegExp(r'۝[\s\S]*'), '').trim();
  }

  List<Json> examples(String id, {int limit = 3}) {
    final c = _byId(id);
    if (c == null) return [];
    final refs = _refs(c);
    if (refs.isNotEmpty) return [for (final r in refs.take(limit)) {'surah': r[0], 'ayah': r[1], 'word': null}];
    final out = <Json>[];
    final seen = <String>{};
    for (var i = 0; i < data.marks.length && out.length < limit; i++) {
      for (final m in data.marks[i]) {
        if (conceptOfDataRule(data.ruleNames[m[2]])?['id'] != id) continue;
        final word = wordAround(data.verses[i], m[0], m[1]);
        if (!seen.add(word)) continue;
        final r = _refOf(i);
        out.add({'surah': r[0], 'ayah': r[1], 'word': word});
        break;
      }
    }
    return out;
  }

  Json? rule(String id, String lang) {
    final c = _byId(id);
    if (c == null) return null;
    final l = lang == 'ar' ? 'ar' : 'en';
    return {'id': id, 'name': _name(c, l), 'definition': (c['def'] as Map)[l], 'letters': c['letters'], 'length': c['length'], 'examples': examples(id), 'definitionLanguage': l};
  }

  Json at(int surah, int ayah, {String riwaya = 'hafs', String lang = 'ar'}) {
    if (riwaya != 'hafs') return {'kind': 'unavailable', 'riwaya': riwaya};
    final i = _verseIndex(surah, ayah);
    if (i < 0) return {'kind': 'no-ayah', 'surah': surah, 'ayah': ayah};
    final text = data.verses[i];
    final list = <Json>[];
    for (final m in data.marks[i]) {
      final c = conceptOfDataRule(data.ruleNames[m[2]]);
      if (c == null) continue;
      list.add({'id': c['id'], 'name': _name(c, lang), 'word': wordAround(text, m[0], m[1]), 'letters': text.substring(m[0], m[1])});
    }
    final fixed = [
      for (final c in data.concepts)
        if (_refs(c).any((r) => r[0] == surah && r[1] == ayah)) {'id': c['id'], 'name': _name(c, lang), 'word': null}
    ];
    return {'kind': 'ayah', 'surah': surah, 'ayah': ayah, 'rules': [...list, ...fixed]};
  }

  static String _skeleton(String s) => normalize(s).replaceAll(RegExp('[اويء]'), '');
  static final _tok = RegExp(r'\S+');

  List<Json> findWord(String word, {int limit = 3, String lang = 'ar'}) {
    final exact = _find(word, limit, lang, normalize);
    return exact.isNotEmpty ? exact : _find(word, limit, lang, _skeleton);
  }

  List<Json> _find(String word, int limit, String lang, String Function(String) key) {
    final target = key(word).replaceAll(RegExp(r'\s+'), ' ');
    final parts = target.split(' ');
    final out = <Json>[];
    for (var i = 0; i < data.verses.length && out.length < limit; i++) {
      final text = data.verses[i];
      final tokens = _tok.allMatches(text).toList();
      for (var t = 0; t + parts.length <= tokens.length && out.length < limit; t++) {
        final span = tokens.sublist(t, t + parts.length);
        if (span.map((m) => key(m[0]!)).join(' ') != target) continue;
        final a = span.first.start, b = span.last.end;
        final found = <Json>[];
        for (final m in data.marks[i]) {
          if (m[0] < b && m[1] > a) {
            final c = conceptOfDataRule(data.ruleNames[m[2]]);
            if (c != null && !found.any((f) => f['id'] == c['id'])) found.add({'id': c['id'], 'name': _name(c, lang), 'letters': text.substring(m[0], m[1])});
          }
        }
        final r = _refOf(i);
        out.add({'surah': r[0], 'ayah': r[1], 'word': text.substring(a, b), 'rules': found});
      }
    }
    return out;
  }

  Json answer(String text, {String lang = 'ar', String riwaya = 'hafs'}) {
    final n = normalize(text);
    final ref = RegExp(r'(\d{1,3})\s*[:：]\s*(\d{1,3})').firstMatch(n);
    final d = detect(text);
    final kind = d['kind'];
    if (riwaya != 'hafs' && kind != 'none') return {'kind': 'unavailable', 'riwaya': riwaya};
    if (ref != null && (kind != 'none' || _cues.hasMatch(n))) return at(int.parse(ref[1]!), int.parse(ref[2]!), riwaya: riwaya, lang: lang);
    if (kind == 'word') return {'kind': 'word', 'word': d['word'], 'occurrences': findWord('${d['word']}', lang: lang)};
    if (kind != 'rules' && kind != 'family') {
      final tail = RegExp(r'(?:حكم|احكام|rule|rules|tajweed)\s+(?:(?:ال)?(?:نون|ميم|لام|راء|همزه|تنوين|مد|غنه|تجويد|حرف\s+\S+)|tajweed|noon|meem)\s+(?:في|in)\s+(\p{Script=Arabic}[\p{Script=Arabic}\s]{1,40})$', unicode: true).firstMatch(n);
      if (tail != null) {
        final w = tail[1]!.trim();
        final occ = findWord(w, lang: lang);
        if (occ.isNotEmpty) return {'kind': 'word', 'word': w, 'occurrences': occ};
      }
    }
    final ids = (d['rules'] as List? ?? const []).cast<String>();
    if (kind == 'rules') return {'kind': 'rules', 'rules': [for (final id in ids) rule(id, lang)]};
    if (kind == 'family') return {'kind': 'family', 'family': d['family'], 'rules': [for (final id in ids) {'id': id, 'name': _name(_byId(id)!, lang)}]};
    if (kind == 'unknown') return {'kind': 'unknown', 'term': d['term'], 'known': [for (final c in data.concepts) {'id': c['id'], 'name': _name(c, lang)}]};
    return {'kind': 'none'};
  }

  // ---- recitation.js formatTajweed / answerTajweed / runNabraCommand texts ----
  static const words = {
    'ar': {'letters': 'الحروف', 'length': 'المقدار', 'counts': 'حركة', 'or': ' أو ', 'example': 'مثال', 'none': 'لا توجد في أحكام حفص المعتمدة عندي قاعدة بهذا الاسم', 'list': 'اكتب /tajweed-rules لعرض القواعد المتاحة.', 'family': 'أحكام هذا الباب:', 'pick': 'اكتب /tajweed ثم اسم القاعدة لعرض تعريفها.',
      'warsh': 'بيانات أحكام التجويد متوفرة لرواية حفص فقط حاليًا.', 'noWord': 'لم أجد هذه الكلمة في المصحف.', 'noRules': 'لا تحمل بيانات المصحف حكمًا على هذه الكلمة.', 'ayah': 'الأحكام المعلّمة في الآية', 'noAyah': 'لا توجد هذه الآية.', 'all': 'قواعد التجويد المتاحة (حفص):', 'source': 'المصدر: محرك التجويد في محراب وبيانات تلوين التجويد المعتمدة لرواية حفص. هذه نتيجة حسابية ثابتة، لا يكتبها نموذج ولا يخمّنها.'},
    'en': {'letters': 'Letters', 'length': 'Length', 'counts': 'counts', 'or': ' or ', 'example': 'Example', 'none': 'There is no rule by this name among the verified Hafs rules I have', 'list': 'Type /tajweed-rules to list the available rules.', 'family': 'Rules in this group:', 'pick': 'Type /tajweed and a rule name to see its definition.',
      'warsh': 'Tajweed data is available for Hafs only for now.', 'noWord': 'I could not find this word in the Mushaf.', 'noRules': 'The Mushaf data marks no rule on this word.', 'ayah': 'Rules marked in ayah', 'noAyah': 'This ayah does not exist.', 'all': 'Available tajweed rules (Hafs):', 'source': 'Source: Mihrab’s tajweed engine and its verified Hafs tajweed-colouring data. A fixed computed result, not written or guessed by a model.'},
  };
  static Map<String, String> _w(String lang) => words[lang] ?? words['en']!;

  static String format(Json r, String lang) {
    final body = _body(r, lang);
    return const ['rules', 'ayah', 'word'].contains(r['kind']) ? '$body\n\n> ${_w(lang)['source']}' : body;
  }

  static String _body(Json r, String lang) {
    final w = _w(lang);
    String ref(Object? s, Object? a) => '$s:$a';
    switch (r['kind']) {
      case 'unavailable':
        return w['warsh']!;
      case 'no-ayah':
        return w['noAyah']!;
      case 'unknown':
        final term = r['term'];
        return '${w['none']}${term != null && '$term'.isNotEmpty ? ' («$term»)' : ''}. ${w['list']}';
      case 'family':
        return '${w['family']}\n${(r['rules'] as List).map((x) => '- ${x['name']}').join('\n')}\n\n${w['pick']}';
      case 'ayah':
        final uniq = <String, Map>{};
        for (final x in (r['rules'] as List).cast<Map>()) {
          uniq['${x['id']}|${x['word'] ?? ''}'] ??= x;
        }
        final lines = uniq.values.map((x) => '- ${x['name']}${x['word'] != null && '${x['word']}'.isNotEmpty ? ' — «${x['word']}»' : ''}').join('\n');
        return '**${w['ayah']} ${ref(r['surah'], r['ayah'])}**\n${lines.isEmpty ? '-' : lines}';
      case 'word':
        final occ = (r['occurrences'] as List).cast<Map>();
        if (occ.isEmpty) return w['noWord']!;
        return occ.map((o) {
          final rules = (o['rules'] as List).cast<Map>();
          return '**«${o['word']}»** (${ref(o['surah'], o['ayah'])})\n${rules.isNotEmpty ? rules.map((x) => '- ${x['name']}').join('\n') : w['noRules']}';
        }).join('\n\n');
      case 'rules':
        return (r['rules'] as List).whereType<Map>().map((x) {
          final len = x['length'] == null ? '' : '${'${x['length']}'.split('|').join(w['or']!)} ${w['counts']}';
          final ex = (x['examples'] as List?)?.cast<Map>().firstOrNull;
          return '**${x['name']}**\n${x['definition']}'
              '${x['letters'] != null && '${x['letters']}'.isNotEmpty ? '\n${w['letters']}: ${x['letters']}' : ''}'
              '${len.isNotEmpty ? '\n${w['length']}: $len' : ''}'
              '${ex != null ? '\n${w['example']}: ${ex['word'] != null ? '«${ex['word']}» ' : ''}(${ref(ex['surah'], ex['ayah'])})' : ''}';
        }).join('\n\n');
    }
    return '';
  }

  String listAll(String lang) {
    final l = lang == 'ar' ? 'ar' : 'en';
    return '${_w(lang)['all']}\n${data.concepts.map((c) => '- ${_name(c, l)}').join('\n')}\n\n${_w(lang)['pick']}';
  }

  /// One handler for the chat controller's onTajweedRequest: '' = list; 'S:A' = ayah; else a question.
  /// [automatic] returns null when the text is not a tajweed question (the request continues down the path).
  String? reply(String query, String lang, {bool automatic = false, String riwaya = 'hafs'}) {
    if (query.trim().isEmpty) return listAll(lang);
    if (automatic && detect(query)['kind'] == 'none') return null;
    final r = answer(query, lang: lang, riwaya: riwaya);
    if (r['kind'] == 'none') return automatic ? null : format({'kind': 'unknown', 'term': query.trim()}, lang);
    return format(r, lang);
  }
}

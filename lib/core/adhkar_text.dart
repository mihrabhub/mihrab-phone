// How a dhikr's text is split before it is drawn (mihrab-phone/src/ui/adhkar-ui.js renderAdhkarText).
// The bundled data is already curated (entries that only describe a virtue are left out); the text marks
// Quranic passages with {braces} and separates their verses with "*". The Mu'awwidhat written in (parentheses)
// are marked the same way. Drawing: a plain passage is a paragraph; a Quranic passage is its own inner box
// (.adhkar-quran) whose verses are joined by a "۞" divider (.adhkar-verse-divider).

class AdhkarPassage {
  const AdhkarPassage.plain(this.text)
      : quran = false,
        verses = const [];
  const AdhkarPassage.quran(this.verses)
      : quran = true,
        text = '';

  final bool quran;

  /// The paragraph, for a plain passage.
  final String text;

  /// The verses, for a Quranic passage; draw "۞" between them.
  final List<String> verses;
}

final _muawwidhat = RegExp(r'\((قُلْ أَعُوذُ بِرَبِّ النَّاسِ[^()]*\*[^()]*)\)', unicode: true);
final _braces = RegExp(r'\{([^{}]+)\}', unicode: true);
final _star = RegExp(r'\s*\*\s*', unicode: true);

List<AdhkarPassage> adhkarPassages(String value) {
  final marked = value.replaceAllMapped(_muawwidhat, (m) => '{${m[1]}}');
  final out = <AdhkarPassage>[];
  var last = 0;
  void plain(String s) {
    final t = s.trim();
    if (t.isNotEmpty) out.add(AdhkarPassage.plain(t));
  }

  for (final m in _braces.allMatches(marked)) {
    plain(marked.substring(last, m.start));
    final content = m[1]!.trim();
    if (content.isNotEmpty) out.add(AdhkarPassage.quran(content.split(_star)));
    last = m.end;
  }
  plain(marked.substring(last));
  return out;
}

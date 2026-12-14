// Syntax highlighting, tokenization, and inline completion for Mihrab's recitation DSL.
// Ported from mihrab-phone/src/ui/recitation.js (checkEditor + completion) and recitation.css.
import 'package:material_ui/material_ui.dart';

import '../../nabra/contracts.dart';

/// Exact Capacitor dark-editor palette from recitation.css (.recitation-editor).
abstract final class RecitationEditorColors {
  static const Color paper = Color(0xFF182230);
  static const Color background = Color(0xFF0F1722);
  static const Color surfaceElevated = Color(0xFF1F2C3D);
  static const Color ink = Color(0xFFE9F0FA);
  static const Color line = Color(0xFF40526D);
  static const Color lineSubtle = Color(0xFF2B3C52);
  static const Color muted = Color(0xFFA9BBD2);
  static const Color gutter = Color(0xFF6F7D92);
  static const Color accent = Color(0xFF8CDCC2);
  static const Color error = Color(0xFFFF777A);
  static const Color warning = Color(0xFFFFBF81);
  static const Color info = Color(0xFF82C6FF);

  // Token colors matching recitation.css lines 164-170, 260, 274-275.
  static const Color tokenKeyword = Color(0xFFC8A4FF);
  static const Color tokenTimes = Color(0xFFD9ADFF);
  static const Color tokenBigUnit = Color(0xFF82C6FF); // juz, hizb, rub
  static const Color tokenSmallUnit = Color(0xFF79E0B7); // surah, page, ayah
  static const Color tokenPause = Color(0xFFFFBF81); // pause, reply, replay, between
  static const Color tokenBounds = Color(0xFFFFA4BF); // start, end
  static const Color tokenSpeed = Color(0xFF80DEF0); // set, speed
  static const Color tokenNumber = Color(0xFFFFE28A);
  static const Color tokenComment = Color(0xFF6F7D92);
}

final RegExp _dslTokenRe = RegExp(
  r'//.*|->|[{}]|\b(?:bounds|use|global|start|end|automatic|repeat|pause|reply|replay|each|between|set|speed|in|all|relative|clip|juz|hizb|rub|surah|page|ayah|wird)\b|\b[apjhrs](?=\d|\b)|times\b|\d+(?:\.\d+)?(?:min|s)?|\.\.',
  caseSensitive: false,
);

final RegExp _bigUnitRe = RegExp(r'^(juz|hizb|rub|j|h|r)$', caseSensitive: false);
final RegExp _smallUnitRe = RegExp(r'^(surah|page|ayah|s|p|a)$', caseSensitive: false);
final RegExp _pauseRe = RegExp(r'^(pause|reply|replay|between)$', caseSensitive: false);
final RegExp _boundsRe = RegExp(r'^(start|end)$', caseSensitive: false);
final RegExp _speedRe = RegExp(r'^(set|speed)$', caseSensitive: false);
final RegExp _timesRe = RegExp(r'^times$', caseSensitive: false);
final RegExp _keywordRe = RegExp(
  r'^(bounds|use|global|automatic|repeat|each|in|all|relative|clip|wird|\{|\}|->)$',
  caseSensitive: false,
);

/// Returns the Capacitor token color for a matched DSL token, or null for default ink.
Color? dslTokenColor(String token) {
  if (token.startsWith('//')) return RecitationEditorColors.tokenComment;
  if (_bigUnitRe.hasMatch(token)) return RecitationEditorColors.tokenBigUnit;
  if (_smallUnitRe.hasMatch(token)) return RecitationEditorColors.tokenSmallUnit;
  if (_pauseRe.hasMatch(token)) return RecitationEditorColors.tokenPause;
  if (_boundsRe.hasMatch(token)) return RecitationEditorColors.tokenBounds;
  if (_speedRe.hasMatch(token)) return RecitationEditorColors.tokenSpeed;
  if (_timesRe.hasMatch(token)) return RecitationEditorColors.tokenTimes;
  if (_keywordRe.hasMatch(token)) return RecitationEditorColors.tokenKeyword;
  if (token.isNotEmpty && token.codeUnitAt(0) >= 48 && token.codeUnitAt(0) <= 57) {
    return RecitationEditorColors.tokenNumber;
  }
  return null;
}

/// Builds a syntax-highlighted [TextSpan] for [source], optionally underlining
/// error spans reported in [errors] (1-based line and column as returned by `dsl_compile`).
TextSpan buildDslHighlightedSpan(
  String source, {
  required TextStyle baseStyle,
  List<DslDiagnostic> errors = const [],
}) {
  final errorByLine = <int, DslDiagnostic>{};
  for (final e in errors) {
    if (e.line > 0) {
      errorByLine.putIfAbsent(e.line, () => e);
    }
  }

  final lines = source.split('\n');
  final children = <InlineSpan>[];

  for (var lineIdx = 0; lineIdx < lines.length; lineIdx++) {
    final line = lines[lineIdx];
    final lineNumber = lineIdx + 1;
    final diag = errorByLine[lineNumber];
    final errorCol = diag != null ? (diag.column > 0 ? diag.column - 1 : 0) : null;

    var pos = 0;
    for (final match in _dslTokenRe.allMatches(line)) {
      if (match.start > pos) {
        final plain = line.substring(pos, match.start);
        children.add(_styledSegment(plain, baseStyle, null, pos, errorCol));
      }
      final token = match.group(0)!;
      final color = dslTokenColor(token);
      final isComment = token.startsWith('//');
      children.add(
        _styledSegment(
          token,
          baseStyle.copyWith(
            color: color ?? baseStyle.color,
            fontStyle: isComment ? FontStyle.italic : null,
          ),
          color,
          match.start,
          errorCol,
        ),
      );
      pos = match.end;
    }
    if (pos < line.length) {
      final tail = line.substring(pos);
      children.add(_styledSegment(tail, baseStyle, null, pos, errorCol));
    }

    if (lineIdx < lines.length - 1) {
      children.add(const TextSpan(text: '\n'));
    }
  }

  return TextSpan(style: baseStyle, children: children);
}

TextSpan _styledSegment(
  String text,
  TextStyle style,
  Color? _,
  int segmentStart,
  int? errorCol,
) {
  if (errorCol == null || segmentStart + text.length <= errorCol) {
    return TextSpan(text: text, style: style);
  }
  final errStyle = style.copyWith(
    decoration: TextDecoration.underline,
    decorationStyle: TextDecorationStyle.wavy,
    decorationColor: RecitationEditorColors.error,
    decorationThickness: 1.8,
  );
  if (segmentStart >= errorCol) {
    return TextSpan(text: text, style: errStyle);
  }
  final splitAt = errorCol - segmentStart;
  return TextSpan(
    children: [
      TextSpan(text: text.substring(0, splitAt), style: style),
      TextSpan(text: text.substring(splitAt), style: errStyle),
    ],
  );
}

/// [TextEditingController] that renders live DSL syntax highlighting and
/// wavy-red error underlines directly inside Flutter's [TextField].
class DslCodeEditingController extends TextEditingController {
  DslCodeEditingController({super.text});

  List<DslDiagnostic> _errors = const [];
  List<DslDiagnostic> get errors => _errors;

  set errors(List<DslDiagnostic> value) {
    if (identical(_errors, value)) return;
    _errors = value;
    notifyListeners();
  }

  @override
  TextSpan buildTextSpan({
    required BuildContext context,
    TextStyle? style,
    required bool withComposing,
  }) {
    final base = (style ?? const TextStyle()).copyWith(
      color: RecitationEditorColors.ink,
    );
    return buildDslHighlightedSpan(text, baseStyle: base, errors: _errors);
  }
}

/// Inline completion examples ported from recitation.js lines 3851-3877.
const List<String> kDslCompletionExamples = [
  'repeat each all ayah = 2',
  'repeat all ayah = 3',
  'repeat ayah 1..3 = 2',
  'repeat each ayah 1..5 = 3',
  'repeat relative ayah 1 = 2',
  'repeat page 1 = 2',
  'repeat page 1..2 {',
  'repeat each ayah 1..3 {',
  'repeat surah 1 = 3',
  'repeat surah 1 {',
  'repeat surah 1 in page 5 clip = 2',
  'pause reply all ayah = 2s',
  'pause between all ayah = 1s',
  'pause between each all ayah = 1s',
  'set speed = 1.2',
  'set ayah 1 speed = 1.1',
  'set surah 1 speed = 1.2',
  'automatic repeat ayah 4',
  'bounds surah 1 -> surah 1',
  'bounds surah 1 ayah 1 -> surah 1 ayah 10',
  'bounds page 1 -> page 2',
  'start surah 1',
  'end surah 1',
  'use global;',
];

String _lineShape(String line) => line
    .replaceAll(RegExp(r'//.*$'), '')
    .trim()
    .toLowerCase()
    .replaceAll(RegExp(r'\s*;$'), '')
    .replaceAll(RegExp(r'\d+(?:\.\d+)?'), '#')
    .replaceAll(RegExp(r'\s*=.*$'), '');

/// Computes the inline completion suffix for [text] at [cursor], matching
/// Capacitor's `completion()` in recitation.js.
String dslCompletionFor(String text, int cursor) {
  if (cursor < 0 || cursor > text.length) return '';
  if (cursor < text.length && text[cursor] != '\n') return '';
  final before = text.substring(0, cursor).split('\n');
  final prefix = before.last.trimLeft().toLowerCase();
  if (prefix.isEmpty || prefix.startsWith('//')) return '';
  final row = before.length - 1;
  final allLines = text.split('\n');
  final otherShapes = <String>{
    for (var i = 0; i < allLines.length; i++)
      if (i != row) _lineShape(allLines[i]),
  };
  for (final ex in kDslCompletionExamples) {
    if (ex.startsWith(prefix) && ex != prefix && !otherShapes.contains(_lineShape(ex))) {
      return ex.substring(prefix.length);
    }
  }
  if (kDslCompletionExamples.contains(prefix.trim()) ||
      !RegExp(r'^(repeat|pause|set|start|end|bounds)\s').hasMatch(prefix)) {
    return '';
  }
  final wordMatch = RegExp(r'[a-z]+$').firstMatch(prefix);
  final word = wordMatch?.group(0);
  if (word == null) return '';
  final tokens = RegExp(r'\bin\s+[a-z]*$').hasMatch(prefix)
      ? const ['juz', 'hizb', 'rub', 'page', 'surah', 'wird']
      : RegExp(r'^(start|end|bounds)\s+[a-z]*$|->\s*[a-z]*$').hasMatch(prefix)
          ? const ['surah', 'page', 'rub', 'hizb', 'juz']
          : const [
              'speed',
              'ayah',
              'reply',
              'between',
              'relative',
              'all',
              'in',
              'clip',
              'times',
              'surah',
              'page',
              'rub',
              'hizb',
              'juz',
            ];
  for (final token in tokens) {
    if (token.startsWith(word) && token != word) {
      return '${token.substring(word.length)} ';
    }
  }
  return '';
}

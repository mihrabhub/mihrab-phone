// Compact calligraphic honorifics (ﷺ, رضي الله عنه …) shared by the reader and the share images.
import 'package:material_ui/material_ui.dart';

  // Diacritic-tolerant regex for classical Islamic honorifics (with optional surrounding dashes/parens).
final kHonorificRe = RegExp(
  r'(?:[\(\-\–]\s*)?'
  r'(?:'
  r'ص[\u064B-\u065F]*ل[\u064B-\u065F]*ى\s+ال[\u064B-\u065F]*ل[\u064B-\u065F]*ه[\u064B-\u065F]*\s+ع[\u064B-\u065F]*ل[\u064B-\u065F]*ي[\u064B-\u065F]*ه[\u064B-\u065F]*\s+و[\u064B-\u065F]*س[\u064B-\u065F]*ل[\u064B-\u065F]*م[\u064B-\u065F]*'
  r'|ﷺ'
  r'|ع[\u064B-\u065F]*ل[\u064B-\u065F]*ي[\u064B-\u065F]*ه[\u064B-\u065F]*\s+ال[\u064B-\u065F]*ص[\u064B-\u065F]*ل[\u064B-\u065F]*ا[\u064B-\u065F]*ة[\u064B-\u065F]*\s+و[\u064B-\u065F]*ال[\u064B-\u065F]*س[\u064B-\u065F]*ل[\u064B-\u065F]*ا[\u064B-\u065F]*م[\u064B-\u065F]*'
  r'|ع[\u064B-\u065F]*ل[\u064B-\u065F]*ي[\u064B-\u065F]*ه[\u064B-\u065F]*(?:م[\u064B-\u065F]*ا|م[\u064B-\u065F]*)?\s+ال[\u064B-\u065F]*س[\u064B-\u065F]*ل[\u064B-\u065F]*ا[\u064B-\u065F]*م[\u064B-\u065F]*'
  r'|ر[\u064B-\u065F]*ض[\u064B-\u065F]*ي[\u064B-\u065F]*\s+ال[\u064B-\u065F]*ل[\u064B-\u065F]*ه[\u064B-\u065F]*\s+ع[\u064B-\u065F]*ن[\u064B-\u065F]*ه[\u064B-\u065F]*(?:م[\u064B-\u065F]*ا|م[\u064B-\u065F]*|ن[\u064B-\u065F]*|ا)?'
  r')'
  r'(?:\s*[\)\-\–])?',
);

({String? asset, String top, String bottom})? honorificSpec(String raw) {
  final clean = raw.replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640\(\)\-\–]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
  if (clean == 'ﷺ' || clean.startsWith('صلى الله عليه وسلم')) {
    return (asset: 'assets/data/honorifics/pbuh.png', top: 'صلى الله', bottom: 'عليه وسلم');
  }
  if (clean.startsWith('عليه الصلاة والسلام')) {
    return (asset: null, top: 'عليه الصلاة', bottom: 'والسلام');
  }
  if (clean.startsWith('عليهما السلام')) return (asset: null, top: 'عـلـيـهـمـا', bottom: 'الـسـلام');
  if (clean.startsWith('عليهم السلام')) return (asset: null, top: 'عـلـيـهـم', bottom: 'الـسـلام');
  if (clean.startsWith('عليه السلام')) {
    return (asset: 'assets/data/honorifics/as.png', top: 'عليه', bottom: 'السلام');
  }
  if (clean.startsWith('رضي الله عنهما')) {
    return (asset: 'assets/data/honorifics/ra_anhuma.png', top: 'رضي الله', bottom: 'عنهما');
  }
  if (clean.startsWith('رضي الله عنهم')) {
    return (asset: 'assets/data/honorifics/ra_anhum.png', top: 'رضي الله', bottom: 'عنهم');
  }
  if (clean.startsWith('رضي الله عنهن')) {
    return (asset: null, top: 'رضي الله', bottom: 'عـنـهـن');
  }
  if (clean.startsWith('رضي الله عنها')) {
    return (asset: 'assets/data/honorifics/ra_anha.png', top: 'رضي الله', bottom: 'عنها');
  }
  if (clean.startsWith('رضي الله عنه')) {
    return (asset: 'assets/data/honorifics/ra_anhu.png', top: 'رضي الله', bottom: 'عنه');
  }
  return null;
}


/// Renders an authentic calligraphic honorific PNG (tinted to the reader ink) or stacked Kashida fallback.
class HonorificGlyph extends StatelessWidget {
  const HonorificGlyph({super.key,
    required this.asset,
    required this.top,
    required this.bottom,
    required this.color,
    required this.fontSize,
  });

  final String? asset;
  final String top;
  final String bottom;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) {
    final glyphH = (fontSize * 1.48).clamp(18.0, 32.0);
    if (asset != null) {
      return Padding(
        padding: const EdgeInsets.symmetric(horizontal: 3),
        child: Image.asset(
          asset!,
          height: glyphH,
          color: color,
          colorBlendMode: BlendMode.srcIn,
          filterQuality: FilterQuality.medium,
        ),
      );
    }
    final s = TextStyle(
      fontFamily: 'Amiri',
      color: color,
      fontSize: (fontSize * 0.54).clamp(8.5, 11.5),
      fontWeight: FontWeight.w700,
      height: 0.92,
    );
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 3),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Text(top, style: s, textAlign: TextAlign.center, textScaler: TextScaler.noScaling),
          Text(bottom, style: s, textAlign: TextAlign.center, textScaler: TextScaler.noScaling),
        ],
      ),
    );
  }
}


/// Rich spans for [text] where every honorific becomes a compact calligraphic glyph tinted with [color].
/// [measure]: plain text stand-ins of similar width (TextPainter cannot size widget spans).
List<InlineSpan> honorificSpans(String text, TextStyle style, {required Color color, bool measure = false}) {
  final out = <InlineSpan>[];
  var cursor = 0;
  final fs = style.fontSize ?? 16;
  for (final m in kHonorificRe.allMatches(text)) {
    final spec = honorificSpec(m.group(0)!);
    if (spec == null) continue;
    if (m.start > cursor) out.add(TextSpan(text: text.substring(cursor, m.start), style: style));
    if (measure) {
      out.add(TextSpan(text: ' ${spec.top} ', style: style.copyWith(fontSize: fs * 0.75)));
    } else {
      out.add(WidgetSpan(
        alignment: PlaceholderAlignment.middle,
        child: HonorificGlyph(asset: spec.asset, top: spec.top, bottom: spec.bottom, color: color, fontSize: fs),
      ));
    }
    cursor = m.end;
  }
  if (cursor < text.length) out.add(TextSpan(text: text.substring(cursor), style: style));
  return out;
}

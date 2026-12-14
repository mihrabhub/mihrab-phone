// Lightweight Unicode normalization helpers matching JS String.prototype.normalize
// ('NFKC' and 'NFD') for Arabic, Latin, Urdu, Bengali, Turkish, French, and Indonesian text.

/// Maps precomposed Latin characters to their base ASCII letter (equivalent to NFD + stripping U+0300..U+036F).
const Map<int, String> _latinDecompose = {
  // Latin-1 Supplement uppercase
  0x00C0: 'A', 0x00C1: 'A', 0x00C2: 'A', 0x00C3: 'A', 0x00C4: 'A', 0x00C5: 'A',
  0x00C7: 'C',
  0x00C8: 'E', 0x00C9: 'E', 0x00CA: 'E', 0x00CB: 'E',
  0x00CC: 'I', 0x00CD: 'I', 0x00CE: 'I', 0x00CF: 'I',
  0x00D1: 'N',
  0x00D2: 'O', 0x00D3: 'O', 0x00D4: 'O', 0x00D5: 'O', 0x00D6: 'O',
  0x00D9: 'U', 0x00DA: 'U', 0x00DB: 'U', 0x00DC: 'U',
  0x00DD: 'Y',
  // Latin-1 Supplement lowercase
  0x00E0: 'a', 0x00E1: 'a', 0x00E2: 'a', 0x00E3: 'a', 0x00E4: 'a', 0x00E5: 'a',
  0x00E7: 'c',
  0x00E8: 'e', 0x00E9: 'e', 0x00EA: 'e', 0x00EB: 'e',
  0x00EC: 'i', 0x00ED: 'i', 0x00EE: 'i', 0x00EF: 'i',
  0x00F1: 'n',
  0x00F2: 'o', 0x00F3: 'o', 0x00F4: 'o', 0x00F5: 'o', 0x00F6: 'o',
  0x00F9: 'u', 0x00FA: 'u', 0x00FB: 'u', 0x00FC: 'u',
  0x00FD: 'y', 0x00FF: 'y',
  // Latin Extended-A
  0x0100: 'A', 0x0101: 'a', 0x0102: 'A', 0x0103: 'a', 0x0104: 'A', 0x0105: 'a',
  0x0106: 'C', 0x0107: 'c', 0x0108: 'C', 0x0109: 'c', 0x010A: 'C', 0x010B: 'c', 0x010C: 'C', 0x010D: 'c',
  0x010E: 'D', 0x010F: 'd',
  0x0112: 'E', 0x0113: 'e', 0x0114: 'E', 0x0115: 'e', 0x0116: 'E', 0x0117: 'e', 0x0118: 'E', 0x0119: 'e', 0x011A: 'E', 0x011B: 'e',
  0x011C: 'G', 0x011D: 'g', 0x011E: 'G', 0x011F: 'g', 0x0120: 'G', 0x0121: 'g', 0x0122: 'G', 0x0123: 'g',
  0x0124: 'H', 0x0125: 'h',
  0x0128: 'I', 0x0129: 'i', 0x012A: 'I', 0x012B: 'i', 0x012C: 'I', 0x012D: 'i', 0x012E: 'I', 0x012F: 'i', 0x0130: 'I',
  0x0134: 'J', 0x0135: 'j',
  0x0136: 'K', 0x0137: 'k',
  0x0139: 'L', 0x013A: 'l', 0x013B: 'L', 0x013C: 'l', 0x013D: 'L', 0x013E: 'l',
  0x0143: 'N', 0x0144: 'n', 0x0145: 'N', 0x0146: 'n', 0x0147: 'N', 0x0148: 'n',
  0x014C: 'O', 0x014D: 'o', 0x014E: 'O', 0x014F: 'o', 0x0150: 'O', 0x0151: 'o',
  0x0154: 'R', 0x0155: 'r', 0x0156: 'R', 0x0157: 'r', 0x0158: 'R', 0x0159: 'r',
  0x015A: 'S', 0x015B: 's', 0x015C: 'S', 0x015D: 's', 0x015E: 'S', 0x015F: 's', 0x0160: 'S', 0x0161: 's',
  0x0162: 'T', 0x0163: 't', 0x0164: 'T', 0x0165: 't',
  0x0168: 'U', 0x0169: 'u', 0x016A: 'U', 0x016B: 'u', 0x016C: 'U', 0x016D: 'u', 0x016E: 'U', 0x016F: 'u', 0x0170: 'U', 0x0171: 'u', 0x0172: 'U', 0x0173: 'u',
  0x0174: 'W', 0x0175: 'w',
  0x0176: 'Y', 0x0177: 'y', 0x0178: 'Y',
  0x0179: 'Z', 0x017A: 'z', 0x017B: 'Z', 0x017C: 'z', 0x017D: 'Z', 0x017E: 'z',
};

final _combiningLatinRe = RegExp(r'[\u0300-\u036f]');
final _combiningMarksRe = RegExp(r'\p{M}', unicode: true);

/// Equivalent to JS: `s.normalize('NFD').replace(/[\u0300-\u036f]/g, '')`.
String stripLatinDiacritics(String s) {
  final sb = StringBuffer();
  for (final code in s.codeUnits) {
    final mapped = _latinDecompose[code];
    if (mapped != null) {
      sb.write(mapped);
    } else if (code < 0x0300 || code > 0x036F) {
      sb.writeCharCode(code);
    }
  }
  return sb.toString().replaceAll(_combiningLatinRe, '');
}

/// Equivalent to JS: `s.normalize('NFD').replace(/\p{M}/gu, '')` for Latin & Arabic strings.
String nfdStripMarks(String s) {
  final sb = StringBuffer();
  for (final code in s.codeUnits) {
    final mapped = _latinDecompose[code];
    if (mapped != null) {
      sb.write(mapped);
      continue;
    }
    switch (code) {
      case 0x0622: // آ -> ا + madda
      case 0x0623: // أ -> ا + hamza above
      case 0x0625: // إ -> ا + hamza below
        sb.write('ا');
      case 0x0624: // ؤ -> و + hamza above
        sb.write('و');
      case 0x0626: // ئ -> ي + hamza above
        sb.write('ي');
      default:
        sb.writeCharCode(code);
    }
  }
  return sb.toString().replaceAll(_combiningMarksRe, '');
}

/// Lightweight NFKC normalization matching JS `String.prototype.normalize('NFKC')`
/// for spaces, fullwidth ASCII, and common Arabic/Latin combining sequences.
String normalizeNfkc(String s) {
  if (s.isEmpty) return s;
  final sb = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    final c = s.codeUnitAt(i);
    // Compatibility spaces -> ASCII space
    if (c == 0x00A0 || (c >= 0x2000 && c <= 0x200A) || c == 0x202F || c == 0x205F || c == 0x3000) {
      sb.write(' ');
      continue;
    }
    // Fullwidth ASCII variants (FF01..FF5E -> 0021..007E)
    if (c >= 0xFF01 && c <= 0xFF5E) {
      sb.writeCharCode(c - 0xFEE0);
      continue;
    }
    // Compose Arabic alef/waw/yeh + combining hamza/madda (NFD -> NFC)
    if (i + 1 < s.length) {
      final next = s.codeUnitAt(i + 1);
      if (c == 0x0627 && next == 0x0653) {
        sb.writeCharCode(0x0622); // آ
        i++;
        continue;
      }
      if (c == 0x0627 && next == 0x0654) {
        sb.writeCharCode(0x0623); // أ
        i++;
        continue;
      }
      if (c == 0x0627 && next == 0x0655) {
        sb.writeCharCode(0x0625); // إ
        i++;
        continue;
      }
      if (c == 0x0648 && next == 0x0654) {
        sb.writeCharCode(0x0624); // ؤ
        i++;
        continue;
      }
      if (c == 0x064A && next == 0x0654) {
        sb.writeCharCode(0x0626); // ئ
        i++;
        continue;
      }
    }
    sb.writeCharCode(c);
  }
  return sb.toString();
}

/// Parses a numeric string the way JS `Number(s)` does, returning [int] when
/// the value is an exact integer so JSON equality matches JS output.
num? tryParseJsNumber(String s) {
  final d = double.tryParse(s);
  if (d == null || !d.isFinite) return null;
  final i = d.truncate();
  return d == i.toDouble() ? i : d;
}

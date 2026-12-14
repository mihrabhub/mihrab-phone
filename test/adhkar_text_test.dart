import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/core/adhkar_text.dart';

void main() {
  test('splits plain and Quranic passages like renderAdhkarText', () {
    final p = adhkarPassages('أعوذ بالله {اللَّهُ لَا إِلَهَ * لَهُ مَا فِي} ثم يقول');
    expect(p.length, 3);
    expect(p[0].quran, false);
    expect(p[1].verses, ['اللَّهُ لَا إِلَهَ', 'لَهُ مَا فِي']);
    expect(p[2].text, 'ثم يقول');
    final m = adhkarPassages('(قُلْ أَعُوذُ بِرَبِّ النَّاسِ * مَلِكِ النَّاسِ)');
    expect(m.single.quran, true);
  });
}

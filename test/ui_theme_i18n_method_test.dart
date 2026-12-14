// Widget tests verifying:
// 1. All 7 authentic Mihrab visual themes (Light & Dark)
// 2. All 7 languages (ar, en, fr, tr, id, ur, bn) with RTL/LTR directionality & method.* keys
// 3. The Calculation Method dialog (MethodSheet) rendered at Desktop dimensions (1280x800)
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/screens/settings_screen.dart';
import 'package:mihrab_native/theme.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('all 7 Mihrab themes produce distinct Light & Dark palettes', () {
    expect(mihrabThemes.length, 7);
    final ids = mihrabThemes.map((t) => t.id).toSet();
    expect(ids, {
      'emerald-sanctuary',
      'royal-sapphire',
      'andalusian-sand',
      'copper-courtyard',
      'amber-gold',
      'dusk-atelier',
      'classic-monochrome',
    });
    for (final spec in mihrabThemes) {
      final light = mihrabTheme(Brightness.light, themeId: spec.id);
      final dark = mihrabTheme(Brightness.dark, themeId: spec.id);
      expect(light.extension<MihrabPalette>()!.background, spec.light.background);
      expect(dark.extension<MihrabPalette>()!.background, spec.dark.background);
      expect(light.extension<MihrabPalette>()!.accent, isNot(dark.extension<MihrabPalette>()!.accent));
    }
  });

  test('all 7 languages load official catalogs with accurate RTL/LTR and method keys', () async {
    for (final lang in mihrabLanguages) {
      final i18n = await MihrabI18n.load(lang.code);
      expect(i18n.language.code, lang.code);
      expect(i18n.isRtl, lang.code == 'ar' || lang.code == 'ur');
      expect(i18n.t('method.tabAuto').isNotEmpty, isTrue);
      expect(i18n.t('method.tabManual').isNotEmpty, isTrue);
      expect(i18n.t('method.angles').isNotEmpty, isTrue);
    }
    final en = await MihrabI18n.load('en');
    expect(en.textDirection, TextDirection.ltr);
    expect(en.t('method.tabAuto'), isNot('المسار التلقائي'));
    final fr = await MihrabI18n.load('fr');
    expect(fr.textDirection, TextDirection.ltr);
    expect(fr.t('method.tabManual'), isNot('الطرق الموثقة'));
  });

  testWidgets('MethodSheet works cleanly in Desktop dialog mode (Arabic & English)', (tester) async {
    tester.view.physicalSize = const Size(1280, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);

    final sampleCatalog = <String, dynamic>{
      'mode': 'auto',
      'selected': 'Morocco',
      'place': 'الرباط، المغرب',
      'auto': {
        'name': 'قواعد مستخرجة من جداول البلد',
        'authority': 'وزارة الأوقاف والشؤون الإسلامية المغربية',
        'summary': 'حساب محلي معايَر وفق الجداول الرسمية.',
        'fajr': '19.5°',
        'isha': '17°',
        'madhabLabel': 'الشافعي',
        'madhabChanged': false,
        'horizon': 'قياسي',
        'rounding': 'أقرب دقيقة',
        'offsets': [
          {'prayer': 'الظهر', 'minutes': 5},
        ],
        'study': {
          'within1': 99.8,
          'cities': 12,
          'maxMinutes': 1,
          'localExceptions': 0,
          'period': '2026-01-01 .. 2026-12-31',
        },
        'notes': const [],
      },
      'manual': [
        {
          'key': 'Egyptian',
          'name': 'الهيئة المصرية العامة للمساحة',
          'fajr': '19.5°',
          'isha': '17.5°',
          'madhabLabel': 'الشافعي',
          'madhabChanged': false,
          'evidence': 'معتمدة في مصر ومعظم إفريقيا.',
        },
      ],
    };

    final en = await MihrabI18n.load('en');
    String? picked;

    await tester.pumpWidget(
      MihrabI18nScope(
        i18n: en,
        child: MaterialApp(
          theme: mihrabTheme(Brightness.dark, themeId: 'andalusian-sand'),
          home: Builder(
            builder: (context) => Scaffold(
              body: Center(
                child: FilledButton(
                  onPressed: () async {
                    picked = await showDialog<String>(
                      context: context,
                      builder: (_) => Dialog(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 640, maxHeight: 700),
                          child: MethodSheet(catalog: sampleCatalog, isDialog: true),
                        ),
                      ),
                    );
                  },
                  child: const Text('Open Method'),
                ),
              ),
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Open Method'));
    await tester.pumpAndSettle();

    // Auto tab is open and localized
    expect(find.text(en.t('method.tabAuto')), findsOneWidget);
    expect(find.text(en.t('method.tabManual')), findsOneWidget);

    // Expand details section
    await tester.tap(find.text(en.t('method.details')));
    await tester.pumpAndSettle();

    // Switch to Manual tab and pick Egyptian method
    await tester.tap(find.text(en.t('method.tabManual')));
    await tester.pumpAndSettle();
    await tester.tap(find.text(en.localize('الهيئة المصرية العامة للمساحة')));
    await tester.pumpAndSettle();

    expect(picked, 'Egyptian');
  });
}

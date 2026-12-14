// Golden & behavioral tests for the Recitation Editor UI (G3).
// Covers the 4 required states:
//   1. Empty editor
//   2. Valid DSL code (dsl_compile returns valid)
//   3. Invalid DSL code with diagnostic errors displayed
//   4. Examples open / applied
// Plus tab switching («المحرر | نبرة»), Apply/Clear callbacks, and syntax highlighting.
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/nabra/contracts.dart';
import 'package:mihrab_native/recitation/editor/recitation_editor.dart';
import 'package:mihrab_native/theme.dart';

Future<void> _loadFont(String family, List<String> paths) async {
  final loader = FontLoader(family);
  for (final path in paths) {
    final file = File(path);
    if (file.existsSync()) {
      loader.addFont(Future.value(ByteData.sublistView(file.readAsBytesSync())));
    }
  }
  await loader.load();
}

Widget _wrapEditor(Widget child, {MihrabI18n? i18n}) {
  return MihrabI18nScope(
    i18n: i18n ?? MihrabI18n.fallbackAr(),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: mihrabTheme(Brightness.dark),
      home: Scaffold(
        backgroundColor: RecitationEditorColors.paper,
        body: SizedBox.expand(child: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    await _loadFont('IBMPlexSansArabic', [
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-SemiBold.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ]);
    final consola = File('C:/Windows/Fonts/consola.ttf');
    await _loadFont('monospace', [
      if (consola.existsSync()) consola.path else 'assets/fonts/IBMPlexSansArabic-Regular.ttf',
    ]);
    final mi = File(
      'C:/disk D files/My_Git/tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (mi.existsSync()) {
      await _loadFont('MaterialIcons', [mi.path]);
    }
  });

  void setPhoneSurface(WidgetTester tester) {
    tester.view.physicalSize = const Size(420 * 2, 760 * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('1. Golden: empty editor', (tester) async {
    setPhoneSurface(tester);

    await tester.pumpWidget(
      _wrapEditor(
        RecitationEditorSheet(
          initialSource: '',
          compile: (_) async => const DslCompileResult(valid: true),
          validationDebounce: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('أوامر التكرار'), findsOneWidget);
    expect(find.text('المحرر'), findsOneWidget);
    expect(find.text('نبرة'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/editor_empty.png'),
    );
  });

  testWidgets('2. Golden: valid DSL code', (tester) async {
    setPhoneSurface(tester);

    const validSource = 'start surah 1 ayah 1\n'
        'end surah 1 ayah 10\n'
        'set speed = 0.9\n'
        'repeat each all ayah pause reply 1s = 3\n'
        'repeat ayah 5 = 5';

    String? appliedSource;
    DslCompileResult? appliedResult;

    await tester.pumpWidget(
      _wrapEditor(
        RecitationEditorSheet(
          initialSource: validSource,
          compile: (src) async => DslCompileResult(
            valid: true,
            raw: {'valid': true, 'sourceLength': src.length},
          ),
          onApply: (src, res) {
            appliedSource = src;
            appliedResult = res;
          },
          validationDebounce: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('الأوامر صالحة وجاهزة للتطبيق'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/editor_valid.png'),
    );

    // Verify Apply invokes callback with valid result
    await tester.tap(find.text('تطبيق'));
    await tester.pumpAndSettle();
    expect(appliedSource, validSource);
    expect(appliedResult?.valid, isTrue);
  });

  testWidgets('3. Golden: invalid DSL code with diagnostics', (tester) async {
    setPhoneSurface(tester);

    const invalidSource = 'repeat page 3 in surah 1 = 2\n'
        'pause each ayah 1..3 = 2s';

    var applyCalled = false;

    await tester.pumpWidget(
      _wrapEditor(
        RecitationEditorSheet(
          initialSource: invalidSource,
          compile: (_) async => const DslCompileResult(
            valid: false,
            errors: [
              DslDiagnostic(
                line: 1,
                column: 8,
                code: 'partial_overlap',
                message: 'page 3 crosses surah 1 boundary; add clip to intersect',
              ),
              DslDiagnostic(
                line: 2,
                column: 1,
                code: 'syntax_error',
                message: 'Expected reply or between after pause',
              ),
            ],
          ),
          onApply: (_, _) => applyCalled = true,
          validationDebounce: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('أوامر غير صالحة (2)'), findsOneWidget);
    expect(find.text('L1:8'), findsOneWidget);
    expect(find.text('L2:1'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/editor_invalid.png'),
    );

    // Apply button must remain disabled when diagnostics exist
    await tester.tap(find.text('تطبيق'));
    await tester.pump();
    expect(applyCalled, isFalse);
  });

  testWidgets('4. Golden: examples open and applied', (tester) async {
    setPhoneSurface(tester);

    var compileCalls = 0;

    await tester.pumpWidget(
      _wrapEditor(
        RecitationEditorSheet(
          initialSource: '',
          initialExamplesOpen: true,
          compile: (_) async {
            compileCalls++;
            return const DslCompileResult(valid: true);
          },
          validationDebounce: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('أمثلة جاهزة'), findsOneWidget);
    expect(find.text('تكرار كل آية'), findsOneWidget);

    // Tap the first quick example to apply it into the editor
    await tester.tap(find.text('تكرار كل آية'));
    await tester.pumpAndSettle();

    expect(compileCalls, greaterThanOrEqualTo(1));
    expect(find.text('أُدرج المثال في المحرر دون تشغيله.'), findsOneWidget);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/editor_examples.png'),
    );
  });

  testWidgets('Tab switching renders injected nabraTab slot and Clear resets editor', (tester) async {
    setPhoneSurface(tester);

    String latestSource = 'repeat page 1 = 2';

    await tester.pumpWidget(
      _wrapEditor(
        RecitationEditorSheet(
          initialSource: latestSource,
          compile: (_) async => const DslCompileResult(valid: true),
          onSourceChanged: (s) => latestSource = s,
          nabraTab: const Center(child: Text('NABRA_SLOT_WIDGET')),
          validationDebounce: Duration.zero,
        ),
      ),
    );
    await tester.pumpAndSettle();

    // Switch to Nabra tab
    await tester.tap(find.text('نبرة'));
    await tester.pumpAndSettle();
    expect(find.text('NABRA_SLOT_WIDGET'), findsOneWidget);

    // Switch back to Editor tab
    await tester.tap(find.text('المحرر'));
    await tester.pumpAndSettle();
    expect(find.text('NABRA_SLOT_WIDGET'), findsNothing);

    // Clear command empties the source
    await tester.tap(find.byTooltip('مسح الأوامر'));
    await tester.pumpAndSettle();
    expect(latestSource, isEmpty);
  });

  test('Syntax highlighter and inline completion match Capacitor rules', () {
    expect(dslTokenColor('repeat'), RecitationEditorColors.tokenKeyword);
    expect(dslTokenColor('juz'), RecitationEditorColors.tokenBigUnit);
    expect(dslTokenColor('ayah'), RecitationEditorColors.tokenSmallUnit);
    expect(dslTokenColor('pause'), RecitationEditorColors.tokenPause);
    expect(dslTokenColor('start'), RecitationEditorColors.tokenBounds);
    expect(dslTokenColor('speed'), RecitationEditorColors.tokenSpeed);
    expect(dslTokenColor('3'), RecitationEditorColors.tokenNumber);
    expect(dslTokenColor('// note'), RecitationEditorColors.tokenComment);

    expect(dslCompletionFor('repeat each all', 15), ' ayah = 2');
    expect(dslCompletionFor('set spe', 7), 'ed = 1.2');
    expect(dslCompletionFor('// comment', 10), '');
  });
}

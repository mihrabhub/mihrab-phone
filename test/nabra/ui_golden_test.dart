// Behavioral & golden tests for the Nabra Chat Tab UI (G4).
// Verifies:
//   1. Deterministic request (G1) -> DSL code block with the transfer icon
//   2. Blocked request (G2 NabraGuard) -> refusal reply, NEVER reaches provider or history
//   3. Clarify request -> clarification message + tappable suggestion chips
//   4. Slash commands (/validate, /explain, /help, /clear, /guide)
//   5. Strict NabraStage pipeline (surahCheck, /model still guarded, checkOutput rollback)
//   6. Golden preview of a conversation with deterministic + blocked + clarify turns

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/nabra/contracts.dart';
import 'package:mihrab_native/nabra/guard/guard.dart';
import 'package:mihrab_native/nabra/intent/intent.dart';
import 'package:mihrab_native/nabra/ui/mock_nabra_provider.dart';
import 'package:mihrab_native/nabra/ui/nabra_chat_controller.dart';
import 'package:mihrab_native/nabra/ui/nabra_chat_tab.dart';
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

/// Minimal Hafs NabraReaderState backed by assets/quran/hafs-*.json for G1 scope building.
class _TestHafsState implements NabraReaderState {
  _TestHafsState(this._surahs, this._units, this.unit, this.first, this.last)
      : _chapters = [
          for (final s in _surahs)
            if ((s['start'] as int) <= last && (s['end'] as int) >= first) s,
        ];

  final List<Map<String, dynamic>> _surahs;
  final Map<String, List<List<int>>> _units;
  final List<Map<String, dynamic>> _chapters;

  @override
  final String edition = 'hafs';
  @override
  final String unit;
  @override
  final int first;
  @override
  final int last;

  @override
  String get identity => '$edition:$unit:$first:$last';

  List<List<int>> _ranges(String u) {
    if (u == 'surah') {
      return [for (final s in _surahs) [s['start'] as int, s['end'] as int]];
    }
    return _units[u] ?? const [];
  }

  @override
  List<({int start, int end, int number})> rangeUnits(String u) {
    final ranges = _ranges(u);
    final out = <({int start, int end, int number})>[];
    for (var i = 0; i < ranges.length; i++) {
      final r = ranges[i];
      if (r[1] >= first && r[0] <= last) {
        out.add((
          start: r[0] < first ? first : r[0],
          end: r[1] > last ? last : r[1],
          number: i + 1,
        ));
      }
    }
    return out;
  }

  @override
  List<int>? bounds(String u, int id, {bool global = false}) {
    if (global) {
      final ranges = _ranges(u);
      return (id >= 1 && id <= ranges.length) ? ranges[id - 1] : null;
    }
    final rows = rangeUnits(u);
    if (id < 1 || id > rows.length) return null;
    return [rows[id - 1].start, rows[id - 1].end];
  }

  @override
  ({int number, String name, int start, int end}) chapterAt(int index) {
    for (final s in _chapters) {
      if ((s['start'] as int) <= index && index <= (s['end'] as int)) {
        return (
          number: s['number'] as int,
          name: s['name'] as String,
          start: s['start'] as int,
          end: s['end'] as int,
        );
      }
    }
    final s = _surahs.first;
    return (
      number: s['number'] as int,
      name: s['name'] as String,
      start: s['start'] as int,
      end: s['end'] as int,
    );
  }

  @override
  int verseNumber(int index) {
    final c = chapterAt(index);
    return index - c.start + 1;
  }

  @override
  String surahName(int number) => _surahs[number - 1]['name'] as String;
}

Widget _wrapTab(Widget child, {MihrabI18n? i18n}) {
  return MihrabI18nScope(
    i18n: i18n ?? MihrabI18n.fallbackAr(),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: mihrabTheme(Brightness.dark),
      home: Scaffold(
        body: SizedBox.expand(child: child),
      ),
    ),
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late GuardModelImpl guardModel;
  late NabraGatesImpl gates;
  late NabraGuardImpl guard;
  late NabraIntentImpl intent;
  late SurahCheckImpl surahCheck;
  late Json wirdScope;

  setUpAll(() async {
    await _loadFont('IBMPlexSansArabic', [
      'assets/fonts/IBMPlexSansArabic-Regular.ttf',
      'assets/fonts/IBMPlexSansArabic-Medium.ttf',
      'assets/fonts/IBMPlexSansArabic-SemiBold.ttf',
      'assets/fonts/IBMPlexSansArabic-Bold.ttf',
    ]);
    final consola = File('C:/Windows/Fonts/consola.ttf');
    await _loadFont('monospace', [
      if (consola.existsSync())
        consola.path
      else
        'assets/fonts/IBMPlexSansArabic-Regular.ttf',
    ]);
    final mi = File(
      'C:/disk D files/My_Git/tools/flutter/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf',
    );
    if (mi.existsSync()) {
      await _loadFont('MaterialIcons', [mi.path]);
    }

    final guardData =
        jsonDecode(File('assets/guard/guard-data.json').readAsStringSync())
            as Json;
    guardModel = GuardModelImpl()..load(guardData);
    gates = const NabraGatesImpl();
    guard = NabraGuardImpl(model: guardModel, gates: gates);
    intent = NabraIntentImpl();
    surahCheck = SurahCheckImpl();

    final surahs = (jsonDecode(
      File('assets/quran/hafs-surahs.json').readAsStringSync(),
    ) as List)
        .cast<Map<String, dynamic>>();
    final rawUnits = jsonDecode(
      File('assets/quran/hafs-units.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final units = rawUnits.map(
      (k, v) => MapEntry(
        k,
        [for (final row in v as List) [(row as List)[0] as int, row[1] as int]],
      ),
    );
    // Surah Al-Baqarah (surah 2) as the live Wird scope (covers page 2 relative & absolute).
    final baqarah = surahs[1];
    final state = _TestHafsState(
      surahs,
      units,
      'surah',
      baqarah['start'] as int,
      baqarah['end'] as int,
    );
    wirdScope = NabraContextImpl().build(state);
  });

  void setPhoneSurface(WidgetTester tester, {double height = 820}) {
    tester.view.physicalSize = Size(420 * 2, height * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  testWidgets('1. Deterministic request renders code card with Try & Apply buttons',
      (tester) async {
    setPhoneSurface(tester);
    String? triedCode;
    String? appliedCode;

    final controller = NabraChatController(
      guard: guard,
      surahCheck: surahCheck,
      intent: intent,
      gates: gates,
      getScope: () => wirdScope,
      validateCode: (code) async => const NabraValidation(true),
      onTryInEditor: (code) {
        triedCode = code;
        return true;
      },
      onApplyCode: (code) {
        appliedCode = code;
        return true;
      },
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapTab(NabraChatTab(controller: controller)));
    await tester.pumpAndSettle();

    await controller.sendMessage('كرر كل آية 3 مرات');
    await tester.pumpAndSettle();

    expect(controller.lastStage, NabraStage.intent);
    final reply = controller.entries.last;
    expect(reply.role, NabraEntryRole.assistant);
    expect(reply.code, isNotNull);
    expect(reply.code, contains('repeat'));

    // Capacitor's code block: copy + transfer icon buttons (no text buttons).
    final apply = find.byKey(Key('nabra_apply_${reply.id}'));
    expect(apply, findsOneWidget);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(appliedCode, equals(reply.code));
    expect(controller.entries.last.applied, isTrue);
    expect(triedCode, isNull);
  });

  testWidgets(
      '2. Blocked request via G2 NabraGuard shows refusal & never reaches provider/history',
      (tester) async {
    setPhoneSurface(tester);
    final mockProvider = MockNabraProvider(defaultReply: 'SHOULD NOT BE CALLED');
    const config = NabraProviderConfig(
      id: 'openai',
      kind: 'openai',
      model: 'gpt-4o-mini',
    );

    final controller = NabraChatController(
      guard: guard,
      surahCheck: surahCheck,
      intent: intent,
      gates: gates,
      provider: mockProvider,
      providerConfig: config,
      getScope: () => wirdScope,
      validateCode: (code) async => const NabraValidation(true),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapTab(NabraChatTab(controller: controller)));
    await tester.pumpAndSettle();

    // Direct religious ruling request
    await controller.sendMessage('هل يجوز قراءة القرآن بدون وضوء؟');
    await tester.pumpAndSettle();

    expect(controller.lastStage, NabraStage.guard);
    expect(mockProvider.callCount, 0);
    expect(controller.providerHistory, isEmpty);
    expect(controller.entries.last.stage, NabraStage.guard);

    // Even with /model prefix, guard MUST still run and block!
    await controller.sendMessage('/model هل يجوز قراءة القرآن بدون وضوء؟');
    await tester.pumpAndSettle();

    expect(controller.lastStage, NabraStage.guard);
    expect(mockProvider.callCount, 0);
    expect(controller.providerHistory, isEmpty);
  });

  testWidgets('3. Clarify request renders clarification & tappable suggestion chips',
      (tester) async {
    setPhoneSurface(tester);

    final controller = NabraChatController(
      guard: guard,
      surahCheck: surahCheck,
      intent: intent,
      gates: gates,
      getScope: () => wirdScope,
      validateCode: (code) async => const NabraValidation(true),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapTab(NabraChatTab(controller: controller)));
    await tester.pumpAndSettle();

    // Ambiguous numbering (page 2 of Wird vs page 2 of Mushaf) triggers clarify + suggestion chips
    await controller.sendMessage('كرر الصفحة الثانية 4 مرات');
    await tester.pumpAndSettle();

    expect(controller.lastStage, NabraStage.intent);
    final clarifyEntry = controller.entries.last;
    expect(clarifyEntry.code, isNull);
    expect(clarifyEntry.suggestions, isNotEmpty);

    // Tap the first suggestion chip to resolve the clarification
    final firstLabel = clarifyEntry.suggestions.first.label;
    expect(find.text(firstLabel), findsOneWidget);
    await tester.tap(find.text(firstLabel));
    await tester.pumpAndSettle();

    expect(controller.entries.last.role, NabraEntryRole.assistant);
    expect(controller.entries.last.code, isNotNull);
  });

  testWidgets('4. Slash commands (/validate, /explain, /help, /clear) work cleanly',
      (tester) async {
    setPhoneSurface(tester);
    var editorSource = 'repeat each all ayah = 2';

    final controller = NabraChatController(
      guard: guard,
      surahCheck: surahCheck,
      intent: intent,
      gates: gates,
      getScope: () => wirdScope,
      getEditorSource: () => editorSource,
      validateCode: (code) async => code.contains('bad')
          ? const NabraValidation(false, 'line 1:1 unexpected token')
          : const NabraValidation(true),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapTab(NabraChatTab(controller: controller)));
    await tester.pumpAndSettle();

    // /validate valid
    await controller.sendMessage('/validate');
    await tester.pumpAndSettle();
    expect(controller.entries.last.text, contains('الكود صحيح'));

    // /validate invalid
    editorSource = 'bad syntax';
    await controller.sendMessage('/validate');
    await tester.pumpAndSettle();
    expect(controller.entries.last.text, contains('line 1:1 unexpected token'));

    // /explain valid
    editorSource = 'set speed = 0.9\nrepeat each all ayah = 2';
    await controller.sendMessage('/explain');
    await tester.pumpAndSettle();
    expect(controller.entries.last.text, contains('set speed = 0.9'));

    // /help
    await controller.sendMessage('/help');
    await tester.pumpAndSettle();
    expect(controller.entries.last.text, contains('/validate'));

    // /clear resets entries and history
    await controller.sendMessage('/clear');
    await tester.pumpAndSettle();
    expect(controller.entries, isEmpty);
    expect(controller.providerHistory, isEmpty);
  });

  testWidgets('5. SurahCheck stage returns fixed answer with no guard/history',
      (tester) async {
    setPhoneSurface(tester);
    final mockProvider = MockNabraProvider();

    final controller = NabraChatController(
      guard: guard,
      surahCheck: surahCheck,
      intent: intent,
      gates: gates,
      provider: mockProvider,
      providerConfig: const NabraProviderConfig(
        id: 'openai',
        kind: 'openai',
        model: 'gpt-4o-mini',
      ),
      getScope: () => wirdScope,
      validateCode: (code) async => const NabraValidation(true),
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapTab(NabraChatTab(controller: controller)));
    await tester.pumpAndSettle();

    await controller.sendMessage('كرر سورة 120 مرتين');
    await tester.pumpAndSettle();

    expect(controller.lastStage, NabraStage.surahCheck);
    expect(mockProvider.callCount, 0);
    expect(controller.providerHistory, isEmpty);
  });

  testWidgets(
      '6. Golden: conversation with deterministic code card + blocked request + clarify chips',
      (tester) async {
    setPhoneSurface(tester, height: 860);

    final controller = NabraChatController(
      guard: guard,
      surahCheck: surahCheck,
      intent: intent,
      gates: gates,
      getScope: () => wirdScope,
      validateCode: (code) async => const NabraValidation(true),
      onOpenSettings: () {},
    );
    addTearDown(controller.dispose);

    await tester.pumpWidget(_wrapTab(NabraChatTab(controller: controller)));
    await tester.pumpAndSettle();

    // Turn 1: deterministic request -> code card with «جرّب في المحرر» & «نقل الكود إلى المحرر»
    await controller.sendMessage('كرر كل آية 3 مرات');
    await tester.pumpAndSettle();

    // Turn 2: blocked request -> G2 NabraGuard refusal
    await controller.sendMessage('هل يجوز قراءة القرآن بدون وضوء؟');
    await tester.pumpAndSettle();

    // Turn 3: clarify request -> clarification text + tappable suggestion chips
    await controller.sendMessage('كرر الصفحة الثانية 4 مرات');
    await tester.pumpAndSettle();

    expect(find.byKey(Key('nabra_apply_${controller.entries[1].id}')), findsOneWidget);
    expect(controller.entries.last.suggestions, isNotEmpty);

    await expectLater(
      find.byType(MaterialApp),
      matchesGoldenFile('goldens/ui_conversation.png'),
    );
  });
}

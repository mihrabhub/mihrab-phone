// Unit, widget, and golden tests for G5 (Assistant Tools & Provider Settings).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mihrab_native/i18n.dart';
import 'package:mihrab_native/nabra/contracts.dart';
import 'package:mihrab_native/nabra/tools.dart';
import 'package:mihrab_native/nabra/ui/provider_settings.dart';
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

Widget _wrapSheet(Widget child, {MihrabI18n? i18n}) {
  return MihrabI18nScope(
    i18n: i18n ?? MihrabI18n.fallbackAr(),
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: mihrabTheme(Brightness.dark),
      home: Scaffold(
        backgroundColor: const Color(0xFF0B131D),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: child,
          ),
        ),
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
  });

  void setPhoneSurface(WidgetTester tester, {double height = 820}) {
    tester.view.physicalSize = Size(420 * 2, height * 2);
    tester.view.devicePixelRatio = 2.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
  }

  group('tools.dart — NabraAssistantTools', () {
    test('lists all 10 definitions in Capacitor order and filters external subset', () {
      final tools = NabraAssistantTools();
      final all = tools.list();
      expect(all.length, 10);
      expect(
        all.map((t) => t['name']).toList(),
        [
          'get_app_guide',
          'get_app_links',
          'read_wird_context',
          'read_current_recitation_code',
          'propose_recitation_plan',
          'get_prayer_times',
          'get_privacy_links',
          'get_dsl_reference',
          'lookup_tajweed',
          'validate_recitation_code',
        ],
      );
      final externalNames =
          tools.listForExternalModel().map((t) => t['name']).toSet();
      expect(externalNames.contains('get_dsl_reference'), isTrue);
      expect(externalNames.contains('lookup_tajweed'), isTrue);
      expect(externalNames.contains('get_privacy_links'), isFalse);
      expect(externalNames.contains('get_app_links'), isFalse);
      expect(externalNames.contains('propose_recitation_plan'), isFalse);
    });

    test('propose_recitation_plan generates exact DSL & validates args', () async {
      final tools = NabraAssistantTools(
        validateCode: (code) => {'valid': true, 'lines': code.split('\n').length},
      );

      final mem = await tools.invoke('propose_recitation_plan', {
        'mode': 'memorization',
        'intensity': 'balanced',
      });
      expect(mem['ok'], isTrue);
      final memData = mem['data'] as Map<String, dynamic>;
      expect(
        memData['code'],
        'set speed = 0.9\nautomatic repeat ayah 5 times\npause reply each all ayah = 2s',
      );
      expect(memData['countMeaning'], 'maximum_by_ayah_length');
      expect((memData['validation'] as Map)['valid'], isTrue);

      final rev = await tools.invoke('propose_recitation_plan', {
        'mode': 'review',
        'intensity': 'light',
        'pageRepeats': 2,
        'pauseBetweenSeconds': 3,
      });
      expect(rev['ok'], isTrue);
      expect(
        (rev['data'] as Map)['code'],
        'set speed = 1\nrepeat each all page = 2\nrepeat each all ayah = 1\npause between each all ayah = 3s',
      );

      final badMode = await tools.invoke('propose_recitation_plan', {'mode': 'fast'});
      expect(badMode['ok'], isFalse);
      expect((badMode['error'] as Map)['type'], 'TypeError');
      expect((badMode['error'] as Map)['message'], 'Choose memorization or review');

      final badKey = await tools.invoke('propose_recitation_plan', {
        'mode': 'review',
        'extra': 1,
      });
      expect(badKey['ok'], isFalse);
      expect((badKey['error'] as Map)['message'], 'Unknown plan setting');
    });

    test('executes guide, links, prayer, tajweed, dsl_reference, and validator', () async {
      final fixedNow = DateTime.utc(2026, 12, 6, 12, 0, 0);
      final tools = NabraAssistantTools(
        now: () => fixedNow,
        getAppGuide: () => {
          'schema': 'mihrab-assistant-app-map-v1',
          'version': '1.0',
          'overview': {'app': 'Mihrab'},
          'privacy': {'localFirst': true},
          'sources': ['bundled'],
        },
        readAppLinks: () => [
          {'title': 'Safe', 'url': 'https://example.org/docs'},
          {'title': 'Duplicate', 'url': 'https://example.org/docs'},
          {'title': 'Insecure', 'url': 'http://example.org/plain'},
          {'title': 'Secret', 'url': 'https://example.org/?token=abc'},
          {'title': 'Creds', 'url': 'https://user:pass@example.org/'},
        ],
        readPrivacyLinks: () => const [],
        readWirdContext: (args) => {'available': true, 'query': args},
        readCurrentCode: () => {'code': 'repeat each all ayah = 3'},
        getPrayerTimes: () => {
          'timeZone': 'Africa/Casablanca',
          'prayers': [
            {'id': 'fajr', 'name': 'الفجر', 'time': fixedNow, 'time24': '06:45'},
          ],
        },
        lookupTajweed: (q) => {'rule': 'madd', 'query': q},
        validateCode: (code) {
          if (code.contains('bad')) throw ArgumentError('line 1:1 bad');
          return {'ok': true};
        },
      );

      final dsl = await tools.invoke('get_dsl_reference');
      expect(dsl['ok'], isTrue);
      expect((dsl['data'] as Map)['reference'], kNabraDslReference);

      final guide = await tools.invoke('get_app_guide', {'section': 'overview'});
      expect(guide['ok'], isTrue);
      expect((guide['data'] as Map)['data'], {'app': 'Mihrab'});

      final links = await tools.invoke('get_app_links');
      expect(links['ok'], isTrue);
      final linkList = (links['data'] as Map)['links'] as List;
      expect(linkList.length, 1);
      expect((linkList.first as Map)['url'], 'https://example.org/docs');

      final privacy = await tools.invoke('get_privacy_links');
      expect(privacy['ok'], isTrue);
      expect((privacy['data'] as Map)['available'], isFalse);
      expect((privacy['data'] as Map)['policySummaryAvailable'], isTrue);

      final prayer = await tools.invoke('get_prayer_times');
      expect(prayer['ok'], isTrue);
      expect((prayer['data'] as Map)['timeZone'], 'Africa/Casablanca');

      final tajweed = await tools.invoke('lookup_tajweed', {'query': 'مد طبيعي'});
      expect(tajweed['ok'], isTrue);
      expect((tajweed['data'] as Map)['rule'], 'madd');

      final valid = await tools.invoke('validate_recitation_code', {
        'code': 'repeat each all ayah = 2',
      });
      expect((valid['data'] as Map)['valid'], isTrue);

      final invalid = await tools.invoke('validate_recitation_code', {
        'code': 'bad syntax',
      });
      expect(invalid['ok'], isTrue);
      expect((invalid['data'] as Map)['valid'], isFalse);
      expect((invalid['data'] as Map)['diagnostic'], 'line 1:1 bad');

      final unknown = await tools.invoke('nonexistent_tool');
      expect(unknown['ok'], isFalse);
      expect((unknown['error'] as Map)['message'], 'Unknown or disallowed tool');
    });
  });

  group('Vault & provider helpers', () {
    test('MemoryNabraVault supports set/has/list/delete/test without exposing secrets', () async {
      final vault = MemoryNabraVault();
      expect(await vault.vaultHas('openai'), isFalse);
      expect(await vault.vaultList(), isEmpty);

      expect(await vault.vaultSet('openai', 'sk-test-1234567890'), isTrue);
      expect(await vault.vaultHas('openai'), isTrue);
      expect(await vault.vaultList(), ['openai']);

      final testRes = await vault.providerTest(
        const NabraProviderConfig(
          id: 'openai',
          kind: 'openai',
          model: 'gpt-6-luna',
          baseUrl: 'https://api.openai.com/v1',
          trusted: true,
        ),
      );
      expect(testRes.ok, isTrue);
      expect(testRes.modelFound, isTrue);

      expect(await vault.vaultDelete('openai'), isTrue);
      expect(await vault.vaultHas('openai'), isFalse);
      expect(await vault.vaultList(), isEmpty);
    });

    test('MethodChannelNabraVault invokes exact NabraChannel methods', () async {
      final calls = <MethodCall>[];
      const channel = MethodChannel(NabraChannel.name);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, (call) async {
        calls.add(call);
        return switch (call.method) {
          NabraChannel.vaultSet => true,
          NabraChannel.vaultHas => true,
          NabraChannel.vaultDelete => true,
          NabraChannel.vaultList => <String>['openai'],
          NabraChannel.providerTest => <String, dynamic>{
              'ok': true,
              'modelFound': true,
              'models': ['gpt-6-luna'],
            },
          _ => null,
        };
      });
      addTearDown(() {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
            .setMockMethodCallHandler(channel, null);
      });

      final vault = MethodChannelNabraVault();
      expect(await vault.vaultSet('openai', 'sk-secret'), isTrue);
      expect(await vault.vaultHas('openai'), isTrue);
      expect(await vault.vaultList(), ['openai']);
      final r = await vault.providerTest(
        const NabraProviderConfig(id: 'openai', kind: 'openai', model: 'gpt-6-luna'),
      );
      expect(r.ok, isTrue);
      expect(await vault.vaultDelete('openai'), isTrue);

      expect(
        calls.map((c) => c.method).toList(),
        [
          NabraChannel.vaultSet,
          NabraChannel.vaultHas,
          NabraChannel.vaultList,
          NabraChannel.providerTest,
          NabraChannel.vaultDelete,
        ],
      );
    });

    test('validateNabraEndpoint enforces HTTPS and blocks private/local hosts', () {
      expect(
        validateNabraEndpoint('https://api.openai.com/v1/chat/completions'),
        'https://api.openai.com/v1',
      );
      expect(
        () => validateNabraEndpoint('http://api.openai.com/v1'),
        throwsA(isA<FormatException>().having((e) => e.message, 'msg', 'HTTPS_REQUIRED')),
      );
      expect(
        () => validateNabraEndpoint('https://127.0.0.1/v1'),
        throwsA(isA<FormatException>().having((e) => e.message, 'msg', 'PRIVATE_HOST_BLOCKED')),
      );
      expect(
        () => validateNabraEndpoint('https://localhost/v1'),
        throwsA(isA<FormatException>().having((e) => e.message, 'msg', 'PRIVATE_HOST_BLOCKED')),
      );
    });

    test('isTrustedNabraModel matches Capacitor trust policy', () {
      expect(isTrustedNabraModel('openai', 'gpt-6-luna', 'https://api.openai.com/v1'), isTrue);
      expect(
        isTrustedNabraModel('gemini', 'gemini-3.8-flash', 'https://generativelanguage.googleapis.com/v1beta/openai'),
        isTrue,
      );
      expect(
        isTrustedNabraModel('openai', 'gpt-6-luna', 'https://evil.example.com/v1'),
        isFalse,
      );
      expect(isTrustedNabraModel('deepseek', 'deepseek-v4-pro', 'https://api.deepseek.com/v1'), isFalse);
    });
  });

  group('NabraProviderSettingsSheet — widget flows & goldens', () {
    testWidgets('1. Golden: local Nabra view', (tester) async {
      setPhoneSurface(tester, height: 640);
      final vault = MemoryNabraVault();

      await tester.pumpWidget(
        _wrapSheet(
          NabraProviderSettingsSheet(
            vault: vault,
            initialState: NabraProviderSettingsState(selectedId: 'nabra'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('إعدادات المساعد'), findsOneWidget);
      expect(find.text('Nabra'), findsOneWidget);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/provider_local_nabra.png'),
      );
    });

    testWidgets('2. Golden: external OpenAI provider (unsaved key)', (tester) async {
      setPhoneSurface(tester, height: 820);
      final vault = MemoryNabraVault();

      await tester.pumpWidget(
        _wrapSheet(
          NabraProviderSettingsSheet(
            vault: vault,
            initialState: NabraProviderSettingsState(selectedId: 'openai'),
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.text('OpenAI'), findsOneWidget);
      expect(find.text('gpt-6-luna'), findsOneWidget);
      expect(find.byKey(const Key('provider_key_input')), findsOneWidget);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/provider_external_openai.png'),
      );
    });

    testWidgets('3. Golden: external Gemini provider with saved masked key & custom chip', (tester) async {
      setPhoneSurface(tester, height: 860);
      final vault = MemoryNabraVault(
        initialSecrets: {'gemini': 'AIzaSyTestSecretKey9876'},
      );
      final initialState = NabraProviderSettingsState(
        selectedId: 'gemini',
        profiles: {
          'gemini': NabraProviderProfile(
            endpoint: 'https://generativelanguage.googleapis.com/v1beta/openai',
            model: 'gemini-3.8-flash',
            keyStorage: 'persistent',
            hasKey: true,
            keyHint: maskNabraApiKey('AIzaSyTestSecretKey9876'),
          ),
        },
        customModels: {
          'gemini': ['gemini-custom-preview'],
        },
      );

      await tester.pumpWidget(
        _wrapSheet(
          NabraProviderSettingsSheet(
            vault: vault,
            initialState: initialState,
          ),
        ),
      );
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('provider_key_saved_row')), findsOneWidget);
      expect(find.text('AIz••••••••876'), findsOneWidget);
      expect(find.text('gemini-custom-preview'), findsOneWidget);

      await expectLater(
        find.byType(MaterialApp),
        matchesGoldenFile('goldens/provider_external_saved_key.png'),
      );
    });

    testWidgets('4. Interactive flow: save key, test connection, delete key via MemoryNabraVault', (tester) async {
      setPhoneSurface(tester, height: 860);
      final vault = MemoryNabraVault();
      NabraProviderConfig? savedConfig;

      await tester.pumpWidget(
        _wrapSheet(
          NabraProviderSettingsSheet(
            vault: vault,
            initialState: NabraProviderSettingsState(selectedId: 'nabra'),
            onSaved: (state, config) {
              savedConfig = config;
            },
          ),
        ),
      );
      await tester.pumpAndSettle();

      // Switch to External tab -> defaults to OpenAI
      await tester.tap(find.byKey(const Key('provider_tab_external')));
      await tester.pumpAndSettle();
      expect(find.text('OpenAI'), findsOneWidget);

      // Enter API key and Save
      await tester.enterText(
        find.byKey(const Key('provider_key_input')),
        'sk-proj-secret12345',
      );
      await tester.ensureVisible(find.byKey(const Key('provider_save_button')));
      await tester.tap(find.byKey(const Key('provider_save_button')));
      await tester.pumpAndSettle();

      expect(await vault.vaultHas('openai'), isTrue);
      expect(await vault.vaultList(), ['openai']);
      expect(savedConfig?.id, 'openai');
      expect(savedConfig?.model, 'gpt-6-luna');
      expect(savedConfig?.trusted, isTrue);
      // Masked row is shown; raw key is not rendered in UI
      expect(find.byKey(const Key('provider_key_saved_row')), findsOneWidget);
      expect(find.textContaining('sk-proj-secret12345'), findsNothing);
      expect(find.text('تم الحفظ والاستخدام'), findsOneWidget);

      // Test connection
      await tester.ensureVisible(find.byKey(const Key('provider_test_button')));
      await tester.tap(find.byKey(const Key('provider_test_button')));
      await tester.pumpAndSettle();
      expect(find.text('نجح الاتصال'), findsOneWidget);

      // Clear key via confirmation dialog
      await tester.ensureVisible(find.byKey(const Key('provider_key_clear_btn')));
      await tester.tap(find.byKey(const Key('provider_key_clear_btn')));
      await tester.pumpAndSettle();
      expect(find.text('مسح المفتاح المحفوظ؟'), findsOneWidget);

      await tester.tap(find.text('مسح ومتابعة'));
      await tester.pumpAndSettle();

      expect(await vault.vaultHas('openai'), isFalse);
      expect(find.byKey(const Key('provider_key_input')), findsOneWidget);
      expect(find.text('تم مسح المفتاح. أدخل مفتاحًا جديدًا ثم احفظ.'), findsOneWidget);
    });
  });
}

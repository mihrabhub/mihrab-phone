import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mihrab_native/nabra/contracts.dart';
import 'package:mihrab_native/nabra/provider/nabra_providers.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final fx = jsonDecode(File('test/nabra/fixtures/provider.json').readAsStringSync()) as Map<String, dynamic>;

  test('trustOf matches nabra-mobile-assistant.js', () {
    for (final c in fx['trust'] as List) {
      expect(trustOf(c['provider'], c['model'], c['endpoint']), c['out'], reason: '$c');
    }
  });

  test('extractJson matches', () {
    for (final c in fx['extractJson'] as List) {
      expect(extractJson(c['in'] as String), c['out'], reason: c['in']);
    }
  });

  test('endpoint checks', () {
    expect(endpointOf('https://api.openai.com/v1/chat/completions'), 'https://api.openai.com/v1');
    for (final bad in ['http://api.openai.com/v1', 'https://localhost/v1', 'https://192.168.1.4/v1', 'https://a.com/v1?x=1', 'https://u:p@a.com']) {
      expect(() => endpointOf(bad), throwsA(isA<NabraProviderError>()), reason: bad);
    }
  });

  test('save -> status -> chat through the vault channel; key never stored in the settings file', () async {
    const ch = MethodChannel(NabraChannel.name);
    final calls = <MethodCall>[];
    var meta = <String, dynamic>{};
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(ch, (call) async {
      calls.add(call);
      final a = (call.arguments as Map?)?.cast<String, dynamic>() ?? {};
      switch (call.method) {
        case 'vaultList':
          return meta;
        case 'vaultSet':
          meta = {a['providerId']: {'hasKey': true, 'keyHint': 'sk-••••••••xyz', 'storage': a['storage'], 'origin': a['origin']}};
          return meta[a['providerId']];
        case 'vaultRequest':
          expect(a.containsKey('apiKey') && (a['apiKey'] as String).isNotEmpty, isFalse);
          final body = jsonDecode(a['body'] as String) as Map;
          expect(body['max_completion_tokens'], 2048);
          expect((body['messages'] as List).first['role'], 'system');
          return {'status': 200, 'body': jsonEncode({'choices': [{'message': {'content': '{"action":"reply","message":"ok"}'}}]})};
      }
      return null;
    });
    final dir = Directory.systemTemp.createTempSync('nabra');
    final store = File('${dir.path}/providers.json');
    final p = NabraProviders(store: store, loadSystemPrompt: () async => 'SYSTEM', toolSummary: () => 'read_editor()');
    await p.save({'id': 'openai', 'model': 'gpt-4o', 'apiKey': 'sk-secret-xyz', 'keyStorage': 'persistent'});
    expect(store.readAsStringSync().contains('sk-secret'), isFalse);
    final st = await p.status();
    expect(st['available'], isTrue);
    expect(st['trust'], 'trusted');
    final r = await p.chat({'messages': [{'role': 'user', 'content': 'hi'}], 'language': 'ar'});
    expect(r['answer'], {'action': 'reply', 'message': 'ok'});
    expect(calls.map((c) => c.method), containsAllInOrder(['vaultList', 'vaultSet', 'vaultList', 'vaultRequest']));
  });
}

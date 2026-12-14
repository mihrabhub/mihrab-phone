// D4 — Nabra wiring for the mushaf: builds the guard (G2), intent/context/surah-check (G1), the assistant tools
// (G5), the provider layer (D1) and the chat controller (G4) for the current Wird. Order of a message is the
// controller's (contracts.dart NabraStage): tajweed/prayer → surah-check → guard → intent → provider.

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../recitation/recitation_engine.dart';
import 'contracts.dart';
import 'guard/guard.dart';
import 'intent/nabra_context.dart';
import 'intent/nabra_intent.dart';
import 'intent/nabra_surah_check.dart';
import 'provider/nabra_providers.dart';
import 'provider/nabra_turn.dart';
import 'tajweed/tajweed_engine.dart';
import 'tools.dart';
import 'ui/nabra_chat_controller.dart';
import 'ui/provider_settings.dart';

/// [RecitationScope] seen as nabra-context's reader state.
class ScopeReaderState implements NabraReaderState {
  ScopeReaderState(this.s);
  final RecitationScope s;
  @override
  String get edition => s.edition;
  @override
  String get unit => s.unit;
  @override
  int get first => s.first;
  @override
  int get last => s.last;
  @override
  String get identity => s.identity;
  @override
  List<({int start, int end, int number})> rangeUnits(String unit) => s.rangeUnits(unit);
  @override
  List<int>? bounds(String unit, int id, {bool global = false}) {
    final rows = s.unitRows?.call(unit) ?? [for (final r in s.rangeUnits(unit)) [r.start, r.end]];
    final list = global ? rows : rows.where((r) => r[0] <= s.last && r[1] >= s.first).toList();
    return id >= 1 && id <= list.length ? list[id - 1] : null;
  }

  @override
  ({int number, String name, int start, int end}) chapterAt(int index) => s.chapterAt(index)!;
  @override
  int verseNumber(int index) => s.verseNumber(index);
  @override
  String surahName(int number) => s.surahName?.call(number) ?? s.chapters.where((c) => c.number == number).firstOrNull?.name ?? '';
}

/// G5's settings screen on top of the real provider layer: the typed key is held in memory only until
/// save/test hands it to the native vault (never written by Dart).
class BackendVaultClient implements NabraVaultClient {
  BackendVaultClient(this.backend);
  final NabraProviderBackend backend;
  final Map<String, String> _pending = {};

  Future<Json> _profile(String id) async => (((await backend.getSettings())['profiles'] as Map?)?[id] as Map?)?.cast<String, dynamic>() ?? {};

  @override
  Future<bool> vaultSet(String id, String secret) async {
    _pending[id] = secret;
    return true;
  }

  @override
  Future<bool> vaultHas(String id) async => _pending.containsKey(id) || (await _profile(id))['hasKey'] == true;

  @override
  Future<bool> vaultDelete(String id) async {
    if (_pending.remove(id) != null) return true; // a key typed only for «اختبار»
    await backend.clearKey({'id': id});
    return true;
  }

  @override
  Future<List<String>> vaultList() async {
    final profiles = ((await backend.getSettings())['profiles'] as Map?) ?? const {};
    return [for (final e in profiles.entries) if ((e.value as Map)['hasKey'] == true) '${e.key}', ..._pending.keys];
  }

  @override
  Future<NabraProviderTestResult> providerTest(NabraProviderConfig config) async {
    try {
      final r = await backend.test({'id': config.id, 'endpoint': config.baseUrl, 'model': config.model, 'apiKey': _pending[config.id] ?? ''});
      return NabraProviderTestResult.fromJson({...r, 'ok': true});
    } catch (e) {
      return NabraProviderTestResult(ok: false, error: '$e');
    }
  }

  /// G5 onSaved → the real save.
  Future<void> save(NabraProviderSettingsState state, NabraProviderConfig config) async {
    await backend.save({
      'id': config.id,
      if (config.baseUrl != null && config.baseUrl!.isNotEmpty) 'endpoint': config.baseUrl,
      'model': config.model,
      'apiKey': _pending.remove(config.id) ?? '',
      'keyStorage': state.profileOf(config.id).keyStorage,
    });
  }

  Future<NabraProviderSettingsState> initialState() async {
    final st = await backend.getSettings();
    final profiles = (st['profiles'] as Map).cast<String, dynamic>();
    return NabraProviderSettingsState(
      selectedId: '${st['selected'] ?? 'nabra'}',
      skipKeyChangeConfirmation: st['skipKeyChangeConfirmation'] == true,
      profiles: {
        for (final e in profiles.entries)
          e.key: NabraProviderProfile(
            endpoint: '${(e.value as Map)['endpoint'] ?? ''}',
            model: '${(e.value as Map)['model'] ?? ''}',
            keyStorage: '${(e.value as Map)['keyStorage'] ?? 'session'}',
            hasKey: (e.value as Map)['hasKey'] == true,
            keyHint: '${(e.value as Map)['keyHint'] ?? ''}',
          ),
      },
    );
  }
}

class NabraRuntime {
  NabraRuntime._(this.backend, this.guard, this.vault, this.tajweed);

  static NabraRuntime? _instance;

  /// One per app run (guard data is ~MBs; loaded once).
  static Future<NabraRuntime> instance() async {
    if (_instance != null) return _instance!;
    final dir = await const MethodChannel('mihrab/platform').invokeMethod<String>('filesDir').catchError((_) => null) ?? Directory.systemTemp.path;
    final backend = NabraProviders(store: File('$dir${Platform.pathSeparator}nabra-providers.json'));
    final data = jsonDecode(await rootBundle.loadString('assets/guard/guard-data.json')) as Json;
    final model = GuardModelImpl()..load(data);
    final gates = const NabraGatesImpl();
    final guard = NabraGuardImpl(model: model, gates: gates);
    final tajweed = TajweedEngine(await TajweedData.load());
    return _instance = NabraRuntime._(backend, guard, BackendVaultClient(backend), tajweed);
  }

  final NabraProviders backend;
  final NabraGuard guard;
  final BackendVaultClient vault;
  final TajweedEngine tajweed;
  final NabraIntent intent = NabraIntentImpl();
  final NabraContext context = const NabraContextImpl();
  final NabraGates gates = const NabraGatesImpl();

  NabraChatController? _chat;
  String? _chatKey;

  /// The chat controller for [recitation]'s Wird. Kept while the Wird and the selected provider stay the same
  /// (the conversation survives closing and reopening the editor).
  Future<NabraChatController> chat({
    required RecitationController recitation,
    required String uiLanguage,
    required String Function() editorSource,
    required Future<bool> Function(String code) applyCode,
    required void Function() openSettings,
    Future<Json?> Function()? prayerDay,
  }) async {
    final st = await backend.status();
    final s = recitation.scope();
    final key = '${s?.identity}|${st['providerId']}|${st['model']}|${st['available']}|$uiLanguage';
    if (_chat != null && _chatKey == key) return _chat!;
    _chat?.dispose();

    Json scope() {
      final sc = recitation.scope();
      if (sc == null) return context.build(null);
      final from = recitation.first ?? sc.first, to = recitation.last ?? sc.last;
      return context.build(ScopeReaderState(sc), options: {'listening': {'first': from, 'last': to}});
    }

    Future<NabraValidation> validate(String code) async {
      try {
        final r = recitation.compileCode(code);
        if (r['valid'] == true) return const NabraValidation(true);
        final e = (r['errors'] as List?)?.cast<Map>().firstOrNull;
        return NabraValidation(false, e == null ? 'invalid' : 'line ${e['line']}:${e['column']} ${e['message']}');
      } catch (e) {
        return NabraValidation(false, '$e');
      }
    }

    final tools = NabraAssistantTools(
      validateCode: (code) {
        try {
          final r = recitation.compileCode(code);
          return {'valid': r['valid'] == true, 'errors': r['errors'] ?? [], 'warnings': r['warnings'] ?? []};
        } catch (e) {
          return {'valid': false, 'errors': [{'message': '$e'}]};
        }
      },
      readCurrentCode: () => {'code': editorSource()},
      getPrayerTimes: prayerDay,
      lookupTajweed: (q) {
        final r = tajweed.answer(q, lang: uiLanguage, riwaya: recitation.scope()?.edition ?? 'hafs');
        return r;
      },
      readWirdContext: (args) => args.isEmpty ? context.query(scope(), const {}) : context.query(scope(), args),
    );
    final available = st['available'] == true;
    QuranLimits? limits() {
      final sc = recitation.scope();
      final rows = sc?.unitRows;
      if (rows == null) return null;
      return QuranLimits(
        juz: rows('juz').length, hizb: rows('hizb').length, rub: rows('rub').length, page: rows('page').length,
        surah: rows('surah').length, ayahs: [for (final r in rows('surah')) r[1] - r[0] + 1],
      );
    }

    _chatKey = key;
    return _chat = NabraChatController(
      guard: guard,
      surahCheck: SurahCheckImpl(readNumber: (t) { final v = intent.readNumber(t); return v is num ? v : null; }),
      intent: intent,
      gates: gates,
      provider: available ? NabraTurnProvider(backend: backend, tools: tools, language: () => uiLanguage, scope: scope) : null,
      providerConfig: available
          ? NabraProviderConfig(id: '${st['providerId']}', kind: 'external', model: '${st['model']}', trusted: st['trust'] == 'trusted')
          : null,
      providerLabel: available ? '${st['providerLabel']}' : null,
      uiLanguage: uiLanguage,
      getScope: scope,
      validateCode: validate,
      getEditorSource: editorSource,
      getQuranLimits: limits,
      onApplyCode: applyCode,
      onTryInEditor: applyCode,
      onOpenSettings: openSettings,
      getPrayerDay: prayerDay,
      invokeTool: (name, args) => tools.invoke(name, args),
      onTajweedRequest: (q, lang) async {
        final riwaya = recitation.scope()?.edition ?? 'hafs';
        final ref = RegExp(r'^\s*(\d{1,3}):(\d{1,3})\s*$').firstMatch(q);
        if (ref != null) return TajweedEngine.format(tajweed.at(int.parse(ref[1]!), int.parse(ref[2]!), riwaya: riwaya, lang: lang), lang);
        return tajweed.reply(q, lang, automatic: true, riwaya: riwaya);
      },
    );
  }
}

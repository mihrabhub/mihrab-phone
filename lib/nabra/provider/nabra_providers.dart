// Port of mihrab-phone/src/ui/nabra-mobile-assistant.js (external providers only; the local model 'nabra' is
// deferred — E1 — and reported unavailable). Same presets, trust rules, endpoint checks, request body and
// answer extraction. Keys never touch Dart: they go to NabraVault.kt (channel 'org.mihrab/nabra').

import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';

import '../contracts.dart';

class NabraProviderError implements Exception {
  NabraProviderError(this.code, [this.body]);
  final String code;
  final String? body;
  @override
  String toString() => code;
}

const _maxKeyLen = 8192, _maxPayloadLen = 512000, _maxMsgLen = 16000;

const officialOrigins = {
  'openai': 'https://api.openai.com',
  'gemini': 'https://generativelanguage.googleapis.com',
  'anthropic': 'https://api.anthropic.com',
  'openrouter': 'https://openrouter.ai',
};

const nabraPresets = <Json>[
  {'id': 'nabra', 'kind': 'local', 'name': 'Nabra', 'endpoint': ''},
  {'id': 'openai', 'kind': 'external', 'name': 'OpenAI', 'endpoint': 'https://api.openai.com/v1'},
  {'id': 'openrouter', 'kind': 'external', 'name': 'OpenRouter', 'endpoint': 'https://openrouter.ai/api/v1'},
  {'id': 'gemini', 'kind': 'external', 'name': 'Gemini', 'endpoint': 'https://generativelanguage.googleapis.com/v1beta/openai'},
  {'id': 'groq', 'kind': 'external', 'name': 'Groq', 'endpoint': 'https://api.groq.com/openai/v1'},
  {'id': 'deepseek', 'kind': 'external', 'name': 'DeepSeek', 'endpoint': 'https://api.deepseek.com/v1'},
  {'id': 'custom', 'kind': 'external', 'name': 'OpenAI-compatible', 'endpoint': ''},
];

Json _preset(String? id) =>
    nabraPresets.firstWhere((p) => p['id'] == id, orElse: () => throw NabraProviderError('UNKNOWN_PROVIDER'));

// ---------- trust (same rules as mihrab-desktop/src/assistant-trust.cjs) ----------
double _ver(String a, String? b) => double.parse(a) + (b != null && b.isNotEmpty ? double.parse('0.$b') : 0);

bool _trustedGoogle(String id) {
  final m = RegExp(r'^gemini-(\d+)(?:[.-](\d+))?-(flash(?:-lite)?|pro|ultra|nano)?').firstMatch(id);
  if (m == null) return false;
  final v = _ver(m[1]!, m[2]);
  return v >= 4 || (v >= 3.5 && (m[3] ?? '').startsWith('flash'));
}

bool _trustedOpenAI(String id) {
  if (id.startsWith('gpt-oss')) return false;
  final m = RegExp(r'^(?:chat)?gpt-(\d+)(?:\.(\d+))?').firstMatch(id);
  if (m != null) return _ver(m[1]!, m[2]) >= 4;
  return RegExp(r'^o[1-9](?:-|$)').hasMatch(id);
}

bool _trustedAnthropic(String id) {
  if (!id.startsWith('claude')) return false;
  if (id.startsWith('claude-fable')) return true;
  final fam = RegExp(r'(opus|sonnet|haiku)').firstMatch(id)?[1];
  double? v;
  var m = RegExp(r'^claude-(\d+)(?:[.-](\d))?(?:-|$)').firstMatch(id);
  if (m != null) v = _ver(m[1]!, m[2]);
  m = RegExp(r'^claude-(?:opus|sonnet|haiku)-(\d+)(?:-(\d))?(?:-|$)').firstMatch(id);
  if (m != null) v = _ver(m[1]!, m[2]);
  if (v == null) return false;
  if (v >= 5) return true;
  if (fam == 'haiku') return v >= 4.5;
  if (fam == 'opus') return v >= 4;
  return v >= 3.5;
}

/// 'trusted' | 'restricted' | 'local-trained'.
String trustOf(String? providerId, String? model, String? endpoint) {
  final pid = (providerId ?? '').trim().toLowerCase();
  if (pid == 'nabra') return 'local-trained';
  if (!officialOrigins.containsKey(pid)) return 'restricted';
  if (endpoint != null && endpoint.isNotEmpty) {
    final u = Uri.tryParse(endpoint);
    if (u == null || !u.hasScheme || u.origin != officialOrigins[pid]) return 'restricted';
  }
  final raw = (model ?? '').trim().toLowerCase();
  if (raw.isEmpty) return 'restricted';
  String dash(String s) => s.replaceAll(RegExp(r'[_\s]+'), '-');
  String t(bool ok) => ok ? 'trusted' : 'restricted';
  switch (pid) {
    case 'openai':
      return t(!raw.contains('/') && _trustedOpenAI(dash(raw)));
    case 'gemini':
      final clean = raw.replaceFirst(RegExp(r'^models/'), '');
      return t(!clean.contains('/') && _trustedGoogle(dash(clean)));
    case 'anthropic':
      return t(!raw.contains('/') && _trustedAnthropic(dash(raw)));
    case 'openrouter':
      final parts = raw.split('/');
      if (parts.length != 2) return 'restricted';
      final id = dash(parts[1].split(':')[0]);
      return switch (parts[0]) {
        'openai' => t(_trustedOpenAI(id)),
        'google' => t(_trustedGoogle(id)),
        'anthropic' => t(_trustedAnthropic(id)),
        _ => 'restricted',
      };
  }
  return 'restricted';
}

// ---------- endpoint checks (also re-checked natively) ----------
bool isDisallowedHost(String hostname) {
  final h = hostname.toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
  if (h.isEmpty || h == 'localhost' || h.endsWith('.localhost') || h.endsWith('.local') || h == '::1' || h == '0.0.0.0') return true;
  final m = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(h);
  if (m != null) {
    final b0 = int.parse(m[1]!), b1 = int.parse(m[2]!);
    if (b0 == 0 || b0 == 10 || b0 == 127) return true;
    if (b0 == 169 && b1 == 254) return true;
    if (b0 == 172 && b1 >= 16 && b1 <= 31) return true;
    if (b0 == 192 && b1 == 168) return true;
    if (b0 == 100 && b1 >= 64 && b1 <= 127) return true;
  }
  if (RegExp(r'^(?:fc|fd|fe[89ab])[0-9a-f]{2}:', caseSensitive: false).hasMatch(h)) return true;
  return false;
}

/// Normalized base endpoint (no trailing '/', no '/chat/completions').
String endpointOf(String value) {
  final url = Uri.tryParse(value);
  if (url == null || !url.hasScheme || url.host.isEmpty) throw NabraProviderError('INVALID_ENDPOINT');
  if (url.scheme != 'https') throw NabraProviderError('HTTPS_REQUIRED');
  if (url.userInfo.isNotEmpty || url.hasQuery || url.hasFragment) throw NabraProviderError('INVALID_ENDPOINT');
  if (isDisallowedHost(url.host)) throw NabraProviderError('PRIVATE_HOST_BLOCKED');
  return url.toString().replaceFirst(RegExp(r'/+$'), '').replaceFirst(RegExp(r'/chat/completions$'), '');
}

String _originOf(String url) => Uri.parse(url).origin;

/// Same as the JS extractJson: whole text, else the first balanced {...}.
Object? extractJson(String raw) {
  final text = raw.trim().replaceFirst(RegExp(r'^```(?:json)?\s*\n?', caseSensitive: false), '').replaceFirst(RegExp(r'\s*```$'), '');
  try {
    return jsonDecode(text);
  } catch (_) {}
  final start = text.indexOf('{');
  if (start < 0) return null;
  var depth = 0;
  var inStr = false, esc = false;
  for (var i = start; i < text.length; i++) {
    final ch = text[i];
    if (inStr) {
      if (esc) {
        esc = false;
      } else if (ch == r'\') {
        esc = true;
      } else if (ch == '"') {
        inStr = false;
      }
      continue;
    }
    if (ch == '"') {
      inStr = true;
    } else if (ch == '{') {
      depth++;
    } else if (ch == '}' && --depth == 0) {
      final chunk = text.substring(start, i + 1);
      try {
        return jsonDecode(chunk);
      } catch (_) {
        try {
          return jsonDecode(chunk.replaceAll(RegExp(r'u(?![0-9a-fA-F]{4})') /* same as the JS regex without the u flag: the letter u */, '').replaceAllMapped(RegExp(r',\s*([}\]])'), (m) => m[1]!));
        } catch (_) {
          return null;
        }
      }
    }
  }
  return null;
}

Json generationOptions(String id, int limit, String model) => {
      if (id == 'openai') 'max_completion_tokens': limit else 'max_tokens': limit,
      if (id == 'deepseek') 'thinking': {'type': 'disabled'},
      if (id == 'openrouter') 'usage': {'include': true},
      if (RegExp('gpt-oss', caseSensitive: false).hasMatch(model)) 'reasoning_effort': 'low',
    };

const _trustedExtra =
    '\nTRUSTED MODEL: you may express yourself freely and in depth. When the user discusses, asks why, compares (each vs all, reply vs between…), disagrees or wants to understand, give a complete explanation with reasons and small valid examples, as long as it needs to be. Stay short for greetings, plain code requests and questions outside the app (2-3 sentences, no code). TAJWEED PROTOCOL (every tajweed question, including comparisons and follow-ups): (1) BEFORE writing anything about tajweed, call lookup_tajweed for exactly the scope of the question: each rule it names ("madd tabii" and "madd badal" = two calls, one per turn), the quoted word or phrase, or the surah:ayah. (2) Wait for the results; never answer from memory, even partly, even if you are sure. (3) Then explain by REPHRASING the engine definitions more clearly without changing their meaning: what each rule is, its letters and length exactly as returned, and for a comparison the difference between the two returned definitions. (4) Use ONLY the examples the engine returned (its words and positions); never search for or invent another example of the same pattern. (5) If the engine returns nothing for a part, say so for that part instead of filling it in. (6) Questions about a WHOLE family (how many types of madd, which kinds of idgham, all noon/meem rules, "are there more?") need the family query, not single names: call lookup_tajweed with the family (e.g. "أنواع المدود", "أحكام النون الساكنة والتنوين", "أحكام الميم الساكنة"); it returns the complete list of that family in the engine. Then fetch any member you explain in detail. Never say a list is complete unless it came from a family query. (7) COUNTS (harakat): read them from the "length" field of each returned rule: a number = that many counts (2), "4|5" = 4 or 5, "2|4|6" = 2, 4 or 6 by the reading; null = the rule has no length (not a madd or timing rule): say so, never estimate one. Never say you cannot explain. The hard rules above still apply.';
const _restrictedExtra =
    '\nRESTRICTED MODE: state only facts returned by the tools in this conversation. Never explain tajweed, Quran, app features or language rules from your own knowledge: call the tool, and if it has no answer say you do not know. Never guess numbers, names or rules.';

class NabraProviders implements NabraProviderBackend {
  /// [store]: JSON file for the non-secret settings (selected, profiles {endpoint, model, keyStorage}).
  /// [toolSummary]: 'name(arg,…); …' of the assistant tools (D4 supplies it; get_privacy_links, get_app_links and
  /// propose_recitation_plan are excluded there, as in the JS). [isNetworkAllowed]: the app's network switch.
  NabraProviders({
    required this.store,
    this.toolSummary,
    this.isNetworkAllowed,
    this.recordNetworkUsage,
    MethodChannel? channel,
    Future<String> Function()? loadSystemPrompt,
  })  : _ch = channel ?? const MethodChannel(NabraChannel.name),
        _loadSystem = loadSystemPrompt ?? (() => rootBundle.loadString('assets/nabra/nabra-external-system.txt'));

  final File store;
  final String Function()? toolSummary;
  final bool Function()? isNetworkAllowed;
  final void Function(int bytes)? recordNetworkUsage;
  final MethodChannel _ch;
  final Future<String> Function() _loadSystem;

  Json _data = {'selected': 'nabra', 'profiles': <String, dynamic>{}};
  Json _vaultMeta = {};
  String? _system;
  late final Future<void> _ready = _init();

  Json get _profiles => (_data['profiles'] as Map).cast<String, dynamic>();

  Future<void> _init() async {
    try {
      if (store.existsSync()) {
        final parsed = jsonDecode(await store.readAsString());
        if (parsed is Map) {
          _data = {'selected': 'nabra', 'profiles': <String, dynamic>{}, ...parsed.cast<String, dynamic>()};
          // never keep a raw key in the settings file
          var scrubbed = false;
          for (final row in _profiles.values) {
            if (row is Map && row.containsKey('key')) {
              row.remove('key');
              scrubbed = true;
            }
          }
          if (scrubbed) await _persist();
        }
      }
    } catch (_) {}
    await _refreshVaultMeta();
  }

  Future<void> _persist() async {
    final clean = <String, dynamic>{};
    for (final e in _profiles.entries) {
      if (e.value is! Map) continue;
      clean[e.key] = Map<String, dynamic>.from(e.value as Map)..remove('key');
    }
    _data['profiles'] = clean;
    try {
      await store.parent.create(recursive: true);
      await store.writeAsString(jsonEncode(_data));
    } catch (_) {}
  }

  Future<void> _refreshVaultMeta() async {
    try {
      final r = await _ch.invokeMethod<Map>(NabraChannel.vaultList);
      _vaultMeta = jsonDecode(jsonEncode(r ?? {})) as Json;
    } catch (_) {
      _vaultMeta = {};
    }
  }

  Json _metaOf(String id) => (_vaultMeta[id] as Json?) ?? {'hasKey': false, 'keyHint': '', 'storage': 'session', 'origin': ''};

  Future<T> _invoke<T>(String method, Json args) async {
    try {
      return await _ch.invokeMethod<T>(method, args) as T;
    } on PlatformException catch (e) {
      throw NabraProviderError(e.code);
    } on MissingPluginException {
      throw NabraProviderError('ENCRYPTION_UNAVAILABLE');
    }
  }

  Json _candidate(Json input, {bool allowEmptyModel = false, bool allowClearKey = false}) {
    final p = _preset(input['id'] as String?);
    if (p['id'] == 'nabra') return {'id': 'nabra'};
    final id = p['id'] as String;
    final old = (_profiles[id] as Map?)?.cast<String, dynamic>() ?? {};
    String pick(Object? a, Object? b, Object? c) =>
        [a, b, c].map((v) => v?.toString() ?? '').firstWhere((v) => v.isNotEmpty, orElse: () => '');
    final base = endpointOf(pick(input['endpoint'], old['endpoint'], p['endpoint']));
    final newOrigin = _originOf(base);
    final model = (input['model'] ?? '').toString().trim();
    if ((model.isEmpty && !allowEmptyModel) || model.length > 200) throw NabraProviderError('MODEL_REQUIRED');
    final storage = pick(input['keyStorage'], old['keyStorage'], 'session');
    if (storage != 'session' && storage != 'persistent') throw NabraProviderError('INVALID_KEY_STORAGE');
    final provided = input['apiKey'] is String ? input['apiKey'] as String : '';
    if (provided.length > _maxKeyLen) throw NabraProviderError('INVALID_API_KEY');
    final clearKey = input['clearKey'] == true;
    final saved = _metaOf(id);
    final hasSaved = saved['hasKey'] == true;
    if (!clearKey && provided.isEmpty && hasSaved) {
      final bound = (saved['origin'] as String?)?.isNotEmpty == true
          ? saved['origin'] as String
          : ((old['endpoint'] as String?)?.isNotEmpty == true ? _originOf(old['endpoint'] as String) : '');
      if (bound.isNotEmpty && bound != newOrigin) throw NabraProviderError('REENTER_KEY_FOR_NEW_HOST');
    }
    if (provided.isEmpty && !hasSaved && !(allowClearKey && clearKey)) throw NabraProviderError('API_KEY_REQUIRED');
    return {
      'id': id, 'endpoint': base, 'origin': newOrigin, 'model': model, 'keyStorage': storage,
      'providedKey': clearKey ? '' : provided, 'hasSaved': !clearKey && hasSaved, 'clearKey': clearKey,
    };
  }

  Json _get() => {
        'selected': _data['selected'],
        'skipKeyChangeConfirmation': _data['skipKeyChangeConfirmation'] == true,
        'presets': nabraPresets,
        'profiles': {
          for (final p in nabraPresets)
            p['id']: () {
              final r = (_profiles[p['id']] as Map?) ?? const {}, m = _metaOf(p['id'] as String);
              return {
                'endpoint': r['endpoint'] ?? p['endpoint'],
                'model': r['model'] ?? '',
                'keyStorage': r['keyStorage'] ?? m['storage'] ?? 'session',
                'hasKey': m['hasKey'] == true,
                'keyHint': m['keyHint'] ?? '',
                'modelPath': '',
                'serverPath': '',
              };
            }(),
        },
      };

  @override
  Future<Json> getSettings() async {
    await _ready;
    return _get();
  }

  @override
  Future<Json> save(Json input) async {
    await _ready;
    final c = _candidate(input, allowClearKey: true);
    if (c['id'] == 'nabra') {
      _profiles['nabra'] = <String, dynamic>{};
      _data['selected'] = 'nabra';
      await _persist();
      return _get();
    }
    if (c['clearKey'] == true) {
      await _invoke<void>(NabraChannel.vaultDelete, {'providerId': c['id']});
    } else if ((c['providedKey'] as String).isNotEmpty) {
      await _invoke<Map>(NabraChannel.vaultSet,
          {'providerId': c['id'], 'origin': c['origin'], 'apiKey': c['providedKey'], 'storage': c['keyStorage']});
    }
    _profiles[c['id'] as String] = {'endpoint': c['endpoint'], 'model': c['model'], 'keyStorage': c['keyStorage']};
    _data['selected'] = c['id'];
    await _persist();
    await _refreshVaultMeta();
    return _get();
  }

  @override
  Future<Json> clearKey(Json input) async {
    await _ready;
    final id = _preset(input['id'] as String?)['id'] as String;
    if (id != 'nabra') await _invoke<void>(NabraChannel.vaultDelete, {'providerId': id});
    (_profiles[id] as Map?)?.remove('key');
    if (input['skipConfirmation'] == true) _data['skipKeyChangeConfirmation'] = true;
    await _persist();
    await _refreshVaultMeta();
    return _get();
  }

  @override
  Future<Json> status() async {
    await _ready;
    final p = _preset(_data['selected'] as String?);
    if (p['id'] == 'nabra') {
      // E1 (local model) is deferred: never available in this build.
      return {'available': false, 'inDevelopment': true, 'loaded': false, 'busy': false, 'diagnosticMode': false,
        'providerId': 'nabra', 'providerLabel': 'نبرة', 'model': 'nabra', 'protocol': 'nabra-small', 'kind': 'local', 'trust': 'local-trained'};
    }
    final r = (_profiles[p['id']] as Map?) ?? const {}, m = _metaOf(p['id'] as String);
    final model = (r['model'] ?? '') as String;
    return {'available': model.isNotEmpty && m['hasKey'] == true, 'diagnosticMode': false, 'providerId': p['id'],
      'providerLabel': p['name'], 'model': model, 'external': true, 'kind': 'external',
      'trust': trustOf(p['id'] as String, model, (r['endpoint'] ?? p['endpoint']) as String?)};
  }

  Future<Json> _request(String providerId, String url, {String method = 'GET', String body = '', String apiKey = ''}) async {
    if (isNetworkAllowed != null && !isNetworkAllowed!()) throw NabraProviderError('NETWORK_DISABLED');
    endpointOf(url); // re-validate right before dispatch
    final res = await _invoke<Map>(NabraChannel.vaultRequest,
        {'providerId': providerId, 'url': url, 'method': method, 'body': body, 'apiKey': apiKey});
    final st = (res['status'] as num?)?.toInt() ?? 0;
    final text = (res['body'] ?? '').toString();
    recordNetworkUsage?.call(body.length + text.length);
    if (st < 200 || st >= 300) throw NabraProviderError('PROVIDER_HTTP_$st', text.length > 4000 ? text.substring(0, 4000) : text);
    try {
      final v = jsonDecode(text.isEmpty ? '{}' : text);
      return v is Map ? v.cast<String, dynamic>() : {};
    } catch (_) {
      throw NabraProviderError('PROVIDER_CONNECTION_FAILED');
    }
  }

  @override
  Future<Json> test(Json input) async {
    await _ready;
    final c = _candidate(input, allowEmptyModel: true);
    if (c['id'] == 'nabra') throw NabraProviderError('LOCAL_MODEL_UNAVAILABLE');
    final list = await _request(c['id'] as String, '${c['endpoint']}/models', apiKey: c['providedKey'] as String);
    final data = list['data'];
    if (data is! List) throw NabraProviderError('INVALID_MODELS_RESPONSE');
    final ids = [for (final r in data) (r is Map ? r['id'] : r).toString().replaceFirst(RegExp(r'^models/'), '')];
    final model = c['model'] as String;
    return {'connected': true, 'modelFound': model.isEmpty || ids.contains(model), 'models': ids.take(500).toList()};
  }

  Future<Json> _externalPrompt(Json payload, Json c) async {
    _system ??= await _loadSystem().catchError((_) => '');
    final trust = trustOf(c['id'] as String, c['model'] as String, c['endpoint'] as String);
    final system = '${_system!.trim()}\nTools: ${toolSummary?.call() ?? ''}'
        "\nApp interface language (only if the user's language is unclear): ${payload['language']}"
        '${trust == 'trusted' ? _trustedExtra : _restrictedExtra}';
    return {
      'messages': [{'role': 'system', 'content': system}, ...(payload['messages'] as List)],
      'runtimeContext': {'assistantName': 'Nabra', 'providerId': c['id'], 'model': c['model'], 'executionMode': 'external',
        'policyVersion': 'mihrab-external-lean-v1', 'trust': trust},
    };
  }

  @override
  Future<Json> chat(Json payload) async {
    await _ready;
    final messages = payload['messages'];
    if (messages is! List || messages.isEmpty || messages.length > 40 || jsonEncode(payload).length > _maxPayloadLen) {
      throw NabraProviderError('INVALID_REQUEST');
    }
    if (messages.any((m) => m is! Map || !['user', 'assistant'].contains(m['role']) || m['content'] is! String || (m['content'] as String).length > _maxMsgLen)) {
      throw NabraProviderError('INVALID_MESSAGE');
    }
    if (_data['selected'] == 'nabra') throw NabraProviderError('LOCAL_MODEL_UNAVAILABLE');
    final sel = _data['selected'] as String;
    final c = _candidate({'id': sel, ...((_profiles[sel] as Map?)?.cast<String, dynamic>() ?? {})});
    final prepared = await _externalPrompt(payload, c);
    final started = DateTime.now();
    final limit = ((payload['maxTokens'] as num?)?.toInt() ?? 2048).clamp(64, 2048);
    final reqBody = jsonEncode({'model': c['model'], 'messages': prepared['messages'], 'stream': false,
      ...generationOptions(c['id'] as String, limit, c['model'] as String)});
    Json r;
    try {
      r = await _request(c['id'] as String, '${c['endpoint']}/chat/completions', method: 'POST', body: reqBody);
    } on NabraProviderError catch (e) {
      Object? body;
      try {
        body = jsonDecode(e.body ?? '');
      } catch (_) {}
      final err = body is Map ? body['error'] : null;
      final failed = err is Map && err['code'] == 'tool_use_failed' && err['failed_generation'] is String ? err['failed_generation'] as String : null;
      if (failed == null) rethrow;
      r = {'choices': [{'message': {'content': failed}}], 'recoveredFrom': 'tool_use_failed'};
    }
    final choice = (r['choices'] is List && (r['choices'] as List).isNotEmpty) ? (r['choices'] as List).first as Map : const {};
    final msg = choice['message'] as Map?;
    final content = msg?['content'];
    String? raw = content is String ? content : content is List ? content.map((v) => v is Map ? (v['text'] ?? '') : '').join() : null;
    final calls = msg?['tool_calls'];
    final call = calls is List ? calls.cast<Object?>().firstWhere((t) => t is Map && t['function'] is Map && (t['function'] as Map)['name'] != null, orElse: () => null) as Map? : null;
    if ((raw == null || raw.trim().isEmpty) && call != null) {
      Object? a = (call['function'] as Map)['arguments'] ?? {};
      if (a is String) {
        try {
          a = jsonDecode(a.isEmpty ? '{}' : a);
        } catch (_) {
          a = {};
        }
      }
      raw = jsonEncode({'action': 'tool_call', 'name': (call['function'] as Map)['name'], 'arguments': a is Map ? a : {}});
    }
    if (raw == null || raw.trim().isEmpty) {
      throw NabraProviderError(choice['finish_reason'] == 'length' ? 'PROVIDER_OUTPUT_LIMIT' : 'INVALID_PROVIDER_RESPONSE');
    }
    final parsed = extractJson(raw);
    Json answer = parsed is Map ? parsed.cast<String, dynamic>() : {'action': 'reply', 'message': raw};
    if (!['action', 'command', 'tool', 'name', 'function', 'recipient_name', 'message', 'code'].any(answer.containsKey)) {
      answer = {'action': 'reply', 'message': raw};
    }
    if (answer['action'] == null && ['compile', 'repair', 'reply', 'clarify', 'offer_alternative', 'tool_call'].contains(answer['command'])) {
      answer = {...answer, 'action': answer['command']};
    }
    if (answer['action'] == null && (answer['tool'] != null || answer['name'] != null || answer['function'] != null)) {
      answer = {...answer, 'action': 'tool_call'};
    }
    if (answer['action'] == null && answer['recipient_name'] is String) {
      answer = {'action': 'tool_call', 'name': (answer['recipient_name'] as String).replaceFirst(RegExp(r'^functions\.'), ''),
        'arguments': answer['parameters'] ?? answer['arguments'] ?? {}};
    }
    return {
      'answer': answer, 'runtimeContext': prepared['runtimeContext'], 'rawResponse': raw,
      'seconds': DateTime.now().difference(started).inMilliseconds / 1000, 'providerId': c['id'], 'model': c['model'],
      'contextUsage': {'usage': r['usage'], 'recoveredFrom': r['recoveredFrom'], 'historyMessagesReceived': messages.length},
    };
  }

  @override
  Future<void> cancel() async {
    try {
      await _ch.invokeMethod(NabraChannel.providerCancel);
    } catch (_) {}
  }
}

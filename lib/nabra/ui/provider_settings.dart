// Port of mihrab-phone/src/ui/assistant-provider-settings.js (and presets/trust/validation
// from nabra-mobile-assistant.js) to Flutter.
//
// Security invariant: API key secrets are write-only via [NabraVaultClient] (AndroidKeyStore
// on native via [MethodChannelNabraVault], volatile write-only map in [MemoryNabraVault]).
// Raw secrets are never read back into Dart UI; only `hasKey` and a masked hint are shown.

import 'dart:async';
import 'dart:ui' as ui;

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n.dart';
import '../../theme.dart';
import '../../widgets/svg_canvas.dart';
import '../contracts.dart';
import 'provider_logos_data.dart';

// ---------------------------------------------------------------------------
// Vault contract (matches contracts.dart NabraChannel)
// ---------------------------------------------------------------------------

/// Result of `NabraChannel.providerTest`.
class NabraProviderTestResult {
  const NabraProviderTestResult({
    required this.ok,
    this.modelFound = true,
    this.models = const [],
    this.error,
  });

  final bool ok;
  final bool modelFound;
  final List<String> models;
  final String? error;

  factory NabraProviderTestResult.fromJson(Json j) {
    final rawModels = j['models'];
    return NabraProviderTestResult(
      ok: j['ok'] == true || j['connected'] == true,
      modelFound: j['modelFound'] != false,
      models: rawModels is List
          ? [for (final m in rawModels) '$m']
          : const [],
      error: j['error']?.toString(),
    );
  }
}

/// Write-only API key vault + provider connection test client.
/// Secrets are written via [vaultSet] and NEVER read back into Dart.
abstract class NabraVaultClient {
  Future<bool> vaultSet(String id, String secret);
  Future<bool> vaultHas(String id);
  Future<bool> vaultDelete(String id);
  Future<List<String>> vaultList();
  Future<NabraProviderTestResult> providerTest(NabraProviderConfig config);
}

/// Native AndroidKeyStore / MethodChannel implementation (`NabraChannel.name`).
class MethodChannelNabraVault implements NabraVaultClient {
  MethodChannelNabraVault({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel(NabraChannel.name);

  final MethodChannel _channel;

  @override
  Future<bool> vaultSet(String id, String secret) async {
    final res = await _channel.invokeMethod<bool>(
      NabraChannel.vaultSet,
      {'id': id, 'secret': secret},
    );
    return res == true;
  }

  @override
  Future<bool> vaultHas(String id) async {
    final res = await _channel.invokeMethod<bool>(
      NabraChannel.vaultHas,
      {'id': id},
    );
    return res == true;
  }

  @override
  Future<bool> vaultDelete(String id) async {
    final res = await _channel.invokeMethod<bool>(
      NabraChannel.vaultDelete,
      {'id': id},
    );
    return res == true;
  }

  @override
  Future<List<String>> vaultList() async {
    final res = await _channel.invokeMethod<List<dynamic>>(
      NabraChannel.vaultList,
      const <String, dynamic>{},
    );
    return res == null ? const [] : [for (final item in res) '$item'];
  }

  @override
  Future<NabraProviderTestResult> providerTest(NabraProviderConfig config) async {
    final res = await _channel.invokeMethod<Map<dynamic, dynamic>>(
      NabraChannel.providerTest,
      {'config': config.toJson()},
    );
    if (res == null) {
      return const NabraProviderTestResult(ok: false, error: 'EMPTY_PROVIDER_RESPONSE');
    }
    return NabraProviderTestResult.fromJson(Map<String, dynamic>.from(res));
  }
}

/// In-memory write-only mock vault for unit/golden tests and pre-D1 usage.
/// Never exposes stored secrets via any public getter or method.
class MemoryNabraVault implements NabraVaultClient {
  MemoryNabraVault({
    Map<String, String>? initialSecrets,
    this.onTest,
  }) {
    if (initialSecrets != null) {
      for (final entry in initialSecrets.entries) {
        if (entry.value.isNotEmpty) {
          _secrets[entry.key] = entry.value;
        }
      }
    }
  }

  final Map<String, String> _secrets = {};
  final FutureOr<NabraProviderTestResult> Function(NabraProviderConfig config, bool hasKey)?
      onTest;

  @override
  Future<bool> vaultSet(String id, String secret) async {
    if (id.trim().isEmpty || secret.isEmpty) return false;
    _secrets[id] = secret;
    return true;
  }

  @override
  Future<bool> vaultHas(String id) async => _secrets.containsKey(id);

  @override
  Future<bool> vaultDelete(String id) async => _secrets.remove(id) != null;

  @override
  Future<List<String>> vaultList() async => _secrets.keys.toList(growable: false);

  @override
  Future<NabraProviderTestResult> providerTest(NabraProviderConfig config) async {
    final hasKey = _secrets.containsKey(config.id);
    if (onTest != null) {
      return await onTest!(config, hasKey);
    }
    if (!hasKey && config.kind != 'local') {
      return const NabraProviderTestResult(ok: false, error: 'API_KEY_REQUIRED');
    }
    final catalog = kNabraModelCatalog[config.id] ?? const [];
    final models = [for (final m in catalog) m.id];
    final found = config.model.isEmpty ||
        models.isEmpty ||
        models.contains(config.model);
    return NabraProviderTestResult(
      ok: true,
      modelFound: found,
      models: models,
    );
  }
}

// ---------------------------------------------------------------------------
// Presets, model catalog, endpoint validation & trust rules
// ---------------------------------------------------------------------------

enum NabraModelTier { free, cheap, strong }

class NabraModelChoice {
  const NabraModelChoice(this.id, this.tier);
  final String id;
  final NabraModelTier tier;
}

class NabraProviderPreset {
  const NabraProviderPreset({
    required this.id,
    required this.kind,
    required this.name,
    required this.defaultEndpoint,
    required this.brandColor,
    this.monogram,
    this.monogramColor = Colors.white,
  });

  final String id;
  final String kind; // 'local' | 'external'
  final String name;
  final String defaultEndpoint;
  final Color brandColor;
  final String? monogram;
  final Color monogramColor;
}

/// Exact mobile presets from `nabra-mobile-assistant.js` lines 104-111.
const List<NabraProviderPreset> kNabraProviderPresets = [
  NabraProviderPreset(
    id: 'nabra',
    kind: 'local',
    name: 'Nabra',
    defaultEndpoint: '',
    brandColor: Color(0xFF2F8F74),
    monogram: 'ن',
  ),
  NabraProviderPreset(
    id: 'openai',
    kind: 'external',
    name: 'OpenAI',
    defaultEndpoint: 'https://api.openai.com/v1',
    brandColor: Color(0xFF10A37F),
    monogram: 'AI',
  ),
  NabraProviderPreset(
    id: 'openrouter',
    kind: 'external',
    name: 'OpenRouter',
    defaultEndpoint: 'https://openrouter.ai/api/v1',
    brandColor: Color(0xFF6467F2),
    monogram: 'OR',
  ),
  NabraProviderPreset(
    id: 'gemini',
    kind: 'external',
    name: 'Gemini',
    defaultEndpoint: 'https://generativelanguage.googleapis.com/v1beta/openai',
    brandColor: Color(0xFF4285F4),
  ),
  NabraProviderPreset(
    id: 'groq',
    kind: 'external',
    name: 'Groq',
    defaultEndpoint: 'https://api.groq.com/openai/v1',
    brandColor: Color(0xFFF55036),
    monogram: 'G',
  ),
  NabraProviderPreset(
    id: 'deepseek',
    kind: 'external',
    name: 'DeepSeek',
    defaultEndpoint: 'https://api.deepseek.com/v1',
    brandColor: Color(0xFF4D6BFE),
    monogram: 'DS',
  ),
  NabraProviderPreset(
    id: 'custom',
    kind: 'external',
    name: 'OpenAI-compatible',
    defaultEndpoint: '',
    brandColor: Color(0xFF5B7088),
  ),
];

/// Exact model catalog from `assistant-provider-settings.js` lines 6-12.
const Map<String, List<NabraModelChoice>> kNabraModelCatalog = {
  'openai': [
    NabraModelChoice('gpt-6-luna', NabraModelTier.cheap),
    NabraModelChoice('gpt-6.1-terra', NabraModelTier.cheap),
    NabraModelChoice('gpt-6.2-sol', NabraModelTier.strong),
    NabraModelChoice('gpt-6.2-astra', NabraModelTier.strong),
  ],
  'gemini': [
    NabraModelChoice('gemini-3.8-flash', NabraModelTier.free),
    NabraModelChoice('gemini-3.5-flash-lite', NabraModelTier.free),
    NabraModelChoice('gemini-4-hydrogen', NabraModelTier.free),
    NabraModelChoice('gemini-4-argon', NabraModelTier.strong),
    NabraModelChoice('gemini-4-carbon', NabraModelTier.strong),
    NabraModelChoice('gemini-4-neon', NabraModelTier.strong),
  ],
  'groq': [
    NabraModelChoice('openai/gpt-oss-20b', NabraModelTier.cheap),
    NabraModelChoice('llama-3.1-8b-instant', NabraModelTier.cheap),
    NabraModelChoice('openai/gpt-oss-120b', NabraModelTier.strong),
    NabraModelChoice('llama-3.3-70b-versatile', NabraModelTier.strong),
  ],
  'deepseek': [
    NabraModelChoice('deepseek-flash', NabraModelTier.cheap),
    NabraModelChoice('deepseek-v4-pro', NabraModelTier.strong),
  ],
  'openrouter': [
    NabraModelChoice('nvidia/nemotron-3-ultra-550b-a55b:free', NabraModelTier.free),
    NabraModelChoice('nvidia/nemotron-3.5-lightning:free', NabraModelTier.free),
    NabraModelChoice('nvidia/nemotron-3.5-super-vl:free', NabraModelTier.free),
  ],
};

NabraProviderPreset? nabraPresetById(String id) {
  for (final p in kNabraProviderPresets) {
    if (p.id == id) return p;
  }
  return null;
}

/// Masks an API key into a safe display hint (never shows the full secret).
/// Matches `nabra-mobile-assistant.js` line 172.
String maskNabraApiKey(String key) {
  if (key.isEmpty) return '';
  if (key.length > 8) {
    return '${key.substring(0, 3)}••••••••${key.substring(key.length - 3)}';
  }
  return '${key.substring(0, 1)}••••••••••••${key.substring(key.length - 1)}';
}

const Map<String, String> _officialOrigins = {
  'openai': 'https://api.openai.com',
  'gemini': 'https://generativelanguage.googleapis.com',
  'anthropic': 'https://api.anthropic.com',
  'openrouter': 'https://openrouter.ai',
};

double _parseVer(String a, String? b) =>
    (double.tryParse(a) ?? 0) + (b != null ? (double.tryParse('0.$b') ?? 0) : 0);

bool _isTrustedGoogle(String id) {
  final m = RegExp(r'^gemini-(\d+)(?:[.-](\d+))?-(flash(?:-lite)?|pro|ultra|nano)?')
      .firstMatch(id);
  if (m == null) return false;
  final v = _parseVer(m.group(1)!, m.group(2));
  return v >= 4 || (v >= 3.5 && (m.group(3) ?? '').startsWith('flash'));
}

bool _isTrustedOpenAI(String id) {
  if (id.startsWith('gpt-oss')) return false;
  final m = RegExp(r'^(?:chat)?gpt-(\d+)(?:\.(\d+))?').firstMatch(id);
  if (m != null) return _parseVer(m.group(1)!, m.group(2)) >= 4;
  return RegExp(r'^o[1-9](?:-|$)').hasMatch(id);
}

bool _isTrustedAnthropic(String id) {
  if (!id.startsWith('claude')) return false;
  if (id.startsWith('claude-fable')) return true;
  final fam = RegExp(r'(opus|sonnet|haiku)').firstMatch(id)?.group(1);
  double? v;
  var m = RegExp(r'^claude-(\d+)(?:[.-](\d))?(?:-|$)').firstMatch(id);
  if (m != null) v = _parseVer(m.group(1)!, m.group(2));
  m = RegExp(r'^claude-(?:opus|sonnet|haiku)-(\d+)(?:-(\d))?(?:-|$)').firstMatch(id);
  if (m != null) v = _parseVer(m.group(1)!, m.group(2));
  if (v == null) return false;
  if (v >= 5) return true;
  if (fam == 'haiku') return v >= 4.5;
  if (fam == 'opus') return v >= 4;
  return v >= 3.5;
}

/// Port of `trustOf(providerId, model, endpoint)` from `nabra-mobile-assistant.js`.
bool isTrustedNabraModel(String providerId, String model, String? endpoint) {
  final pid = providerId.trim().toLowerCase();
  final official = _officialOrigins[pid];
  if (official == null) return false;
  if (endpoint != null && endpoint.trim().isNotEmpty) {
    final uri = Uri.tryParse(endpoint.trim());
    if (uri == null || !uri.hasScheme || uri.origin != official) return false;
  }
  final raw = model.trim().toLowerCase();
  if (raw.isEmpty) return false;
  if (pid == 'openai') {
    return !raw.contains('/') &&
        _isTrustedOpenAI(raw.replaceAll(RegExp(r'[_\s]+'), '-'));
  }
  if (pid == 'gemini') {
    final clean = raw.replaceFirst(RegExp(r'^models/'), '');
    return !clean.contains('/') &&
        _isTrustedGoogle(clean.replaceAll(RegExp(r'[_\s]+'), '-'));
  }
  if (pid == 'anthropic') {
    return !raw.contains('/') &&
        _isTrustedAnthropic(raw.replaceAll(RegExp(r'[_\s]+'), '-'));
  }
  if (pid == 'openrouter') {
    final parts = raw.split('/');
    if (parts.length != 2) return false;
    final vendor = parts[0];
    final id = parts[1].split(':').first.replaceAll(RegExp(r'[_\s]+'), '-');
    if (vendor == 'openai') return _isTrustedOpenAI(id);
    if (vendor == 'google') return _isTrustedGoogle(id);
    if (vendor == 'anthropic') return _isTrustedAnthropic(id);
    return false;
  }
  return false;
}

bool _isDisallowedHost(String hostname) {
  final h = hostname.trim().toLowerCase().replaceAll(RegExp(r'^\[|\]$'), '');
  if (h.isEmpty ||
      h == 'localhost' ||
      h.endsWith('.localhost') ||
      h.endsWith('.local') ||
      h == '::1' ||
      h == '0.0.0.0') {
    return true;
  }
  final m = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$').firstMatch(h);
  if (m != null) {
    final b0 = int.parse(m.group(1)!);
    final b1 = int.parse(m.group(2)!);
    if (b0 == 0 || b0 == 10 || b0 == 127) return true;
    if (b0 == 169 && b1 == 254) return true;
    if (b0 == 172 && b1 >= 16 && b1 <= 31) return true;
    if (b0 == 192 && b1 == 168) return true;
    if (b0 == 100 && b1 >= 64 && b1 <= 127) return true;
  }
  if (RegExp(r'^(?:fc|fd|fe[89ab])[0-9a-f]{2}:', caseSensitive: false).hasMatch(h)) {
    return true;
  }
  return false;
}

/// Validates and normalizes an external HTTPS provider endpoint.
/// Throws [FormatException] with Capacitor's error code (`INVALID_ENDPOINT`,
/// `HTTPS_REQUIRED`, `PRIVATE_HOST_BLOCKED`).
String validateNabraEndpoint(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || !uri.hasScheme || uri.host.isEmpty) {
    throw const FormatException('INVALID_ENDPOINT');
  }
  if (uri.scheme.toLowerCase() != 'https') {
    throw const FormatException('HTTPS_REQUIRED');
  }
  if (uri.userInfo.isNotEmpty || uri.hasQuery || uri.hasFragment) {
    throw const FormatException('INVALID_ENDPOINT');
  }
  if (_isDisallowedHost(uri.host)) {
    throw const FormatException('PRIVATE_HOST_BLOCKED');
  }
  return uri
      .toString()
      .replaceAll(RegExp(r'/+$'), '')
      .replaceFirst(RegExp(r'/chat/completions$'), '');
}

// ---------------------------------------------------------------------------
// State model (never stores raw API keys)
// ---------------------------------------------------------------------------

class NabraProviderProfile {
  const NabraProviderProfile({
    this.endpoint = '',
    this.model = '',
    this.keyStorage = 'session',
    this.hasKey = false,
    this.keyHint = '',
  });

  final String endpoint;
  final String model;
  final String keyStorage; // 'session' | 'persistent'
  final bool hasKey;
  final String keyHint;

  NabraProviderProfile copyWith({
    String? endpoint,
    String? model,
    String? keyStorage,
    bool? hasKey,
    String? keyHint,
  }) {
    return NabraProviderProfile(
      endpoint: endpoint ?? this.endpoint,
      model: model ?? this.model,
      keyStorage: keyStorage ?? this.keyStorage,
      hasKey: hasKey ?? this.hasKey,
      keyHint: keyHint ?? this.keyHint,
    );
  }
}

class NabraProviderSettingsState {
  NabraProviderSettingsState({
    this.selectedId = 'nabra',
    Map<String, NabraProviderProfile>? profiles,
    Map<String, List<String>>? customModels,
    this.skipKeyChangeConfirmation = false,
  })  : profiles = {
          for (final p in kNabraProviderPresets)
            p.id: profiles?[p.id] ??
                NabraProviderProfile(endpoint: p.defaultEndpoint),
        },
        customModels = {
          if (customModels != null)
            for (final e in customModels.entries) e.key: List<String>.from(e.value),
        };

  final String selectedId;
  final Map<String, NabraProviderProfile> profiles;
  final Map<String, List<String>> customModels;
  final bool skipKeyChangeConfirmation;

  NabraProviderProfile profileOf(String id) {
    final preset = nabraPresetById(id);
    return profiles[id] ??
        NabraProviderProfile(endpoint: preset?.defaultEndpoint ?? '');
  }

  /// Builds a [NabraProviderConfig] contract object for [id] (defaults to [selectedId]).
  NabraProviderConfig toProviderConfig([String? id]) {
    final pid = id ?? selectedId;
    final preset = nabraPresetById(pid);
    final profile = profileOf(pid);
    final endpoint = profile.endpoint.isNotEmpty
        ? profile.endpoint
        : (preset?.defaultEndpoint ?? '');
    final kind = switch (pid) {
      'openai' => 'openai',
      'gemini' => 'gemini',
      'openrouter' => 'openrouter',
      'anthropic' => 'anthropic',
      'nabra' => 'local',
      _ => 'custom',
    };
    return NabraProviderConfig(
      id: pid,
      kind: kind,
      model: profile.model,
      baseUrl: endpoint.isEmpty ? null : endpoint,
      trusted: isTrustedNabraModel(pid, profile.model, endpoint),
    );
  }

  NabraProviderSettingsState copyWith({
    String? selectedId,
    Map<String, NabraProviderProfile>? profiles,
    Map<String, List<String>>? customModels,
    bool? skipKeyChangeConfirmation,
  }) {
    return NabraProviderSettingsState(
      selectedId: selectedId ?? this.selectedId,
      profiles: profiles ?? this.profiles,
      customModels: customModels ?? this.customModels,
      skipKeyChangeConfirmation:
          skipKeyChangeConfirmation ?? this.skipKeyChangeConfirmation,
    );
  }
}

// ---------------------------------------------------------------------------
// Localized copy (exact parity with assistant-provider-settings.js)
// ---------------------------------------------------------------------------

const Map<String, (String ar, String en)> _kCopy = {
  'title': ('إعدادات المساعد', 'Assistant settings'),
  'external': ('خارجي', 'External'),
  'local': ('محلي', 'Local'),
  'provider': ('مزوّد الربط', 'Connection provider'),
  'endpoint': ('عنوان API', 'API base URL'),
  'model': ('معرّف النموذج', 'Model ID'),
  'key': ('مفتاح API', 'API key'),
  'storage': ('طريقة حفظ المفتاح', 'Key storage'),
  'session': (
    'مؤقت مشفّر — حتى إغلاق التطبيق',
    'Encrypted session — until the app closes',
  ),
  'persistent': (
    'دائم مشفّر — بحماية النظام',
    'Persistent encryption — protected by the OS',
  ),
  'sessionHelp': (
    'يبقى المفتاح مشفّرًا في ذاكرة التطبيق فقط ويُحذف عند إغلاقه. تُفك نسخة مؤقتة أثناء الاتصال.',
    'The stored key is encrypted in app memory only and is discarded when the app closes. A temporary copy is decrypted for the request.',
  ),
  'persistentHelp': (
    'يُحفظ المفتاح مشفّرًا بحماية النظام. برنامج يعمل بصلاحية حسابك قد يتمكن من استخدامه أثناء التشغيل؛ تجنّب الحفظ الدائم على جهاز مشترك.',
    'The key is encrypted using OS protection. Software running with your account permissions may use it during operation; avoid persistent storage on shared devices.',
  ),
  'externalHelp': (
    'عند الإرسال، تصل رسالتك وسياق الورد إلى المزوّد المختار. تغيير الإعدادات يبدأ سياقًا جديدًا ولا يرسل الرسائل السابقة إليه.',
    'Sending shares your message and Wird context with the selected provider. Changing settings starts fresh model context without forwarding earlier messages.',
  ),
  'localHelp': (
    'الاتصال المحلي محصور بهذا الجهاز. شغّل خادم Ollama أو LM Studio قبل الاختبار.',
    'Local endpoints are restricted to this device. Start your Ollama or LM Studio server before testing.',
  ),
  'nabraHelp': (
    'المساعد الذكي «نبرة» قيد التطوير وسيُوفَّر لاحقاً بإذن الله. يمكنك حالياً ربط نموذج ذكاء اصطناعي خاص بك من تبويب «خارجي»، أو استخدام الأوامر المباشرة في المحادثة.',
    'The Nabra assistant is under development and will be available later. For now you can connect your own AI model in the External tab, or use direct commands in chat.',
  ),
  'test': ('اختبار الاتصال', 'Test connection'),
  'save': ('حفظ واستخدام', 'Save and use'),
  'close': ('إغلاق', 'Close'),
  'testing': ('جارٍ اختبار الاتصال…', 'Testing connection…'),
  'connected': ('نجح الاتصال', 'Connected successfully'),
  'missingModel': (
    'نجح الاتصال، لكن معرّف النموذج غير موجود في القائمة',
    'Connected, but the model ID is not listed',
  ),
  'failed': ('تعذر إتمام العملية', 'The operation failed'),
  'saving': ('جارٍ الحفظ…', 'Saving…'),
  'testHelp': (
    'اختبار الاتصال يرسل طلبًا تجريبيًا قصيرًا دون محادثتك أو سياق الورد؛ قد يحتسبه المزوّد ضمن الاستخدام.',
    'Connection testing sends a short sample request without your conversation or Wird context; the provider may charge for it.',
  ),
  'saved': ('تم الحفظ والاستخدام', 'Saved and selected'),
  'storedKey': ('المفتاح محفوظ', 'Key saved'),
  'changeKey': ('تغيير', 'Change'),
  'cleanKey': ('مسح', 'Clear'),
  'confirmTitle': ('مسح المفتاح المحفوظ؟', 'Clear the saved key?'),
  'confirmHelp': (
    'لحمايتك، سيُمسح المفتاح الحالي من ذاكرة محراب أو تخزينه الدائم قبل إدخال مفتاح آخر. لن يمكن التراجع عن المسح.',
    'For your protection, the current key will be removed from Mihrab memory or persistent storage before entering another. Clearing cannot be undone.',
  ),
  'skipConfirm': (
    'عدم طلب التأكيد عند تغيير المفتاح لاحقًا',
    'Skip confirmation for future key changes',
  ),
  'approve': ('مسح ومتابعة', 'Clear and continue'),
  'cancel': ('إلغاء', 'Cancel'),
  'cleared': (
    'تم مسح المفتاح. أدخل مفتاحًا جديدًا ثم احفظ.',
    'Key cleared. Enter a new key and save.',
  ),
  'authError': (
    'المفتاح مرفوض. تحقق منه ومن المزوّد المختار.',
    'The key was rejected. Check the key and selected provider.',
  ),
  'creditError': (
    'تعذر تنفيذ الطلب؛ تحقق من رصيد حساب المزوّد.',
    'Request failed; check your provider account balance.',
  ),
  'limitError': (
    'وصل المزوّد إلى حد الطلبات. حاول لاحقًا.',
    'Provider rate limit reached. Try again later.',
  ),
  'emptyError': (
    'لم يُرجع النموذج نصًا. جرّب نموذجًا آخر أو أعد المحاولة.',
    'The model returned no text. Try another model or retry.',
  ),
  'tierFree': ('مجاني أو اقتصادي', 'Free or low cost'),
  'tierStrong': ('قوي — مدفوع', 'Strong — paid'),
  'tierMine': ('نماذجي', 'My models'),
  'custom': ('نموذج آخر غير مدرج', 'Another model (not listed)'),
  'customShort': (
    'أدخل معرّفه كما يسمّيه المزوّد',
    'Enter its ID as the provider names it',
  ),
  'customHelp': (
    'اكتب معرّف النموذج كما يسمّيه المزوّد. يُضاف إلى «نماذجي» عند الحفظ.',
    'Type the model ID as the provider names it. It is added to “My models” when you save.',
  ),
  'free': ('مجاني', 'free'),
  'cheap': ('اقتصادي', 'low cost'),
  'strong': ('قوي', 'strong'),
  'freeData': (
    'في الفئة المجانية قد يستخدم المزوّد البيانات لتحسين خدماته.',
    'On free tiers the provider may use the data to improve its services.',
  ),
  'removeModel': ('حذف من نماذجي', 'Remove from my models'),
};

const Map<String, (String ar, String en)> _kProviderHints = {
  'openai': ('نماذج GPT الرسمية من OpenAI', 'Official GPT models from OpenAI'),
  'openrouter': (
    'مئات النماذج بمفتاح واحد، منها مجانية',
    'Hundreds of models with one key, some free',
  ),
  'gemini': ('نماذج Google مع فئة مجانية', 'Google models with a free tier'),
  'groq': ('ردود سريعة جدًا لنماذج مفتوحة', 'Very fast replies from open models'),
  'deepseek': ('نماذج قوية بتكلفة منخفضة', 'Strong models at low cost'),
  'custom': (
    'أي خدمة تتبع واجهة OpenAI',
    'Any service that follows the OpenAI API',
  ),
  'nabra': ('النموذج المحلي المدمج في محراب', 'The local model built into Mihrab'),
};

const String _kCustomModelValue = '__custom__';

// ---------------------------------------------------------------------------
// Dialog / Sheet wrapper & main view
// ---------------------------------------------------------------------------

/// Modal dialog/sheet wrapper for [NabraProviderSettingsView].
class NabraProviderSettingsSheet extends StatelessWidget {
  const NabraProviderSettingsSheet({
    super.key,
    required this.vault,
    this.initialState,
    this.onSaved,
    this.onClose,
  });

  final NabraVaultClient vault;
  final NabraProviderSettingsState? initialState;
  final FutureOr<void> Function(
    NabraProviderSettingsState state,
    NabraProviderConfig activeConfig,
  )? onSaved;
  final VoidCallback? onClose;

  static Future<NabraProviderConfig?> show(
    BuildContext context, {
    required NabraVaultClient vault,
    NabraProviderSettingsState? initialState,
    FutureOr<void> Function(
      NabraProviderSettingsState state,
      NabraProviderConfig activeConfig,
    )? onSaved,
  }) {
    return showDialog<NabraProviderConfig>(
      context: context,
      barrierColor: Colors.black54,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
        child: NabraProviderSettingsSheet(
          vault: vault,
          initialState: initialState,
          onSaved: (state, config) async {
            await onSaved?.call(state, config);
          },
          onClose: () => Navigator.of(ctx).pop(),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final surface = palette.isDark
        ? const Color(0xFF182230)
        : palette.bgSurfaceElevated;
    final border = palette.isDark
        ? const Color(0xFF40526D)
        : palette.borderStrong;

    return Directionality(
      textDirection: i18n.textDirection,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 512),
        child: Material(
          color: surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
            side: BorderSide(color: border),
          ),
          clipBehavior: Clip.antiAlias,
          child: NabraProviderSettingsView(
            vault: vault,
            initialState: initialState,
            onSaved: onSaved,
            onClose: onClose,
          ),
        ),
      ),
    );
  }
}

/// Main provider settings view ported from `assistant-provider-settings.js`.
class NabraProviderSettingsView extends StatefulWidget {
  const NabraProviderSettingsView({
    super.key,
    required this.vault,
    this.initialState,
    this.onSaved,
    this.onClose,
  });

  final NabraVaultClient vault;
  final NabraProviderSettingsState? initialState;
  final FutureOr<void> Function(
    NabraProviderSettingsState state,
    NabraProviderConfig activeConfig,
  )? onSaved;
  final VoidCallback? onClose;

  @override
  State<NabraProviderSettingsView> createState() =>
      _NabraProviderSettingsViewState();
}

class _NabraProviderSettingsViewState extends State<NabraProviderSettingsView> {
  late NabraProviderSettingsState _state;
  late String _currentId;
  late String _kind; // 'external' | 'local'
  late String _selectedModelChoice; // catalog/custom ID or '__custom__'
  late String _keyStorage;

  late final TextEditingController _endpointCtrl;
  late final TextEditingController _modelCtrl;
  late final TextEditingController _keyCtrl;

  bool _inFlight = false;
  int _revision = 0;
  String _statusText = '';
  bool _statusIsError = false;
  List<String> _discoveredModels = const [];

  @override
  void initState() {
    super.initState();
    _state = widget.initialState ?? NabraProviderSettingsState();
    _currentId = _state.selectedId;
    _kind = nabraPresetById(_currentId)?.kind ?? 'local';
    _endpointCtrl = TextEditingController();
    _modelCtrl = TextEditingController();
    _keyCtrl = TextEditingController();
    _loadProviderFields(_currentId);
    _syncVaultStatus();
  }

  @override
  void dispose() {
    _keyCtrl.clear();
    _endpointCtrl.dispose();
    _modelCtrl.dispose();
    _keyCtrl.dispose();
    super.dispose();
  }

  Future<void> _syncVaultStatus() async {
    try {
      final storedIds = (await widget.vault.vaultList()).toSet();
      if (!mounted) return;
      final updatedProfiles = Map<String, NabraProviderProfile>.from(_state.profiles);
      for (final p in kNabraProviderPresets) {
        if (p.kind == 'external') {
          final existing = updatedProfiles[p.id] ??
              NabraProviderProfile(endpoint: p.defaultEndpoint);
          final has = storedIds.contains(p.id);
          updatedProfiles[p.id] = existing.copyWith(
            hasKey: has,
            keyHint: has
                ? (existing.keyHint.isNotEmpty ? existing.keyHint : '••••••••')
                : '',
          );
        }
      }
      setState(() {
        _state = _state.copyWith(profiles: updatedProfiles);
      });
    } catch (_) {
      // Keep initial state if vault query fails.
    }
  }

  void _loadProviderFields(String id) {
    _revision++;
    _statusText = '';
    _statusIsError = false;
    _discoveredModels = const [];
    _keyCtrl.clear();

    final preset = nabraPresetById(id);
    final profile = _state.profileOf(id);
    _endpointCtrl.text = profile.endpoint.isNotEmpty
        ? profile.endpoint
        : (preset?.defaultEndpoint ?? '');
    _keyStorage = profile.keyStorage;

    final catalog = kNabraModelCatalog[id] ?? const [];
    final mine = _state.customModels[id] ?? const [];
    final known = {for (final m in catalog) m.id, ...mine};

    if (profile.model.isNotEmpty && known.contains(profile.model)) {
      _selectedModelChoice = profile.model;
      _modelCtrl.text = profile.model;
    } else if (profile.model.isNotEmpty) {
      _selectedModelChoice = _kCustomModelValue;
      _modelCtrl.text = profile.model;
    } else if (catalog.isNotEmpty) {
      _selectedModelChoice = catalog.first.id;
      _modelCtrl.text = catalog.first.id;
    } else {
      _selectedModelChoice = _kCustomModelValue;
      _modelCtrl.text = '';
    }
  }

  String _text(MihrabI18n i18n, String key) {
    final pair = _kCopy[key];
    final fallback = pair == null
        ? key
        : (i18n.language.code == 'ar' ? pair.$1 : pair.$2);
    return i18n.t('recitation.provider.$key', fallback);
  }

  String _hintFor(MihrabI18n i18n, String id) {
    final pair = _kProviderHints[id];
    if (pair == null) return '';
    final fallback = i18n.language.code == 'ar' ? pair.$1 : pair.$2;
    return i18n.t('recitation.provider.hint.$id', fallback);
  }

  String _errorMessage(MihrabI18n i18n, Object err) {
    final raw = err is FormatException ? err.message : '$err';
    final code = RegExp(r'[A-Z][A-Z0-9_]{2,}').firstMatch(raw)?.group(0) ?? '';
    final key = switch (code) {
      'PROVIDER_HTTP_401' || 'PROVIDER_HTTP_403' => 'authError',
      'PROVIDER_HTTP_402' => 'creditError',
      'PROVIDER_HTTP_429' => 'limitError',
      'EMPTY_PROVIDER_RESPONSE' => 'emptyError',
      _ => 'failed',
    };
    final base = _text(i18n, key);
    return code.isNotEmpty ? '$base · $code' : base;
  }

  void _selectKind(String nextKind) {
    if (_inFlight || nextKind == _kind) return;
    final matchingSelected = kNabraProviderPresets.where(
      (p) => p.kind == nextKind && p.id == _state.selectedId,
    );
    final nextId = matchingSelected.isNotEmpty
        ? matchingSelected.first.id
        : kNabraProviderPresets.firstWhere((p) => p.kind == nextKind).id;
    setState(() {
      _kind = nextKind;
      _currentId = nextId;
      _loadProviderFields(nextId);
    });
  }

  void _selectProvider(String id) {
    if (_inFlight || id == _currentId) return;
    setState(() {
      _currentId = id;
      _loadProviderFields(id);
    });
  }

  void _selectModelChoice(String choice) {
    setState(() {
      _selectedModelChoice = choice;
      if (choice == _kCustomModelValue) {
        _modelCtrl.clear();
      } else {
        _modelCtrl.text = choice;
      }
    });
  }

  void _removeCustomModel(String id, String modelId) {
    final nextMine = List<String>.from(_state.customModels[id] ?? const [])
      ..remove(modelId);
    final nextCustom = Map<String, List<String>>.from(_state.customModels)
      ..[id] = nextMine;
    setState(() {
      _state = _state.copyWith(customModels: nextCustom);
      if (_selectedModelChoice == modelId) {
        final catalog = kNabraModelCatalog[id] ?? const [];
        _selectedModelChoice =
            catalog.isNotEmpty ? catalog.first.id : _kCustomModelValue;
        _modelCtrl.text =
            _selectedModelChoice == _kCustomModelValue ? '' : _selectedModelChoice;
      }
    });
  }

  NabraProviderConfig _buildCandidateConfig({bool allowEmptyModel = false}) {
    final preset = nabraPresetById(_currentId);
    if (preset == null) throw const FormatException('UNKNOWN_PROVIDER');
    if (preset.id == 'nabra') {
      return const NabraProviderConfig(id: 'nabra', kind: 'local', model: 'nabra');
    }
    final endpoint = validateNabraEndpoint(_endpointCtrl.text);
    final model = _modelCtrl.text.trim();
    if ((!allowEmptyModel && model.isEmpty) || model.length > 200) {
      throw const FormatException('MODEL_REQUIRED');
    }
    final kind = switch (preset.id) {
      'openai' => 'openai',
      'gemini' => 'gemini',
      'openrouter' => 'openrouter',
      'anthropic' => 'anthropic',
      _ => 'custom',
    };
    return NabraProviderConfig(
      id: preset.id,
      kind: kind,
      model: model,
      baseUrl: endpoint,
      trusted: isTrustedNabraModel(preset.id, model, endpoint),
    );
  }

  Future<void> _handleTest(MihrabI18n i18n) async {
    if (_inFlight) return;
    final version = _revision;
    setState(() {
      _inFlight = true;
      _statusText = _text(i18n, 'testing');
      _statusIsError = false;
    });

    try {
      final config = _buildCandidateConfig(allowEmptyModel: true);
      final profile = _state.profileOf(_currentId);
      final typedKey = _keyCtrl.text.trim();
      final hasKey = profile.hasKey || await widget.vault.vaultHas(_currentId);

      if (config.id != 'nabra' && typedKey.isEmpty && !hasKey) {
        throw const FormatException('API_KEY_REQUIRED');
      }
      // If user typed a key before saving, persist it into vault so native test can use it.
      var temporarilyStored = false;
      if (config.id != 'nabra' && typedKey.isNotEmpty && !hasKey) {
        await widget.vault.vaultSet(config.id, typedKey);
        temporarilyStored = true;
      }
      final result = await widget.vault.providerTest(config);
      if (temporarilyStored) {
        await widget.vault.vaultDelete(config.id);
      }

      if (!mounted || version != _revision) return;
      if (!result.ok) {
        throw FormatException(result.error ?? 'PROVIDER_CONNECTION_FAILED');
      }
      setState(() {
        _discoveredModels = result.models;
        _statusText = _text(i18n, result.modelFound ? 'connected' : 'missingModel');
        _statusIsError = !result.modelFound;
        if (_modelCtrl.text.trim().isEmpty && result.models.length == 1) {
          _modelCtrl.text = result.models.first;
        }
      });
    } catch (e) {
      if (!mounted || version != _revision) return;
      setState(() {
        _statusText = _errorMessage(i18n, e);
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _inFlight = false);
      }
    }
  }

  Future<void> _handleSave(MihrabI18n i18n) async {
    if (_inFlight) return;
    setState(() {
      _inFlight = true;
      _statusText = _text(i18n, 'saving');
      _statusIsError = false;
    });

    try {
      final config = _buildCandidateConfig(allowEmptyModel: false);
      final profile = _state.profileOf(_currentId);
      final typedKey = _keyCtrl.text.trim();
      var hasKey = profile.hasKey || await widget.vault.vaultHas(_currentId);
      var keyHint = profile.keyHint;

      if (config.id != 'nabra') {
        if (typedKey.isEmpty && !hasKey) {
          throw const FormatException('API_KEY_REQUIRED');
        }
        if (typedKey.isNotEmpty) {
          if (typedKey.length > 8192) {
            throw const FormatException('INVALID_API_KEY');
          }
          final stored = await widget.vault.vaultSet(config.id, typedKey);
          if (!stored) {
            throw const FormatException('VAULT_WRITE_FAILED');
          }
          hasKey = true;
          keyHint = maskNabraApiKey(typedKey);
        }
      }

      final nextProfiles = Map<String, NabraProviderProfile>.from(_state.profiles);
      nextProfiles[config.id] = profile.copyWith(
        endpoint: config.baseUrl ?? '',
        model: config.model,
        keyStorage: _keyStorage,
        hasKey: config.id == 'nabra' ? false : hasKey,
        keyHint: config.id == 'nabra' ? '' : (keyHint.isNotEmpty ? keyHint : '••••••••'),
      );

      final nextCustom = Map<String, List<String>>.from(_state.customModels);
      final catalog = kNabraModelCatalog[config.id] ?? const [];
      if (config.model.isNotEmpty && !catalog.any((m) => m.id == config.model)) {
        final existing = List<String>.from(nextCustom[config.id] ?? const []);
        existing.remove(config.model);
        existing.insert(0, config.model);
        nextCustom[config.id] = existing.take(30).toList();
      }

      final nextState = _state.copyWith(
        selectedId: config.id,
        profiles: nextProfiles,
        customModels: nextCustom,
      );

      _keyCtrl.clear();
      await widget.onSaved?.call(nextState, config);

      if (!mounted) return;
      setState(() {
        _state = nextState;
        _statusText = _text(i18n, 'saved');
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusText = _errorMessage(i18n, e);
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _inFlight = false);
      }
    }
  }

  Future<void> _handleClearKey(MihrabI18n i18n) async {
    if (_inFlight) return;
    var skipNext = _state.skipKeyChangeConfirmation;

    if (!skipNext) {
      final decision = await _showClearConfirmDialog(i18n);
      if (decision == null || !decision.approved) return;
      skipNext = decision.skip;
    }

    setState(() => _inFlight = true);
    try {
      await widget.vault.vaultDelete(_currentId);
      final nextProfiles = Map<String, NabraProviderProfile>.from(_state.profiles);
      nextProfiles[_currentId] = _state.profileOf(_currentId).copyWith(
            hasKey: false,
            keyHint: '',
          );
      final nextState = _state.copyWith(
        profiles: nextProfiles,
        skipKeyChangeConfirmation: skipNext,
      );
      await widget.onSaved?.call(nextState, nextState.toProviderConfig());
      if (!mounted) return;
      setState(() {
        _state = nextState;
        _keyCtrl.clear();
        _statusText = _text(i18n, 'cleared');
        _statusIsError = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _statusText = _errorMessage(i18n, e);
        _statusIsError = true;
      });
    } finally {
      if (mounted) {
        setState(() => _inFlight = false);
      }
    }
  }

  Future<({bool approved, bool skip})?> _showClearConfirmDialog(
    MihrabI18n i18n,
  ) {
    final palette = MihrabPalette.of(context);
    final surface =
        palette.isDark ? const Color(0xFF182230) : palette.bgSurfaceElevated;
    final textPrimary =
        palette.isDark ? const Color(0xFFE0EAF6) : palette.textPrimary;
    final textMuted =
        palette.isDark ? const Color(0xFFABC4CE) : palette.textSecondary;
    var skip = false;

    return showDialog<({bool approved, bool skip})>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Directionality(
          textDirection: i18n.textDirection,
          child: AlertDialog(
            backgroundColor: surface,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: BorderSide(
                color: palette.isDark
                    ? const Color(0xFF40526D)
                    : palette.borderStrong,
              ),
            ),
            title: Text(
              _text(i18n, 'confirmTitle'),
              style: TextStyle(
                color: textPrimary,
                fontSize: 16,
                fontWeight: FontWeight.w600,
              ),
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _text(i18n, 'confirmHelp'),
                  style: TextStyle(color: textMuted, fontSize: 13, height: 1.6),
                ),
                const SizedBox(height: 12),
                InkWell(
                  onTap: () => setDialogState(() => skip = !skip),
                  borderRadius: BorderRadius.circular(8),
                  child: Row(
                    children: [
                      Checkbox(
                        value: skip,
                        onChanged: (v) => setDialogState(() => skip = v == true),
                      ),
                      Expanded(
                        child: Text(
                          _text(i18n, 'skipConfirm'),
                          style: TextStyle(color: textPrimary, fontSize: 13),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () =>
                    Navigator.of(ctx).pop((approved: false, skip: false)),
                child: Text(_text(i18n, 'cancel')),
              ),
              FilledButton(
                onPressed: () =>
                    Navigator.of(ctx).pop((approved: true, skip: skip)),
                child: Text(_text(i18n, 'approve')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _openProviderPicker(MihrabI18n i18n) async {
    if (_inFlight) return;
    final options =
        kNabraProviderPresets.where((p) => p.kind == _kind).toList(growable: false);
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PickerSheet(
        title: _text(i18n, 'provider'),
        direction: i18n.textDirection,
        children: [
          for (final p in options)
            _PickerOptionRow(
              selected: p.id == _currentId,
              leading: _ProviderLogoTile(preset: p),
              title: p.name,
              subtitle: _hintFor(i18n, p.id),
              onTap: () => Navigator.of(ctx).pop(p.id),
            ),
        ],
      ),
    );
    if (chosen != null) _selectProvider(chosen);
  }

  Future<void> _openModelPicker(MihrabI18n i18n) async {
    if (_inFlight) return;
    final catalog = kNabraModelCatalog[_currentId] ?? const [];
    final freeOrCheap =
        catalog.where((m) => m.tier != NabraModelTier.strong).toList();
    final strong =
        catalog.where((m) => m.tier == NabraModelTier.strong).toList();
    final mine = _state.customModels[_currentId] ?? const [];

    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      isScrollControlled: true,
      builder: (ctx) => _PickerSheet(
        title: _text(i18n, 'model'),
        direction: i18n.textDirection,
        children: [
          if (freeOrCheap.isNotEmpty) ...[
            _PickerGroupHeader(_text(i18n, 'tierFree')),
            for (final m in freeOrCheap)
              _PickerOptionRow(
                selected: m.id == _selectedModelChoice,
                title: _discoveredModels.isNotEmpty &&
                        !_discoveredModels.contains(m.id)
                    ? '${m.id} ⚠'
                    : m.id,
                titleLtr: true,
                badge: _TierBadge(
                  tier: m.tier,
                  label: _text(i18n, m.tier.name),
                ),
                onTap: () => Navigator.of(ctx).pop(m.id),
              ),
          ],
          if (strong.isNotEmpty) ...[
            _PickerGroupHeader(_text(i18n, 'tierStrong')),
            for (final m in strong)
              _PickerOptionRow(
                selected: m.id == _selectedModelChoice,
                title: _discoveredModels.isNotEmpty &&
                        !_discoveredModels.contains(m.id)
                    ? '${m.id} ⚠'
                    : m.id,
                titleLtr: true,
                badge: _TierBadge(
                  tier: m.tier,
                  label: _text(i18n, m.tier.name),
                ),
                onTap: () => Navigator.of(ctx).pop(m.id),
              ),
          ],
          if (mine.isNotEmpty) ...[
            _PickerGroupHeader(_text(i18n, 'tierMine')),
            for (final id in mine)
              _PickerOptionRow(
                selected: id == _selectedModelChoice,
                title: id,
                titleLtr: true,
                onTap: () => Navigator.of(ctx).pop(id),
              ),
          ],
          const Divider(height: 12, color: Color(0xFF2B3C52)),
          _PickerOptionRow(
            selected: _selectedModelChoice == _kCustomModelValue,
            title: _text(i18n, 'custom'),
            subtitle: _text(i18n, 'customShort'),
            accentTitle: true,
            onTap: () => Navigator.of(ctx).pop(_kCustomModelValue),
          ),
        ],
      ),
    );
    if (chosen != null) _selectModelChoice(chosen);
  }

  Future<void> _openStoragePicker(MihrabI18n i18n) async {
    if (_inFlight) return;
    final chosen = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _PickerSheet(
        title: _text(i18n, 'storage'),
        direction: i18n.textDirection,
        children: [
          for (final mode in const ['session', 'persistent'])
            _PickerOptionRow(
              selected: mode == _keyStorage,
              title: _text(i18n, mode),
              onTap: () => Navigator.of(ctx).pop(mode),
            ),
        ],
      ),
    );
    if (chosen != null) {
      setState(() => _keyStorage = chosen);
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final preset = nabraPresetById(_currentId) ?? kNabraProviderPresets.first;
    final profile = _state.profileOf(_currentId);
    final catalog = kNabraModelCatalog[_currentId] ?? const [];
    final mine = _state.customModels[_currentId] ?? const [];

    final isDark = palette.isDark;
    final fieldBg = isDark ? const Color(0xFF101B29) : palette.bgSecondary;
    final border = isDark ? const Color(0xFF40526D) : palette.borderSubtle;
    final textPrimary = isDark ? const Color(0xFFE0EAF6) : palette.textPrimary;
    final textMuted = isDark ? const Color(0xFFABC4CE) : palette.textSecondary;
    final tabActiveBg = isDark ? const Color(0xFF397260) : palette.accentPrimary;
    final statusColor = _statusIsError
        ? const Color(0xFFFF8A8A)
        : (isDark ? const Color(0xFF93DBBF) : palette.accentPrimary);
    final actionBg = isDark ? const Color(0xFF244A40) : palette.accentPrimary;
    final actionFg = isDark ? const Color(0xFFE0EAF6) : palette.onAccent;

    NabraModelTier? activeTier;
    for (final m in catalog) {
      if (m.id == _selectedModelChoice) {
        activeTier = m.tier;
        break;
      }
    }
    final isCustomModel = _selectedModelChoice == _kCustomModelValue;
    final showFreeDataNote =
        _currentId == 'gemini' && activeTier == NabraModelTier.free;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            children: [
              Expanded(
                child: Text(
                  _text(i18n, 'title'),
                  style: TextStyle(
                    color: textPrimary,
                    fontSize: 16,
                    fontWeight: FontWeight.w600,
                    fontFamily: kFontUi,
                  ),
                ),
              ),
              IconButton(
                key: const Key('provider_settings_close'),
                tooltip: _text(i18n, 'close'),
                onPressed: () {
                  _keyCtrl.clear();
                  widget.onClose?.call();
                },
                icon: Icon(Icons.close, color: textPrimary, size: 20),
                visualDensity: VisualDensity.compact,
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Tabs: External | Local
          Container(
            decoration: BoxDecoration(
              color: fieldBg,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: border),
            ),
            padding: const EdgeInsets.all(4),
            child: Row(
              children: [
                for (final k in const ['external', 'local'])
                  Expanded(
                    child: _TabPill(
                      key: Key('provider_tab_$k'),
                      label: _text(i18n, k),
                      selected: _kind == k,
                      enabled: !_inFlight,
                      activeBg: tabActiveBg,
                      inactiveFg:
                          isDark ? const Color(0xFFBDCFDF) : palette.textSecondary,
                      onTap: () => _selectKind(k),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // Provider picker
          _FieldLabel(_text(i18n, 'provider'), color: textPrimary),
          _PickerTriggerButton(
            key: const Key('provider_picker_button'),
            enabled: !_inFlight,
            bg: fieldBg,
            border: border,
            leading: _ProviderLogoTile(preset: preset),
            title: preset.name,
            subtitle: _hintFor(i18n, preset.id),
            textColor: textPrimary,
            subColor: textMuted,
            onTap: () => _openProviderPicker(i18n),
          ),

          if (_currentId == 'nabra') ...[
            const SizedBox(height: 10),
            Text(
              _text(i18n, 'nabraHelp'),
              style: TextStyle(color: textMuted, fontSize: 12, height: 1.7),
            ),
          ] else ...[
            const SizedBox(height: 10),
            Text(
              _text(i18n, _kind == 'external' ? 'externalHelp' : 'localHelp'),
              style: TextStyle(color: textMuted, fontSize: 12, height: 1.7),
            ),
            const SizedBox(height: 12),

            // Endpoint
            _FieldLabel(_text(i18n, 'endpoint'), color: textPrimary),
            Directionality(
              textDirection: TextDirection.ltr,
              child: TextField(
                key: const Key('provider_endpoint_field'),
                controller: _endpointCtrl,
                enabled: !_inFlight,
                style: TextStyle(color: textPrimary, fontSize: 13),
                decoration: _inputDecoration(fieldBg, border),
              ),
            ),
            const SizedBox(height: 12),

            // Model picker
            _FieldLabel(_text(i18n, 'model'), color: textPrimary),
            _PickerTriggerButton(
              key: const Key('provider_model_picker_button'),
              enabled: !_inFlight,
              bg: fieldBg,
              border: border,
              title: isCustomModel
                  ? _text(i18n, 'custom')
                  : _selectedModelChoice,
              titleLtr: !isCustomModel,
              subtitle: isCustomModel ? _text(i18n, 'customShort') : null,
              accentTitle: isCustomModel,
              badge: activeTier != null
                  ? _TierBadge(
                      tier: activeTier,
                      label: _text(i18n, activeTier.name),
                    )
                  : null,
              textColor: textPrimary,
              subColor: textMuted,
              onTap: () => _openModelPicker(i18n),
            ),

            if (isCustomModel) ...[
              const SizedBox(height: 6),
              Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                  key: const Key('provider_custom_model_field'),
                  controller: _modelCtrl,
                  enabled: !_inFlight,
                  style: TextStyle(color: textPrimary, fontSize: 13),
                  decoration: _inputDecoration(fieldBg, border),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                _text(i18n, 'customHelp'),
                style: TextStyle(color: textMuted, fontSize: 12, height: 1.6),
              ),
            ],

            if (showFreeDataNote) ...[
              const SizedBox(height: 4),
              Text(
                _text(i18n, 'freeData'),
                style: TextStyle(color: textMuted, fontSize: 12, height: 1.6),
              ),
            ],

            if (mine.isNotEmpty) ...[
              const SizedBox(height: 6),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  for (final id in mine)
                    Container(
                      padding: const EdgeInsetsDirectional.fromSTEB(10, 2, 4, 2),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(999),
                        border: Border.all(
                          color: textPrimary.withValues(alpha: 0.22),
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text(
                              id,
                              style: TextStyle(color: textPrimary, fontSize: 12),
                            ),
                          ),
                          const SizedBox(width: 4),
                          InkWell(
                            onTap: _inFlight
                                ? null
                                : () => _removeCustomModel(_currentId, id),
                            borderRadius: BorderRadius.circular(12),
                            child: Padding(
                              padding: const EdgeInsets.all(2),
                              child: Icon(
                                Icons.close,
                                size: 14,
                                color: textMuted,
                                semanticLabel: '${_text(i18n, 'removeModel')}: $id',
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                ],
              ),
            ],

            const SizedBox(height: 12),

            // API Key (write-only: shows masked row if saved, obscured input if not)
            _FieldLabel(_text(i18n, 'key'), color: textPrimary),
            if (profile.hasKey)
              Container(
                key: const Key('provider_key_saved_row'),
                height: 44,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF0E1A28) : fieldBg,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: border),
                ),
                child: Directionality(
                  textDirection: TextDirection.ltr,
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          profile.keyHint.isNotEmpty
                              ? profile.keyHint
                              : '••••••••',
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: textPrimary,
                            fontFamily: 'monospace',
                            fontSize: 13.5,
                            letterSpacing: 1.4,
                          ),
                        ),
                      ),
                      IconButton(
                        key: const Key('provider_key_change_btn'),
                        tooltip: _text(i18n, 'changeKey'),
                        onPressed: _inFlight ? null : () => _handleClearKey(i18n),
                        icon: Icon(Icons.edit_outlined, size: 18, color: textMuted),
                        visualDensity: VisualDensity.compact,
                      ),
                      IconButton(
                        key: const Key('provider_key_clear_btn'),
                        tooltip: _text(i18n, 'cleanKey'),
                        onPressed: _inFlight ? null : () => _handleClearKey(i18n),
                        icon: Icon(Icons.delete_outline, size: 18, color: textMuted),
                        visualDensity: VisualDensity.compact,
                      ),
                    ],
                  ),
                ),
              )
            else
              Directionality(
                textDirection: TextDirection.ltr,
                child: TextField(
                  key: const Key('provider_key_input'),
                  controller: _keyCtrl,
                  enabled: !_inFlight,
                  obscureText: true,
                  autocorrect: false,
                  enableSuggestions: false,
                  style: TextStyle(color: textPrimary, fontSize: 13),
                  decoration: _inputDecoration(fieldBg, border),
                ),
              ),

            const SizedBox(height: 12),

            // Key storage picker
            _FieldLabel(_text(i18n, 'storage'), color: textPrimary),
            _PickerTriggerButton(
              key: const Key('provider_storage_picker_button'),
              enabled: !_inFlight,
              bg: fieldBg,
              border: border,
              title: _text(i18n, _keyStorage),
              textColor: textPrimary,
              subColor: textMuted,
              onTap: () => _openStoragePicker(i18n),
            ),
            const SizedBox(height: 8),
            Text(
              _text(i18n, 'testHelp'),
              style: TextStyle(color: textMuted, fontSize: 12, height: 1.65),
            ),
            const SizedBox(height: 6),
            Text(
              _text(
                i18n,
                _keyStorage == 'persistent' ? 'persistentHelp' : 'sessionHelp',
              ),
              style: TextStyle(color: textMuted, fontSize: 12, height: 1.65),
            ),
          ],

          const SizedBox(height: 10),
          // Status line
          ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 22),
            child: Text(
              _statusText,
              key: const Key('provider_status_text'),
              style: TextStyle(
                color: statusColor,
                fontSize: 12.5,
                height: 1.5,
              ),
            ),
          ),

          const SizedBox(height: 10),
          // Footer: Test + Save
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                key: const Key('provider_test_button'),
                onPressed: _inFlight ? null : () => _handleTest(i18n),
                style: OutlinedButton.styleFrom(
                  backgroundColor: actionBg.withValues(alpha: 0.72),
                  foregroundColor: actionFg,
                  side: BorderSide(
                    color: isDark ? const Color(0xFF456576) : border,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                child: Text(_text(i18n, 'test')),
              ),
              const SizedBox(width: 8),
              FilledButton(
                key: const Key('provider_save_button'),
                onPressed: _inFlight ? null : () => _handleSave(i18n),
                style: FilledButton.styleFrom(
                  backgroundColor: actionBg,
                  foregroundColor: actionFg,
                  side: BorderSide(
                    color: isDark ? const Color(0xFF456576) : border,
                  ),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                ),
                child: Text(_text(i18n, 'save')),
              ),
            ],
          ),
        ],
      ),
    );
  }

  InputDecoration _inputDecoration(Color bg, Color border) {
    return InputDecoration(
      isDense: true,
      filled: true,
      fillColor: bg,
      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 11),
      enabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: border),
      ),
      focusedBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: const BorderSide(color: Color(0xFF8CDCC2)),
      ),
      disabledBorder: OutlineInputBorder(
        borderRadius: BorderRadius.circular(8),
        borderSide: BorderSide(color: border.withValues(alpha: 0.5)),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Private UI sub-widgets
// ---------------------------------------------------------------------------

class _FieldLabel extends StatelessWidget {
  const _FieldLabel(this.text, {required this.color});
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Text(
        text,
        style: TextStyle(
          color: color,
          fontSize: 12.5,
          fontWeight: FontWeight.w500,
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({
    super.key,
    required this.label,
    required this.selected,
    required this.enabled,
    required this.activeBg,
    required this.inactiveFg,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool enabled;
  final Color activeBg;
  final Color inactiveFg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? activeBg : Colors.transparent,
      borderRadius: BorderRadius.circular(9),
      child: InkWell(
        onTap: enabled ? onTap : null,
        borderRadius: BorderRadius.circular(9),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Center(
            child: Text(
              label,
              style: TextStyle(
                color: selected ? Colors.white : inactiveFg,
                fontSize: 13.5,
                fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PickerTriggerButton extends StatelessWidget {
  const _PickerTriggerButton({
    super.key,
    required this.enabled,
    required this.bg,
    required this.border,
    required this.title,
    required this.textColor,
    required this.subColor,
    required this.onTap,
    this.leading,
    this.subtitle,
    this.badge,
    this.titleLtr = false,
    this.accentTitle = false,
  });

  final bool enabled;
  final Color bg;
  final Color border;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? badge;
  final bool titleLtr;
  final bool accentTitle;
  final Color textColor;
  final Color subColor;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1.0 : 0.55,
      child: Material(
        color: bg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: border),
        ),
        child: InkWell(
          onTap: enabled ? onTap : null,
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            child: Row(
              children: [
                if (leading != null) ...[
                  leading!,
                  const SizedBox(width: 10),
                ],
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Directionality(
                        textDirection: titleLtr
                            ? TextDirection.ltr
                            : Directionality.of(context),
                        child: Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: accentTitle
                                ? const Color(0xFF8CDCC2)
                                : textColor,
                            fontSize: titleLtr ? 13 : 14,
                            fontWeight: FontWeight.w600,
                            fontFamily: titleLtr ? 'monospace' : kFontUi,
                          ),
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty)
                        Text(
                          subtitle!,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: subColor,
                            fontSize: 11.5,
                            height: 1.35,
                          ),
                        ),
                    ],
                  ),
                ),
                if (badge != null) ...[
                  const SizedBox(width: 8),
                  badge!,
                ],
                const SizedBox(width: 6),
                Icon(Icons.keyboard_arrow_down, size: 20, color: subColor),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _TierBadge extends StatelessWidget {
  const _TierBadge({required this.tier, required this.label});
  final NabraModelTier tier;
  final String label;

  @override
  Widget build(BuildContext context) {
    final color = switch (tier) {
      NabraModelTier.free => const Color(0xFF79E0B7),
      NabraModelTier.cheap => const Color(0xFF82C6FF),
      NabraModelTier.strong => const Color(0xFFFFBF81),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: color,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _ProviderLogoTile extends StatelessWidget {
  const _ProviderLogoTile({required this.preset});
  final NabraProviderPreset preset;

  @override
  Widget build(BuildContext context) {
    if (preset.id == 'nabra') {
      return Container(
        width: 34,
        height: 34,
        decoration: BoxDecoration(
          color: const Color(0xFF0E1D1B),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: const Color(0x407FD8AB)),
        ),
        padding: const EdgeInsets.all(4),
        child: CustomPaint(painter: _NabraEmblemPainter()),
      );
    }
    final real = kProviderLogos[preset.id];
    if (real != null) {
      // .recitation-picker-logo[data-real]: the official mark on a light tile (assets/provider-logos/*.svg)
      return Container(
        width: 33.6,
        height: 33.6,
        decoration: BoxDecoration(
          color: const Color(0xFFF4F7FB),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: const Color(0x26FFFFFF)),
        ),
        alignment: Alignment.center,
        child: SizedBox.square(dimension: 21.6, child: CustomPaint(painter: _LogoPainter(real))),
      );
    }
    const generic = {
      'custom': '<path d="M9 3v5M15 3v5M6 8h12v4a6 6 0 0 1-12 0zM12 18v3"/>',
      'local-custom': '<path d="M5 5h14v5H5zM5 14h14v5H5z"/><path d="M8 7.5h.01M8 16.5h.01"/>',
      'gguf': '<path d="M14 3H7v18h10V6z"/><path d="M14 3v3h3"/>',
    };
    if (generic[preset.id] != null) {
      return Container(
        width: 33.6,
        height: 33.6,
        decoration: BoxDecoration(color: preset.brandColor, borderRadius: BorderRadius.circular(9), border: Border.all(color: const Color(0x26FFFFFF))),
        alignment: Alignment.center,
        child: MihrabSvgIcon(innerSvg: generic[preset.id]!, size: 18, color: Colors.white, strokeWidth: 1.8),
      );
    }
    return Container(
      width: 34,
      height: 34,
      decoration: BoxDecoration(
        color: preset.brandColor,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      alignment: Alignment.center,
      child: preset.monogram != null
          ? Text(
              preset.monogram!,
              style: TextStyle(
                color: preset.monogramColor,
                fontWeight: FontWeight.w700,
                fontSize: preset.monogram!.length >= 2 ? 12 : 14,
              ),
            )
          : Icon(
              preset.id == 'gemini'
                  ? Icons.auto_awesome
                  : Icons.electrical_services,
              size: 18,
              color: preset.monogramColor,
            ),
    );
  }
}

/// Custom-drawn Nabra arch + equalizer bars emblem matching `nabraEmblem()` SVG.
class _NabraEmblemPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final sx = size.width / 36.0;
    final sy = size.height / 36.0;
    canvas.save();
    canvas.scale(sx, sy);

    final baseLine = Paint()
      ..color = const Color(0xA67FD8AB)
      ..strokeWidth = 2.0
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(const Offset(10.5, 30.5), const Offset(25.5, 30.5), baseLine);

    final outerPaint = Paint()
      ..color = const Color(0xFF53B892)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final outer = Path()
      ..moveTo(5, 30.5)
      ..lineTo(8, 30.5)
      ..lineTo(8, 18.5)
      ..cubicTo(8, 11.8, 12.2, 6.8, 18, 4)
      ..cubicTo(23.8, 6.8, 28, 11.8, 28, 18.5)
      ..lineTo(28, 30.5)
      ..lineTo(31, 30.5);
    canvas.drawPath(outer, outerPaint);

    final innerPaint = Paint()
      ..color = const Color(0xFFA6E3D2)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    final inner = Path()
      ..moveTo(11.8, 30.5)
      ..lineTo(11.8, 20.5)
      ..cubicTo(11.8, 16, 14.3, 12.6, 18, 10.6)
      ..cubicTo(21.7, 12.6, 24.2, 16, 24.2, 20.5)
      ..lineTo(24.2, 30.5);
    canvas.drawPath(inner, innerPaint);

    final barSide = Paint()..color = const Color(0xFF7FD8AB);
    final barMid = Paint()..color = const Color(0xFFA6E3D2);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(15.1, 21.5, 1.6, 5.5), const Radius.circular(0.8)),
      barSide,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(17.2, 18.5, 1.6, 8.5), const Radius.circular(0.8)),
      barMid,
    );
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(19.3, 21.5, 1.6, 5.5), const Radius.circular(0.8)),
      barSide,
    );

    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}

class _PickerSheet extends StatelessWidget {
  const _PickerSheet({
    required this.title,
    required this.direction,
    required this.children,
  });

  final String title;
  final TextDirection direction;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Directionality(
      textDirection: direction,
      child: SafeArea(
        child: Container(
          margin: const EdgeInsets.all(12),
          constraints: const BoxConstraints(maxHeight: 460),
          decoration: BoxDecoration(
            color: const Color(0xFF182230),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: const Color(0xFF40526D)),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
                child: Text(
                  title,
                  style: const TextStyle(
                    color: Color(0xFFE0EAF6),
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const Divider(height: 1, color: Color(0xFF2B3C52)),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(6),
                  children: children,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PickerGroupHeader extends StatelessWidget {
  const _PickerGroupHeader(this.label);
  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 8, 10, 4),
      child: Text(
        label,
        style: const TextStyle(
          color: Color(0xFFA9BBD2),
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _PickerOptionRow extends StatelessWidget {
  const _PickerOptionRow({
    required this.selected,
    required this.title,
    required this.onTap,
    this.leading,
    this.subtitle,
    this.badge,
    this.titleLtr = false,
    this.accentTitle = false,
  });

  final bool selected;
  final Widget? leading;
  final String title;
  final String? subtitle;
  final Widget? badge;
  final bool titleLtr;
  final bool accentTitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: selected ? const Color(0x248CDCC2) : Colors.transparent,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              if (leading != null) ...[
                leading!,
                const SizedBox(width: 10),
              ],
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Directionality(
                      textDirection: titleLtr
                          ? TextDirection.ltr
                          : Directionality.of(context),
                      child: Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: accentTitle
                              ? const Color(0xFF8CDCC2)
                              : const Color(0xFFE0EAF6),
                          fontSize: titleLtr ? 13 : 14,
                          fontWeight: FontWeight.w600,
                          fontFamily: titleLtr ? 'monospace' : kFontUi,
                        ),
                      ),
                    ),
                    if (subtitle != null && subtitle!.isNotEmpty)
                      Text(
                        subtitle!,
                        style: const TextStyle(
                          color: Color(0xFFA9BBD2),
                          fontSize: 11.5,
                          height: 1.35,
                        ),
                      ),
                  ],
                ),
              ),
              if (badge != null) ...[
                const SizedBox(width: 8),
                badge!,
              ],
              const SizedBox(width: 8),
              SizedBox(
                width: 18,
                child: selected
                    ? const Icon(Icons.check, size: 16, color: Color(0xFF8CDCC2))
                    : null,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LogoPainter extends CustomPainter {
  _LogoPainter(this.paths);
  final List<LogoPath> paths;
  static final Map<String, Path> _cache = {};

  @override
  void paint(Canvas canvas, Size size) {
    canvas.save();
    canvas.scale(size.width / 24);
    for (final p in paths) {
      final path = (_cache[p.d] ??= parseSvgPathData(p.d))..fillType = p.evenOdd ? PathFillType.evenOdd : PathFillType.nonZero;
      final paint = Paint()..style = PaintingStyle.fill;
      final g = p.gradient;
      if (g != null) {
        // userSpaceOnUse gradient line, in view-box units
        paint.shader = ui.Gradient.linear(Offset(g.$1, g.$2), Offset(g.$3, g.$4), [for (final s in g.$5) s.$2], [for (final s in g.$5) s.$1]);
      } else {
        paint.color = p.color ?? const Color(0xFF000000);
      }
      canvas.drawPath(path, paint);
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_LogoPainter o) => o.paths != paths;
}

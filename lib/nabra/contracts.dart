// Nabra + recitation editor — shared contracts for the Flutter port.
//
// The Dart port must match the original Capacitor JS (mihrab-phone/src/ui) exactly. Parity is checked
// against the JSON in test/nabra/fixtures/, which tools/nabra_fixtures/generate.cjs produces by running
// that JS. Change this file only with care: everything else depends on it.
//
// Rule for every type below: JSON shapes are kept as plain maps (`Map<String, dynamic>`) where the JS
// returns open objects, so a fixture compares with `==` after jsonDecode, with no field lost in mapping.

import 'dart:async';

typedef Json = Map<String, dynamic>;

// ---------------------------------------------------------------------------------------------------
// DSL compile (mihrab-core `dsl_compile`, via MihrabCore.instance.call)
// ---------------------------------------------------------------------------------------------------

/// Result of `{"action":"dsl_compile","request":{"source":..., "scope":...}}`.
class DslCompileResult {
  const DslCompileResult({required this.valid, this.errors = const [], this.raw = const {}});
  final bool valid;
  final List<DslDiagnostic> errors;
  final Json raw;

  factory DslCompileResult.fromJson(Json j) => DslCompileResult(
        valid: j['valid'] == true,
        errors: [for (final e in (j['errors'] as List? ?? const [])) DslDiagnostic.fromJson(Map<String, dynamic>.from(e as Map))],
        raw: j,
      );

  /// First diagnostic as one line, as the JS `validate()` reports it to nabra-intent.
  String? get diagnostic => errors.isEmpty ? null : errors.first.toString();
}

class DslDiagnostic {
  const DslDiagnostic({required this.line, required this.column, required this.code, required this.message});
  final int line, column;
  final String code, message;
  factory DslDiagnostic.fromJson(Json j) =>
      DslDiagnostic(line: j['line'] as int? ?? 0, column: j['column'] as int? ?? 0, code: '${j['code'] ?? ''}', message: '${j['message'] ?? ''}');
  @override
  String toString() => 'line $line:$column $message';
}

/// The check nabra-intent calls before it shows code: `validate(code) => {valid, diagnostic?}`.
typedef NabraValidate = Future<NabraValidation> Function(String code);

class NabraValidation {
  const NabraValidation(this.valid, [this.diagnostic]);
  final bool valid;
  final String? diagnostic;
  Json toJson() => {'valid': valid, if (diagnostic != null) 'diagnostic': diagnostic};
}

// ---------------------------------------------------------------------------------------------------
// Context — nabra-context.js (schema 'nabra-wird-v2'). Owner: G1.
// ---------------------------------------------------------------------------------------------------

/// The live Wird as the reader sees it (quran-reader.js createMihrabRecitation callback).
/// Indexes are global verse positions (0-based over the whole mushaf), as in the JS.
abstract class NabraReaderState {
  String get edition; // 'hafs' | 'warsh' …
  String get unit; // unit of the Wird: surah | page | rub | hizb | juz
  int get first;
  int get last;
  String get identity; // '<edition>:<unit>:<first>:<last>'
  /// Unit rows clipped to the Wird: start/end global indexes and the unit's absolute number.
  List<({int start, int end, int number})> rangeUnits(String unit);
  /// [first,last] of unit [id]; global=true counts in the whole mushaf, else among the rows touching the Wird.
  List<int>? bounds(String unit, int id, {bool global = false});
  ({int number, String name, int start, int end}) chapterAt(int index);
  int verseNumber(int index);
  String surahName(int number);
}

abstract class NabraContext {
  /// nabra-context.build(state, options). `state == null` → `{schema, available:false}`.
  /// options: listening {first,last}, editor {valid, first, last, global, diagnostic}, labels, settings.
  Json build(NabraReaderState? state, {Json options = const {}});

  /// nabra-context.query(snapshot, args). Throws [ArgumentError] with the JS message on bad args.
  Json query(Json snapshot, Json args);
}

// ---------------------------------------------------------------------------------------------------
// Deterministic intent — nabra-intent.js ('nabra-intent-1', IR 'nabra-ir-1'). Owner: G1.
// ---------------------------------------------------------------------------------------------------

class NabraIntentContext {
  const NabraIntentContext({required this.scope, required this.validate, this.pending, this.uiLanguage = 'ar'});
  final Json scope; // a nabra-wird-v2 snapshot
  final NabraValidate validate;
  final Json? pending; // `pending` of the previous clarify reply
  final String uiLanguage;
}

/// kind: 'clarify' | 'plan' | 'code' | 'invalid' | 'cancelled'. Other fields as the JS returns them
/// (lang, message, code, ir, suggestions, pending …) — kept in [raw] for parity.
class NabraReply {
  const NabraReply(this.raw);
  final Json raw;
  String get kind => raw['kind'] as String;
  String? get lang => raw['lang'] as String?;
  String? get message => raw['message'] as String?;
  String? get code => raw['code'] as String?;
  Json? get pending => raw['pending'] as Json?;
  List<dynamic> get suggestions => raw['suggestions'] as List? ?? const [];
}

abstract class NabraIntent {
  static const version = 'nabra-intent-1';
  static const irSchema = 'nabra-ir-1';

  /// null = not a recitation-code request (go on to the guard/provider path).
  Future<NabraReply?> respond(String text, NabraIntentContext ctx);
  Future<NabraReply?> fromIR(Json ir, NabraIntentContext ctx, {String lang = 'ar'});
  Future<NabraReply?> finalize(Json ir, String lang, NabraIntentContext ctx, String? unitName);
  Json? toIR(String text, Json scope);
  String normalize(String text);
  String detectLanguage(String text);
  dynamic readNumber(String text);
  dynamic resolveSurahName(String text, Json scope);
  dynamic durations(String text);
}

// ---------------------------------------------------------------------------------------------------
// Unknown surah — nabra-surah-check.js ('surah-check-2'). Owner: G1.
// ---------------------------------------------------------------------------------------------------

class QuranLimits {
  const QuranLimits({required this.juz, required this.hizb, required this.rub, required this.page, required this.surah, required this.ayahs});
  final int juz, hizb, rub, page, surah;
  final List<int> ayahs; // ayah count per surah
}

abstract class SurahCheck {
  static const version = 'surah-check-2';

  /// Returns `{reason, message, word?, number?, suggestions?}` or null when the text names no impossible surah/unit.
  /// [limits] null → Hafs.
  Json? check(String text, String lang, {QuranLimits? limits});
}

// ---------------------------------------------------------------------------------------------------
// Guards — guard-model.js + nabra-guard.js + recitation.js gates. Owner: G2. MANDATORY, never skipped.
// ---------------------------------------------------------------------------------------------------

/// `{guard:'allow'|'block'|'sanitize', why, r:{manip, topic:{…}}, top, domain?, cleanText?, dropped?, locked?}`.
class GuardDecision {
  const GuardDecision(this.raw);
  final Json raw;
  String get guard => raw['guard'] as String;
  String get why => raw['why'] as String;
  bool get blocked => guard == 'block';
  bool get locked => raw['locked'] == true;
  String? get cleanText => raw['cleanText'] as String?;
}

abstract class GuardModel {
  /// load(guard-data): lexicon + topic + manip linear models (assets/guard/guard-data.json in Flutter).
  void load(Json data);
  bool get ready;
  Json classify(String text);
  String normalize(String text);
  int fnv(String text);
  List<String> windowsOf(String text);
  List<num> lexFeatures(String text);
}

abstract class GuardSession {
  GuardDecision check(String text, {bool isExternal = false, bool sanitizeOfftopic = false});
  void reset();
}

abstract class NabraGuard {
  GuardDecision decide(String text, {bool guardOnly = false, bool sanitizeOfftopic = false});
  bool manipRule(String text);
  /// Checks a model's reply before it is shown (hidden when it breaks the rules).
  Json checkOutput(String text);
  GuardSession session(); // strikes + lock
  GuardSession chatSession(); // the one the app uses per conversation
  String reply(String lang, {bool locked = false});
}

/// recitation.js helpers the guard is wired with (helpers.json fixture).
abstract class NabraGates {
  String plainArabic(String text);
  bool religiousRequest(String text);
  String? prayerQuestionLanguage(String text);
  /// 'tajweed' | 'none' — tajweed-engine detect + the (حكم|احكام) regex, as guardKit() does.
  String tajweedDetect(String text);
}

// ---------------------------------------------------------------------------------------------------
// Providers + key vault. Owner: D1 (native side), G5 (settings UI).
// ---------------------------------------------------------------------------------------------------

class NabraChatMessage {
  const NabraChatMessage(this.role, this.content);
  final String role; // 'user' | 'assistant' (system is added by the provider layer)
  final String content;
  Json toJson() => {'role': role, 'content': content};
}

class NabraProviderConfig {
  const NabraProviderConfig({required this.id, required this.kind, required this.model, this.baseUrl, this.trusted = false});
  final String id; // provider id, also the vault key name
  final String kind;
  final String model;
  final String? baseUrl;
  final bool trusted;
  Json toJson() => {'id': id, 'kind': kind, 'model': model, if (baseUrl != null) 'baseUrl': baseUrl, 'trusted': trusted};
}

/// UI-facing provider for the chat controller, backed by [NabraProviderBackend].
abstract class NabraProvider {
  Stream<String> chat(NabraProviderConfig config, List<NabraChatMessage> messages, {List<Json> tools = const []});
  Future<void> cancel();
}

/// The real provider layer — lib/nabra/provider/nabra_providers.dart (port of nabra-mobile-assistant.js).
/// G5 uses getSettings/save/test/clearKey; D4 uses status/chat/cancel.
abstract class NabraProviderBackend {
  Future<Json> getSettings(); // {selected, skipKeyChangeConfirmation, presets, profiles}
  Future<Json> save(Json input); // {id, endpoint?, model, apiKey?, keyStorage?, clearKey?} -> getSettings()
  Future<Json> test(Json input); // -> {connected, modelFound, models}
  Future<Json> clearKey(Json input); // {id, skipConfirmation?}
  Future<Json> status(); // {available, providerId, providerLabel, model, kind, trust …}
  /// payload {messages:[{role,content}], language, maxTokens?} -> {answer, rawResponse, runtimeContext, …}.
  Future<Json> chat(Json payload);
  Future<void> cancel();
}

/// MethodChannel 'org.mihrab/nabra' — native side: android/.../NabraVault.kt (port of MihrabAssistantVaultPlugin.java).
/// Errors arrive as PlatformException.code with the Capacitor codes (UNKNOWN_PROVIDER, HTTPS_REQUIRED,
/// PRIVATE_HOST_BLOCKED, REENTER_KEY_FOR_NEW_HOST, API_KEY_REQUIRED, REDIRECT_BLOCKED, ENCRYPTION_UNAVAILABLE …).
abstract final class NabraChannel {
  static const name = 'org.mihrab/nabra';
  // vault (Android Keystore AES-GCM; the key is never returned to Dart)
  static const vaultSet = 'vaultSet'; // {providerId, origin, apiKey, storage:'session'|'persistent'} -> {hasKey, keyHint, storage, origin}
  static const vaultList = 'vaultList'; // {} -> {providerId: {hasKey, keyHint, storage, origin}}
  static const vaultHas = 'vaultHas'; // {providerId} -> bool
  static const vaultDelete = 'vaultDelete'; // {providerId}
  // transport: HTTPS only, Bearer added natively, redirects blocked, private hosts blocked
  static const vaultRequest = 'vaultRequest'; // {providerId, url, method:'GET'|'POST', body?, apiKey?} -> {status, body}
  static const providerCancel = 'providerCancel'; // {} disconnects the active request
  // Channel names used by the chat UI; routed through NabraProviderBackend.
  static const events = 'org.mihrab/nabra/stream';
  static const providerChat = 'providerChat';
  static const providerTest = 'providerTest';
  // speech: removed (user decision — the system recognizer is not used). A dictation provider may come later.
  /// Provider ids the vault accepts ('nabra' = the local model, deferred).
  static const providers = ['openai', 'openrouter', 'gemini', 'groq', 'deepseek', 'custom'];
}

/// The order every message goes through (D4), as recitation.js routeAssistantRequest. No reordering:
/// 1 tajweed engine (only when NO model is connected, and not for "/model …") / prayer path
/// → 2 surah-check (fixed answer, no guard, no history) → 3 guard (chatSession; ALWAYS, "/model" included)
/// → 4 intent (deterministic; skipped for "/model …") → 5 provider (reply passes checkOutput before it is shown).
enum NabraStage { tajweedOrPrayer, surahCheck, guard, intent, provider }

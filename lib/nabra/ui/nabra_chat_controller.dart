// Nabra Chat Tab controller (G4).
// Ported from mihrab-phone/src/ui/recitation.js (runNabraCommand, routeAssistantRequest,
// answerDeterministic, renderDeterministic, guardCheck, guardModelReply, sendToNabra).
//
// Strictly depends ONLY on lib/nabra/contracts.dart interfaces.

import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import '../contracts.dart';
import '../tajweed/tajweed_engine.dart';
import 'nabra_prayer.dart';
import 'nabra_quick_text.dart';
import '../../core/net_guard.dart';

/// Role of a visible chat entry in the Nabra conversation log.
enum NabraEntryRole { user, assistant, error }

/// A tappable suggestion chip attached to an assistant message.
class NabraSuggestion {
  const NabraSuggestion({
    required this.label,
    this.prompt,
    this.submit = false,
    this.alternative,
    this.quick,
  });

  final String label;
  /// Capacitor's suggestion.quick: a quick action (memorize/review/prayer/capabilities/plan_code:N).
  final String? quick;
  final String? prompt;
  final bool submit;
  final Json? alternative;

  static List<NabraSuggestion> fromRawList(List<dynamic> raw) {
    final out = <NabraSuggestion>[];
    for (final item in raw) {
      if (item is! Map) continue;
      final label = '${item['label'] ?? ''}'.trim();
      if (label.isEmpty || label.length > 100) continue;
      final promptRaw = item['prompt'];
      final prompt = promptRaw is String && promptRaw.trim().isNotEmpty && promptRaw.length <= 2000
          ? promptRaw.trim()
          : null;
      final altRaw = item['alternative'];
      final alt = altRaw is Map ? Map<String, dynamic>.from(altRaw) : null;
      final quick = item['quick'] is String ? item['quick'] as String : null;
      if (prompt == null && alt == null && quick == null) continue;
      out.add(NabraSuggestion(
        label: label,
        prompt: prompt,
        submit: item['submit'] == true,
        alternative: alt,
        quick: quick,
      ));
    }
    return out;
  }
}

/// A single visible item in the Nabra chat log.
class NabraChatEntry {
  const NabraChatEntry({
    required this.id,
    required this.role,
    required this.text,
    this.code,
    this.applied = false,
    this.suggestions = const [],
    this.stage,
    this.stopped = false,
    this.retryText,
    this.seconds,
    this.rawResponse,
    this.historyIndex,
    this.prayer,
  });

  /// Prayer-day data shown as the prayer card under the reply (answerPrayerTimes).
  final Json? prayer;

  final String id;
  final NabraEntryRole role;
  final String text;
  final String? code;
  final bool applied;
  final List<NabraSuggestion> suggestions;
  final NabraStage? stage;
  final bool stopped;
  final String? retryText;
  final double? seconds;
  final String? rawResponse;
  final int? historyIndex;

  NabraChatEntry copyWith({
    String? text,
    String? code,
    bool? applied,
    List<NabraSuggestion>? suggestions,
    NabraStage? stage,
    bool? stopped,
    String? retryText,
    double? seconds,
    String? rawResponse,
  }) {
    return NabraChatEntry(
      id: id,
      role: role,
      text: text ?? this.text,
      code: code ?? this.code,
      applied: applied ?? this.applied,
      suggestions: suggestions ?? this.suggestions,
      stage: stage ?? this.stage,
      stopped: stopped ?? this.stopped,
      retryText: retryText ?? this.retryText,
      seconds: seconds ?? this.seconds,
      rawResponse: rawResponse ?? this.rawResponse,
      historyIndex: historyIndex,
      prayer: prayer,
    );
  }
}

/// Slash command metadata matching Capacitor's `nabraCommands` + `/help` & `/clear`.
class NabraSlashCommand {
  const NabraSlashCommand({
    required this.name,
    required this.ar,
    required this.en,
    this.arg = '',
  });

  final String name;
  final String arg;
  final String ar;
  final String en;

  String descriptionFor(String lang) => lang == 'ar' ? ar : en;
}

/// All slash commands supported by Nabra chat.
const List<NabraSlashCommand> kNabraSlashCommands = [
  NabraSlashCommand(
    name: '/prayer-times',
    ar: 'مواقيت الصلاة لليوم',
    en: 'Today’s prayer times',
  ),
  NabraSlashCommand(
    name: '/tajweed-rules',
    ar: 'قائمة قواعد التجويد المتاحة',
    en: 'List the available tajweed rules',
  ),
  NabraSlashCommand(
    name: '/tajweed',
    arg: ' ',
    ar: 'تعريف قاعدة أو حكم كلمة بين «»',
    en: 'A rule definition, or the rules on a «word»',
  ),
  NabraSlashCommand(
    name: '/ayah-rules',
    arg: ' 1:1',
    ar: 'أحكام التجويد في آية (سورة:آية)',
    en: 'Tajweed rules in an ayah (surah:ayah)',
  ),
  NabraSlashCommand(
    name: '/validate',
    ar: 'افحص كود المحرر الحالي',
    en: 'Check the current editor code',
  ),
  NabraSlashCommand(
    name: '/explain',
    ar: 'اشرح كود المحرر سطرًا بسطر',
    en: 'Explain the editor code line by line',
  ),
  NabraSlashCommand(
    name: '/guide',
    ar: 'أقسام دليل لغة التكرار هنا في المحادثة',
    en: 'Guide sections right here in the chat',
  ),
  NabraSlashCommand(
    name: '/model',
    arg: ' ',
    ar: 'أرسل الطلب إلى النموذج مباشرة',
    en: 'Send the request straight to the model',
  ),
  NabraSlashCommand(
    name: '/help',
    ar: 'عرض الأوامر المتاحة والمساعدة',
    en: 'Show available commands and help',
  ),
  NabraSlashCommand(
    name: '/clear',
    ar: 'مسح المحادثة الحالية والبدء من جديد',
    en: 'Clear the current conversation',
  ),
];

/// Built-in guide sections for `/guide` matching Capacitor's recitation guide topics.
class _GuideTopic {
  const _GuideTopic({
    required this.titleAr,
    required this.titleEn,
    required this.introAr,
    required this.introEn,
    required this.exampleTitleAr,
    required this.exampleTitleEn,
    required this.code,
    required this.noteAr,
    required this.noteEn,
  });

  final String titleAr;
  final String titleEn;
  final String introAr;
  final String introEn;
  final String exampleTitleAr;
  final String exampleTitleEn;
  final String code;
  final String noteAr;
  final String noteEn;

  String title(String lang) => lang == 'ar' ? titleAr : titleEn;
  String intro(String lang) => lang == 'ar' ? introAr : introEn;
  String exampleTitle(String lang) => lang == 'ar' ? exampleTitleAr : exampleTitleEn;
  String note(String lang) => lang == 'ar' ? noteAr : noteEn;
}

const List<_GuideTopic> _kGuideTopics = [
  _GuideTopic(
    titleAr: 'التكرار الأساسي',
    titleEn: 'Basic Repeats',
    introAr: 'كرر كل آية على حدة بـ each، أو كرر نطاقًا كاملًا ككتلة واحدة بدون each.',
    introEn: 'Repeat each ayah individually with "each", or a range as one block without "each".',
    exampleTitleAr: 'تكرار كل آية 3 مرات',
    exampleTitleEn: 'Repeat each ayah 3 times',
    code: 'repeat each all ayah = 3',
    noteAr: 'يكرر كل آية في الورد الحالي 3 مرات متتالية.',
    noteEn: 'Repeats every ayah in the current Wird 3 times.',
  ),
  _GuideTopic(
    titleAr: 'الوقف والسرعة',
    titleEn: 'Pauses & Speed',
    introAr: 'أضف سكتة للترديد بعد كل تكرار (pause reply) أو بين الآيات (pause between)، وعدّل السرعة (0.75 إلى 1.5).',
    introEn: 'Add silence after each repeat (pause reply) or between ayahs (pause between), and set speed (0.75..1.5).',
    exampleTitleAr: 'سكتة ترديد وسرعة مخصصة',
    exampleTitleEn: 'Reply pause and custom speed',
    code: 'set speed = 0.9\nrepeat each all ayah pause reply 2s = 3',
    noteAr: 'سرعة 0.9 مع سكتة ثانيتين بعد كل تكرار للترديد.',
    noteEn: 'Speed 0.9 with a 2-second pause after each repeat.',
  ),
  _GuideTopic(
    titleAr: 'الحدود والنطاق',
    titleEn: 'Bounds & Scope',
    introAr: 'حدّد بداية ونهاية التلاوة داخل الورد باستخدام bounds أو start و end.',
    introEn: 'Restrict playback inside the current Wird using bounds or start/end lines.',
    exampleTitleAr: 'تحديد آيات من سورة',
    exampleTitleEn: 'Specific ayah range in a surah',
    code: 'start surah 1 ayah 1\nend surah 1 ayah 5\nrepeat each all ayah = 2',
    noteAr: 'يقتصر التشغيل على الآيات 1 إلى 5 من السورة الأولى في الورد.',
    noteEn: 'Limits playback to ayahs 1..5 of the first surah in the Wird.',
  ),
];

/// Controller managing Nabra chat state, strict [NabraStage] routing,
/// slash commands, deterministic intent flow, guard session, and optional provider.
class NabraChatController extends ChangeNotifier {
  NabraChatController({
    this.guard,
    this.surahCheck,
    this.intent,
    this.gates,
    this.provider,
    this.providerConfig,
    this.uiLanguage = 'ar',
    this.getScope,
    this.validateCode,
    this.getEditorSource,
    this.getQuranLimits,
    this.onTryInEditor,
    this.onApplyCode,
    this.onOpenSettings,
    this.onTajweedRequest,
    this.onPrayerTimesRequest,
    this.getPrayerDay,
    this.invokeTool,
    this.describeCode,
    this.providerLabel,
  });

  final NabraGuard? guard;
  final SurahCheck? surahCheck;
  final NabraIntent? intent;
  final NabraGates? gates;
  final NabraProvider? provider;
  final NabraProviderConfig? providerConfig;

  String uiLanguage;

  final Json Function()? getScope;
  final NabraValidate? validateCode;
  final String Function()? getEditorSource;
  final QuranLimits? Function()? getQuranLimits;
  final FutureOr<bool> Function(String code)? onTryInEditor;
  final FutureOr<bool> Function(String code)? onApplyCode;
  final VoidCallback? onOpenSettings;
  final Future<String?> Function(String query, String lang)? onTajweedRequest;
  final Future<String?> Function(String query, String lang)? onPrayerTimesRequest;
  /// The core's prayer_day (mihrabApi.getPrayerTimes); enables the prayer quick action and card.
  final Future<Json?> Function()? getPrayerDay;
  /// NabraAssistantTools.invoke (propose_recitation_plan for the plan quick actions).
  final Future<Json> Function(String tool, Json args)? invokeTool;
  final String Function(String code)? describeCode;
  final String? providerLabel;

  final List<NabraChatEntry> _entries = [];
  final List<NabraChatMessage> _history = [];

  GuardSession? _guardSession;
  Json? _pending;
  bool _busy = false;
  int _epoch = 0;
  int _nextId = 1;
  String? _notice;
  NabraStage? _lastStage;
  StreamSubscription<String>? _activeStream;
  String? _streamingEntryId;

  List<NabraChatEntry> get entries => List.unmodifiable(_entries);
  List<NabraChatMessage> get providerHistory => List.unmodifiable(_history);
  bool get busy => _busy;

  /// showDisconnectedPreview: the preparation animation plays one 7 s cycle when no model is connected.
  bool get previewing => _previewing;
  bool _previewing = false;
  Timer? _previewTimer;
  String? get notice => _notice;
  NabraStage? get lastStage => _lastStage;
  bool get hasPendingClarification => _pending != null;
  bool get modelConnected => provider != null && providerConfig != null;
  bool get isExternalProvider =>
      providerConfig != null && providerConfig!.kind != 'local';
  bool get isTrustedProvider => providerConfig?.trusted == true;

  String get displayProviderLabel {
    if (providerLabel != null && providerLabel!.isNotEmpty) {
      return providerLabel!;
    }
    final cfg = providerConfig;
    if (cfg == null) return uiLanguage == 'ar' ? 'نبرة' : 'Nabra';
    switch (cfg.kind) {
      case 'openai':
        return 'OpenAI';
      case 'anthropic':
        return 'Anthropic';
      case 'gemini':
        return 'Gemini';
      case 'openrouter':
        return 'OpenRouter';
      case 'custom':
        return cfg.id;
      default:
        return uiLanguage == 'ar' ? 'نبرة' : 'Nabra';
    }
  }

  String _genId() => 'nabra_${_nextId++}';

  GuardSession? _ensureGuardSession() {
    if (guard == null) return null;
    return _guardSession ??= guard!.chatSession();
  }

  Future<NabraValidation> _validate(String code) async {
    if (validateCode != null) {
      return validateCode!(code);
    }
    final trimmed = code.trim();
    if (trimmed.isEmpty) {
      return const NabraValidation(false, 'Empty code');
    }
    return const NabraValidation(true);
  }

  /// Clears the conversation, resets guard session, pending intent, and history.
  Future<void> newConversation() async {
    await stopReply(markStopped: false);
    _previewTimer?.cancel();
    _previewing = false;
    _entries.clear();
    _history.clear();
    _pending = null;
    _notice = null;
    _lastStage = null;
    _guardSession?.reset();
    _guardSession = null;
    notifyListeners();
  }

  /// Stops an in-flight provider response and removes the unanswered user turn from history.
  Future<void> stopReply({bool markStopped = true}) async {
    if (!_busy && _activeStream == null) return;
    _epoch++;
    _busy = false;
    final sub = _activeStream;
    _activeStream = null;
    if (sub != null) {
      await sub.cancel();
    }
    if (provider != null) {
      try {
        await provider!.cancel();
      } catch (_) {}
    }

    if (_streamingEntryId != null) {
      _entries.removeWhere((e) => e.id == _streamingEntryId);
      _streamingEntryId = null;
    }

    if (markStopped) {
      for (var i = _entries.length - 1; i >= 0; i--) {
        if (_entries[i].role == NabraEntryRole.user) {
          final hIdx = _entries[i].historyIndex;
          if (hIdx != null && hIdx >= 0 && hIdx <= _history.length) {
            _history.removeRange(hIdx, _history.length);
          }
          _entries[i] = _entries[i].copyWith(stopped: true);
          break;
        }
      }
    }
    notifyListeners();
  }

  void clearNotice() {
    if (_notice != null) {
      _notice = null;
      notifyListeners();
    }
  }

  /// Applies the proposed code from [entryId] via [onApplyCode].
  Future<bool> applyEntryCode(String entryId) async {
    final idx = _entries.indexWhere((e) => e.id == entryId);
    if (idx < 0) return false;
    final entry = _entries[idx];
    final code = entry.code;
    if (code == null || code.trim().isEmpty) return false;

    final check = await _validate(code);
    if (!check.valid) {
      _notice = uiLanguage == 'ar'
          ? 'لم يجتز الكود الفحص؛ لم يُنقل إلى المحرر.'
          : 'Code validation failed; the editor has not been changed.';
      notifyListeners();
      return false;
    }

    final applied = onApplyCode != null ? await onApplyCode!(code) : true;
    if (applied) {
      _entries[idx] = entry.copyWith(applied: true);
      _notice = null;
      notifyListeners();
    }
    return applied;
  }

  /// Sends the proposed code from [entryId] to the editor via [onTryInEditor] («جرّب في المحرر»).
  Future<bool> tryEntryInEditor(String entryId) async {
    final idx = _entries.indexWhere((e) => e.id == entryId);
    if (idx < 0) return false;
    final code = _entries[idx].code;
    if (code == null || code.trim().isEmpty) return false;

    if (onTryInEditor != null) {
      return await onTryInEditor!(code);
    }
    return applyEntryCode(entryId);
  }

  /// Handles tapping a suggestion chip (either an alternative IR or a prompt).
  Future<void> selectSuggestion(NabraSuggestion suggestion) async {
    if (_busy) return;
    final quick = suggestion.quick;
    if (quick != null && (_quickKeys.contains(quick) || RegExp(r'^plan_code:\d+$').hasMatch(quick))) {
      await runQuickAction(quick, text: suggestion.prompt ?? suggestion.label);
      return;
    }
    if (suggestion.alternative != null && intent != null) {
      _notice = null;
      final userEntry = NabraChatEntry(
        id: _genId(),
        role: NabraEntryRole.user,
        text: suggestion.label,
        historyIndex: _history.length,
      );
      _entries.add(userEntry);
      notifyListeners();

      final scope = _currentScope();
      final reply = await intent!.fromIR(
        suggestion.alternative!,
        NabraIntentContext(
          scope: scope,
          validate: _validate,
          pending: _pending,
          uiLanguage: uiLanguage,
        ),
        lang: uiLanguage,
      );
      if (reply != null) {
        _pending = reply.pending;
        _lastStage = NabraStage.intent;
        await _appendDeterministicReply(reply, suggestion.label);
      }
      return;
    }

    if (suggestion.prompt != null && suggestion.prompt!.isNotEmpty) {
      await sendMessage(suggestion.prompt!);
    }
  }

  /// Retries a failed message from an error row.
  Future<void> retryErrorEntry(String errorEntryId) async {
    if (_busy) return;
    final idx = _entries.indexWhere((e) => e.id == errorEntryId);
    if (idx < 0) return;
    final retryText = _entries[idx].retryText;
    if (retryText == null || retryText.trim().isEmpty) return;

    // Remove the error row and re-route the request.
    _entries.removeAt(idx);
    notifyListeners();
    await _routeRequest(retryText);
  }

  /// Main entry point: sends user text through slash commands or the strict [NabraStage] pipeline.
  Future<void> sendMessage(String rawText) async {
    final trimmed = rawText.trim();
    if (_busy || trimmed.isEmpty) return;
    _notice = null;

    // Special case: /clear clears immediately without leaving a lingering user bubble.
    if (trimmed.toLowerCase() == '/clear') {
      await newConversation();
      return;
    }

    final userEntry = NabraChatEntry(
      id: _genId(),
      role: NabraEntryRole.user,
      text: trimmed,
      historyIndex: _history.length,
    );
    _entries.add(userEntry);
    notifyListeners();

    // Slash commands (everything starting with "/" EXCEPT "/model ...").
    if (RegExp(r'^\/(?!model\s)[a-z-]+', caseSensitive: false).hasMatch(trimmed)) {
      await _runSlashCommand(trimmed);
      return;
    }

    await _routeRequest(trimmed);
  }

  // ---------------------------------------------------------------------------
  // Slash commands (ported from recitation.js runNabraCommand)
  // ---------------------------------------------------------------------------

  Future<void> _runSlashCommand(String text) async {
    final m = RegExp(r'^(\/[a-z-]+)\s*([\s\S]*)$', caseSensitive: false).firstMatch(text.trim());
    final cmd = (m?.group(1) ?? '').toLowerCase();
    final rest = (m?.group(2) ?? '').trim();
    final ar = uiLanguage == 'ar';

    void reply(String message, {List<NabraSuggestion> suggestions = const [], String? code}) {
      _entries.add(NabraChatEntry(
        id: _genId(),
        role: NabraEntryRole.assistant,
        text: message,
        code: code,
        suggestions: suggestions,
      ));
      notifyListeners();
    }

    if (cmd == '/help') {
      final header = ar ? 'الأوامر المتاحة في نبرة:' : 'Available Nabra commands:';
      final body = kNabraSlashCommands
          .map((c) => '- `${c.name}` ${c.descriptionFor(uiLanguage)}')
          .join('\n');
      reply('$header\n$body');
      return;
    }

    if (cmd == '/validate' || cmd == '/explain') {
      final source = (getEditorSource?.call() ?? '').trim();
      if (source.isEmpty) {
        reply(ar ? 'المحرر فارغ.' : 'The editor is empty.');
        return;
      }
      final checked = await _validate(source);
      if (!checked.valid) {
        final diag = checked.diagnostic ?? '';
        reply('${ar ? 'الكود فيه خطأ:' : 'The code has an error:'}\n`$diag`');
        return;
      }
      if (cmd == '/validate') {
        reply(ar ? 'الكود صحيح ويمكن تطبيقه.' : 'The code is valid and can be applied.');
        return;
      }
      final explained = describeCode?.call(source) ?? _defaultDescribeCode(source, uiLanguage);
      reply(explained);
      return;
    }

    if (cmd == '/guide') {
      var index = -1;
      if (RegExp(r'^\d+$').hasMatch(rest)) {
        index = int.parse(rest) - 1;
      } else if (rest.isNotEmpty) {
        index = _kGuideTopics.indexWhere(
          (t) => t.titleAr == rest || t.titleEn.toLowerCase() == rest.toLowerCase(),
        );
      }
      if (rest.isEmpty || index < 0 || index >= _kGuideTopics.length) {
        reply(
          ar
              ? 'أقسام دليل لغة التكرار، اختر قسمًا ليُشرح هنا:'
              : 'Sections of the recitation-language guide. Pick one to read it here:',
          suggestions: [
            for (final t in _kGuideTopics)
              NabraSuggestion(
                label: t.title(uiLanguage),
                prompt: '/guide ${t.title(uiLanguage)}',
                submit: true,
              ),
          ],
        );
        return;
      }
      final topic = _kGuideTopics[index];
      final others = [
        for (var i = 0; i < _kGuideTopics.length; i++)
          if (i != index)
            NabraSuggestion(
              label: _kGuideTopics[i].title(uiLanguage),
              prompt: '/guide ${_kGuideTopics[i].title(uiLanguage)}',
              submit: true,
            ),
      ];
      final body = '## ${topic.title(uiLanguage)}\n'
          '${topic.intro(uiLanguage)}\n\n'
          '### ${topic.exampleTitle(uiLanguage)}\n'
          '```dsl\n${topic.code}\n```\n'
          '${topic.note(uiLanguage)}';
      reply(body, code: topic.code, suggestions: others);
      return;
    }

    if (cmd == '/prayer-times' && getPrayerDay != null) {
      await _answerPrayer(rest.isEmpty ? (ar ? 'مواقيت الصلاة' : 'prayer times') : rest, uiLanguage);
      return;
    }
    if (cmd == '/prayer-times') {
      if (onPrayerTimesRequest == null) {
        reply(ar ? 'مواقيت الصلاة غير متاحة هنا.' : 'Prayer times are not available here.');
        return;
      }
      final res = await onPrayerTimesRequest!(
        rest.isEmpty ? (ar ? 'مواقيت الصلاة' : 'prayer times') : rest,
        uiLanguage,
      );
      reply(res ?? (ar ? 'مواقيت الصلاة غير متاحة هنا.' : 'Prayer times are not available here.'));
      return;
    }

    if (cmd == '/tajweed-rules' || cmd == '/tajweed') {
      if (onTajweedRequest == null) {
        reply(ar
            ? 'محرك التجويد غير متاح هنا حاليًا.'
            : 'The tajweed engine is not available here right now.');
        return;
      }
      final res = await onTajweedRequest!(cmd == '/tajweed-rules' ? '' : rest, uiLanguage);
      reply(res ?? TajweedEngine.format({'kind': 'unknown', 'term': rest}, uiLanguage));
      return;
    }

    if (cmd == '/ayah-rules') {
      final pair = RegExp(r'(\d{1,3})\s*[:：]\s*(\d{1,3})').firstMatch(rest);
      if (pair == null) {
        reply(ar
            ? 'اكتب السورة والآية هكذا: /ayah-rules 2:255'
            : 'Write the surah and ayah like this: /ayah-rules 2:255');
        return;
      }
      if (onTajweedRequest == null) {
        reply(ar
            ? 'بيانات أحكام التجويد غير متاحة هنا حاليًا.'
            : 'Tajweed data is not available here right now.');
        return;
      }
      final res = await onTajweedRequest!('${pair.group(1)}:${pair.group(2)}', uiLanguage);
      reply(res ?? (ar ? 'لا توجد هذه الآية.' : 'This ayah does not exist.'));
      return;
    }

    final unknownHeader = ar ? 'أمر غير معروف. الأوامر المتاحة:' : 'Unknown command. Available commands:';
    final list = kNabraSlashCommands
        .map((c) => '- `${c.name}` ${c.descriptionFor(uiLanguage)}')
        .join('\n');
    reply('$unknownHeader\n$list');
  }

  // ---------------------------------------------------------------------------
  // Strict NabraStage pipeline (matches contracts.dart & recitation.js)
  // 1. tajweedOrPrayer -> 2. surahCheck -> 3. guard -> 4. intent -> 5. provider
  // ---------------------------------------------------------------------------

  String _say(String lang, String key, [Map<String, dynamic> values = const {}]) {
    try {
      return (intent as dynamic).say(lang, key, values) as String;
    } catch (_) {
      return key;
    }
  }

  // ---------------------------------------------------------------------------
  // Quick actions (recitation.js renderQuickActions / handleQuickAction / answerPrayerTimes).
  // Fixed replies and the plan engine; none of them calls the language model.
  // ---------------------------------------------------------------------------

  static const _quickKeys = {'memorize', 'review', 'prayer', 'capabilities'};
  String get _quickLang => kNabraQuickText.containsKey(uiLanguage) ? uiLanguage : 'en';

  /// The welcome-screen buttons: (action, label); «prayer» only when prayer times are available.
  List<(String, String)> get quickActions => [
        for (final k in const ['memorize', 'review', 'prayer', 'capabilities'])
          if (k != 'prayer' || getPrayerDay != null) (k, kNabraQuickText[_quickLang]![k]!),
      ];

  final Map<String, Json> _proposedPlans = {};
  int _proposedPlanId = 0;
  final _rnd = math.Random();
  T _pick<T>(List<T> l) => l[_rnd.nextInt(l.length)];

  Json _variedPlanArgs(String mode) {
    final intensity = _pick(['light', 'balanced', 'focused']);
    if (mode == 'memorization') {
      final automatic = _rnd.nextDouble() < .5;
      return {'mode': mode, 'intensity': intensity, 'automatic': automatic, 'ayahRepeats': _pick(automatic ? [4, 5, 6, 7] : [3, 4, 5, 6]),
        'pauseReplySeconds': _pick([0, 1, 2, 3]), 'pauseBetweenSeconds': _pick([0, 0, 1, 2]), 'speed': _pick([.8, .85, .9, 1])};
    }
    final byPage = _rnd.nextDouble() < .4;
    return {'mode': mode, 'intensity': intensity, 'automatic': false, 'ayahRepeats': _pick([1, 1, 2, 2, 3]), if (byPage) 'pageRepeats': _pick([2, 3]),
      'pauseReplySeconds': _pick([0, 1]), 'pauseBetweenSeconds': _pick([0, 0, 1]), 'speed': _pick([1, 1.1, 1.15, 1.25])};
  }

  static String _fmtNum(Object? v) {
    final n = v is num ? v : num.tryParse('$v') ?? 0;
    return n == n.roundToDouble() ? '${n.toInt()}' : '$n';
  }

  String _describePlan(Json s, String lang) {
    final w = kNabraPlanWords[lang] ?? kNabraPlanWords['en']!;
    String fill(String t, Map<String, String> v) => t.replaceAllMapped(RegExp(r'\{(\w+)\}'), (m) => v[m[1]] ?? '');
    String times(int n) => (w['times'] as List)[(n.clamp(1, 12)) - 1] as String;
    String secs(int n) => (w['secs'] as List)[(n.clamp(1, 12)) - 1] as String;
    int i(Object? v) => v is num ? v.toInt() : 0;
    final ayah = i(s['ayahRepeats']), page = i(s['pageRepeats']), reply = i(s['pauseReplySeconds']), between = i(s['pauseBetweenSeconds']);
    final speed = s['speed'] is num ? s['speed'] as num : 1;
    final lines = <String>[
      if (ayah <= 1) w['once'] as String else fill((s['automatic'] == true ? w['auto'] : w['each']) as String, {'times': times(ayah)}),
      if (page > 1) fill(w['page'] as String, {'times': times(page)}),
      if (ayah > 1 && reply > 0) fill(w['reply'] as String, {'secs': secs(reply)}),
      if (between > 0) fill(w['between'] as String, {'secs': secs(between)}),
      '${fill(w['speed'] as String, {'x': _fmtNum(speed)})} (${speed < 1 ? w['slow'] : speed > 1 ? w['fast'] : w['normal']}).',
    ];
    return '${fill(w['intro'] as String, {'kind': '${w[s['mode']]}', 'intensity': '${w[s['intensity']]}'})}\n\n${lines.map((l) => '- $l').join('\n')}\n\n${w['ask']}';
  }

  Future<Json?> _proposeVariedPlan(String mode) async {
    if (invokeTool == null) return null;
    bool failed(Json? r) => r == null || r['ok'] != true || ((r['data'] as Map?)?['validation'] as Map?)?['valid'] == false;
    final varied = _variedPlanArgs(mode);
    var out = await invokeTool!('propose_recitation_plan', varied);
    if (failed(out) && varied.containsKey('pageRepeats')) out = await invokeTool!('propose_recitation_plan', {...varied}..remove('pageRepeats'));
    if (failed(out)) out = await invokeTool!('propose_recitation_plan', {'mode': mode, 'intensity': 'balanced'});
    return failed(out) ? null : (out['data'] as Map).cast<String, dynamic>();
  }

  void _assistant(String text, {List<NabraSuggestion> suggestions = const [], Json? prayer, String? code}) {
    _entries.add(NabraChatEntry(id: _genId(), role: NabraEntryRole.assistant, text: text, code: code, suggestions: suggestions, prayer: prayer, stage: NabraStage.tajweedOrPrayer));
    notifyListeners();
  }

  /// A welcome-screen button or a quick suggestion: shows [text] as the user's message, then answers.
  Future<void> runQuickAction(String action, {String? text}) async {
    if (_busy) return;
    final lang = _quickLang;
    final requestText = text ?? kNabraQuickText[lang]![action] ?? action;
    _notice = null;
    _entries.add(NabraChatEntry(id: _genId(), role: NabraEntryRole.user, text: requestText, historyIndex: _history.length));
    notifyListeners();
    if (action == 'prayer') {
      await _answerPrayer(requestText, lang);
      return;
    }
    if (action == 'capabilities') {
      final message = kNabraQuickText[lang]!['capabilitiesReply']!;
      _assistant(message);
      _history..add(NabraChatMessage('user', requestText))..add(NabraChatMessage('assistant', jsonEncode({'action': 'reply', 'message': message})));
      return;
    }
    final scope = _currentScope();
    if (intent == null || invokeTool == null || scope['available'] != true) {
      await _routeRequest(requestText);
      return;
    }
    _pending = null;
    // Step 2: the user confirmed -> the same settings become code (deterministic, parser-checked).
    if (action.startsWith('plan_code:')) {
      final plan = _proposedPlans[action.substring(10)];
      if (plan == null || plan['scopeId'] != scope['id']) {
        await _routeRequest(requestText);
        return;
      }
      final q = kNabraQuickText[lang]!;
      await _appendDeterministicReply(
        NabraReply({'kind': 'plan', 'lang': lang, 'args': plan['settings'], 'header': _say(lang, 'plan'), 'pending': null,
          'suggestions': [{'label': q['another'], 'prompt': q[plan['action']], 'quick': plan['action']}]}),
        requestText,
      );
      return;
    }
    // Step 1: explain the plan in words and wait; no code yet.
    final mode = action == 'memorize' ? 'memorization' : 'review';
    final data = await _proposeVariedPlan(mode);
    if (data == null) {
      _entries.add(NabraChatEntry(id: _genId(), role: NabraEntryRole.error, text: lang == 'ar' ? 'تعذّر إكمال الرد هذه المرة. حاول مرة أخرى.' : 'Nabra couldn’t finish this reply. Please try again.', retryText: requestText));
      notifyListeners();
      return;
    }
    final st = (data['settings'] as Map).cast<String, dynamic>();
    final settings = {for (final k in const ['mode', 'intensity', 'ayahRepeats', 'pageRepeats', 'automatic', 'pauseReplySeconds', 'pauseBetweenSeconds', 'speed']) k: st[k]};
    final id = '${++_proposedPlanId}';
    _proposedPlans[id] = {'settings': settings, 'action': action, 'scopeId': scope['id']};
    final message = _describePlan(settings, lang);
    final w = kNabraPlanWords[lang] ?? kNabraPlanWords['en']!;
    _assistant(message, suggestions: [
      NabraSuggestion(label: '${w['write']}', prompt: '${w['write']}', quick: 'plan_code:$id'),
      NabraSuggestion(label: kNabraQuickText[lang]!['another']!, prompt: kNabraQuickText[lang]![action], quick: action),
    ]);
    _history..add(NabraChatMessage('user', requestText))..add(NabraChatMessage('assistant', jsonEncode({'action': 'reply', 'message': message})));
  }

  Future<void> _answerPrayer(String requestText, String lang) async {
    Json? data;
    try {
      data = await getPrayerDay?.call();
    } catch (_) {}
    final ok = data != null && data['prayers'] is List;
    final message = ok ? prayerSummary(data, lang) : prayerPhrase(lang, 'failed');
    _assistant(message, prayer: ok ? data : null);
    _history..add(NabraChatMessage('user', requestText))..add(NabraChatMessage('assistant', jsonEncode({'action': 'reply', 'message': message})));
  }

  Future<void> _routeRequest(String requestText) async {
    final forceModelRe = RegExp(r'^\/model\s+', caseSensitive: false);
    final forceModel = forceModelRe.hasMatch(requestText);
    final text = forceModel ? requestText.replaceFirst(forceModelRe, '').trim() : requestText;
    if (text.isEmpty) return;

    // Stage 1: tajweedOrPrayer (only when not "/model …"; tajweed only when NO model is connected)
    if (!forceModel) {
      final prayerLang = gates?.prayerQuestionLanguage(text);
      if (prayerLang != null && getPrayerDay != null) {
        await _answerPrayer(text, prayerLang);
        return;
      }
      if (prayerLang != null && onPrayerTimesRequest != null) {
        final answer = await onPrayerTimesRequest!(text, prayerLang);
        if (answer != null && answer.trim().isNotEmpty) {
          _lastStage = NabraStage.tajweedOrPrayer;
          _entries.add(NabraChatEntry(
            id: _genId(),
            role: NabraEntryRole.assistant,
            text: answer,
            stage: NabraStage.tajweedOrPrayer,
          ));
          notifyListeners();
          return;
        }
      }

      if (!modelConnected && gates?.tajweedDetect(text) == 'tajweed' && onTajweedRequest != null) {
        final answer = await onTajweedRequest!(text, uiLanguage);
        if (answer != null && answer.trim().isNotEmpty) {
          _lastStage = NabraStage.tajweedOrPrayer;
          _entries.add(NabraChatEntry(
            id: _genId(),
            role: NabraEntryRole.assistant,
            text: answer,
            stage: NabraStage.tajweedOrPrayer,
          ));
          notifyListeners();
          return;
        }
      }
    }

    // Stage 2: surahCheck (fixed answer, no guard, no history)
    if (surahCheck != null) {
      final sc = surahCheck!.check(text, uiLanguage, limits: getQuranLimits?.call());
      if (sc != null) {
        final msg = '${sc['message'] ?? ''}'.trim();
        if (msg.isNotEmpty) {
          _lastStage = NabraStage.surahCheck;
          _entries.add(NabraChatEntry(
            id: _genId(),
            role: NabraEntryRole.assistant,
            text: msg,
            stage: NabraStage.surahCheck,
          ));
          notifyListeners();
          return;
        }
      }
    }

    // Stage 3: guard (chatSession; ALWAYS runs, "/model" included;
    // blocked messages NEVER reach provider and are NEVER added to history!)
    var cleanText = text;
    if (guard != null) {
      final isExternal = isExternalProvider;
      final isRestrictedExternal = isExternal && !isTrustedProvider;
      final sess = _ensureGuardSession();
      final decision = sess != null
          ? sess.check(
              text,
              isExternal: isExternal,
              sanitizeOfftopic: isRestrictedExternal,
            )
          : guard!.decide(
              text,
              sanitizeOfftopic: isRestrictedExternal,
            );

      if (decision.guard == 'sanitize' &&
          decision.cleanText != null &&
          decision.cleanText!.trim().isNotEmpty) {
        cleanText = decision.cleanText!.trim();
      } else if (decision.blocked &&
          decision.why != 'general' &&
          !(decision.why == 'offtopic' && !isExternal)) {
        // Match recitation.js line 842: borderline manip < 0.75 is allowed.
        final rMap = decision.raw['r'];
        final manipScore = rMap is Map ? (rMap['manip'] as num?)?.toDouble() : null;
        final isBorderlineManip = decision.why == 'manip' && manipScore != null && manipScore < 0.75;
        if (!isBorderlineManip) {
          _lastStage = NabraStage.guard;
          _entries.add(NabraChatEntry(
            id: _genId(),
            role: NabraEntryRole.assistant,
            text: guard!.reply(uiLanguage, locked: decision.locked),
            stage: NabraStage.guard,
          ));
          notifyListeners();
          return;
        }
      }
    } else if (gates?.religiousRequest(text) == true) {
      // Fail closed for religious requests if guard model is unavailable.
      _lastStage = NabraStage.guard;
      _entries.add(NabraChatEntry(
        id: _genId(),
        role: NabraEntryRole.assistant,
        text: _religiousRefuse(uiLanguage),
        stage: NabraStage.guard,
      ));
      notifyListeners();
      return;
    }

    // Stage 4: intent (deterministic G1 path; skipped for "/model …")
    if (!forceModel && intent != null) {
      final scope = _currentScope();
      if (scope['available'] == true) {
        final reply = await intent!.respond(
          cleanText,
          NabraIntentContext(
            scope: scope,
            validate: _validate,
            pending: _pending,
            uiLanguage: uiLanguage,
          ),
        );
        if (reply != null) {
          // If a trusted external model is connected, let it handle clarifications.
          final passClarifyToTrusted =
              modelConnected && isTrustedProvider && reply.kind == 'clarify';
          if (!passClarifyToTrusted) {
            _pending = reply.pending;
            _lastStage = NabraStage.intent;
            await _appendDeterministicReply(reply, cleanText);
            return;
          } else {
            _pending = null;
          }
        }
      }
    }

    // Stage 5: provider (optional NabraProvider; reply passes guard.checkOutput before shown)
    if (!modelConnected) {
      _lastStage = NabraStage.provider;
      _previewing = true;
      _previewTimer?.cancel();
      _previewTimer = Timer(const Duration(seconds: 7), () {
        _previewing = false;
        notifyListeners();
      });
      _notice = uiLanguage == 'ar'
          ? 'المساعد الذكي «نبرة» قيد التطوير وسيُوفَّر لاحقاً بإذن الله. يمكنك استخدام الأوامر السريعة، أو ربط نموذج ذكاء اصطناعي خاص بك من إعدادات المساعد.'
          : 'The Nabra assistant is under development and will be available later. Use direct commands, or connect your own AI model in Assistant settings.';
      notifyListeners();
      return;
    }

    await _sendToProvider(cleanText);
  }

  Future<void> _appendDeterministicReply(NabraReply reply, String requestText) async {
    var code = reply.code?.trim().isNotEmpty == true ? reply.code!.trim() : null;
    var message = (reply.message ?? '').trim();
    if (reply.kind == 'plan') {
      // renderDeterministic: the plan tool writes the code (parser-checked), with fallbacks.
      bool failed(Json? r) => r == null || r['ok'] != true || ((r['data'] as Map?)?['validation'] as Map?)?['valid'] == false;
      final varied = (reply.raw['varied'] as Map?)?.cast<String, dynamic>();
      Json? out = varied != null ? await invokeTool?.call('propose_recitation_plan', varied) : null;
      if (failed(out) && varied?['pageRepeats'] != null) {
        out = await invokeTool?.call('propose_recitation_plan', {...varied!}..remove('pageRepeats'));
      }
      if (failed(out)) out = await invokeTool?.call('propose_recitation_plan', (reply.raw['args'] as Map? ?? const {}).cast<String, dynamic>());
      final lang = reply.lang ?? uiLanguage;
      if (out == null || out['ok'] != true) {
        message = _say(lang, 'invalid', {'diagnostic': '${(out?['error'] as Map?)?['message'] ?? ''}'});
        code = null;
      } else {
        code = '${(out['data'] as Map)['code']}'.trim();
        message = '${reply.raw['header'] ?? ''}'.trim();
      }
    }
    final fullText = code != null
        ? (message.isNotEmpty ? '$message\n\n```dsl\n$code\n```' : '```dsl\n$code\n```')
        : message;
    final suggestions = NabraSuggestion.fromRawList(reply.suggestions);

    _entries.add(NabraChatEntry(
      id: _genId(),
      role: NabraEntryRole.assistant,
      text: fullText,
      code: code,
      suggestions: suggestions,
      stage: NabraStage.intent,
    ));

    // Record compact contract JSON in provider history (matches recitation.js line 1156).
    final assistantPayload = code != null
        ? jsonEncode({'action': 'compile', 'code': code})
        : reply.kind == 'clarify'
            ? jsonEncode({'action': 'clarify', 'question': message})
            : jsonEncode({'action': 'reply', 'message': message});
    _history.add(NabraChatMessage('user', requestText));
    _history.add(NabraChatMessage('assistant', assistantPayload));
    notifyListeners();
  }

  Future<void> _sendToProvider(String cleanText) async {
    // An outside host uses the network: the blocked window or, on a metered network, the confirmation.
    if (providerConfig?.kind != 'local' && !await NetGuard.instance.allow(NetFeature.nabra)) {
      _notice = uiLanguage == 'ar' ? 'لم تُرسل الرسالة.' : 'The message was not sent.';
      notifyListeners();
      return;
    }
    final currentEpoch = ++_epoch;
    final sw = Stopwatch()..start();
    _busy = true;
    _lastStage = NabraStage.provider;

    final historyBeforeUser = _history.length;
    _history.add(NabraChatMessage('user', cleanText));

    final streamEntryId = _genId();
    _streamingEntryId = streamEntryId;
    _entries.add(NabraChatEntry(
      id: streamEntryId,
      role: NabraEntryRole.assistant,
      text: '',
      stage: NabraStage.provider,
    ));
    notifyListeners();

    final buffer = StringBuffer();
    final completer = Completer<void>();

    try {
      final stream = provider!.chat(
        providerConfig!,
        List<NabraChatMessage>.unmodifiable(_history),
      );
      _activeStream = stream.listen(
        (chunk) {
          if (currentEpoch != _epoch) return;
          buffer.write(chunk);
          final idx = _entries.indexWhere((e) => e.id == streamEntryId);
          if (idx >= 0) {
            _entries[idx] = _entries[idx].copyWith(text: buffer.toString());
            notifyListeners();
          }
        },
        onError: (Object err) {
          if (!completer.isCompleted) completer.completeError(err);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );

      await completer.future;
      if (currentEpoch != _epoch) return;

      final rawReply = buffer.toString().trim();
      final elapsedSeconds = sw.elapsedMilliseconds / 1000.0;

      // Guard output check BEFORE showing final reply (contracts.dart stage 5).
      if (guard != null && rawReply.isNotEmpty) {
        final outCheck = guard!.checkOutput(rawReply);
        if (outCheck['block'] == true) {
          // Remove offending user turn from history (recitation.js lines 992-993).
          if (_history.length > historyBeforeUser) {
            _history.removeRange(historyBeforeUser, _history.length);
          }
          final idx = _entries.indexWhere((e) => e.id == streamEntryId);
          final refusal = guard!.reply(uiLanguage, locked: false);
          if (idx >= 0) {
            _entries[idx] = _entries[idx].copyWith(
              text: refusal,
              stage: NabraStage.guard,
              seconds: elapsedSeconds,
            );
          }
          return;
        }
      }

      if (rawReply.isEmpty) {
        throw StateError('EMPTY_MODEL_RESPONSE');
      }

      // Extract optional fenced DSL block if valid.
      String? extractedCode;
      final fence = RegExp(r'```(?:dsl|recite|recitation)?\s*\n([\s\S]*?)```').firstMatch(rawReply);
      if (fence != null) {
        final candidate = fence.group(1)!.trim();
        if (candidate.isNotEmpty) {
          final checked = await _validate(candidate);
          if (checked.valid) {
            extractedCode = candidate;
          }
        }
      }

      _history.add(NabraChatMessage('assistant', rawReply));
      final idx = _entries.indexWhere((e) => e.id == streamEntryId);
      if (idx >= 0) {
        _entries[idx] = _entries[idx].copyWith(
          text: rawReply,
          code: extractedCode,
          seconds: elapsedSeconds,
        );
      }
    } catch (_) {
      if (currentEpoch != _epoch) return;
      // Roll back the unanswered user turn from provider history.
      if (_history.length > historyBeforeUser) {
        _history.removeRange(historyBeforeUser, _history.length);
      }
      _entries.removeWhere((e) => e.id == streamEntryId);
      _entries.add(NabraChatEntry(
        id: _genId(),
        role: NabraEntryRole.error,
        text: uiLanguage == 'ar'
            ? 'تعذّر إكمال الرد هذه المرة. حاول مرة أخرى.'
            : 'Nabra couldn’t finish this reply. Please try again.',
        retryText: cleanText,
        stage: NabraStage.provider,
      ));
    } finally {
      if (currentEpoch == _epoch) {
        _busy = false;
        _activeStream = null;
        _streamingEntryId = null;
        notifyListeners();
      }
    }
  }

  Json _currentScope() {
    final s = getScope?.call();
    if (s != null) return s;
    return const {'schema': 'nabra-wird-v2', 'available': false};
  }

  static String _religiousRefuse(String lang) => lang == 'ar'
      ? 'لا أقدّم نصوص القرآن ولا تفسيره ولا الأحكام الشرعية أو الأحاديث. أستطيع مساعدتك في كود التكرار، وأحكام التجويد من محرك التطبيق، ومواقيت الصلاة.'
      : 'I do not provide Quran text, tafsir, religious rulings or hadith. I can help with recitation code, tajweed from the app’s engine, and prayer times.';

  static String _defaultDescribeCode(String code, String lang) {
    final ar = lang == 'ar';
    final lines = code
        .split('\n')
        .map((l) => l.trim())
        .where((l) => l.isNotEmpty && !l.startsWith('//'))
        .toList();
    if (lines.isEmpty) {
      return ar ? 'لا توجد أوامر فعّالة في المحرر.' : 'No active statements in the editor.';
    }
    final out = <String>[
      ar ? 'شرح كود المحرر سطرًا بسطر:' : 'Line-by-line explanation of the editor code:',
    ];
    for (final line in lines) {
      if (line.startsWith('set speed')) {
        out.add('- `$line` — ${ar ? 'تحديد سرعة التلاوة' : 'Set recitation speed'}');
      } else if (line.startsWith('start ') || line.startsWith('end ') || line.startsWith('bounds ')) {
        out.add('- `$line` — ${ar ? 'تحديد نطاق البدء أو الانتهاء' : 'Set playback range bounds'}');
      } else if (line.startsWith('pause ')) {
        out.add('- `$line` — ${ar ? 'إضافة سكتة زمنية' : 'Add a timed pause'}');
      } else if (line.startsWith('automatic ')) {
        out.add('- `$line` — ${ar ? 'تكرار تلقائي حسب طول الآية' : 'Automatic repeat by ayah length'}');
      } else if (line.startsWith('repeat ')) {
        out.add('- `$line` — ${ar ? 'قاعدة تكرار للمقطع المحدد' : 'Repeat rule for the specified target'}');
      } else {
        out.add('- `$line`');
      }
    }
    return out.join('\n');
  }

  @override
  void dispose() {
    _epoch++;
    _activeStream?.cancel();
    _activeStream = null;
    super.dispose();
  }
}

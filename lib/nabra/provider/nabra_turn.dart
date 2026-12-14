// One external-model turn — port of recitation.js sendToNabra (the JSON action loop): up to 6 rounds,
// tool_call → NabraAssistantTools, compile/repair → validated by the real parser with 2 repair attempts,
// reply/clarify → text. Exposed as the UI's NabraProvider (one chunk = the finished reply), so the chat
// controller (G4) keeps its guard order and its checkOutput on the final text.

import 'dart:async';
import 'dart:convert';

import '../contracts.dart';
import '../intent/nabra_dsl_guide.dart';
import '../tools.dart';

final _dslStart = RegExp(r'^\s*(use\s+global|bounds|repeat|automatic|pause|set|speed|surah|page|rub|hizb|juz)\b', caseSensitive: false);

class NabraTurnProvider implements NabraProvider {
  NabraTurnProvider({required this.backend, required this.tools, required this.language, this.scope});

  final NabraProviderBackend backend;
  final NabraAssistantTools tools;
  final String Function() language;
  final Json Function()? scope;
  bool _cancelled = false;

  static const _invalidCode = {
    'ar': 'لم أستطع كتابة كود صحيح لهذا الطلب. أعد صياغته أو جرّب المحرر.',
    'en': 'I could not write valid code for this request. Rephrase it or try the editor.',
  };

  @override
  Stream<String> chat(NabraProviderConfig config, List<NabraChatMessage> messages, {List<Json> tools = const []}) async* {
    yield await _turn(messages);
  }

  Future<String> _turn(List<NabraChatMessage> messages) async {
    _cancelled = false;
    final lang = language();
    final history = [for (final m in messages) if (m.role == 'user' || m.role == 'assistant') m.toJson()];
    final request = messages.lastWhere((m) => m.role == 'user', orElse: () => const NabraChatMessage('user', '')).content;
    var codeRepairs = 0, formatRepairs = 0;
    for (var round = 0; round < 6; round++) {
      if (_cancelled) throw StateError('CANCELLED');
      final window = history.length > 14 ? history.sublist(history.length - 14) : history;
      final result = await backend.chat({'language': lang, 'messages': window});
      if (result['formatError'] != null) {
        if (formatRepairs >= 2) throw StateError('${result['formatError']}');
        formatRepairs++;
        history.add({'role': 'assistant', 'content': '${result['rawResponse'] ?? ''}'});
        history.add({'role': 'user', 'content': jsonEncode({'format_feedback': result['formatError'], 'original_request': request,
          'request': 'Return ONE valid JSON object only. For code use {"action":"repair","code":"..."}; escape newlines in JSON strings. No Markdown fences around JSON. Preserve the requested meaning and values; do not execute anything.'})});
        continue;
      }
      var answer = Map<String, dynamic>.from(result['answer'] as Map);
      history.add({'role': 'assistant', 'content': jsonEncode(answer)});
      if (answer['action'] == null && (answer['tool'] ?? answer['name'] ?? answer['function']) != null) answer = {...answer, 'action': 'tool_call'};

      if (answer['action'] == 'tool_call') {
        final fn = answer['function'];
        final tool = '${answer['name'] ?? answer['tool'] ?? answer['tool_name'] ?? (fn is Map ? fn['name'] : '')}';
        Object? args = answer['arguments'] ?? answer['args'] ?? answer['parameters'] ?? (fn is Map ? fn['arguments'] : null) ?? {};
        if (args is String) {
          try {
            args = jsonDecode(args.isEmpty ? '{}' : args);
          } catch (_) {
            args = {};
          }
        }
        if (args is! Map) args = {};
        final allowed = tools.list().any((t) => t['name'] == tool);
        Json output = allowed
            ? await tools.invoke(tool, args)
            : {'ok': false, 'tool': tool, 'error': {'message': 'Unknown tool. Available: ${tools.list().map((t) => t['name']).join(', ')}'}};
        if (tool == 'get_dsl_reference' && output['ok'] == true) {
          final already = history.any((m) => m['role'] == 'user' && '${m['content']}'.contains('"tool":"get_dsl_reference","data"'));
          output = already
              ? {'ok': true, 'tool': tool, 'data': {'note': 'Already provided earlier in this conversation; reuse it.'}}
              : {...output, 'data': {...(output['data'] as Map? ?? {}), 'guide': NabraDslGuide.text}};
        }
        if (jsonEncode({'tool_result': output}).length > 6000) {
          output = {'ok': output['ok'], 'tool': tool, 'data': _trim(output['data']), 'truncated': true};
        }
        if (tool == 'read_current_recitation_code' && output['ok'] == true && (output['data'] as Map?)?['code'] is String) {
          // indirect injection: comments in the user's code never reach the model
          final data = Map<String, dynamic>.from(output['data'] as Map);
          data['code'] = (data['code'] as String).split('\n').map((l) => l.replaceFirst(RegExp(r'//.*$'), '').trimRight()).join('\n');
          data['commentsRemoved'] = true;
          output = {...output, 'data': data};
        }
        history.add({'role': 'user', 'content': jsonEncode({'tool_result': output})});
        continue;
      }

      final action = answer['action'];
      final isCodeAction = action == 'compile' || action == 'repair';
      final message = answer['message'];
      if (!isCodeAction && !(answer['code'] is String && (answer['code'] as String).trim().isNotEmpty) && message is String) {
        final fences = RegExp(r'```[^\n]*\n[\s\S]*?```').allMatches(message).toList();
        final fence = RegExp(r'```([^\n]*)\n([\s\S]*?)```').firstMatch(message);
        final prose = message.replaceAll(RegExp(r'```[\s\S]*?```'), '').trim();
        if (fence != null && fences.length == 1 && prose.length <= 300 && _dslStart.hasMatch(fence[2]!)) {
          answer = {...answer, 'action': 'compile', 'code': fence[2]!.trim(), 'message': message.replaceFirst(fence[0]!, '').trim()};
        }
      }
      if (!(answer['action'] == 'compile' || answer['action'] == 'repair') && answer['code'] is String && (answer['code'] as String).trim().isNotEmpty) {
        answer = {...answer, 'action': 'compile'};
      }
      if (answer['action'] == 'compile' || answer['action'] == 'repair') {
        final code = '${answer['code'] ?? ''}';
        final validation = await tools.invoke('validate_recitation_code', {'code': code});
        final data = validation['data'] is Map ? validation['data'] as Map : const {};
        final ignored = [for (final w in (data['warnings'] as List? ?? const [])) if (RegExp('BLK10').hasMatch('${w is Map ? (w['code'] ?? w['message']) : w}')) w];
        if (validation['ok'] == true && data['valid'] == true && ignored.isNotEmpty && codeRepairs < 2) {
          codeRepairs++;
          history.add({'role': 'user', 'content': jsonEncode({'validation_feedback': {'valid': true, 'ignoredLines': [for (final w in ignored) w is Map ? w['message'] : w]},
            'original_request': request, 'code': code, 'attempt': codeRepairs,
            'request': 'The code is valid but these lines are IGNORED, so part of the request is lost. Lines outside blocks do nothing when blocks exist: move every setting (set speed, pause lines, automatic repeat ayah) INSIDE the block. Return the full corrected code as {"action":"compile","code":"..."}.'})});
          continue;
        }
        if (validation['ok'] != true || data['valid'] != true) {
          if (codeRepairs < 2) {
            codeRepairs++;
            final sc = scope?.call();
            history.add({'role': 'user', 'content': jsonEncode({'validation_feedback': validation, 'original_request': request, 'invalid_code': code, 'attempt': codeRepairs,
              'grammar': 'repeat [each] [all|relative] ayah [N[..M]] [in surah|page|rub|hizb|juz K[..L]] [speed X] = COUNT. The keyword in is mandatory before a container. Example pattern: repeat ayah N in surah R = C.',
              'numbering': sc?['numbering'], 'allowedRepeatTargets': (sc?['allowed'] as Map?)?['repeat'],
              'request': 'Correct the actual reported error; do not echo the same invalid code. Keep user-requested ayah numbers, repeat counts, speed and scope meaning. Map unit numbers only with the live table. Never clamp values or substitute an unsupported request. If ambiguous ask a question; if unsupported offer an alternative.'})});
            continue;
          }
          return _invalidCode[lang] ?? _invalidCode['en']!;
        }
        final text = answer['message'] is String && (answer['message'] as String).trim().isNotEmpty ? (answer['message'] as String).trim() : '';
        final question = answer['question'] is String && (answer['question'] as String).trim().isNotEmpty ? '\n\n${(answer['question'] as String).trim()}' : '';
        return '${text.isEmpty ? '' : '$text\n\n'}```dsl\n$code\n```$question';
      }
      final parts = [answer['message'], answer['question']].whereType<String>().where((t) => t.trim().isNotEmpty).toList();
      if (parts.isEmpty) throw StateError('INVALID_RESPONSE');
      return parts.join('\n\n');
    }
    throw StateError('TOOL_LIMIT');
  }

  static Object? _trim(Object? v) {
    if (v is List) return v.length > 40 ? [...v.take(40).map(_trim), '…${v.length - 40} more'] : v.map(_trim).toList();
    if (v is Map) return {for (final e in v.entries) e.key: _trim(e.value)};
    return v;
  }

  @override
  Future<void> cancel() async {
    _cancelled = true;
    await backend.cancel();
  }
}

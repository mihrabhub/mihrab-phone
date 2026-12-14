// Port of mihrab-phone/src/ui/assistant-tools.js to Dart.
// Keeps exact tool definitions, validation rules, DSL reference, and JSON result shapes.

import 'dart:async';

import 'contracts.dart';

/// Complete compact recitation-language reference (identical to JS `DSL_REFERENCE`).
const String kNabraDslReference =
    'Recitation DSL (one statement per line; // comments).\n'
    'NUMBERS: units juz hizb rub page surah ayah. Unit numbers are relative to the current Wird (1 = first in it) unless the first line is `use global;`. Ayah numbers are real verse numbers of their surah. Ranges a..b inclusive.\n'
    'BOUNDS (optional, before other lines): `bounds <unit> n [ayah a] -> <same unit> m [ayah b]` or `start <unit> n [ayah a]` + `end <unit> m [ayah b]`.\n'
    'REPEAT: `repeat [each] [all|relative] <unit> [n[..m]] [in <unit> k[..l]] [clip] [options] = count [times]` (count 1..10; `times` optional).\n'
    ' each = every unit/ayah separately (`repeat each page 1..2 = 2` repeats page 1 twice, then page 2 twice; `repeat each ayah 1..2 = 2` repeats ayah 1 twice, then ayah 2 twice). Without `each`, ANY range repeats as ONE contiguous block (`repeat page 1..2 = 2` plays page 1+2 together, twice). all = every match (no number: whole scope); relative = ordinal position. `all` and `relative` never together.\n'
    ' in = container, must exist in the Wird; a unit only partly inside a container is an error unless `clip` (plays the overlap).\n'
    ' options after the target, any order: `pause reply Ns` (between repeats of the same target), `pause between Ns` (before moving on), `speed x` (0.75..1.5), `clip`.\n'
    'PAUSE LINE: `pause reply <target> = Ns` / `pause between <target> = Ns` (0s..60min). SPEED LINE: `set speed = x` or `set <target> speed = x`. A dedicated line overrides an inline option.\n'
    'AUTOMATIC: `automatic repeat ayah <N> [times]` (or `= <N> [times]`, N 1..10, `times` optional) scales each ayah\'s repeats by its word length up to N independently, without changing block repeats. Explicit ayah repeat rules still override it.\n'
    'BLOCKS: `repeat <target> {` lines `} [= n [times]] [pause reply Ns] [pause between Ns]`. Do NOT use `each` on a block header (`{}` already runs per instance of the target). Numbers inside are local to the instance; instances play in order, blocks in written order. Lines outside blocks are ignored with a warning, except `use global;` and bounds written before the first block. A surah or ayah block accepts ayah rules only; a block cannot contain its own unit or a larger one; no `use global;` inside.\n'
    'PRIORITY: ayah ranges > surah > other units; a more specific rule beats a general one; `ayah 1` beats `ayah 1..3`; a surah overlapping a page/rub/hizb/juz rule wins (warning). Rules of different layers do not multiply counts.\n'
    'AMBIGUITY: an ayah number found in several surahs of the scope is an error; add `in surah n` or use `all`.\n'
    'ERRORS: `[<Category> Error CODE] line:col — message` (Syntax SYN, Bounds BND, Container CNT, Target TGT, Ambiguity AMB, Value VAL, Range RNG, Block BLK, Conflict CNF); warnings `[Warning CODE] line — message`.\n'
    'EXAMPLES: `repeat each all ayah = 3` · `repeat page 1..2 = 2` (one block) · `repeat each page 1..2 = 2` (each page) · `automatic repeat ayah 4 times` · `bounds surah 1 ayah 3 -> surah 1 ayah 10` · `repeat each page 1..2 {` / `repeat each all ayah = 2` / `} = 2 pause between 3s`.';

/// Tool schema definition matching JS `assistant-tools.js` `definitions`.
class NabraToolDefinition {
  const NabraToolDefinition({
    required this.name,
    required this.description,
    required this.parameters,
  });

  final String name;
  final String description;
  final Map<String, String> parameters;

  Json toJson() => {
        'name': name,
        'description': description,
        'parameters': Map<String, String>.from(parameters),
      };
}

/// All 10 assistant tools in exact Capacitor order.
const List<NabraToolDefinition> kNabraToolDefinitions = [
  NabraToolDefinition(
    name: 'get_app_guide',
    description:
        'Read the bundled app structure, feature guide, declared privacy summary and assistant limits. No Quran/hadith/tafsir content.',
    parameters: {
      'section':
          'optional overview|features|privacy|assistant|limitations|sources; default overview',
    },
  ),
  NabraToolDefinition(
    name: 'get_app_links',
    description:
        'Read public HTTPS links already present in the app UI, without opening or fetching them. No arbitrary URL or religious content retrieval.',
    parameters: {},
  ),
  NabraToolDefinition(
    name: 'read_wird_context',
    description:
        'Read live Wird bounds, explicit relative/absolute unit mappings and ayah references. No execution.',
    parameters: {
      'unit': 'optional surah|page|rub|hizb|juz|ayah',
      'index': 'optional positive integer',
      'name': 'optional exact surah name',
      'coordinate': 'relative|absolute',
      'container': 'optional {unit,index,coordinate}',
      'range': 'optional wird|listening|editor; ayah ordinal reference',
      'offset': 'optional integer',
      'limit': '1..50',
    },
  ),
  NabraToolDefinition(
    name: 'read_current_recitation_code',
    description:
        'Read a fresh snapshot of the current editor draft and Wird bounds; never alter or execute it.',
    parameters: {},
  ),
  NabraToolDefinition(
    name: 'propose_recitation_plan',
    description:
        'Suggest an editable session in the current Wird; never apply it automatically.',
    parameters: {
      'mode': 'memorization|review',
      'intensity': 'light|balanced|focused',
      'ayahRepeats': '1..10; maximum when automatic',
      'pageRepeats': '1..10; each page separately',
      'automatic': 'boolean',
      'pauseReplySeconds': '0..3600',
      'pauseBetweenSeconds': '0..3600',
      'speed': '0.75..1.5',
    },
  ),
  NabraToolDefinition(
    name: 'get_prayer_times',
    description: 'Read current prayer times from Mihrab local engine.',
    parameters: {},
  ),
  NabraToolDefinition(
    name: 'get_privacy_links',
    description: 'Read configured policy links. Never invent a missing URL.',
    parameters: {},
  ),
  NabraToolDefinition(
    name: 'get_dsl_reference',
    description:
        'The complete compact recitation-language reference. Fetch once per conversation before writing or explaining code.',
    parameters: {},
  ),
  NabraToolDefinition(
    name: 'lookup_tajweed',
    description:
        'Verified tajweed answer (Hafs): a rule name, a quoted Quran word, or surah:ayah. Repeat its result; never add tajweed facts of your own.',
    parameters: {'query': 'string'},
  ),
  NabraToolDefinition(
    name: 'validate_recitation_code',
    description:
        'Parse code inside the current Wird, without playing or executing it.',
    parameters: {'code': 'string, 1..12000 characters'},
  ),
];

/// Tool names excluded from the external model system prompt (matches `nabra-mobile-assistant.js`).
const Set<String> kExternalModelExcludedTools = {
  'get_privacy_links',
  'get_app_links',
  'propose_recitation_plan',
};

const Set<String> _guideSections = {
  'overview',
  'features',
  'privacy',
  'assistant',
  'limitations',
  'sources',
};

const Set<String> _planAllowedKeys = {
  'mode',
  'intensity',
  'ayahRepeats',
  'pageRepeats',
  'automatic',
  'pauseReplySeconds',
  'pauseBetweenSeconds',
  'speed',
};

const List<String> _planIntensities = ['light', 'balanced', 'focused'];

final RegExp _sensitiveQueryParamRe =
    RegExp(r'key|token|secret|auth|password|signature', caseSensitive: false);

class _ToolError implements Exception {
  const _ToolError(this.type, this.message);
  final String type;
  final String message;

  @override
  String toString() => '$type: $message';
}

String _formatJsNumber(num value) {
  if (value is int) return value.toString();
  final d = value.toDouble();
  if (d.isFinite && d == d.truncateToDouble()) {
    return d.toInt().toString();
  }
  return d.toString();
}

bool _isJsInteger(dynamic value) {
  if (value is int) return true;
  if (value is double) return value.isFinite && value == value.truncateToDouble();
  return false;
}

/// Pure helper ported directly from `proposePlan(args)` in `assistant-tools.js`.
/// Throws a [FormatException]-like error (captured by [NabraAssistantTools.invoke]) on invalid args.
Json proposeRecitationPlan(Json args) {
  if (args.keys.any((key) => !_planAllowedKeys.contains(key))) {
    throw const _ToolError('TypeError', 'Unknown plan setting');
  }
  final mode = args['mode'];
  if (mode != 'memorization' && mode != 'review') {
    throw const _ToolError('TypeError', 'Choose memorization or review');
  }
  final intensity = args['intensity'] ?? 'balanced';
  if (intensity is! String || !_planIntensities.contains(intensity)) {
    throw const _ToolError('TypeError', 'Invalid intensity');
  }
  final tier = _planIntensities.indexOf(intensity);
  final fresh = mode == 'memorization';

  int readCount(String name, int fallback) {
    final value = args.containsKey(name) && args[name] != null ? args[name] : fallback;
    if (!_isJsInteger(value)) {
      throw _ToolError('TypeError', '$name must be an integer from 1 through 10');
    }
    final intVal = (value as num).toInt();
    if (intVal < 1 || intVal > 10) {
      throw _ToolError('TypeError', '$name must be an integer from 1 through 10');
    }
    return intVal;
  }

  num readSeconds(String name, num fallback) {
    final value = args.containsKey(name) && args[name] != null ? args[name] : fallback;
    if (value is! num || !value.isFinite || value < 0 || value > 3600) {
      throw _ToolError('TypeError', '$name must be 0 through 3600 seconds');
    }
    return value;
  }

  final ayahRepeats = readCount(
    'ayahRepeats',
    fresh ? const [3, 5, 7][tier] : const [1, 2, 3][tier],
  );
  final pageRepeats = readCount('pageRepeats', 1);

  if (args.containsKey('automatic') && args['automatic'] != null && args['automatic'] is! bool) {
    throw const _ToolError('TypeError', 'automatic must be boolean');
  }
  final automatic = ayahRepeats > 1 && ((args['automatic'] as bool?) ?? fresh);

  final pauseReplySeconds = ayahRepeats > 1
      ? readSeconds(
          'pauseReplySeconds',
          fresh ? const [1, 2, 3][tier] : const [0, 1, 2][tier],
        )
      : readSeconds('pauseReplySeconds', 0);
  final pauseBetweenSeconds = readSeconds('pauseBetweenSeconds', 0);

  final speedRaw = args.containsKey('speed') && args['speed'] != null
      ? args['speed']
      : (fresh ? 0.9 : 1);
  if (speedRaw is! num || !speedRaw.isFinite || speedRaw < 0.75 || speedRaw > 1.5) {
    throw const _ToolError('TypeError', 'Speed must be 0.75 through 1.5');
  }

  final lines = <String>['set speed = ${_formatJsNumber(speedRaw)}'];
  if (pageRepeats > 1) {
    lines.add('repeat each all page = $pageRepeats');
  }
  if (automatic) {
    lines.add('automatic repeat ayah $ayahRepeats times');
  } else {
    lines.add('repeat each all ayah = $ayahRepeats');
  }
  if (ayahRepeats > 1 && pauseReplySeconds != 0) {
    lines.add('pause reply each all ayah = ${_formatJsNumber(pauseReplySeconds)}s');
  }
  if (pauseBetweenSeconds != 0) {
    lines.add('pause between each all ayah = ${_formatJsNumber(pauseBetweenSeconds)}s');
  }

  return {
    'scope': 'current_wird',
    'settings': {
      'mode': mode,
      'intensity': intensity,
      'ayahRepeats': ayahRepeats,
      'pageRepeats': pageRepeats,
      'automatic': automatic,
      'pauseReplySeconds': pauseReplySeconds,
      'pauseBetweenSeconds': pauseBetweenSeconds,
      'speed': speedRaw,
    },
    'countMeaning': automatic ? 'maximum_by_ayah_length' : 'fixed_per_ayah',
    'pageMeaning':
        'repeat each available page separately, fully contained inside the current Wird',
    'code': lines.join('\n'),
    'requiresConfirmation': true,
    'applied': false,
    'estimatedDuration': null,
    'limitations': [
      'Starting suggestion, not an assessment of memory or a guarantee of memorization.',
      'No future-day scheduling is performed.',
      'Duration requires actual audio metadata and cannot be promised from the plan alone.',
    ],
  };
}

/// Assistant tool registry and dispatcher (port of `createMihrabAssistantTools`).
class NabraAssistantTools {
  NabraAssistantTools({
    this.getAppGuide,
    this.getPrayerTimes,
    this.readPrivacyLinks,
    this.readAppLinks,
    this.validateCode,
    this.readCurrentCode,
    this.readWirdContext,
    this.lookupTajweed,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final FutureOr<Json?> Function()? getAppGuide;
  final FutureOr<Json?> Function()? getPrayerTimes;
  final List<Json> Function()? readPrivacyLinks;
  final List<Json> Function()? readAppLinks;
  final FutureOr<Json> Function(String code)? validateCode;
  final FutureOr<Json?> Function()? readCurrentCode;
  final FutureOr<Json> Function(Json args)? readWirdContext;
  final FutureOr<dynamic> Function(String query)? lookupTajweed;
  final DateTime Function() _now;

  /// Returns a fresh list of tool schemas matching JS `tools.list()`.
  List<Json> list() => [for (final d in kNabraToolDefinitions) d.toJson()];

  /// Returns the subset of tools advertised to external models in the system prompt.
  List<Json> listForExternalModel() => [
        for (final d in kNabraToolDefinitions)
          if (!kExternalModelExcludedTools.contains(d.name)) d.toJson(),
      ];

  /// Invokes tool [name] with [args], returning `{ok: true, tool, data}` or
  /// `{ok: false, tool, error: {type, message}}`.
  Future<Json> invoke(String name, [dynamic args = const <String, dynamic>{}]) async {
    try {
      if (args is! Map) {
        throw const _ToolError('TypeError', 'Arguments must be an object');
      }
      final map = Map<String, dynamic>.from(args);
      dynamic data;

      switch (name) {
        case 'get_app_guide':
          if (map.keys.any((key) => key != 'section') ||
              (map.containsKey('section') &&
                  map['section'] != null &&
                  !_guideSections.contains(map['section']))) {
            throw const _ToolError('TypeError', 'Unknown guide section');
          }
          if (getAppGuide == null) {
            throw const _ToolError('Error', 'App guide unavailable');
          }
          final guide = await getAppGuide!();
          if (guide == null || guide['schema'] != 'mihrab-assistant-app-map-v1') {
            throw const _ToolError('Error', 'Invalid app guide');
          }
          final section = (map['section'] as String?) ?? 'overview';
          data = {
            'schema': guide['schema'],
            'version': guide['version'],
            'section': section,
            'data': guide[section],
            'sources': guide['sources'],
          };
          break;

        case 'get_app_links':
          if (map.isNotEmpty) {
            throw const _ToolError('TypeError', 'This tool accepts no arguments');
          }
          if (readAppLinks == null) {
            throw const _ToolError('Error', 'App links unavailable');
          }
          final links = <Json>[];
          final seen = <String>{};
          for (final item in readAppLinks!()) {
            final rawUrl = item['url'];
            if (rawUrl is! String || rawUrl.isEmpty) continue;
            final uri = Uri.tryParse(rawUrl);
            if (uri == null ||
                uri.scheme.toLowerCase() != 'https' ||
                uri.host.isEmpty ||
                uri.userInfo.isNotEmpty) {
              continue;
            }
            final href = uri.toString();
            if (href.length > 2048) continue;
            if (uri.queryParameters.keys.any((k) => _sensitiveQueryParamRe.hasMatch(k))) {
              continue;
            }
            if (!seen.add(href)) continue;
            final rawTitle = '${item['title'] ?? ''}'.isNotEmpty
                ? '${item['title']}'
                : uri.host;
            final title = rawTitle.length > 200 ? rawTitle.substring(0, 200) : rawTitle;
            links.add({'title': title, 'url': href});
            if (links.length >= 100) break;
          }
          data = {
            'available': links.isNotEmpty,
            'links': links,
            'fetched': false,
          };
          break;

        case 'read_wird_context':
          if (readWirdContext == null) {
            throw const _ToolError('Error', 'Session context unavailable');
          }
          data = await readWirdContext!(map);
          break;

        case 'read_current_recitation_code':
          if (map.isNotEmpty) {
            throw const _ToolError('TypeError', 'This tool accepts no arguments');
          }
          if (readCurrentCode == null) {
            throw const _ToolError('Error', 'Current editor is unavailable');
          }
          final snapshot = await readCurrentCode!();
          if (snapshot == null || snapshot['code'] is! String) {
            throw const _ToolError('Error', 'Current editor code is unavailable');
          }
          data = snapshot;
          break;

        case 'propose_recitation_plan':
          final plan = proposeRecitationPlan(map);
          if (validateCode != null) {
            plan['validation'] = await validateCode!(plan['code'] as String);
          }
          data = plan;
          break;

        case 'get_prayer_times':
          if (map.isNotEmpty) {
            throw const _ToolError('TypeError', 'This tool accepts no arguments');
          }
          if (getPrayerTimes == null) {
            throw const _ToolError('Error', 'Prayer engine unavailable');
          }
          final result = await getPrayerTimes!();
          final rawPrayers = result?['prayers'];
          if (rawPrayers is! List) {
            throw const _ToolError('Error', 'Prayer times are not available');
          }
          final location = result?['location'];
          final tz = result?['timeZone'] ??
              (location is Map ? location['timeZone'] : null);
          data = {
            'retrievedAt': _now().toUtc().toIso8601String(),
            'timeZone': tz,
            'prayers': [
              for (final entry in rawPrayers)
                if (entry is Map)
                  {
                    'id': entry['id'],
                    'name': entry['name'],
                    'time': entry['time'] is DateTime
                        ? (entry['time'] as DateTime).toUtc().toIso8601String()
                        : entry['time'],
                    'time24': entry['time24'],
                  },
            ],
          };
          break;

        case 'get_privacy_links':
          if (map.isNotEmpty) {
            throw const _ToolError('TypeError', 'This tool accepts no arguments');
          }
          final links = <Json>[];
          for (final item in (readPrivacyLinks?.call() ?? const <Json>[])) {
            final rawUrl = item['url'];
            if (rawUrl is! String || rawUrl.isEmpty) continue;
            final uri = Uri.tryParse(rawUrl);
            if (uri != null &&
                uri.scheme.toLowerCase() == 'https' &&
                uri.host.isNotEmpty &&
                uri.userInfo.isEmpty) {
              links.add({
                'title': '${item['title'] ?? ''}',
                'url': uri.toString(),
              });
            }
          }
          Json? guide;
          if (getAppGuide != null) {
            try {
              guide = await getAppGuide!();
            } catch (_) {
              guide = null;
            }
          }
          final privacy = guide?['privacy'];
          data = {
            'available': links.isNotEmpty,
            'links': links,
            'policySummaryAvailable': privacy != null,
            'policySummary': privacy,
            'sources': guide?['sources'] ?? const [],
            'reason': links.isNotEmpty
                ? null
                : 'No separate privacy URL is configured here. Use the supplied bundled policy summary; do not infer that the app has no policy.',
          };
          break;

        case 'get_dsl_reference':
          data = {'reference': kNabraDslReference};
          break;

        case 'lookup_tajweed':
          final query = map['query'];
          if (map.keys.any((key) => key != 'query') ||
              query is! String ||
              query.trim().isEmpty ||
              query.length > 300) {
            throw const _ToolError(
              'TypeError',
              'Provide query with 1..300 characters',
            );
          }
          if (lookupTajweed == null) {
            throw const _ToolError('Error', 'Tajweed engine unavailable');
          }
          data = await lookupTajweed!(query);
          break;

        case 'validate_recitation_code':
          final code = map['code'];
          if (map.keys.any((key) => key != 'code') ||
              code is! String ||
              code.trim().isEmpty ||
              code.length > 12000) {
            throw const _ToolError(
              'TypeError',
              'Provide code with 1..12000 characters',
            );
          }
          if (validateCode == null) {
            throw const _ToolError('Error', 'Validator unavailable');
          }
          try {
            final res = await validateCode!(code);
            data = {'valid': true, ...res};
          } catch (error) {
            final msg = error is _ToolError
                ? error.message
                : error is ArgumentError
                    ? '${error.message ?? error}'
                    : '$error';
            data = {'valid': false, 'diagnostic': msg};
          }
          break;

        default:
          throw const _ToolError('TypeError', 'Unknown or disallowed tool');
      }

      return {'ok': true, 'tool': name, 'data': data};
    } on _ToolError catch (e) {
      return {
        'ok': false,
        'tool': name,
        'error': {'type': e.type, 'message': e.message},
      };
    } on ArgumentError catch (e) {
      return {
        'ok': false,
        'tool': name,
        'error': {'type': 'TypeError', 'message': '${e.message ?? e}'},
      };
    } catch (e) {
      return {
        'ok': false,
        'tool': name,
        'error': {'type': 'Error', 'message': '$e'},
      };
    }
  }
}

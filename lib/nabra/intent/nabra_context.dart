// Literal port of mihrab-phone/src/ui/nabra-context.js (schema 'nabra-wird-v2').

import 'dart:math' as math;

import '../contracts.dart';
import 'unicode_norm.dart';

class NabraContextImpl implements NabraContext {
  const NabraContextImpl();

  static const List<String> _units = ['surah', 'page', 'rub', 'hizb', 'juz'];
  static const List<String> _hierarchy = ['juz', 'hizb', 'rub', 'page'];
  static const Set<String> _allowedQueryKeys = {
    'unit',
    'index',
    'coordinate',
    'container',
    'offset',
    'limit',
    'name',
    'range',
  };

  @override
  Json build(NabraReaderState? state, {Json options = const {}}) {
    if (state == null) {
      return {'schema': 'nabra-wird-v2', 'available': false};
    }

    final surahs = state.rangeUnits('surah');

    Json ref(int index) {
      final chapter = state.chapterAt(index);
      final surahName = chapter.name.isNotEmpty
          ? chapter.name
          : state.surahName(chapter.number);
      return {
        'surahAbsolute': chapter.number,
        'surahRelative':
            surahs.indexWhere((s) => s.number == chapter.number) + 1,
        'surahName': surahName,
        'ayahNumber': state.verseNumber(index),
        'wirdPosition': index - state.first + 1,
      };
    }

    Json bounds(int first, int last) => {
          'from': ref(first),
          'to': ref(last),
          'ayahCount': last - first + 1,
        };

    final tables = <String, List<List<dynamic>>>{};
    for (final unit in _units) {
      final rows = state.rangeUnits(unit);
      tables[unit] = [
        for (var i = 0; i < rows.length; i++)
          () {
            final row = rows[i];
            final original = state.bounds(unit, row.number, global: true);
            final from = ref(row.start);
            final to = ref(row.end);
            final partial = original != null &&
                (original[0] != row.start || original[1] != row.end);
            return <dynamic>[
              i + 1,
              row.number,
              from['surahAbsolute'],
              from['ayahNumber'],
              to['surahAbsolute'],
              to['ayahNumber'],
              from['wirdPosition'],
              to['wirdPosition'],
              partial,
            ];
          }(),
      ];
    }

    final minimum =
        state.unit == 'surah' ? 3 : _hierarchy.indexOf(state.unit);
    final allowedHierarchy = <String>[
      for (var i = 0; i < _hierarchy.length; i++)
        if (i >= minimum) _hierarchy[i],
    ];
    final allowedRepeat = <String>[...allowedHierarchy, 'surah', 'ayah'];

    bool validRange(dynamic range) {
      if (range is! Map) return false;
      final f = range['first'];
      final l = range['last'];
      return f is int &&
          l is int &&
          f >= state.first &&
          l <= state.last &&
          f <= l;
    }

    final listeningOpt = options['listening'];
    final editorOpt = options['editor'];

    Json? editorMap;
    if (editorOpt is Map) {
      editorMap = {
        'valid': editorOpt['valid'] == true,
        'mode': editorOpt['global'] == true ? 'absolute_units' : 'relative_units',
        'bounds': validRange(editorOpt)
            ? bounds(editorOpt['first'] as int, editorOpt['last'] as int)
            : null,
        'diagnostic': editorOpt['diagnostic'],
      };
    }

    final surahNames = <String, String>{};
    for (final s in surahs) {
      final n1 = state.surahName(s.number);
      surahNames['${s.number}'] =
          n1.isNotEmpty ? n1 : state.chapterAt(s.start).name;
    }

    return {
      'schema': 'nabra-wird-v2',
      'available': true,
      'id': state.identity,
      'edition': state.edition,
      'unit': state.unit,
      'wird': bounds(state.first, state.last),
      'listening': validRange(listeningOpt)
          ? bounds(
              (listeningOpt as Map)['first'] as int,
              listeningOpt['last'] as int,
            )
          : bounds(state.first, state.last),
      'editor': editorMap,
      'displayedBoundaryLabels': options['labels'],
      'settings': options['settings'],
      'numbering': {
        'unitDefault': 'relative_to_wird',
        'absoluteUnitsRequire': 'use global;',
        'ayahDefault': 'actual_number_within_surah_even_without_global',
        'relativeAyah': 'position_in_selected_scope',
        'all': 'all_matching_intersections',
        'internalIndexesAreNotDSLNumbers': true,
      },
      'scopePolicy': {
        'implicitClipping': false,
        'explicitClippingKeyword': 'clip',
        'clipRequiresIn': true,
        'clipPreservesEachOrBlockIntent': true,
        'eachKeyword': 'each',
        'ayahRangeDefault': 'block',
        'allMeaning': 'all_matching_runs',
        'containerMustBeFullyInsideListeningBounds': true,
        'targetMustBeFullyInsideContainer': true,
      },
      'syntax': {
        'container':
            'repeat ayah <actual verse number> in <container unit> <unit number> = <count>',
        'connectorRequired': 'in',
        'relativeAyah': 'repeat relative ayah <scope position> = <count>',
      },
      'allowed': {
        'repeat': allowedRepeat,
        'speed': List<String>.from(allowedRepeat),
        'containers': <String>[...allowedHierarchy, 'surah'],
      },
      'columns': [
        'relative',
        'absolute',
        'fromSurah',
        'fromAyah',
        'toSurah',
        'toAyah',
        'fromWirdPosition',
        'toWirdPosition',
        'partial',
      ],
      'tables': tables,
      'surahNames': surahNames,
    };
  }

  static String _cleanName(String s) {
    return nfdStripMarks(s)
        .replaceAll(RegExp(r'[أإآ]'), 'ا')
        .replaceFirst(RegExp(r'^سورة\s*'), '')
        .replaceAll(RegExp(r'[\s_-]+'), '')
        .toLowerCase();
  }

  @override
  Json query(Json snapshot, Json args) {
    if (snapshot['available'] != true) {
      return {'available': false, 'reason': 'No current Wird session'};
    }
    if (args.keys.any((k) => !_allowedQueryKeys.contains(k))) {
      throw ArgumentError('Unknown context query');
    }

    final hasName = args.containsKey('name') && args['name'] != null;
    if (hasName) {
      final nameVal = args['name'];
      if (args['unit'] != 'surah' ||
          nameVal is! String ||
          nameVal.trim().isEmpty ||
          nameVal.length > 80) {
        throw ArgumentError('A name query requires a surah name');
      }
    }

    final coordinate = (args['coordinate'] as String?) ?? 'relative';
    if (coordinate != 'relative' && coordinate != 'absolute') {
      throw ArgumentError('Choose relative or absolute coordinates');
    }

    final tables = snapshot['tables'] as Map<String, dynamic>;
    final surahNames = snapshot['surahNames'] as Map<String, dynamic>;

    if (!args.containsKey('unit') || args['unit'] == null) {
      if ((args.containsKey('index') && args['index'] != null) ||
          (args.containsKey('container') && args['container'] != null)) {
        throw ArgumentError('Specify a unit');
      }
      final out = Map<String, dynamic>.from(snapshot)..remove('tables');
      out['counts'] = {
        for (final u in _units) u: (tables[u] as List).length,
      };
      return out;
    }

    final unit = args['unit'];
    if (unit is! String || (!_units.contains(unit) && unit != 'ayah')) {
      throw ArgumentError('Unknown unit');
    }

    final offsetRaw = args['offset'] ?? 0;
    final limitRaw = args['limit'] ?? 20;
    if (offsetRaw is! int ||
        offsetRaw < 0 ||
        limitRaw is! int ||
        limitRaw < 1 ||
        limitRaw > 50) {
      throw ArgumentError('Invalid pagination');
    }
    final offset = offsetRaw;
    final limit = limitRaw;

    final hasIndex = args.containsKey('index') && args['index'] != null;
    int? index;
    if (hasIndex) {
      final idxRaw = args['index'];
      if (idxRaw is! int || idxRaw < 1) {
        throw ArgumentError('Index must be a positive integer');
      }
      index = idxRaw;
    }

    final wird = snapshot['wird'] as Map<String, dynamic>;
    var lower = 1;
    var upper = wird['ayahCount'] as int;

    if (args.containsKey('range') && args['range'] != null) {
      final rangeKey = args['range'];
      if (rangeKey != 'wird' &&
          rangeKey != 'listening' &&
          rangeKey != 'editor') {
        throw ArgumentError('Unknown reference range');
      }
      Map<String, dynamic>? selected;
      if (rangeKey == 'editor') {
        final ed = snapshot['editor'] as Map<String, dynamic>?;
        selected = ed?['bounds'] as Map<String, dynamic>?;
      } else {
        selected = snapshot[rangeKey as String] as Map<String, dynamic>?;
      }
      if (selected == null) {
        throw ArgumentError('Requested reference range unavailable');
      }
      lower = (selected['from'] as Map<String, dynamic>)['wirdPosition'] as int;
      upper = (selected['to'] as Map<String, dynamic>)['wirdPosition'] as int;
    }

    final containerArg = args['container'];
    if (containerArg != null) {
      if (containerArg is! Map) {
        throw ArgumentError('Invalid container');
      }
      final cUnit = containerArg['unit'];
      final cIndex = containerArg['index'];
      final cCoord = (containerArg['coordinate'] as String?) ?? 'relative';
      if (cUnit is! String ||
          !_units.contains(cUnit) ||
          cIndex is! int ||
          cIndex < 1 ||
          (cCoord != 'relative' && cCoord != 'absolute')) {
        throw ArgumentError('Invalid container');
      }
      final cRows = tables[cUnit] as List;
      List<dynamic>? foundRow;
      final col = cCoord == 'relative' ? 0 : 1;
      for (final r in cRows) {
        final row = r as List;
        if (row[col] == cIndex) {
          foundRow = row;
          break;
        }
      }
      if (foundRow == null) {
        throw ArgumentError('Container outside current Wird');
      }
      lower = math.max(lower, foundRow[6] as int);
      upper = math.min(upper, foundRow[7] as int);
      if (lower > upper) {
        throw ArgumentError('Container outside requested range');
      }
    }

    if (unit == 'ayah') {
      final surahRows = tables['surah'] as List;
      final spans = <List<dynamic>>[];
      for (final r in surahRows) {
        final row = r as List<dynamic>;
        if ((row[7] as int) >= lower && (row[6] as int) <= upper) {
          spans.add(row);
        }
      }
      final results = <Json>[];
      for (final row in spans) {
        final r6 = row[6] as int;
        final r7 = row[7] as int;
        final r3 = row[3] as int;
        final first = math.max(lower, r6);
        final last = math.min(upper, r7);
        final name = surahNames['${row[1]}'];
        if (index == null) {
          results.add({
            'surahAbsolute': row[1],
            'surahRelative': row[0],
            'name': name,
            'fromAyah': r3 + first - r6,
            'toAyah': r3 + last - r6,
            'fromScopePosition': first - lower + 1,
            'toScopePosition': last - lower + 1,
          });
          continue;
        }
        final position =
            coordinate == 'relative' ? lower + index - 1 : r6 + index - r3;
        if (position >= first && position <= last) {
          results.add({
            'surahAbsolute': row[1],
            'surahRelative': row[0],
            'name': name,
            'ayahNumber': r3 + position - r6,
            'wirdPosition': position,
            'scopePosition': position - lower + 1,
          });
        }
      }
      final end = math.min(offset + limit, results.length);
      final sliced = offset >= results.length
          ? <Json>[]
          : results.sublist(offset, end);
      return {
        'available': true,
        'unit': 'ayah',
        'coordinate': coordinate,
        'total': results.length,
        'results': sliced,
        'note': coordinate == 'absolute'
            ? 'Multiple actual ayah-number matches are returned; normal DSL uses the first intersection unless all is explicit.'
            : 'Positions are within the requested container, or the Wird if omitted.',
      };
    }

    final unitRows = tables[unit] as List;
    final filtered = <List<dynamic>>[];
    var relIdx = 0;
    for (final r in unitRows) {
      final row = r as List;
      if ((row[7] as int) >= lower && (row[6] as int) <= upper) {
        relIdx++;
        if (containerArg != null) {
          filtered.add(<dynamic>[relIdx, ...row.sublist(1)]);
        } else {
          filtered.add(List<dynamic>.from(row));
        }
      }
    }

    var rows = filtered;
    if (hasName) {
      final targetName = _cleanName(args['name'] as String);
      rows = [
        for (final r in rows)
          if (_cleanName('${surahNames['${r[1]}'] ?? ''}') == targetName) r,
      ];
    }
    if (index != null) {
      final col = coordinate == 'relative' ? 0 : 1;
      rows = [
        for (final r in rows)
          if (r[col] == index) r,
      ];
    }

    final end = math.min(offset + limit, rows.length);
    final sliced = offset >= rows.length ? <List<dynamic>>[] : rows.sublist(offset, end);

    return {
      'available': true,
      'unit': unit,
      'coordinate': coordinate,
      'columns': snapshot['columns'],
      'total': rows.length,
      'rows': sliced,
      'surahNames': surahNames,
    };
  }
}

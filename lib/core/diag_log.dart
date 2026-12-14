// A small diagnostic log kept on the phone, for problems that only show away from the computer (on the data plan,
// where wireless debugging is not available). It records the network guard's decisions and the app's uncaught
// errors; nothing personal (no location, no text the user wrote). The last lines are kept in a file in the app's
// own folder (at most ~256 KB). Developer mode shows it, with copy and share.
import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

class DiagLog {
  DiagLog._();
  static final instance = DiagLog._();

  static const _channel = MethodChannel('mihrab/platform');
  static const _maxLines = 600;
  final List<String> _lines = [];
  File? _file;
  bool _loading = false, _loaded = false;
  Timer? _flush;

  List<String> get lines => List.unmodifiable(_lines);

  /// Uncaught Flutter and platform errors go to the log too (the previous handlers still run).
  void captureErrors() {
    final flutter = FlutterError.onError;
    FlutterError.onError = (details) {
      add('error', '${details.exceptionAsString()} @ ${details.library ?? ''} ${details.stack.toString().split('\n').take(4).join(' | ')}');
      flutter?.call(details);
    };
    final platform = PlatformDispatcher.instance.onError;
    PlatformDispatcher.instance.onError = (error, stack) {
      add('error', '$error ${stack.toString().split('\n').take(4).join(' | ')}');
      return platform?.call(error, stack) ?? false;
    };
  }

  Future<void> _load() async {
    if (_loaded || _loading) return;
    _loading = true;
    try {
      final dir = await _channel.invokeMethod<String>('filesDir');
      _file = File('$dir${Platform.pathSeparator}diag.log');
      if (await _file!.exists()) {
        final old = (await _file!.readAsString()).split('\n').where((l) => l.isNotEmpty).toList();
        _lines.insertAll(0, old);
        _trim();
      }
    } catch (_) {
    } finally {
      _loaded = true;
      _loading = false;
    }
  }

  void _trim() {
    if (_lines.length > _maxLines) _lines.removeRange(0, _lines.length - _maxLines);
  }

  void add(String tag, String message) {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    _lines.add('${t.month}/${two(t.day)} ${two(t.hour)}:${two(t.minute)}:${two(t.second)} [$tag] $message');
    _trim();
    if (kDebugMode) debugPrint('DIAG [$tag] $message');
    _flush?.cancel();
    _flush = Timer(const Duration(seconds: 2), save);
    if (!_loaded) unawaited(_load());
  }

  Future<void> save() async {
    await _load();
    try {
      await _file?.writeAsString('${_lines.join('\n')}\n');
    } catch (_) {}
  }

  Future<void> clear() async {
    _lines.clear();
    await save();
  }

  String get text => _lines.join('\n');
}

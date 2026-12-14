// Mock NabraProvider implementation for offline/development use and tests (G4).
// Implements NabraProvider from contracts.dart without touching network or vault.

import 'dart:async';

import '../contracts.dart';

typedef MockNabraResponder = Stream<String> Function(
  NabraProviderConfig config,
  List<NabraChatMessage> messages,
  List<Json> tools,
);

/// Deterministic mock [NabraProvider] used until D1 native providers are wired,
/// and in unit/golden tests to verify guard isolation and history hygiene.
class MockNabraProvider implements NabraProvider {
  MockNabraProvider({
    this.responder,
    this.defaultReply = 'أهلاً بك في نبرة. يمكنك طلب تكرار الآيات أو استخدام الأوامر مثل /guide و /validate.',
    this.chunkDelay = Duration.zero,
  });

  final MockNabraResponder? responder;
  final String defaultReply;
  final Duration chunkDelay;

  final List<List<NabraChatMessage>> receivedHistories = [];
  final List<NabraProviderConfig> receivedConfigs = [];
  int callCount = 0;
  bool cancelled = false;
  StreamController<String>? _activeController;

  @override
  Stream<String> chat(
    NabraProviderConfig config,
    List<NabraChatMessage> messages, {
    List<Json> tools = const [],
  }) {
    callCount++;
    cancelled = false;
    receivedConfigs.add(config);
    receivedHistories.add(List<NabraChatMessage>.unmodifiable(messages));

    if (responder != null) {
      return responder!(config, messages, tools);
    }

    final controller = StreamController<String>();
    _activeController = controller;

    () async {
      try {
        final chunks = _splitChunks(defaultReply);
        for (final chunk in chunks) {
          if (cancelled || controller.isClosed) break;
          if (chunkDelay > Duration.zero) {
            await Future<void>.delayed(chunkDelay);
          }
          if (cancelled || controller.isClosed) break;
          controller.add(chunk);
        }
      } finally {
        if (!controller.isClosed) {
          await controller.close();
        }
        if (_activeController == controller) {
          _activeController = null;
        }
      }
    }();

    return controller.stream;
  }

  @override
  Future<void> cancel() async {
    cancelled = true;
    final ctrl = _activeController;
    _activeController = null;
    if (ctrl != null && !ctrl.isClosed) {
      await ctrl.close();
    }
  }

  void reset() {
    receivedHistories.clear();
    receivedConfigs.clear();
    callCount = 0;
    cancelled = false;
  }

  static List<String> _splitChunks(String text) {
    if (text.length <= 24) return [text];
    final out = <String>[];
    for (var i = 0; i < text.length; i += 24) {
      final end = (i + 24 < text.length) ? i + 24 : text.length;
      out.add(text.substring(i, end));
    }
    return out;
  }
}

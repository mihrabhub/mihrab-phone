// Shared floating action-feedback toast matching Capacitor `#action-feedback` (`style.css` line 633):
// Small floating capsule positioned 112px above the bottom bar, accented border, auto-dismissing after 7s.
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../perf/performance_mode.dart';
import '../theme.dart';

OverlayEntry? _activeFeedbackEntry;
Timer? _activeFeedbackTimer;

/// Dismisses any currently visible Mihrab floating feedback toast.
void dismissMihrabFeedback() {
  _activeFeedbackTimer?.cancel();
  _activeFeedbackTimer = null;
  _activeFeedbackEntry?.remove();
  _activeFeedbackEntry = null;
}

/// Shows a floating feedback toast 112px above the bottom edge, matching Capacitor `#action-feedback`.
void showMihrabFeedback(
  BuildContext context,
  String message, {
  Duration duration = const Duration(seconds: 7),
}) {
  final text = message.trim();
  if (text.isEmpty) return;
  final overlay = Overlay.maybeOf(context, rootOverlay: true);
  if (overlay == null) return;

  final p = MihrabPalette.of(context);
  final perf = MihrabPerfConfig.of(context);
  final dir = Directionality.of(context);

  dismissMihrabFeedback();

  late final OverlayEntry entry;
  entry = OverlayEntry(
    builder: (ctx) {
      final width = MediaQuery.sizeOf(ctx).width;
      final maxW = math.min(520.0, width * 0.90);
      return Positioned(
        left: 0,
        right: 0,
        bottom: 112,
        child: IgnorePointer(
          child: Center(
            child: Directionality(
              textDirection: dir,
              child: Material(
                type: MaterialType.transparency,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxW),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
                    decoration: BoxDecoration(
                      color: p.bgSecondary,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: p.accentPrimary, width: 1.1),
                      boxShadow: perf.enableShadows
                          ? const [
                              BoxShadow(
                                color: Color(0x40000000),
                                blurRadius: 24,
                                offset: Offset(0, 8),
                              ),
                            ]
                          : null,
                    ),
                    child: Text(
                      text,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontFamily: kFontUi,
                        color: p.textPrimary,
                        fontSize: 14.5,
                        fontWeight: FontWeight.w500,
                        height: 1.4,
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
    },
  );

  _activeFeedbackEntry = entry;
  overlay.insert(entry);
  _activeFeedbackTimer = Timer(duration, () {
    if (_activeFeedbackEntry == entry) {
      dismissMihrabFeedback();
    }
  });
}

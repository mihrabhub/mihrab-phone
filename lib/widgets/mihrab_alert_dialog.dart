// One frame for every confirmation window: a badge, a title, the body and two equal buttons across the bottom.
// Only the content and the tone change from one window to another (data plan, privacy…), never the layout.
import 'package:material_ui/material_ui.dart';

import '../core/net_guard.dart' show NetDialogStyle;
import '../theme.dart';

/// How serious the question is: it sets the badge colour.
enum MihrabAlertTone { warning, sensitive, info }

/// The badge colour: amber for a cost (data plan), rose for anything that leaves the device.
Color mihrabAlertColor(NetDialogStyle s, MihrabAlertTone tone) => switch (tone) {
      MihrabAlertTone.warning => s.dark ? const Color(0xFFF2B451) : const Color(0xFFB7791F),
      MihrabAlertTone.sensitive => s.dark ? const Color(0xFFF08A7E) : const Color(0xFFB4473A),
      MihrabAlertTone.info => s.accent,
    };

class MihrabAlertFrame extends StatelessWidget {
  const MihrabAlertFrame({
    super.key,
    required this.style,
    required this.tone,
    required this.icon,
    required this.title,
    required this.body,
    required this.actions,
    this.footer,
  });

  final NetDialogStyle style;
  final MihrabAlertTone tone;
  final IconData icon;
  final String title;
  final List<Widget> body;
  /// Above the buttons, e.g. a "don't ask again" box.
  final Widget? footer;
  /// Secondary first, primary last; they share the width equally.
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) {
    final s = style;
    final c = mihrabAlertColor(s, tone);
    return Dialog(
      backgroundColor: s.surface,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 26, vertical: 24),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24), side: BorderSide(color: s.border)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(22, 22, 22, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: c.withValues(alpha: .16),
                border: Border.all(color: c.withValues(alpha: .55)),
              ),
              child: Icon(icon, color: c, size: 24),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title,
                  style: TextStyle(fontFamily: kFontUi, color: s.ink, fontSize: 19, fontWeight: FontWeight.w700, height: 1.3)),
            ),
          ]),
          const SizedBox(height: 14),
          ...body,
          if (footer != null) ...[const SizedBox(height: 4), footer!],
          const SizedBox(height: 14),
          Row(children: [for (var i = 0; i < actions.length; i++) ...[if (i > 0) const SizedBox(width: 10), Expanded(child: actions[i])]]),
        ]),
      ),
    );
  }
}

/// A tinted box in the badge colour, for what matters most in the window (the size, what is sent…).
class MihrabAlertBox extends StatelessWidget {
  const MihrabAlertBox({super.key, required this.style, required this.tone, required this.child});
  final NetDialogStyle style;
  final MihrabAlertTone tone;
  final Widget child;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
        decoration: BoxDecoration(
          color: mihrabAlertColor(style, tone).withValues(alpha: .10),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: mihrabAlertColor(style, tone).withValues(alpha: .28)),
        ),
        child: child,
      );
}

/// [onTap] null keeps the button locked (e.g. while a countdown runs).
Widget mihrabAlertPrimary(NetDialogStyle s, String label, VoidCallback? onTap) => FilledButton(
      style: FilledButton.styleFrom(
        backgroundColor: s.accent,
        foregroundColor: s.onAccent,
        disabledBackgroundColor: s.accent.withValues(alpha: .28),
        disabledForegroundColor: s.ink.withValues(alpha: .55),
        minimumSize: const Size(0, 48),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontFamily: kFontUi, fontSize: 15, fontWeight: FontWeight.w700),
      ),
      onPressed: onTap,
      child: Text(label, textAlign: TextAlign.center),
    );

Widget mihrabAlertSecondary(NetDialogStyle s, String label, VoidCallback? onTap) => OutlinedButton(
      style: OutlinedButton.styleFrom(
        foregroundColor: s.ink,
        disabledForegroundColor: s.ink.withValues(alpha: .45),
        backgroundColor: Colors.transparent,
        minimumSize: const Size(0, 48),
        side: BorderSide(color: s.border),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        textStyle: const TextStyle(fontFamily: kFontUi, fontSize: 15, fontWeight: FontWeight.w600),
      ),
      onPressed: onTap,
      child: Text(label, textAlign: TextAlign.center),
    );

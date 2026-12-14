// How money is shown in the zakat screens: always "number currency" left to right ("44.5k mad"), whatever the
// language, with the currency code in lower case so it stays quiet next to the number. Numbers of four digits and
// more are shortened (k, m, b); the zakat due can be shown exact.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import 'zakat_tour.dart';

String _trim(double x, int digits) {
  final t = x.toStringAsFixed(digits);
  return t.contains('.') ? t.replaceFirst(RegExp(r'\.?0+$'), '') : t;
}

/// 950 → "950", 1234 → "1.2k", 2_500_000 → "2.5m", 3e9 → "3b".
String compactNumber(double v) {
  final a = v.abs(), sign = v < 0 ? '−' : '';
  if (a >= 1e9) return '$sign${_trim(a / 1e9, 1)}b';
  if (a >= 1e6) return '$sign${_trim(a / 1e6, 1)}m';
  if (a >= 1e3) return '$sign${_trim(a / 1e3, 1)}k';
  return '$sign${_trim(a, 2)}';
}

/// "44.5k mad", isolated left to right so Arabic text around it cannot flip it.
String moneyText(double v, String code, {bool exact = false}) =>
    '⁦${exact ? _trim(v, 2) : compactNumber(v)} ${code.toLowerCase()}⁩';

/// A number field that shows "44.5k mad" when left and the bare number while typing. The currency is display
/// only: it comes from the settings and cannot be typed over.
class MoneyField extends StatefulWidget {
  const MoneyField({super.key, required this.value, required this.currency, required this.onChanged, this.autofocus = false, this.big = false, this.trailing});
  final double value;
  final String currency;
  final ValueChanged<double> onChanged;
  final bool autofocus;
  final bool big;

  /// Replaces the shown unit, e.g. a currency selector inside the field.
  final Widget? trailing;
  @override
  State<MoneyField> createState() => _MoneyFieldState();
}

class _MoneyFieldState extends State<MoneyField> {
  final focus = FocusNode();
  late final c = TextEditingController(text: _shown());
  late double value = widget.value;

  String _raw() => value == 0 ? '' : _trim(value, 2);
  String _shown() => value == 0 ? '' : widget.trailing != null ? compactNumber(value) : moneyText(value, widget.currency);

  @override
  void initState() {
    super.initState();
    focus.addListener(() {
      c.text = focus.hasFocus ? _raw() : _shown();
      if (focus.hasFocus) c.selection = TextSelection.collapsed(offset: c.text.length);
      if (mounted) setState(() {});
    });
    if (widget.autofocus) WidgetsBinding.instance.addPostFrameCallback((_) => focus.requestFocus());
  }

  @override
  void dispose() {
    focus.dispose();
    c.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final border = OutlineInputBorder(borderRadius: BorderRadius.circular(widget.big ? 12 : 9), borderSide: BorderSide(color: p.borderSubtle));
    // Left to right as a whole, so the unit sits after the number (on its right) while typing.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: TextField(
      controller: c,
      focusNode: focus,
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
      textAlign: widget.big ? TextAlign.start : TextAlign.center,
      textDirection: TextDirection.ltr,
      style: TextStyle(color: p.textPrimary, fontSize: widget.big ? 20 : 14, fontWeight: widget.big ? FontWeight.w600 : FontWeight.normal),
      decoration: InputDecoration(
        // Focused: no «0 mad» hint, only the unit beside the cursor.
        hintText: focus.hasFocus ? null : widget.trailing != null ? '0' : '0 ${widget.currency.toLowerCase()}',
        hintTextDirection: TextDirection.ltr,
        // While typing the currency stays beside the number, display only.
        suffixText: widget.trailing == null && focus.hasFocus ? widget.currency.toLowerCase() : null,
        suffixIcon: widget.trailing,
        suffixIconConstraints: const BoxConstraints(minWidth: 0, minHeight: 0),
        suffixStyle: TextStyle(color: p.textSecondary, fontSize: widget.big ? 15 : 12.5),
        isDense: !widget.big,
        filled: true,
        fillColor: widget.big ? p.bgSurfaceElevated : p.bgSurface,
        contentPadding: widget.big ? null : const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
        border: border,
        enabledBorder: border,
      ),
      onSubmitted: (_) => ZakatTour.submitted(),
      onChanged: (t) {
        if (!focus.hasFocus) return;
        value = double.tryParse(t) ?? 0;
        widget.onChanged(value);
      },
      ),
    );
  }
}

/// Three bars stacked (two below, one on top), flat: the usual sign for gold, and in grey for silver.
class IngotIcon extends StatelessWidget {
  const IngotIcon({super.key, required this.gold, this.size = 20});
  final bool gold;
  final double size;
  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(size, size * 0.8), painter: _BarsPainter(gold));
}

class _BarsPainter extends CustomPainter {
  _BarsPainter(this.gold);
  final bool gold;

  @override
  void paint(Canvas canvas, Size size) {
    final body = gold ? const Color(0xFFF2C230) : const Color(0xFFCDD3DA);
    final top = gold ? const Color(0xFFFFE07A) : const Color(0xFFF2F4F6);
    final edge = gold ? const Color(0xFFB8860B) : const Color(0xFF7D8792);
    final w = size.width, h = size.height;
    final bw = w * 0.5, bh = h * 0.46;
    // A bar: a trapezoid (narrower on top) with a lighter top face.
    void bar(double x, double y) {
      final inset = bw * 0.16;
      final path = Path()
        ..moveTo(x + inset, y)
        ..lineTo(x + bw - inset, y)
        ..lineTo(x + bw, y + bh)
        ..lineTo(x, y + bh)
        ..close();
      canvas.drawPath(path, Paint()..color = body);
      final face = Path()
        ..moveTo(x + inset, y)
        ..lineTo(x + bw - inset, y)
        ..lineTo(x + bw - inset * 1.6, y + bh * 0.38)
        ..lineTo(x + inset * 1.6, y + bh * 0.38)
        ..close();
      canvas.drawPath(face, Paint()..color = top);
      canvas.drawPath(path, Paint()
        ..color = edge
        ..style = PaintingStyle.stroke
        ..strokeWidth = w * 0.035
        ..strokeJoin = StrokeJoin.round);
    }

    bar(0, h - bh);
    bar(w - bw, h - bh);
    bar((w - bw) / 2, h - bh * 2 + bh * 0.08);
  }

  @override
  bool shouldRepaint(_BarsPainter old) => old.gold != gold;
}

/// One plain line: everything is computed on the phone and nothing leaves it.
Widget privacyLine(MihrabPalette p, MihrabI18n i18n) => Padding(
      padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
      child: Row(children: [
        Icon(Icons.lock_outline, size: 15, color: p.textSecondary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(i18n.tr('كل الحسابات تتم على هاتفك، ولا يخرج منه شيء من أموالك.', 'Everything is computed on your phone; nothing about your money leaves it.'),
              style: TextStyle(color: p.textSecondary, fontSize: 12)),
        ),
      ]),
    );

// Sharing the money log (approved preview): a summary image (whole card, or the chart alone) in the same dialog
// frame as the hadith and fawaid images (no aspect-ratio button), the same summary as text, and the whole log as a
// file the user saves or opens through the system picker. Everything is made on the phone.
import 'dart:convert';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/hijri.dart';
import '../core/hijri_sync.dart';
import '../i18n.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import 'zakat_engine.dart';
import 'zakat_log.dart';
import 'zakat_log_model.dart';
import 'zakat_money.dart';
import 'zakat_reminder.dart';
import 'zakat_settings.dart';
import 'zakat_vault.dart';

const _channel = MethodChannel('mihrab/platform');

/// What the image and the text both say.
class _Summary {
  _Summary(AppState s, MoneyLog log, MihrabI18n i18n) {
    final st = hawlStateOf(s, log);
    final z = zakatPrefs(s);
    final custom = Madhhab.values.where((m) => m.name == z['custom']).firstOrNull;
    final country = z['country'] as String? ?? s.countryCode;
    place = custom != null ? madhhabName(i18n, custom) : (country == null ? '' : countryReferenceLabel(i18n, country));
    code = zakatCurrency(s);
    nisab = currentNisab(s);
    total = st.total;
    start = st.start;
    end = st.end;
    broken = st.lastBroken;
    zakat = total >= nisab && start != null ? total * 0.025 : 0;
    final from = start ?? (st.points.isEmpty ? null : st.points.first.date);
    points = [for (final q in st.points) if (from == null || !q.date.isBefore(from)) q];
    if (points.length < 2) points = st.points;
    final cal = hijriCalendarOf(s);
    hijri = (DateTime d) {
      final h = cal.of(d);
      return h == null ? '${d.day}/${d.month}/${d.year}' : '${h.day} ${hijriMonthNames[h.month - 1]} ${h.year}';
    };
  }
  late final String place, code;
  late final double nisab, total, zakat;
  late final DateTime? start, end, broken;
  late final List<BalancePoint> points;
  late final String Function(DateTime) hijri;

  String verdict(MihrabI18n i18n) {
    if (start != null && broken == null) {
      return i18n.tr('بقي رصيدك فوق النصاب منذ بداية الحول، فإن تمّ الحول وجبت الزكاة.', 'Your balance stayed above the nisab since the hawl began.');
    }
    if (start != null) {
      return i18n.tf('نزل رصيدك عن النصاب {broken}، فبدأ حول جديد {start}.', 'Your balance fell below the nisab {broken}, so a new hawl began {start}.', {'broken': hijri(broken!), 'start': hijri(start!)});
    }
    return i18n.tr('رصيدك دون النصاب الآن، فلا حول جارٍ.', 'Your balance is below the nisab: no hawl is running.');
  }

  String text(MihrabI18n i18n) => [
        i18n.tr('ملخص زكاة المال', 'Zakat summary'),
        if (place.isNotEmpty) place,
        if (start != null) '${i18n.tr('بداية الحول', 'Hawl began')}: ${hijri(start!)}',
        if (end != null) '${i18n.tr('يوم الزكاة', 'Zakat day')}: ${hijri(end!)}',
        '${i18n.tr('المال', 'Wealth')}: ${moneyText(total, code)}',
        '${i18n.tr('النصاب', 'Nisab')}: ${moneyText(nisab, code)}',
        '${i18n.tr('الزكاة', 'Zakat')}: ${zakat > 0 ? moneyText(zakat, code, exact: true) : i18n.tr('لا زكاة', 'none')}',
        i18n.tr('— من تطبيق محراب، تقدير بحسب ما أُدخل.', '— from Mihrab, an estimate from what was entered.'),
      ].join('\n');
}

/// The share sheet of the money log.
Future<void> openLogShare(BuildContext context, AppState s, MoneyLog log, VoidCallback reload) {
  final i18n = MihrabI18n.of(context);
  return showModalBottomSheet<void>(
    context: context,
    backgroundColor: Colors.transparent,
    builder: (ctx) {
      final p = MihrabPalette.of(ctx);
      Widget row(IconData icon, String title, String sub, VoidCallback onTap) => Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Material(
              color: p.bgSurfaceElevated,
              borderRadius: BorderRadius.circular(12),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () {
                  Navigator.pop(ctx);
                  onTap();
                },
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(children: [
                    Icon(icon, color: p.accentPrimary, size: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(title, style: TextStyle(color: p.textPrimary, fontSize: 14)),
                        Text(sub, style: TextStyle(color: p.textSecondary, fontSize: 12)),
                      ]),
                    ),
                  ]),
                ),
              ),
            ),
          );
      return Container(
        decoration: BoxDecoration(color: p.bgSurface, borderRadius: const BorderRadius.vertical(top: Radius.circular(24))),
        padding: EdgeInsets.fromLTRB(16, 10, 16, 16 + MediaQuery.of(ctx).padding.bottom),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(child: Container(width: 38, height: 4, decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(4)))),
          const SizedBox(height: 10),
          Text(i18n.tr('مشاركة السجل', 'Share the log'), style: TextStyle(color: p.textPrimary, fontSize: 16, fontWeight: FontWeight.w700)),
          row(Icons.image_outlined, i18n.tr('صورة الملخص', 'Summary image'), i18n.tr('بطاقة جاهزة للإرسال', 'A card ready to send'),
              () => showDialog<void>(context: context, builder: (_) => _ShareImageDialog(state: s, log: log))),
          row(Icons.notes_rounded, i18n.tr('نص الملخص', 'Summary text'), i18n.tr('يُنسخ لتلصقه في رسالة', 'Copied to paste in a message'), () async {
            await Clipboard.setData(ClipboardData(text: _Summary(s, log, i18n).text(i18n)));
            if (context.mounted) showMihrabFeedback(context, i18n.tr('نُسخ الملخص.', 'Summary copied.'));
          }),
          row(Icons.file_upload_outlined, i18n.tr('حفظ ملف السجل', 'Save the log file'), i18n.tr('مشفّر بكلمة مرور، نسخة احتياطية أو لهاتف جديد', 'Sealed with a password; a backup or for a new phone'), () async {
            final password = await currentOrNewPassword(context);
            if (password == null) return;
            final sealed = await sealText(jsonEncode(log.toJson()), password);
            if (sealed == null) {
              if (context.mounted) showMihrabFeedback(context, i18n.tr('تعذّر تشفير الملف.', 'Could not seal the file.'));
              return;
            }
            final text = jsonEncode({'mihrabZakatLog': 2, 'sealed': sealed});
            final ok = await _channel.invokeMethod<bool>('saveDocument', {'name': 'mihrab-zakat-log.json', 'text': text});
            if (context.mounted && ok == true) showMihrabFeedback(context, i18n.tr('حُفظ الملف.', 'File saved.'));
          }),
          row(Icons.key_rounded, i18n.tr('كلمة مرور الملفات', 'File password'), i18n.tr('تُعرض بالبصمة أو قفل الهاتف', 'Shown after your fingerprint or lock'),
              () => openPasswordsSheet(context)),
          row(Icons.file_download_outlined, i18n.tr('فتح ملف سجل', 'Open a log file'), i18n.tr('يستبدل السجل الحالي بعد التأكيد', 'Replaces this log after you confirm'), () async {
            final text = await _channel.invokeMethod<String>('openDocument');
            if (text == null || !context.mounted) return;
            MoneyLog? read;
            try {
              final m = jsonDecode(text);
              if (m is Map && m['mihrabZakatLog'] == 2 && m['sealed'] is String) {
                // Saved passwords first, newest to oldest; then the user's.
                String? plain;
                for (final pw in await savedPasswords()) {
                  plain = await openSealed(m['sealed'] as String, pw.password);
                  if (plain != null) break;
                }
                while (plain == null && context.mounted) {
                  final pw = await askPassword(context);
                  if (pw == null) return;
                  plain = await openSealed(m['sealed'] as String, pw);
                  if (plain == null && context.mounted) showMihrabFeedback(context, i18n.tr('كلمة المرور غير صحيحة.', 'Wrong password.'));
                }
                if (plain != null) read = MoneyLog.fromJson(jsonDecode(plain));
              }
            } catch (_) {}
            if (!context.mounted) return;
            if (read == null) {
              showMihrabFeedback(context, i18n.tr('هذا ليس ملف سجل من محراب.', 'This is not a Mihrab log file.'));
              return;
            }
            final yes = await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                content: Text(i18n.tf('سيُستبدل سجلك الحالي بما في الملف ({length} قيدًا). هل تتابع؟', 'Your log will be replaced by the file ({length} records). Continue?', {'length': read!.entries.length})),
                actions: [
                  TextButton(onPressed: () => Navigator.pop(c, false), child: Text(i18n.tr('إلغاء', 'Cancel'))),
                  TextButton(onPressed: () => Navigator.pop(c, true), child: Text(i18n.tr('استبدال', 'Replace'))),
                ],
              ),
            );
            if (yes != true) return;
            await saveMoneyLog(s, read);
            reload();
            if (context.mounted) showMihrabFeedback(context, i18n.tr('فُتح السجل.', 'Log opened.'));
          }),
        ]),
      );
    },
  );
}

class _ShareImageDialog extends StatefulWidget {
  const _ShareImageDialog({required this.state, required this.log});
  final AppState state;
  final MoneyLog log;
  @override
  State<_ShareImageDialog> createState() => _ShareImageDialogState();
}

class _ShareImageDialogState extends State<_ShareImageDialog> {
  final _key = GlobalKey();
  bool _busy = false;
  bool _simple = false;

  static const _bg = Color(0xFF7FD6AE), _ink = Color(0xFF06261C), _soft = Color(0xFF085041);

  Future<void> _run(String method, String ok) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final boundary = _key.currentContext?.findRenderObject() as RenderRepaintBoundary?;
      if (boundary == null) throw StateError('no boundary');
      final image = await boundary.toImage(pixelRatio: 3);
      final data = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      final res = await _channel.invokeMethod<bool>(method, {
        'bytes': data!.buffer.asUint8List(),
        'filename': 'mihrab-zakat-${DateTime.now().millisecondsSinceEpoch}.png',
      });
      if (mounted) showMihrabFeedback(context, res == true ? ok : 'تعذّر إنشاء الصورة.');
    } catch (_) {
      if (mounted) showMihrabFeedback(context, 'تعذّر إنشاء الصورة.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _chip(MihrabPalette p, {required bool on, required VoidCallback onTap, required Widget child}) => Material(
        color: on ? p.accentPrimary.withValues(alpha: 0.16) : p.bgPrimary.withValues(alpha: 0.45),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(13), side: BorderSide(color: on ? p.accentPrimary : p.borderSubtle)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(onTap: onTap, child: Padding(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9), child: child)),
      );

  Widget _card(MihrabI18n i18n, _Summary m) {
    TextStyle t(double size, {bool bold = false, Color c = _ink}) => TextStyle(color: c, fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w400, height: 1.35);
    Widget cell(String k, String v, {bool ltr = false}) => Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(k, style: t(10.5, c: _soft)),
          Text(v, textDirection: ltr ? TextDirection.ltr : null, style: t(12.5)),
        ]);
    final chart = Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
      if (!_simple) ...[
        Text(i18n.tr('رصيدك خلال سنة الحول', 'Your balance over the hawl year'), style: t(12.5, bold: true)),
        const SizedBox(height: 6),
      ],
      SizedBox(height: _simple ? 46 : 150, child: CustomPaint(painter: _simple ? _SparkPainter(m) : _ChartPainter(m, i18n))),
      if (!_simple) ...[
      const SizedBox(height: 6),
      Row(children: [
        Container(width: 14, height: 3, color: _ink),
        const SizedBox(width: 5),
        Text(i18n.tr('رصيدك', 'Your balance'), style: t(10.5)),
        const SizedBox(width: 14),
        SizedBox(width: 14, height: 3, child: CustomPaint(painter: _DashPainter())),
        const SizedBox(width: 5),
        Text(i18n.tr('حد النصاب', 'Nisab line'), style: t(10.5)),
      ]),
      const SizedBox(height: 6),
      Text(m.verdict(i18n), style: t(11)),
      ],
    ]);
    return Container(
      width: 340,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: _bg, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        Row(children: [
          Expanded(child: Text(i18n.tr('ملخص زكاة المال', 'Zakat summary'), style: t(15, bold: true))),
          Text(i18n.tr('محراب', 'Mihrab'), style: t(11)),
        ]),
        if (m.place.isNotEmpty) Text(m.place, style: t(11, c: _soft)),
        ...[
          const SizedBox(height: 12),
          Text(i18n.tr('الزكاة المستحقة', 'Zakat due'), style: t(11, c: _soft)),
          Text(m.zakat > 0 ? moneyText(m.zakat, m.code, exact: true) : i18n.tr('لا زكاة', 'No zakat'), style: t(24, bold: true)),
          Container(height: 1, color: _ink.withValues(alpha: 0.2), margin: const EdgeInsets.symmetric(vertical: 12)),
          Row(children: [
            Expanded(child: cell(i18n.tr('بداية الحول', 'Hawl began'), m.start == null ? '—' : m.hijri(m.start!))),
            Expanded(child: cell(i18n.tr('يوم الزكاة', 'Zakat day'), m.end == null ? '—' : m.hijri(m.end!))),
          ]),
          const SizedBox(height: 8),
          Row(children: [
            Expanded(child: cell(i18n.tr('المال', 'Wealth'), moneyText(m.total, m.code))),
            Expanded(child: cell(i18n.tr('النصاب', 'Nisab'), moneyText(m.nisab, m.code))),
          ]),
          const SizedBox(height: 14),
        ],
        chart,
        const SizedBox(height: 8),
        Text(i18n.tr('تقدير بحسب ما أُدخل، وليس فتوى.', 'An estimate from what was entered, not a fatwa.'), style: t(10, c: _soft)),
      ]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final m = _Summary(widget.state, widget.log, i18n);
    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 760),
        child: Container(
          decoration: BoxDecoration(color: p.bgSecondary, borderRadius: BorderRadius.circular(22), border: Border.all(color: p.borderSubtle)),
          clipBehavior: Clip.antiAlias,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 12, 10),
              child: Row(children: [
                Expanded(child: Text(i18n.tr('صورة ملخص الزكاة', 'Zakat summary image'), style: mihrabDisplayStyle(context, fontSize: 18, color: p.accentPrimary))),
                TextButton(onPressed: () => Navigator.pop(context), child: Text(i18n.tr('إغلاق', 'Close'), style: TextStyle(color: p.textPrimary))),
              ]),
            ),
            Flexible(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14),
                child: Center(
                  child: FittedBox(
                    child: RepaintBoundary(
                      key: _key,
                      child: MediaQuery(
                        data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                        child: _card(i18n, m),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
              decoration: BoxDecoration(border: Border(top: BorderSide(color: p.borderSubtle))),
              child: Row(children: [
                Material(
                  color: p.accentPrimary,
                  borderRadius: BorderRadius.circular(13),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _busy ? null : () => _run('saveImageToGallery', i18n.tr('حُفظت الصورة في المعرض.', 'Saved to the gallery.')),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      child: Text(i18n.tr('تحميل', 'Save'), style: TextStyle(color: p.onAccent, fontSize: 13.5, fontWeight: FontWeight.w700)),
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                _chip(p,
                    on: false,
                    onTap: () => _busy ? null : _run('copyImageToClipboard', i18n.tr('نُسخت الصورة.', 'Image copied.')),
                    child: Text(i18n.tr('نسخ', 'Copy'), style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600))),
                const Spacer(),
                _chip(p,
                    on: _simple,
                    onTap: () => setState(() => _simple = !_simple),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      Icon(_simple ? Icons.short_text_rounded : Icons.insights_rounded, size: 17, color: p.textPrimary),
                      const SizedBox(width: 4),
                      Text(_simple ? i18n.tr('مبيان مختصر', 'Simple chart') : i18n.tr('مبيان مفصّل', 'Detailed chart'),
                          style: TextStyle(color: p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w700)),
                    ])),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}

class _DashPainter extends CustomPainter {
  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = const Color(0xFFA32D2D)
      ..strokeWidth = 2;
    for (var x = 0.0; x < size.width; x += 6) {
      canvas.drawLine(Offset(x, size.height / 2), Offset(x + 3.5, size.height / 2), paint);
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => false;
}

/// Balance line over the hawl, drawn left to right, against the dashed nisab line; dates under both ends.
class _ChartPainter extends CustomPainter {
  _ChartPainter(this.m, this.i18n);
  final _Summary m;
  final MihrabI18n i18n;

  static const _ink = Color(0xFF04342C), _soft = Color(0xFF085041), _red = Color(0xFFA32D2D);

  void _text(Canvas c, String s, Offset at, {double size = 9, Color color = _soft, TextAlign align = TextAlign.left, bool bold = false}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size, fontWeight: bold ? FontWeight.w700 : FontWeight.w400)),
      textDirection: TextDirection.rtl,
    )..layout();
    final dx = switch (align) {
      TextAlign.right => at.dx - tp.width,
      TextAlign.center => at.dx - tp.width / 2,
      _ => at.dx,
    };
    tp.paint(c, Offset(dx, at.dy));
    tp.dispose();
  }

  @override
  void paint(Canvas canvas, Size size) {
    const left = 34.0, top = 6.0, bottom = 30.0;
    final w = size.width - left, h = size.height - top - bottom;
    final plot = Rect.fromLTWH(left, top, w, h);
    canvas.drawRRect(RRect.fromRectAndRadius(plot, const Radius.circular(6)), Paint()..color = const Color(0x59FFFFFF));
    final pts = m.points;
    final peak = [for (final q in pts) q.total, m.nisab].fold<double>(1, (a, b) => a > b ? a : b) * 1.1;
    double y(double v) => plot.bottom - (v / peak).clamp(0, 1) * h;
    // Axis: 0, half, top.
    for (final v in [0.0, peak / 2, peak]) {
      _text(canvas, compactNumber(v), Offset(left - 4, y(v) - 6), align: TextAlign.right);
      if (v > 0) {
        canvas.drawLine(Offset(left, y(v)), Offset(plot.right, y(v)), Paint()
          ..color = const Color(0x1F06261C)
          ..strokeWidth = 0.8);
      }
    }
    if (pts.isNotEmpty) {
      final t0 = pts.first.date, t1 = pts.length > 1 ? pts.last.date : pts.first.date.add(const Duration(days: 1));
      final span = t1.difference(t0).inMinutes.toDouble().clamp(1, double.infinity);
      double x(DateTime d) => left + 4 + (d.difference(t0).inMinutes / span) * (w - 8);
      final line = Path();
      for (var i = 0; i < pts.length; i++) {
        final o = Offset(x(pts[i].date), y(pts[i].total));
        i == 0 ? line.moveTo(o.dx, o.dy) : line.lineTo(o.dx, o.dy);
      }
      final area = Path.from(line)
        ..lineTo(x(pts.last.date), plot.bottom)
        ..lineTo(x(pts.first.date), plot.bottom)
        ..close();
      canvas.drawPath(area, Paint()..color = const Color(0x380F6E56));
      canvas.drawPath(line, Paint()
        ..color = _ink
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.5
        ..strokeJoin = StrokeJoin.round);
      final a = Offset(x(pts.first.date), y(pts.first.total)), b = Offset(x(pts.last.date), y(pts.last.total));
      canvas.drawCircle(a, 4, Paint()..color = _ink);
      canvas.drawCircle(b, 5, Paint()..color = const Color(0xFF7FD6AE));
      canvas.drawCircle(b, 4, Paint()..color = _ink);
      _text(canvas, compactNumber(pts.first.total), a + const Offset(6, -14), color: _ink);
      _text(canvas, compactNumber(pts.last.total), b + const Offset(-6, -16), color: _ink, align: TextAlign.right, bold: true);
      // Dates under both ends.
      _text(canvas, m.start != null ? i18n.tr('بداية الحول', 'Hawl began') : i18n.tr('أول قيد', 'First record'), Offset(left, plot.bottom + 4));
      _text(canvas, m.hijri(pts.first.date), Offset(left, plot.bottom + 16));
      _text(canvas, i18n.tr('اليوم', 'Today'), Offset(plot.right, plot.bottom + 4), align: TextAlign.right);
      _text(canvas, m.hijri(pts.last.date), Offset(plot.right, plot.bottom + 16), align: TextAlign.right);
    }
    // Nisab: dashed red line with its chip.
    final ny = y(m.nisab);
    final dash = Paint()
      ..color = _red
      ..strokeWidth = 2;
    for (var x = left; x < plot.right; x += 8) {
      canvas.drawLine(Offset(x, ny), Offset((x + 5).clamp(left, plot.right), ny), dash);
    }
    final label = '${i18n.tr('النصاب', 'Nisab')} ${compactNumber(m.nisab)}';
    final tp = TextPainter(text: TextSpan(text: label, style: const TextStyle(color: Colors.white, fontSize: 9)), textDirection: TextDirection.rtl)..layout();
    final chip = RRect.fromRectAndRadius(Rect.fromLTWH(plot.right - tp.width - 14, ny - 8, tp.width + 10, 16), const Radius.circular(8));
    canvas.drawRRect(chip, Paint()..color = _red);
    tp.paint(canvas, Offset(chip.left + 5, ny - tp.height / 2));
    tp.dispose();
  }

  @override
  bool shouldRepaint(_ChartPainter old) => true;
}

/// The short chart: the balance line and the dashed nisab line only, no numbers or dates.
class _SparkPainter extends CustomPainter {
  _SparkPainter(this.m);
  final _Summary m;
  @override
  void paint(Canvas canvas, Size size) {
    final pts = m.points;
    final peak = [for (final q in pts) q.total, m.nisab].fold<double>(1, (a, b) => a > b ? a : b) * 1.15;
    double y(double v) => size.height - 3 - (v / peak).clamp(0, 1) * (size.height - 6);
    final ny = y(m.nisab);
    final dash = Paint()
      ..color = const Color(0xFFA32D2D)
      ..strokeWidth = 1.6;
    for (var x = 0.0; x < size.width; x += 7) {
      canvas.drawLine(Offset(x, ny), Offset(x + 4, ny), dash);
    }
    if (pts.length < 2) return;
    final t0 = pts.first.date;
    final span = pts.last.date.difference(t0).inMinutes.toDouble().clamp(1, double.infinity);
    final line = Path();
    for (var i = 0; i < pts.length; i++) {
      final o = Offset(pts[i].date.difference(t0).inMinutes / span * size.width, y(pts[i].total));
      i == 0 ? line.moveTo(o.dx, o.dy) : line.lineTo(o.dx, o.dy);
    }
    canvas.drawPath(line, Paint()
      ..color = const Color(0xFF04342C)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2.2
      ..strokeJoin = StrokeJoin.round);
  }

  @override
  bool shouldRepaint(_SparkPainter old) => true;
}

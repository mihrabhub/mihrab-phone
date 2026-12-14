// Quote from a PDF page: draw a box around a passage, read its text (PDF text layer, else on-device OCR),
// review/correct it, then hand it to the faidah editor.
import 'dart:ui' as ui;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import '../theme.dart';

const _channel = MethodChannel('mihrab/platform');

/// Returns the reviewed quote text, or null when cancelled.
Future<String?> showPdfQuotePicker(
  BuildContext context, {
  required Uint8List pageImage,
  required String pdfPath,
  required int pageIndex,
}) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PdfQuotePicker(image: pageImage, path: pdfPath, page: pageIndex),
    ),
  );
}

/// Review/correct OCR text before it becomes a quote.
Future<String?> showPdfQuoteReview(BuildContext context, String text) {
  return Navigator.of(context).push<String>(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => _PdfQuotePicker(image: Uint8List(0), path: '', page: 0, initialText: text),
    ),
  );
}

enum _Stage { pick, reading, review }

class _PdfQuotePicker extends StatefulWidget {
  const _PdfQuotePicker({required this.image, required this.path, required this.page, this.initialText});
  final String? initialText;
  final Uint8List image;
  final String path;
  final int page;
  @override
  State<_PdfQuotePicker> createState() => _PdfQuotePickerState();
}

class _PdfQuotePickerState extends State<_PdfQuotePicker> {
  double? _aspect;
  Offset? _a, _b; // fractions 0..1
  int _mode = 0; // 0 new box, 1 resize a corner, 2 move
  Offset? _last;
  _Stage _stage = _Stage.pick;
  String _source = '';
  String _error = '';
  bool _firstOcr = false;
  final _text = TextEditingController();

  @override
  void initState() {
    super.initState();
    if (widget.initialText != null) {
      _stage = _Stage.review;
      _source = 'ocr';
      _text.text = widget.initialText!;
      return;
    }
    ui.decodeImageFromList(widget.image, (img) {
      if (mounted) setState(() => _aspect = img.width / img.height);
      img.dispose();
    });
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Rect? get _rect {
    if (_a == null || _b == null) return null;
    final r = Rect.fromPoints(_a!, _b!);
    return r.width < 0.02 || r.height < 0.01 ? null : r;
  }

  Future<void> _read({bool forceOcr = false}) async {
    final r = _rect;
    if (r == null) return;
    var ready = true;
    try {
      ready = await _channel.invokeMethod<bool>('pdfOcrReady') ?? true;
    } catch (_) {}
    setState(() {
      _stage = _Stage.reading;
      _error = '';
      _firstOcr = !ready;
    });
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('pdfExtractText', {
        'path': widget.path,
        'pageIndex': widget.page,
        'l': r.left,
        't': r.top,
        'r': r.right,
        'b': r.bottom,
        'forceOcr': forceOcr,
      });
      final text = ((res?['text'] as String?) ?? '').trim();
      if (!mounted) return;
      setState(() {
        _source = (res?['source'] as String?) ?? '';
        _text.text = text;
        _stage = _Stage.review;
        if (text.isEmpty) _error = 'لم يُعثر على نص في هذا الجزء. يمكنك كتابته بنفسك أو إعادة التحديد.';
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _stage = _Stage.pick;
        _error = _firstOcr
            ? 'تعذّر تحميل نموذج القراءة العربية. تحقق من الاتصال بالإنترنت ثم أعد المحاولة.'
            : 'تعذّرت قراءة النص. أعد المحاولة.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Scaffold(
      backgroundColor: p.bgPrimary,
      appBar: AppBar(
        backgroundColor: p.bgSecondary,
        foregroundColor: p.textPrimary,
        title: Text(
          _stage == _Stage.review ? 'راجع نص الاقتباس' : 'اقتباس من الصفحة',
          style: mihrabDisplayStyle(context, fontSize: 18, color: p.textPrimary),
        ),
      ),
      body: SafeArea(
        top: false,
        child: switch (_stage) {
          _Stage.pick => _pick(p),
          _Stage.reading => _reading(p),
          _Stage.review => _review(p),
        },
      ),
    );
  }

  Widget _pick(MihrabPalette p) {
    final r = _rect;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(children: [
          Icon(Icons.crop_free_rounded, size: 18, color: p.accentPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Text('ارسم مستطيلًا حول الفقرة، ثم اسحب زواياه لتعديله أو حرّكه من وسطه.',
                style: TextStyle(color: p.textSecondary, fontSize: 13.5)),
          ),
        ]),
      ),
      Expanded(
        child: _aspect == null
            ? const Center(child: CircularProgressIndicator())
            : Center(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: AspectRatio(
                    aspectRatio: _aspect!,
                    child: LayoutBuilder(builder: (context, c) {
                      Offset frac(Offset local) => Offset(
                            (local.dx / c.maxWidth).clamp(0.0, 1.0),
                            (local.dy / c.maxHeight).clamp(0.0, 1.0),
                          );
                      return GestureDetector(
                        onPanStart: (d) => setState(() {
                          _error = '';
                          final pt = frac(d.localPosition);
                          final r = _rect;
                          _mode = 0;
                          if (r != null) {
                            final tolX = 30 / c.maxWidth, tolY = 30 / c.maxHeight;
                            bool near(double x, double y) => (pt.dx - x).abs() < tolX && (pt.dy - y).abs() < tolY;
                            if (near(r.left, r.top)) {
                              _a = r.bottomRight; _b = r.topLeft; _mode = 1;
                            } else if (near(r.right, r.top)) {
                              _a = r.bottomLeft; _b = r.topRight; _mode = 1;
                            } else if (near(r.left, r.bottom)) {
                              _a = r.topRight; _b = r.bottomLeft; _mode = 1;
                            } else if (near(r.right, r.bottom)) {
                              _a = r.topLeft; _b = r.bottomRight; _mode = 1;
                            } else if (r.contains(pt)) {
                              _mode = 2;
                              _last = pt;
                            }
                          }
                          if (_mode == 0) {
                            _a = pt;
                            _b = pt;
                          }
                        }),
                        onPanUpdate: (d) => setState(() {
                          final pt = frac(d.localPosition);
                          if (_mode == 2 && _a != null && _b != null && _last != null) {
                            final r = Rect.fromPoints(_a!, _b!);
                            final dx = (pt.dx - _last!.dx).clamp(-r.left, 1 - r.right);
                            final dy = (pt.dy - _last!.dy).clamp(-r.top, 1 - r.bottom);
                            _a = _a! + Offset(dx, dy);
                            _b = _b! + Offset(dx, dy);
                            _last = pt;
                          } else {
                            _b = pt;
                          }
                        }),
                        child: Stack(fit: StackFit.expand, children: [
                          Image.memory(widget.image, fit: BoxFit.fill, gaplessPlayback: true),
                          if (r != null) ...[
                            // Dim outside the selection.
                            CustomPaint(painter: _DimPainter(r, p.accentPrimary)),
                          ],
                        ]),
                      );
                    }),
                  ),
                ),
              ),
      ),
      if (_error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(_error, textAlign: TextAlign.center, style: TextStyle(color: const Color(0xFFE07A6A), fontSize: 13)),
        ),
      Padding(
        padding: const EdgeInsets.all(14),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: p.accentPrimary,
            foregroundColor: p.onAccent,
            minimumSize: const Size.fromHeight(48),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          ),
          onPressed: r == null ? null : () => _read(),
          icon: const Icon(Icons.text_snippet_outlined),
          label: const Text('استخراج النص', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
        ),
      ),
    ]);
  }

  Widget _reading(MihrabPalette p) => Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          CircularProgressIndicator(color: p.accentPrimary),
          const SizedBox(height: 16),
          Text('يقرأ النص…', style: TextStyle(color: p.textPrimary, fontSize: 15)),
          if (_firstOcr) ...[
            const SizedBox(height: 6),
            Text('أول مرة: يُحمَّل نموذج القراءة العربية (نحو 1.4 MB).',
                style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
          ],
        ]),
      );

  Widget _review(MihrabPalette p) {
    final ocr = _source == 'ocr';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
        child: Row(children: [
          Icon(ocr ? Icons.document_scanner_outlined : Icons.text_fields_rounded, size: 18, color: p.accentPrimary),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              ocr ? 'قُرئ بالمسح الضوئي — راجع النص وصحّح ما يلزم.' : 'قُرئ من طبقة النص في الملف.',
              style: TextStyle(color: p.textSecondary, fontSize: 13),
            ),
          ),
        ]),
      ),
      if (_error.isNotEmpty)
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(_error, style: TextStyle(color: const Color(0xFFE07A6A), fontSize: 13)),
        ),
      Expanded(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 6),
          child: TextField(
            controller: _text,
            maxLines: null,
            expands: true,
            textAlignVertical: TextAlignVertical.top,
            textDirection: TextDirection.rtl,
            style: TextStyle(fontFamily: kFontDisplay, fontSize: 18, height: 1.8, color: p.textPrimary),
            decoration: InputDecoration(
              filled: true,
              fillColor: p.bgSurface,
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.borderSubtle)),
              enabledBorder:
                  OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.borderSubtle)),
            ),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(14, 6, 14, 14),
        child: Row(children: [
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
            onPressed: () => widget.initialText != null
                ? Navigator.pop(context)
                : setState(() {
                    _stage = _Stage.pick;
                    _error = '';
                  }),
            child: Text(widget.initialText != null ? 'إلغاء' : 'إعادة التحديد', style: TextStyle(color: p.textPrimary)),
          ),
          if (!ocr && widget.initialText == null) ...[
            const SizedBox(width: 8),
            OutlinedButton(
              style: OutlinedButton.styleFrom(minimumSize: const Size(0, 48)),
              onPressed: () => _read(forceOcr: true),
              child: Text('مسح ضوئي', style: TextStyle(color: p.textPrimary)),
            ),
          ],
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: p.accentPrimary,
                foregroundColor: p.onAccent,
                minimumSize: const Size(0, 48),
              ),
              onPressed: () {
                final t = _text.text.trim();
                if (t.isNotEmpty) Navigator.pop(context, t);
              },
              icon: const Icon(Icons.edit_note_rounded),
              label: const Text('حفظ الفائدة', style: TextStyle(fontWeight: FontWeight.w700)),
            ),
          ),
        ]),
      ),
    ]);
  }
}

class _DimPainter extends CustomPainter {
  _DimPainter(this.r, this.accent);
  final Rect r;
  final Color accent;

  @override
  void paint(Canvas canvas, Size size) {
    final sel = Rect.fromLTRB(r.left * size.width, r.top * size.height, r.right * size.width, r.bottom * size.height);
    final outside = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(RRect.fromRectAndRadius(sel, const Radius.circular(6)));
    canvas.drawPath(outside, Paint()..color = const Color(0x88000000));
    canvas.drawRRect(
      RRect.fromRectAndRadius(sel, const Radius.circular(6)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..color = accent,
    );
    final dot = Paint()..color = accent;
    final ring = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2;
    for (final o in [sel.topLeft, sel.topRight, sel.bottomLeft, sel.bottomRight]) {
      canvas.drawCircle(o, 8, dot);
      canvas.drawCircle(o, 8, ring);
    }
  }

  @override
  bool shouldRepaint(covariant _DimPainter old) => old.r != r;
}

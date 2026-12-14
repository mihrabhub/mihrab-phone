// Direct text selection on a PDF page image: long-press a word, drag the two handles, save as a faidah.
// Words (with boxes) come from the PDF text layer, or from on-device OCR for scanned pages.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

const _channel = MethodChannel('mihrab/platform');

class PdfWord {
  PdfWord(this.text, this.l, this.t, this.r, this.b, this.line);
  final String text;
  final double l, t, r, b; // fractions of the displayed page
  final int line;
}

class PdfPageWords {
  PdfPageWords(this.words, this.ocr);
  final List<PdfWord> words;
  final bool ocr;
}

/// Holds the current selection (one page at a time) and caches page words.
class PdfSelectionController extends ChangeNotifier {
  String? path;
  final Map<int, PdfPageWords> _cache = {};
  final Set<int> _loading = {};
  String error = '';

  int? page;
  int a = 0, b = 0;

  bool get active => page != null;
  bool isLoading(int p) => _loading.contains(p);
  PdfPageWords? wordsOf(int p) => _cache[p];

  int get start => a < b ? a : b;
  int get end => a < b ? b : a;

  String get selectedText {
    final w = page == null ? null : _cache[page!];
    if (w == null) return '';
    return w.words.sublist(start, end + 1).map((e) => e.text).join(' ');
  }

  bool get selectedIsOcr => page != null && (_cache[page!]?.ocr ?? false);

  void clear() {
    if (page == null && error.isEmpty) return;
    page = null;
    error = '';
    notifyListeners();
  }

  void resetDocument(String? newPath) {
    if (newPath == path) return;
    path = newPath;
    _cache.clear();
    page = null;
    notifyListeners();
  }

  Future<PdfPageWords?> load(int p) async {
    final cached = _cache[p];
    if (cached != null) return cached;
    if (path == null || _loading.contains(p)) return null;
    _loading.add(p);
    error = '';
    notifyListeners();
    try {
      final res = await _channel.invokeMapMethod<String, dynamic>('pdfPageWords', {'path': path, 'pageIndex': p});
      final raw = (res?['words'] as List?) ?? const [];
      final words = <PdfWord>[
        for (final w in raw)
          if (w is List && w.length >= 6)
            PdfWord('${w[0]}', (w[1] as num).toDouble(), (w[2] as num).toDouble(), (w[3] as num).toDouble(),
                (w[4] as num).toDouble(), (w[5] as num).toInt()),
      ];
      final out = PdfPageWords(words, res?['source'] == 'ocr');
      _cache[p] = out;
      return out;
    } catch (e) {
      error = 'تعذّر تجهيز نص الصفحة. تحقق من الاتصال إن كانت أول مرة تُقرأ فيها صفحة مصوّرة.';
      return null;
    } finally {
      _loading.remove(p);
      notifyListeners();
    }
  }

  void select(int p, int i) {
    page = p;
    a = i;
    b = i;
    notifyListeners();
  }

  void moveHandle(bool first, int i) {
    if (first) {
      if (a <= b) {
        a = i;
      } else {
        b = i;
      }
    } else {
      if (a <= b) {
        b = i;
      } else {
        a = i;
      }
    }
    notifyListeners();
  }
}

/// Transparent layer laid exactly over a page image.
class PdfSelectLayer extends StatefulWidget {
  const PdfSelectLayer({
    super.key,
    required this.controller,
    required this.pageIndex,
    required this.accent,
    required this.onNoText,
  });
  final PdfSelectionController controller;
  final int pageIndex;
  final Color accent;

  /// Long-press on a page where no words could be found.
  final VoidCallback onNoText;

  @override
  State<PdfSelectLayer> createState() => _PdfSelectLayerState();
}

class _PdfSelectLayerState extends State<PdfSelectLayer> {
  PdfSelectionController get c => widget.controller;
  bool? _dragFirst;

  int? _nearest(Offset local, Size size, List<PdfWord> words) {
    if (words.isEmpty) return null;
    final fx = local.dx / size.width, fy = local.dy / size.height;
    var best = 0;
    var bd = double.infinity;
    for (var i = 0; i < words.length; i++) {
      final w = words[i];
      final dx = fx < w.l ? w.l - fx : (fx > w.r ? fx - w.r : 0.0);
      final dy = fy < w.t ? w.t - fy : (fy > w.b ? fy - w.b : 0.0);
      // Vertical distance weighs more: stay on the line under the finger.
      final d = dx * size.width + dy * size.height * 2.5;
      if (d < bd) {
        bd = d;
        best = i;
      }
    }
    return best;
  }

  Future<void> _longPress(Offset local, Size size) async {
    HapticFeedback.selectionClick();
    final words = c.wordsOf(widget.pageIndex) ?? await c.load(widget.pageIndex);
    if (!mounted || words == null) return;
    if (words.words.isEmpty) {
      widget.onNoText();
      return;
    }
    final i = _nearest(local, size, words.words);
    if (i != null) c.select(widget.pageIndex, i);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => LayoutBuilder(builder: (context, box) {
        final size = Size(box.maxWidth, box.maxHeight);
        final mine = c.page == widget.pageIndex;
        final words = c.wordsOf(widget.pageIndex)?.words;
        final children = <Widget>[
          Positioned.fill(
            child: GestureDetector(
              behavior: HitTestBehavior.translucent,
              onLongPressStart: (d) => _longPress(d.localPosition, size),
              onLongPressMoveUpdate: mine && words != null
                  ? (d) {
                      final i = _nearest(d.localPosition, size, words);
                      if (i != null) c.moveHandle(false, i);
                    }
                  : null,
            ),
          ),
        ];
        if (c.isLoading(widget.pageIndex)) {
          children.add(Center(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: BoxDecoration(color: const Color(0xCC000000), borderRadius: BorderRadius.circular(20)),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
                SizedBox(width: 8),
                Text('يجهّز النص…', style: TextStyle(color: Colors.white, fontSize: 13)),
              ]),
            ),
          ));
        }
        if (mine && words != null && words.isNotEmpty) {
          final s = c.start.clamp(0, words.length - 1), e = c.end.clamp(0, words.length - 1);
          // One highlight box per line.
          final byLine = <int, Rect>{};
          for (var i = s; i <= e; i++) {
            final w = words[i];
            final r = Rect.fromLTRB(w.l * size.width, w.t * size.height, w.r * size.width, w.b * size.height);
            byLine[w.line] = byLine[w.line]?.expandToInclude(r) ?? r;
          }
          for (final r in byLine.values) {
            children.add(Positioned.fromRect(
              rect: r.inflate(1.5),
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: widget.accent.withValues(alpha: 0.28),
                    borderRadius: BorderRadius.circular(2),
                  ),
                ),
              ),
            ));
          }
          final first = words[s], last = words[e];
          // RTL: the selection starts at the right edge of the first word and ends at the left edge of the last.
          children.add(_handle(Offset(first.r * size.width, first.t * size.height), true, size, words, top: true));
          children.add(_handle(Offset(last.l * size.width, last.b * size.height), false, size, words, top: false));
        }
        return Stack(clipBehavior: Clip.none, children: children);
      }),
    );
  }

  Widget _handle(Offset at, bool first, Size size, List<PdfWord> words, {required bool top}) {
    const d = 22.0;
    return Positioned(
      left: at.dx - d / 2,
      top: top ? at.dy - d : at.dy,
      width: d,
      height: d,
      child: Listener(
        behavior: HitTestBehavior.opaque,
        onPointerDown: (_) => _dragFirst = first,
        onPointerMove: (ev) {
          if (_dragFirst != first) return;
          final rb = context.findRenderObject() as RenderBox?;
          if (rb == null) return;
          final local = rb.globalToLocal(ev.position);
          final i = _nearest(local, size, words);
          if (i != null) c.moveHandle(first, i);
        },
        onPointerUp: (_) => _dragFirst = null,
        onPointerCancel: (_) => _dragFirst = null,
        child: Container(
          decoration: BoxDecoration(
            color: widget.accent,
            shape: BoxShape.circle,
            border: Border.all(color: Colors.white, width: 2),
            boxShadow: const [BoxShadow(color: Color(0x44000000), blurRadius: 4)],
          ),
        ),
      ),
    );
  }
}

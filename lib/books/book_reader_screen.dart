// Museum-grade 1:1 Print-Matched Islamic Book Reader ("قارئ الكتب والمتون"):
// - Exact 1:1 page count matching original printed/PDF edition (28 = 28)
// - Static full-screen fixed page geometry: toggling top/bottom floating chrome NEVER shifts height or resets page
// - Per-page Auto-Fit optimal font size via TextPainter binary search: fills each fixed page cleanly with ZERO inner scrollbar
// - Gallery-style temporary Pinch-to-Zoom & Double-Tap Zoom (1.0x - 3.5x) on BOTH Formatted Text and PDF pages
// - Font Family selector (Amiri / IBM Plex Arabic / Hafs) with balanced visual metrics
// - Real structured TOC, Jump-to-Page dialog, Book Notes/Fawaid, In-Book Search, and Audio Dock
import 'dart:async';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../lessons/library_service.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/svg_canvas.dart';
import '../fawaid/fawaid_editor.dart';
import '../fawaid/pdf_quote_picker.dart';
import '../fawaid/pdf_select_layer.dart';
import '../widgets/honorifics.dart';
import '../fawaid/fawaid_pages.dart';
import '../fawaid/fawaid_service.dart';
import 'books_service.dart';
import '../core/diag_log.dart';
import '../core/net_guard.dart';

typedef _ReaderPalette = ({
  Color outerBg,
  Color pageBg,
  Color chromeBg,
  Color ink,
  Color verseInk,
  Color muted,
  Color accent,
  Color border,
  Color innerBorder,
});

class BookReaderScreen extends StatefulWidget {
  const BookReaderScreen({
    super.key,
    required this.book,
    this.initialPage = 0,
    this.openAudioBar = false,
  });

  final ReadableBook book;
  final int initialPage;
  final bool openAudioBar;

  @override
  State<BookReaderScreen> createState() => _BookReaderScreenState();
}

class _BookReaderScreenState extends State<BookReaderScreen> {
  final _sel = PdfSelectionController();
  bool _selWasActive = false;
  void _onSel() {
    if (_sel.active != _selWasActive) {
      _selWasActive = _sel.active;
      if (mounted) setState(() {});
    }
  }

  late int _pageIndex;
  late PageController _pageCtrl;
  late PageController _pdfPageCtrl;
  final _scrollCtrl = ScrollController();
  final _pdfScrollCtrl = ScrollController();
  bool _chromeVisible = true;
  late bool _audioBarOpen;
  bool _isZoomed = false;
  int? _pendingTextScrollPage;

  // Cache for TextPainter optimal font size per (pageIndex, fontFamily, width, height)
  final Map<String, double> _fitSizeCache = {};

  // Direct PDF state
  bool _pdfLoading = false;

  /// While a remote PDF downloads: bytes received and the size, read from the platform every half second.
  (int, int)? _pdfProgress;
  Timer? _pdfProgressTimer;

  void _watchDownload(bool on) {
    _pdfProgressTimer?.cancel();
    _pdfProgress = null;
    if (!on) return;
    _pdfProgressTimer = Timer.periodic(const Duration(milliseconds: 500), (_) async {
      try {
        final m = await const MethodChannel('mihrab/platform').invokeMapMethod<String, dynamic>('pdfProgress');
        final done = (m?['done'] as num?)?.toInt() ?? 0, total = (m?['total'] as num?)?.toInt() ?? 0;
        if (mounted && _pdfLoading && done > 0) setState(() => _pdfProgress = (done, total));
      } catch (_) {}
    });
  }
  String? _pdfError;
  String? _pdfPath;
  int _pdfPageCount = 0;
  String _selectedText = '';
  int _pdfCurrentPage = 0;
  int _lastPdfRenderW = 0;
  final Map<int, Uint8List> _pdfPageCache = {};
  final Map<int, MemoryImage> _pdfImageCache = {};

  // Passive single-tap detector for SelectionArea (so tapping text toggles chrome without blocking selection)
  Offset? _textTapDownPos;
  DateTime? _textTapDownAt;
  int _textActivePointers = 0;
  bool _textTapMoved = false;
  bool _textHadSelectionOnDown = false;
  Timer? _textChromeTapTimer;
  DateTime? _lastChromeToggleAt;

  // Vertical (scroll) PDF mode: one zoomable/pannable column of pages.
  final _vCtrl = TransformationController();
  double? _docAspect; // width / height of the book's (cropped) pages
  double _vExtent = 0; // height of one page slot incl. gap, at scale 1
  double _vViewportH = 0;
  int? _vPendingPage; // page to show once the column is laid out
  static const double _vGap = 12;

  // Chrome visibility before a zoom hid it (null = not hidden by zoom).
  bool? _chromeBeforeZoom;
  final Set<int> _pdfInFlight = {};

  BooksService get _svc => BooksService.instance;
  LibraryService get _lib => LibraryService.instance;

  /// Text pages exist only for generated books (OpenITI, Quranpedia); everything else is a PDF.
  bool get _isPdf => widget.book.pages.isEmpty;
  bool get _isPaged => _svc.layoutMode == BookLayoutMode.paged;

  @override
  void initState() {
    super.initState();
    _sel.addListener(_onSel);
    _pageIndex = widget.initialPage.clamp(0, 999999);
    _pdfCurrentPage = _pageIndex;
    _pageCtrl = PageController(initialPage: _pageIndex);
    _pdfPageCtrl = PageController(initialPage: _pdfCurrentPage);
    _audioBarOpen = widget.openAudioBar && widget.book.hasAudio;
    _svc.addListener(_onChanged);
    _lib.addListener(_onChanged);
    _scrollCtrl.addListener(_onContinuousScroll);
    _pdfScrollCtrl.addListener(_onPdfScroll);
    _vCtrl.addListener(_onVTransform);
    _vPendingPage = _pageIndex;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _svc.updatePosition(widget.book.id, _pageIndex, 0.5, pageCount: _isPdf ? null : widget.book.pages.length);
      if (_isPdf) _ensurePdfLoaded();
    });
  }

  @override
  void dispose() {
    NetGuard.instance.useStyle(NetFeature.books, null);
    _pdfProgressTimer?.cancel();
    _textChromeTapTimer?.cancel();
    _sel.removeListener(_onSel);
    _sel.dispose();
    _svc.removeListener(_onChanged);
    _lib.removeListener(_onChanged);
    _scrollCtrl.removeListener(_onContinuousScroll);
    _pdfScrollCtrl.removeListener(_onPdfScroll);
    _scrollCtrl.dispose();
    _pdfScrollCtrl.dispose();
    _pageCtrl.dispose();
    _pdfPageCtrl.dispose();
    _vCtrl.removeListener(_onVTransform);
    _vCtrl.dispose();
    if (_pdfPath != null) _svc.closePdf();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _onContinuousScroll() {
    if (!_scrollCtrl.hasClients || _isPdf || _isPaged || widget.book.pages.isEmpty) return;
    final maxExt = _scrollCtrl.position.maxScrollExtent;
    final frac = maxExt <= 0 ? 1.0 : (_scrollCtrl.offset / maxExt).clamp(0.0, 1.0);
    final approx = (frac * (widget.book.pages.length - 1)).round().clamp(0, widget.book.pages.length - 1);
    if (approx != _pageIndex) {
      setState(() => _pageIndex = approx);
    }
    _svc.updatePosition(widget.book.id, approx, frac);
  }

  void _onPdfScroll() {
    if (!_pdfScrollCtrl.hasClients || _pdfPageCount <= 0 || _isPaged) return;
    final maxExt = _pdfScrollCtrl.position.maxScrollExtent;
    if (maxExt <= 0) return;
    final approx = ((_pdfScrollCtrl.offset / maxExt) * (_pdfPageCount - 1)).round().clamp(0, _pdfPageCount - 1);
    if (approx != _pdfCurrentPage) {
      setState(() => _pdfCurrentPage = approx);
    }
  }

  void _goToPage(int index) {
    if (_isPdf) {
      if (_pdfPageCount <= 0) return;
      final target = index.clamp(0, _pdfPageCount - 1);
      setState(() {
        _pdfCurrentPage = target;
        _isZoomed = false;
      });
      if (_isPaged) {
        if (_pdfPageCtrl.hasClients) {
          _pdfPageCtrl.animateToPage(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
        }
      } else {
        _vJumpTo(target);
      }
      _savePdfPosition(target);
      return;
    }

    final total = widget.book.pages.length;
    if (total == 0) return;
    final target = index.clamp(0, total - 1);
    setState(() {
      _pageIndex = target;
      _isZoomed = false;
    });
    _svc.updatePosition(widget.book.id, target, 0.5);
    if (_isPaged) {
      if (_pageCtrl.hasClients) {
        _pageCtrl.animateToPage(target, duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
      }
    } else if (_scrollCtrl.hasClients && total > 1) {
      final maxExt = _scrollCtrl.position.maxScrollExtent;
      _scrollCtrl.animateTo((target / (total - 1)) * maxExt,
          duration: const Duration(milliseconds: 220), curve: Curves.easeOutCubic);
    }
  }

  Future<void> _ensurePdfLoaded({String? overridePath}) async {
    final source = overridePath ?? _svc.localPdfOf(widget.book.id).ifEmpty(widget.book.pdfUrl);
    if (source.isEmpty) {
      setState(() {
        _pdfPath = null;
        _pdfPageCount = 0;
        _pdfError = null;
        _pdfLoading = false;
      });
      return;
    }
    if (_pdfPath == source && _pdfPageCount > 0) return;
    DiagLog.instance.add('book', 'open ${widget.book.id}: size="${widget.book.sizeLabel}" remote=${source.startsWith('http')}');
    // A remote PDF not yet cached: the blocked window, and on a data plan a question when it is large (5 MB+).
    if (source.startsWith('http') && !await _svc.pdfCached(widget.book.id)) {
      // The spinner shows while the network is checked, never the «no PDF» card.
      if (mounted) setState(() => _pdfLoading = true);
      final bytes = BooksService.sizeBytes(widget.book.sizeLabel);
      final large = bytes == null || bytes >= 5 * 1024 * 1024;
      DiagLog.instance.add('book', 'not cached: bytes=$bytes large=$large');
      final ok = await NetGuard.instance.allow(NetFeature.books, bytes: bytes, askOnMetered: large);
      if (!mounted) return;
      if (!ok) {
        setState(() {
          _pdfLoading = false;
          _pdfError = 'network';
        });
        return;
      }
    }

    setState(() {
      _pdfLoading = true;
      _pdfError = null;
      _pdfPageCache.clear();
      _pdfImageCache.clear();
      _pdfInFlight.clear();
    });
    try {
      _watchDownload(source.startsWith('http'));
      final info = await _svc.openPdf(source, cacheKey: widget.book.id);
      _watchDownload(false);
      if (!mounted) return;
      if (info == null || info.pageCount <= 0) {
        setState(() {
          _pdfLoading = false;
          _pdfError = 'empty';
        });
        return;
      }
      final startPdf = _pageIndex.clamp(0, info.pageCount - 1);
      setState(() {
        _pdfPath = info.path;
        _sel.resetDocument(info.path);
        _pdfPageCount = info.pageCount;
        _pdfCurrentPage = startPdf;
        _pdfLoading = false;
      });
      _vPendingPage = startPdf;
      _savePdfPosition(startPdf);
      if (_isPaged) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && _pdfPageCtrl.hasClients) _pdfPageCtrl.jumpToPage(startPdf);
        });
      }
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _pdfLoading = false;
        _pdfError = e.toString();
      });
    }
  }

  Future<void> _pickAndAttachPdf() async {
    final picked = await _svc.pickPdfFile();
    if (picked == null || picked.isEmpty || !mounted) return;
    _svc.attachLocalPdf(widget.book.id, picked);
    await _ensurePdfLoaded(overridePath: picked);
  }

  void _savePdfPosition(int page) {
    if (_pdfPageCount <= 0) return;
    _svc.updatePosition(widget.book.id, page, 0.5, pageCount: _pdfPageCount);
  }

  void _setPdfPage(int page) {
    if (page == _pdfCurrentPage) return;
    setState(() => _pdfCurrentPage = page);
    _savePdfPosition(page);
    if (_lastPdfRenderW > 0) _prefetchAdjacentPdfPages(page, _lastPdfRenderW);
  }

  /// Zoom started: hide the bars, remembering whether they were shown. Zoom ended: put them back as they were.
  void _onZoomState(bool zoomed) {
    if (zoomed == _isZoomed) return;
    setState(() {
      _isZoomed = zoomed;
      if (zoomed) {
        _chromeBeforeZoom ??= _chromeVisible;
        _chromeVisible = false;
      } else if (_chromeBeforeZoom != null) {
        _chromeVisible = _chromeBeforeZoom!;
        _chromeBeforeZoom = null;
      }
    });
  }

  void _toggleChrome() {
    final now = DateTime.now();
    if (_lastChromeToggleAt != null && now.difference(_lastChromeToggleAt!).inMilliseconds < 180) {
      return;
    }
    _lastChromeToggleAt = now;
    setState(() {
      _chromeVisible = !_chromeVisible;
      // A manual toggle while zoomed decides what stays after the zoom ends.
      if (_chromeBeforeZoom != null) _chromeBeforeZoom = _chromeVisible;
    });
  }

  void _onVTransform() {
    if (_isPaged || _vExtent <= 0 || _pdfPageCount <= 0) return;
    final m = _vCtrl.value;
    final scale = m.getMaxScaleOnAxis();
    final y = -m.getTranslation().y / scale; // content y at the top of the screen
    final mid = y + (_vViewportH / scale) * 0.35;
    // At the very bottom the last pages share the screen, so the page under the top third is not the
    // last one: count the end of the document as the last page (100%).
    final maxY = _vGap + _pdfPageCount * _vExtent - _vViewportH / scale;
    final atEnd = maxY > 0 && y >= maxY - 4;
    _setPdfPage(atEnd ? _pdfPageCount - 1 : ((mid - _vGap) / _vExtent).floor().clamp(0, _pdfPageCount - 1));
    _onZoomState(scale > 1.04);
  }

  void _vJumpTo(int page) {
    if (_vExtent <= 0) {
      _vPendingPage = page;
      return;
    }
    final totalH = _vGap + _pdfPageCount * _vExtent;
    final maxY = (totalH - _vViewportH).clamp(0.0, double.infinity);
    final y = (page * _vExtent).clamp(0.0, maxY);
    _vCtrl.value = Matrix4.translationValues(0, -y, 0);
  }

  void _prefetchAdjacentPdfPages(int center, int widthPx) {
    if (_pdfPath == null || _pdfPageCount <= 0 || widthPx <= 0 || !mounted) return;
    final offsets = MihrabPerfConfig.of(context).pdfPrefetchOffsets;
    for (final offset in offsets) {
      final p = center + offset;
      if (p >= 0 && p < _pdfPageCount) {
        _requestPdfPage(p, widthPx, prefetch: false);
      }
    }
  }

  void _requestPdfPage(int pageIndex, int widthPx, {bool prefetch = true}) {
    final path = _pdfPath;
    if (path == null) return;
    _lastPdfRenderW = widthPx;
    if (_pdfPageCache.containsKey(pageIndex)) {
      if (prefetch) _prefetchAdjacentPdfPages(pageIndex, widthPx);
      return;
    }
    if (_pdfInFlight.contains(pageIndex)) return;
    _pdfInFlight.add(pageIndex);
    _svc.renderPdfPage(path, pageIndex, widthPx).then((bytes) {
      _pdfInFlight.remove(pageIndex);
      if (!mounted || bytes == null) return;
      final cap = MihrabPerfConfig.of(context).pdfCacheCap;
      if (_pdfPageCache.length >= cap) {
        final farthest = _pdfPageCache.keys.reduce(
          (a, b) => (a - _pdfCurrentPage).abs() > (b - _pdfCurrentPage).abs() ? a : b,
        );
        _pdfPageCache.remove(farthest);
        _pdfImageCache.remove(farthest);
      }
      final provider = MemoryImage(bytes);
      _pdfImageCache[pageIndex] = provider;
      // Decode PNG into GPU texture immediately so flipping to this page has zero white flash.
      precacheImage(provider, context).catchError((_) {});
      setState(() {
        _pdfPageCache[pageIndex] = bytes;
        if (_docAspect == null) {
          final a = _pngAspect(bytes);
          if (a != null) {
            _docAspect = a;
            _vPendingPage ??= _pdfCurrentPage; // slot size changed: keep the reader on the same page
          }
        }
      });
      if (prefetch) _prefetchAdjacentPdfPages(pageIndex, widthPx);
    }).catchError((_) {
      _pdfInFlight.remove(pageIndex);
    });
  }

  _ReaderPalette _paperColors(BuildContext context) {
    final p = MihrabPalette.of(context);
    return switch (_svc.paperTheme) {
      BookPaperTheme.ivory => (
          outerBg: const Color(0xFFE7DFCE),
          pageBg: const Color(0xFFFBF7EE),
          chromeBg: const Color(0xF5F3ECDC),
          ink: const Color(0xFF1D2E27),
          verseInk: const Color(0xFF1A5E48),
          muted: const Color(0xFF6B6556),
          accent: const Color(0xFF967335),
          border: const Color(0x66BFA46E),
          innerBorder: const Color(0x38BFA46E),
        ),
      BookPaperTheme.dark => (
          outerBg: const Color(0xFF0E1012),
          pageBg: const Color(0xFF171A1D),
          chromeBg: const Color(0xF5202428),
          ink: const Color(0xFFECE6DA),
          verseInk: const Color(0xFF8CD3B0),
          muted: const Color(0xFF9AA2AA),
          accent: const Color(0xFFE5AE78),
          border: const Color(0x38E5AE78),
          innerBorder: const Color(0x1FE5AE78),
        ),
      BookPaperTheme.mihrab => (
          outerBg: p.bgPrimary,
          pageBg: p.bgSecondary,
          chromeBg: p.bgSurfaceElevated.withValues(alpha: 0.96),
          ink: p.textPrimary,
          verseInk: p.accentPrimary,
          muted: p.textSecondary,
          accent: p.accentPrimary,
          border: p.borderSubtle,
          innerBorder: p.borderSubtle.withValues(alpha: 0.55),
        ),
    };
  }

  /// Binary-searches the largest comfortable font size so the ENTIRE page
  /// (all paragraphs, headings, and footnotes) fits strictly inside [availH] with ZERO scroll & ZERO clip.
  double _computeOptimalFontSize(BookPage pg, double availW, double availH) {
    final fam = _svc.flutterFontName;
    final scale = _svc.fontMetricScale;
    final cacheKey = '${pg.number}_${fam}_${availW.round()}_${availH.round()}';
    final cached = _fitSizeCache[cacheKey];
    if (cached != null) return cached;

    double measurePageHeight(double baseSize) {
      final sz = baseSize * scale;
      final lh = baseSize >= 17 ? 1.62 : 1.50;
      final paraGap = (baseSize * 0.45).clamp(5.0, 10.0);
      var totalH = 0.0;

      for (var i = 0; i < pg.paragraphs.length; i++) {
        final isHead = pg.headings.contains(i);
        final paraText = pg.paragraphs[i];
        if (paraText.startsWith('[IMG:')) {
          totalH += availW * 0.5 + paraGap;
          continue;
        }
        const k = Color(0xFF000000);
        final isPoetry = paraText.contains('***') || paraText.contains('۞');
        final isVerseCard = !isHead && !isPoetry && _isStandaloneOpeningVerse(paraText);
        final effectiveW = (isPoetry || isVerseCard) ? (availW - 26).clamp(160.0, availW) : availW;
        if (isPoetry) {
          final sep = paraText.contains('***') ? '***' : '۞';
          final parts = paraText.split(sep).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
          final prevIsPoetry = i > 0 && (pg.paragraphs[i - 1].contains('***') || pg.paragraphs[i - 1].contains('۞'));
          if (!prevIsPoetry) totalH += 14.0; // group card top/bottom padding + border
          if (parts.length == 2) {
            for (final hem in parts) {
              final tp = TextPainter(
                text: TextSpan(text: hem, style: TextStyle(fontFamily: fam, fontSize: (sz * 0.96).clamp(10.0, 20.0), height: lh * 0.94)),
                textDirection: TextDirection.rtl,
              )..layout(maxWidth: effectiveW);
              totalH += tp.height + 3.0;
            }
            totalH += 6.0;
          } else {
            final tp = TextPainter(
              text: TextSpan(text: paraText, style: TextStyle(fontFamily: fam, fontSize: sz, height: lh)),
              textDirection: TextDirection.rtl,
            )..layout(maxWidth: effectiveW);
            totalH += tp.height + paraGap;
          }
          if (totalH > availH + 40) return totalH;
          continue;
        }
        final tp = TextPainter(
          text: _buildRichParagraph(paraText, sz, lh, k, k, k, isHead, plainForMeasure: true),
          textDirection: TextDirection.rtl,
          textAlign: isVerseCard ? TextAlign.center : _paragraphAlign(pg, i, false),
        )..layout(maxWidth: effectiveW);
        totalH += tp.height + paraGap + (isVerseCard ? 19.0 : 0.0);
        if (totalH > availH + 40) return totalH;
      }

      if (pg.footnotes.isNotEmpty) {
        totalH += 14.0; // separator rule + spacing
        final fnSz = (sz * 0.76).clamp(9.5, 13.5);
        for (var i = 0; i < pg.footnotes.length; i++) {
          final tp = TextPainter(
            text: TextSpan(
              text: '(${pg.footnoteStart + i}) ${pg.footnotes[i]}',
              style: TextStyle(fontFamily: fam, fontSize: fnSz, height: 1.42),
            ),
            textDirection: TextDirection.rtl,
          )..layout(maxWidth: availW);
          totalH += tp.height + 3.0;
          if (totalH > availH + 40) return totalH;
        }
      }
      return totalH;
    }

    // Fast binary search between 9.5pt and 21.5pt with 4% height safety margin (zero clipping, full width)
    final safeH = availH * 0.96;
    var lo = 9.5;
    var hi = 21.5;
    var best = lo;
    if (measurePageHeight(hi) <= safeH) {
      best = hi;
    } else {
      for (var iter = 0; iter < 9; iter++) {
        final mid = (lo + hi) * 0.5;
        if (measurePageHeight(mid) <= safeH) {
          best = mid;
          lo = mid;
        } else {
          hi = mid;
        }
      }
    }

    if (_fitSizeCache.length > 80) _fitSizeCache.clear();
    _fitSizeCache[cacheKey] = best;
    return best;
  }

  /// Centre headings, cover lines and paragraphs the book centres; everything else starts at the right edge.
  /// (No full justification: on a phone-width column it opens wide gaps between Arabic words.)
  TextAlign _paragraphAlign(BookPage pg, int i, bool coverLike) =>
      (coverLike || pg.headings.contains(i) || pg.centered.contains(i)) ? TextAlign.center : TextAlign.start;

  static RegExp get _honorificRe => kHonorificRe;
  static ({String? asset, String top, String bottom})? _honorificSpec(String raw) => honorificSpec(raw);

  static final _verseRefNumericRe = RegExp(r'^[0-9٠-٩][\s0-9٠-٩:،,؛/\-–—]*$');
  static final _verseRefSurahRe = RegExp(r'^[\u0621-\u064A\u064B-\u065F\s]+:\s*[0-9٠-٩][\s0-9٠-٩:،,؛/\-–—]*$');
  static final _footnoteTokenRe = RegExp(r'^\(\s*[0-9٠-٩]{1,3}\s*\)$');
  static final _arabicLetterRe = RegExp(r'[\u0621-\u064A]');

  /// Returns true ONLY when `[...]` is a genuine Quranic verse/surah reference
  /// immediately following an explicit verse closing (`﴾`, `}`, or `)` of a verse).
  static bool _isQuranicVerseRef(String precedingText, String bracketToken) {
    if (bracketToken.length < 3 || !bracketToken.startsWith('[') || !bracketToken.endsWith(']')) {
      return false;
    }
    final inner = bracketToken.substring(1, bracketToken.length - 1).trim();
    if (inner.isEmpty) return false;
    final isNumericRef = _verseRefNumericRe.hasMatch(inner);
    final isSurahRef = !isNumericRef && _verseRefSurahRe.hasMatch(inner);
    if (!isNumericRef && !isSurahRef) return false;

    // Scan backwards past whitespace and non-letter punctuation to find what precedes `[...]`.
    var idx = precedingText.length - 1;
    while (idx >= 0) {
      final ch = precedingText[idx];
      if (RegExp(r'[\s\.،,؛;:!؟?"«»\-\–\—•·*]').hasMatch(ch)) {
        idx--;
        continue;
      }
      if (ch == '﴾' || ch == '}') return true;
      if (ch == ')') {
        final openIdx = precedingText.lastIndexOf('(', idx);
        if (openIdx >= 0) {
          final inside = precedingText.substring(openIdx + 1, idx);
          if (_arabicLetterRe.allMatches(inside).length >= 6) return true;
        }
      }
      return false;
    }
    return false;
  }

  TextSpan _buildRichParagraph(
    String text,
    double fontSize,
    double lineHeight,
    Color ink,
    Color verseInk,
    Color accent,
    bool isHeading, {
    bool plainForMeasure = false,
    bool isFootnoteLine = false,
  }) {
    final fam = _svc.flutterFontName;
    final baseStyle = TextStyle(
      fontFamily: fam,
      color: isHeading ? verseInk : ink,
      fontSize: isHeading ? fontSize + 1.2 : fontSize,
      fontWeight: isHeading ? FontWeight.w700 : FontWeight.w400,
      height: lineHeight,
    );
    final children = <InlineSpan>[];
    final re = RegExp('﴿[^﴾]+﴾|\\[[^\\]]{1,32}\\]|\\(\\s*[0-9٠-٩]{1,3}\\s*\\)|${_honorificRe.pattern}');

    // Inline marks from the book file: bold (U+E000/E001) and the book's accent colour (U+E002/E003).
    var bold = false;
    var colour = false;
    final buf = StringBuffer();
    final seenPlain = StringBuffer();
    void flush() {
      if (buf.isEmpty) return;
      final seg = buf.toString();
      buf.clear();
      var style = baseStyle;
      if (bold) style = style.copyWith(fontWeight: FontWeight.w700);
      if (colour) style = style.copyWith(color: verseInk);
      // Keep verses in the exact same reading font (no Uthmani Hafs switch), highlighted in verseInk.
      final verseStyle = style.copyWith(color: verseInk, fontWeight: FontWeight.w600);
      final verseBracketStyle = style.copyWith(color: accent.withValues(alpha: 0.85), fontWeight: FontWeight.w600);
      final fnBaseStyle = style.copyWith(
        color: accent,
        fontSize: (fontSize * 0.78).clamp(9.5, 15.0),
        fontWeight: FontWeight.w700,
      );
      final fnSuperStyle = TextStyle(
        fontFamily: fam,
        color: accent,
        fontSize: (fontSize * 0.64).clamp(8.5, 12.5),
        fontWeight: FontWeight.w700,
        height: 1.0,
      );
      var cursor = 0;
      for (final m in re.allMatches(seg)) {
        if (m.start > cursor) {
          final plainChunk = seg.substring(cursor, m.start);
          children.add(TextSpan(text: plainChunk, style: style));
          seenPlain.write(plainChunk);
        }
        final tok = seg.substring(m.start, m.end);
        if (tok.startsWith('﴿') && tok.endsWith('﴾') && tok.length > 2) {
          children.add(TextSpan(text: '﴿ ', style: verseBracketStyle));
          children.add(TextSpan(text: tok.substring(1, tok.length - 1).trim(), style: verseStyle));
          children.add(TextSpan(text: ' ﴾', style: verseBracketStyle));
        } else if (tok.startsWith('[') && tok.endsWith(']')) {
          if (_isQuranicVerseRef(seenPlain.toString(), tok)) {
            if (plainForMeasure) {
              children.add(TextSpan(text: tok, style: style.copyWith(fontSize: (fontSize * 0.72).clamp(8.5, 13.0))));
            } else {
              // Indivisible lowerscript verse-reference badge (never splits across end of line!)
              children.add(
                WidgetSpan(
                  alignment: PlaceholderAlignment.baseline,
                  baseline: TextBaseline.alphabetic,
                  child: Transform.translate(
                    offset: const Offset(0, 2.5),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 2),
                      child: Text(
                        tok,
                        style: TextStyle(
                          fontFamily: fam,
                          color: ink.withValues(alpha: 0.58),
                          fontSize: (fontSize * 0.70).clamp(8.5, 12.5),
                          fontWeight: FontWeight.w500,
                          height: 1.0,
                        ),
                        textScaler: TextScaler.noScaling,
                      ),
                    ),
                  ),
                ),
              );
            }
          } else {
            // Normal editorial/poetry-meter brackets like [الطويل]: keep standard reading text style!
            children.add(TextSpan(text: tok, style: style));
          }
        } else if (_footnoteTokenRe.hasMatch(tok)) {
          final isLeadingFootnoteLabel = isFootnoteLine && seenPlain.isEmpty;
          if (plainForMeasure || isLeadingFootnoteLabel) {
            children.add(TextSpan(text: tok, style: fnBaseStyle));
          } else {
            // Clean superscript footnote marker in body text
            children.add(
              WidgetSpan(
                alignment: PlaceholderAlignment.baseline,
                baseline: TextBaseline.alphabetic,
                child: Transform.translate(
                  offset: Offset(0, -(fontSize * 0.28).clamp(3.0, 5.5)),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: Text(
                      tok,
                      style: fnSuperStyle,
                      textScaler: TextScaler.noScaling,
                    ),
                  ),
                ),
              ),
            );
          }
        } else {
          final spec = _honorificSpec(tok);
          if (spec != null) {
            if (plainForMeasure) {
              children.add(TextSpan(text: ' ${spec.top} ', style: style.copyWith(fontSize: (fontSize * 0.75).clamp(9.0, 14.0))));
            } else {
              children.add(
                WidgetSpan(
                  alignment: PlaceholderAlignment.middle,
                  child: HonorificGlyph(
                    asset: spec.asset,
                    top: spec.top,
                    bottom: spec.bottom,
                    color: ink.withValues(alpha: 0.92),
                    fontSize: fontSize,
                  ),
                ),
              );
            }
          } else {
            children.add(TextSpan(text: tok, style: style));
          }
        }
        seenPlain.write(tok);
        cursor = m.end;
      }
      if (cursor < seg.length) {
        final tail = seg.substring(cursor);
        children.add(TextSpan(text: tail, style: style));
        seenPlain.write(tail);
      }
    }

    for (final r in text.runes) {
      switch (r) {
        case 0xE000:
          flush();
          bold = true;
        case 0xE001:
          flush();
          bold = false;
        case 0xE002:
          flush();
          colour = true;
        case 0xE003:
          flush();
          colour = false;
        default:
          buf.writeCharCode(r);
      }
    }
    flush();
    if (children.isEmpty) return TextSpan(text: '', style: baseStyle);
    if (children.length == 1 && children.first is TextSpan) return children.first as TextSpan;
    return TextSpan(children: children, style: baseStyle);
  }

  void _openJumpToPageDialog(int total, int current) {
    final c = _paperColors(context);
    final i18n = MihrabI18n.of(context);
    final ctrl = TextEditingController(text: '${current + 1}');
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: c.pageBg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(color: c.border),
        ),
        title: Text(
          i18n.tr('الانتقال إلى صفحة', 'Go to Page'),
          style: TextStyle(fontFamily: kFontDisplay, color: c.accent, fontSize: 17, fontWeight: FontWeight.w700),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          keyboardType: TextInputType.number,
          style: TextStyle(color: c.ink, fontSize: 16, fontWeight: FontWeight.w700),
          decoration: InputDecoration(
            hintText: '1 - $total',
            hintStyle: TextStyle(color: c.muted),
            filled: true,
            fillColor: c.outerBg.withValues(alpha: 0.45),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: c.border),
            ),
          ),
          onSubmitted: (val) {
            final numVal = int.tryParse(val.trim());
            Navigator.pop(ctx);
            if (numVal != null) _goToPage((numVal - 1).clamp(0, total - 1));
          },
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(i18n.tr('إلغاء', 'Cancel'), style: TextStyle(color: c.muted)),
          ),
          TextButton(
            onPressed: () {
              final numVal = int.tryParse(ctrl.text.trim());
              Navigator.pop(ctx);
              if (numVal != null) _goToPage((numVal - 1).clamp(0, total - 1));
            },
            child: Text(i18n.tr('انتقال', 'Go'), style: TextStyle(color: c.accent, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  int get _curPage => _isPdf ? _pdfCurrentPage : _pageIndex;
  int get _pageTotal => _isPdf ? _pdfPageCount : widget.book.pages.length;
  String _printedLabel(int i) => !_isPdf && i < widget.book.pages.length ? '${widget.book.pages[i].number}' : '${i + 1}';

  Faidah _newFaidah(FaidahScope scope, {String quote = ''}) {
    final i = _curPage;
    return Faidah(
      id: FawaidService.instance.newId(),
      kind: kFaidahBook,
      targetId: widget.book.id,
      targetTitle: widget.book.title,
      author: widget.book.author,
      scope: scope,
      pageFrom: i,
      pageTo: i,
      pageFromLabel: _printedLabel(i),
      pageToLabel: _printedLabel(i),
      section: _isPdf ? '' : widget.book.headingForPage(i),
      quote: quote,
    );
  }

  Future<void> _editFaidah(Faidah f) => showFaidahEditor(
        context,
        f,
        pageCount: _pageTotal,
        pageLabelOf: _printedLabel,
        onOpenAll: () => openFawaidTarget(context, kFaidahBook, widget.book.id, widget.book.title),
      );

  void _openNotesSheet() =>
      _editFaidah(_newFaidah(_pageTotal > 0 && _pageTotal < 60 ? FaidahScope.whole : FaidahScope.range));

  void _tapPdf() {
    if (_sel.active) {
      _sel.clear();
    } else {
      _toggleChrome();
    }
  }

  Future<void> _saveSelection() async {
    final text = _sel.selectedText;
    final ocr = _sel.selectedIsOcr;
    final page = _sel.page;
    _sel.clear();
    if (text.trim().isEmpty || page == null) return;
    if (!ocr) {
      _saveQuote(text);
      return;
    }
    // OCR may misread: review first.
    final q = await showPdfQuoteReview(context, text);
    if (q != null && mounted) _saveQuote(q);
  }

  Widget _selectionBar(_ReaderPalette c) {
    Widget btn(IconData icon, String label, VoidCallback onTap, {bool main = false}) => InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(14),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              Icon(icon, size: 18, color: main ? c.accent : c.ink),
              if (label.isNotEmpty) ...[
                const SizedBox(width: 6),
                Text(label,
                    style: TextStyle(color: main ? c.accent : c.ink, fontSize: 13.5, fontWeight: main ? FontWeight.w700 : FontWeight.w600)),
              ],
            ]),
          ),
        );
    return Material(
      color: c.pageBg,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.border)),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        btn(Icons.edit_note_rounded, 'حفظ الفائدة', _saveSelection, main: true),
        Container(width: 1, height: 22, color: c.border),
        btn(Icons.copy_rounded, 'نسخ', () {
          Clipboard.setData(ClipboardData(text: _sel.selectedText));
          _sel.clear();
          showMihrabFeedback(context, 'نُسخ النص.', duration: const Duration(seconds: 2));
        }),
        Container(width: 1, height: 22, color: c.border),
        btn(Icons.crop_free_rounded, '', () {
          _sel.clear();
          _pdfQuote();
        }),
        btn(Icons.close_rounded, '', _sel.clear),
      ]),
    );
  }

  Future<void> _pdfQuote() async {
    final path = _pdfPath;
    final img = _pdfPageCache[_pdfCurrentPage];
    if (path == null || img == null) {
      showMihrabFeedback(context, 'انتظر حتى تظهر الصفحة.');
      return;
    }
    final q = await showPdfQuotePicker(context, pageImage: img, pdfPath: path, pageIndex: _pdfCurrentPage);
    if (q != null && mounted) _saveQuote(q);
  }

  void _saveQuote(String text) {
    final q = text.replaceAll(RegExp('[-]'), '').replaceAll(RegExp(r'\s+'), ' ').trim();
    if (q.isEmpty) return;
    _editFaidah(_newFaidah(FaidahScope.quote, quote: q));
  }

  void _openTocSheet() {
    final c = _paperColors(context);
    final i18n = MihrabI18n.of(context);
    final entries = widget.book.toc;
    // One width for every number box, sized to the longest page number, so the column stays even.
    final digits = entries.fold<int>(1, (m, e) => '${e.pageIndex + 1}'.length > m ? '${e.pageIndex + 1}'.length : m);
    final numW = 16.0 + digits * 7.5;
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: c.pageBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 16, 18, 10),
              child: Text(
                i18n.tr('فهرس الكتاب', 'Table of Contents'),
                style: TextStyle(fontFamily: kFontDisplay, fontSize: 18, color: c.accent, fontWeight: FontWeight.w700),
              ),
            ),
            Divider(height: 1, color: c.border),
            if (_isPdf || entries.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 34),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.menu_book_outlined, size: 36, color: c.muted),
                    const SizedBox(height: 10),
                    Text(
                      _isPdf
                          ? i18n.tr('لا يوجد فهرس متاح لملف PDF هذا', 'No table of contents available for this PDF')
                          : i18n.tr('لا يوجد فهرس مفصّل لهذا الكتاب', 'No detailed table of contents for this book'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.ink, fontSize: 14.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      i18n.tr('يمكنك الانتقال مباشرة إلى أي صفحة بالضغط على رقم الصفحة في الشريط السفلي.',
                          'Tap the page number in the bottom bar to jump directly to any page.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: c.muted, fontSize: 12.5, height: 1.5),
                    ),
                  ],
                ),
              )
            else
              Flexible(
                child: ListView.separated(
                  shrinkWrap: true,
                  itemCount: entries.length,
                  separatorBuilder: (_, _) => Divider(height: 1, color: c.border),
                  itemBuilder: (ctx, i) {
                    final entry = entries[i];
                    final active = entry.pageIndex == _pageIndex;
                    return ListTile(
                      leading: Container(
                        width: numW < 30 ? 30 : numW,
                        height: 28,
                        decoration: BoxDecoration(
                          color: active ? c.accent : c.accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(8),
                        ),
                        alignment: Alignment.center,
                        child: Text(
                          '${entry.pageIndex + 1}',
                          style: TextStyle(
                            color: active ? Colors.white : c.accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      title: Text(
                        entry.title,
                        style: TextStyle(
                          color: active ? c.accent : c.ink,
                          fontSize: 14,
                          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                        ),
                      ),
                      onTap: () {
                        Navigator.pop(ctx);
                        _goToPage(entry.pageIndex);
                      },
                    );
                  },
                ),
              ),
          ],
        ),
      ),
    );
  }

  void _openSearchSheet() {
    final c = _paperColors(context);
    final i18n = MihrabI18n.of(context);
    final ctrl = TextEditingController();
    Timer? debounce;
    var cachedHits = const <BookSearchHit>[];
    var visibleLimit = 20;
    var activeQuery = '';

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: c.pageBg,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final shownCount = cachedHits.length < visibleLimit ? cachedHits.length : visibleLimit;
          final hasMore = cachedHits.length > shownCount;
          return Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
            child: SizedBox(
              height: 460,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: TextField(
                      controller: ctrl,
                      autofocus: true,
                      onChanged: (val) {
                        debounce?.cancel();
                        debounce = Timer(const Duration(milliseconds: 260), () {
                          if (!ctx.mounted) return;
                          final q = val.trim();
                          setSheet(() {
                            activeQuery = q;
                            visibleLimit = 20;
                            cachedHits = q.length < 2 ? const [] : _svc.searchInsideBook(widget.book, q);
                          });
                        });
                      },
                      style: TextStyle(color: c.ink, fontSize: 14),
                      decoration: InputDecoration(
                        hintText: i18n.tr('ابحث داخل الكتاب (دون تشكيل)…', 'Search inside book…'),
                        hintStyle: TextStyle(color: c.muted),
                        prefixIcon: Icon(Icons.search_rounded, color: c.accent),
                        filled: true,
                        fillColor: c.outerBg.withValues(alpha: 0.45),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide: BorderSide(color: c.border),
                        ),
                      ),
                    ),
                  ),
                  if (activeQuery.isNotEmpty && cachedHits.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 6),
                      child: Text(
                        i18n.tParams('bookreaderscreen.ShowingShowncountOfArgResultsa7f79f0', {'shownCount': '${shownCount}', 'arg2': '${cachedHits.length}'}, 'عرض {shownCount} من أصل {arg2} نتيجة', 'Showing {shownCount} of {arg2} results'),
                        style: TextStyle(color: c.muted, fontSize: 11.8, fontWeight: FontWeight.w600),
                      ),
                    ),
                  Expanded(
                    child: activeQuery.length < 2
                        ? Center(
                            child: Text(
                              i18n.tr('اكتب كلمتين أو حرفين على الأقل للبحث.', 'Type at least 2 characters to search.'),
                              style: TextStyle(color: c.muted, fontSize: 13),
                            ),
                          )
                        : cachedHits.isEmpty
                            ? Center(
                                child: Text(
                                  i18n.tr('لا توجد نتائج مطابقة.', 'No matching results.'),
                                  style: TextStyle(color: c.muted, fontSize: 13),
                                ),
                              )
                            : ListView.separated(
                                itemCount: shownCount + (hasMore ? 1 : 0),
                                separatorBuilder: (_, _) => Divider(height: 1, color: c.border),
                                itemBuilder: (ctx, i) {
                                  if (i == shownCount) {
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 16),
                                      child: OutlinedButton(
                                        style: OutlinedButton.styleFrom(
                                          foregroundColor: c.accent,
                                          side: BorderSide(color: c.border),
                                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                        ),
                                        onPressed: () => setSheet(() => visibleLimit += 20),
                                        child: Text(
                                          i18n.tParams('bookreaderscreen.ShowMoreArgRemaininge4d1113', {'arg1': '${cachedHits.length - shownCount}'}, 'عرض المزيد ({arg1} متبقية)', 'Show more ({arg1} remaining)'),
                                          style: const TextStyle(fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                    );
                                  }
                                  final hit = cachedHits[i];
                                  return ListTile(
                                    title: Text(
                                      hit.pageLabel,
                                      style: TextStyle(color: c.accent, fontSize: 13.2, fontWeight: FontWeight.w700),
                                    ),
                                    subtitle: Text(
                                      hit.snippet,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: c.ink, fontSize: 12.5, height: 1.5),
                                    ),
                                    onTap: () {
                                      debounce?.cancel();
                                      Navigator.pop(ctx);
                                      if (_isPdf) {
                                        _svc.updateReaderSettings(newSourceFormat: BookSourceFormat.text);
                                      }
                                      _goToPage(hit.pageIndex);
                                    },
                                  );
                                },
                              ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    ).whenComplete(() => debounce?.cancel());
  }

  void _openAppearanceSheet() {
    final i18n = MihrabI18n.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ListenableBuilder(
        listenable: _svc,
        builder: (ctx, _) {
          final c = _paperColors(ctx);
          final p = MihrabPalette.of(ctx);
          return Container(
            decoration: BoxDecoration(
              color: c.pageBg,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
              border: Border(top: BorderSide(color: c.border)),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 20),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      i18n.tr('إعدادات القراءة', 'Reading Settings'),
                      style: TextStyle(fontFamily: kFontDisplay, fontSize: 18, color: c.accent, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 14),

                    // Section 1: "المظهر" (Circular Orbs)
                    Text(
                      i18n.tr('المظهر', 'Appearance'),
                      style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 10),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        for (final item in [
                          (BookPaperTheme.ivory, i18n.tr('ورق عاجي', 'Ivory'), const Color(0xFFFBF7EE), const Color(0xFF967335)),
                          (BookPaperTheme.mihrab, i18n.tr('قالب محراب', 'Mihrab'), p.bgPrimary, p.accentPrimary),
                          (BookPaperTheme.dark, i18n.tr('داكن هادئ', 'Calm Dark'), const Color(0xFF171A1D), const Color(0xFFE5AE78)),
                        ])
                          _PaperOrbSwatch(
                            label: item.$2,
                            primaryColor: item.$3,
                            accentColor: item.$4,
                            ringColor: c.accent,
                            surfaceBg: c.pageBg,
                            textColor: _svc.paperTheme == item.$1 ? c.accent : c.muted,
                            selected: _svc.paperTheme == item.$1,
                            onTap: () => _svc.updateReaderSettings(newPaperTheme: item.$1),
                          ),
                      ],
                    ),
                    const SizedBox(height: 16),

                    // Section 3: "وضع العرض" (Horizontal Fixed Pages vs Vertical Scroll)
                    Text(
                      i18n.tr('وضع العرض', 'Display Mode'),
                      style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: _ModeBtn(
                            label: i18n.tr('تقليب أفقي', 'Horizontal Pages'),
                            icon: Icons.auto_stories_outlined,
                            active: _isPaged,
                            c: c,
                            onTap: () {
                              if (_isPdf) {
                                _pdfPageCtrl.dispose();
                                _pdfPageCtrl = PageController(initialPage: _pdfCurrentPage);
                              } else {
                                _pageCtrl.dispose();
                                _pageCtrl = PageController(initialPage: _pageIndex);
                              }
                              _svc.updateReaderSettings(newLayoutMode: BookLayoutMode.paged);
                            },
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _ModeBtn(
                            label: i18n.tr('تمرير عمودي', 'Vertical Scroll'),
                            icon: Icons.view_day_outlined,
                            active: !_isPaged,
                            c: c,
                            onTap: () {
                              _pendingTextScrollPage = _pageIndex;
                              _vPendingPage = _pdfCurrentPage;
                              _svc.updateReaderSettings(newLayoutMode: BookLayoutMode.scroll);
                            },
                          ),
                        ),
                      ],
                    ),

                    // Section 4: "الخط" (Balanced Arabic Typefaces — auto-fit handles optimal sizing per page!)
                    if (!_isPdf) ...[
                      const SizedBox(height: 14),
                      Text(
                        i18n.tr('نوع الخط', 'Font Family'),
                        style: TextStyle(color: c.muted, fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          for (final f in [
                            (BookFontFamily.amiri, i18n.tr('الأميري', 'Amiri'), 'Amiri'),
                            (BookFontFamily.ibmPlex, i18n.tr('الحديث', 'Modern'), 'IBMPlexSansArabic'),
                            (BookFontFamily.system, i18n.tr('نسخ النظام', 'System'), null),
                          ]) ...[
                            if (f.$1 != BookFontFamily.amiri) const SizedBox(width: 6),
                            Expanded(
                              child: Material(
                                color: _svc.fontFamily == f.$1 ? c.accent : c.outerBg.withValues(alpha: 0.45),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  side: BorderSide(color: _svc.fontFamily == f.$1 ? c.accent : c.border),
                                ),
                                clipBehavior: Clip.antiAlias,
                                child: InkWell(
                                  onTap: () {
                                    _fitSizeCache.clear();
                                    _svc.updateReaderSettings(newFontFamily: f.$1);
                                  },
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 6),
                                    child: Text(
                                      f.$2,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontFamily: f.$3,
                                        color: _svc.fontFamily == f.$1 ? Colors.white : c.ink,
                                        fontSize: 13.5,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  static bool _isStandaloneOpeningVerse(String raw) {
    final s = raw.replaceAll(RegExp(r'[\uE000-\uE003]'), '').trim();
    if (s.isEmpty || s.length > 420) return false;
    // Pure Quranic verse block: one or more ﴿...﴾ (with optional ayah range like (١ - ٧) or [البقرة: ١])
    final strippedVerses = s.replaceAll(RegExp(r'﴿[^﴾]+﴾'), '').replaceAll(RegExp(r'[\(\[\{][^\)\]\}]*[\)\]\}]'), '').replaceAll(RegExp(r'[\s\.\،\؛\:\-–0-9\u0660-\u0669]+'), '');
    if (s.contains('﴿') && s.contains('﴾') && strippedVerses.isEmpty) {
      return true;
    }
    // Tafsir opening line: "قوله تعالى: (الآية)." or "قوله: ﴿الآية﴾" with no explanation prose after it
    final norm = s.replaceAll(RegExp(r'[\u064B-\u065F\u0670\u0640]'), '');
    if (RegExp(r'^(و)?قوله(\s+تعالى)?\s*[:：]\s*[﴿\(][^﴾\)]+[﴾\)]\s*\.?$').hasMatch(norm)) {
      return true;
    }
    return false;
  }

  static bool _isPoetryLine(String raw) => raw.contains('***') || raw.contains('۞');

  Widget _buildPoetryGroupCard(
    List<String> lines,
    double fontSize,
    double lineHeight,
    _ReaderPalette c, {
    required double bottomGap,
  }) {
    final fam = _svc.flutterFontName;
    final style = TextStyle(
      fontFamily: fam,
      color: c.ink,
      fontSize: (fontSize * 0.96).clamp(10.0, 20.0),
      height: lineHeight * 0.94,
    );
    return Container(
      margin: EdgeInsets.only(bottom: bottomGap),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: c.accent.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.innerBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var k = 0; k < lines.length; k++) ...[
            if (k > 0)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Divider(height: 1, color: c.innerBorder.withValues(alpha: 0.55)),
              ),
            Builder(builder: (_) {
              final raw = lines[k];
              final sep = raw.contains('***') ? '***' : '۞';
              final parts = raw.split(sep).map((s) => s.trim()).where((s) => s.isNotEmpty).toList();
              if (parts.length != 2) {
                return Text(raw, textAlign: TextAlign.center, style: style);
              }
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(parts[0], textAlign: TextAlign.start, style: style),
                  const SizedBox(height: 2),
                  Text(parts[1], textAlign: TextAlign.end, style: style),
                ],
              );
            }),
          ],
        ],
      ),
    );
  }

  Widget _buildOpeningVerseCard(
    String raw,
    double fontSize,
    double lineHeight,
    _ReaderPalette c, {
    required double bottomGap,
  }) {
    return Container(
      margin: EdgeInsets.only(bottom: bottomGap),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: c.verseInk.withValues(alpha: 0.065),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.verseInk.withValues(alpha: 0.25)),
      ),
      child: Text.rich(
        _buildRichParagraph(raw, fontSize, lineHeight, c.verseInk, c.verseInk, c.accent, false),
        textAlign: TextAlign.center,
      ),
    );
  }

  /// Renders a fixed-frame 1:1 book page with auto-fit optimal font size (ZERO vertical scrollbar!).
  Widget _buildAutoFitPageLeaf(
    BookPage pg,
    int idx,
    _ReaderPalette c, {
    required double pageWidth,
    required double pageHeight,
  }) {
    final total = widget.book.pages.length;
    final b = widget.book;
    final fam = _svc.flutterFontName;
    final innerW = (pageWidth - 40).clamp(200.0, 640.0);
    // Reserve ~64px for running header + page number footer + internal padding
    final availBodyH = (pageHeight - 86).clamp(220.0, 1300.0);
    final baseSz = _computeOptimalFontSize(pg, innerW, availBodyH);
    final sz = baseSz * _svc.fontMetricScale;
    final lh = baseSz >= 17 ? 1.62 : 1.50;
    final paraGap = (baseSz * 0.45).clamp(5.0, 10.0);
    final fnSz = (sz * 0.76).clamp(9.5, 13.5);
    final isCoverLike = idx == 0 && pg.paragraphs.length <= 6;

    return Container(
      width: pageWidth,
      height: pageHeight,
      decoration: BoxDecoration(
        color: c.pageBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: c.border, width: 1.1),
        boxShadow: const [BoxShadow(color: Color(0x1E000000), blurRadius: 16, offset: Offset(0, 5))],
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: c.innerBorder, width: 0.75),
                ),
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 20, 12),
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Running header
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          b.title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: fam, color: c.muted, fontSize: 11.2),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Flexible(
                        child: Text(
                          b.authorShort,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontFamily: fam, color: c.muted, fontSize: 10.8),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Container(height: 0.6, color: c.innerBorder),
                  const SizedBox(height: 10),

                  // Auto-fitted full-width body (NO FittedBox horizontal shrinkage!)
                  Expanded(
                    child: Align(
                      alignment: isCoverLike ? Alignment.center : Alignment.topCenter,
                      child: ClipRect(
                        child: Listener(
                          behavior: HitTestBehavior.translucent,
                          onPointerDown: (e) {
                            _textActivePointers++;
                            if (_textChromeTapTimer != null) {
                              // Second tap of a double-tap: cancel pending chrome toggle.
                              _textChromeTapTimer?.cancel();
                              _textChromeTapTimer = null;
                              _textTapMoved = true;
                            } else if (_textActivePointers == 1) {
                              _textTapDownPos = e.position;
                              _textTapDownAt = DateTime.now();
                              _textTapMoved = false;
                              _textHadSelectionOnDown = _selectedText.isNotEmpty;
                            } else {
                              _textTapMoved = true;
                            }
                          },
                          onPointerMove: (e) {
                            if (_textTapDownPos != null && (e.position - _textTapDownPos!).distance > 10.0) {
                              _textTapMoved = true;
                            }
                          },
                          onPointerCancel: (_) {
                            _textActivePointers = (_textActivePointers - 1).clamp(0, 10);
                            _textTapMoved = true;
                          },
                          onPointerUp: (_) {
                            final wasSingle = _textActivePointers == 1;
                            _textActivePointers = (_textActivePointers - 1).clamp(0, 10);
                            if (wasSingle && !_textTapMoved && !_textHadSelectionOnDown && _textTapDownAt != null) {
                              final elapsed = DateTime.now().difference(_textTapDownAt!).inMilliseconds;
                              if (elapsed < 320) {
                                _textChromeTapTimer = Timer(const Duration(milliseconds: 220), () {
                                  _textChromeTapTimer = null;
                                  if (mounted && _selectedText.isEmpty) _toggleChrome();
                                });
                              }
                            }
                          },
                          child: SelectionArea(
                          onSelectionChanged: (sel) => _selectedText = sel?.plainText ?? '',
                          contextMenuBuilder: (ctx, st) {
                            final pal = MihrabPalette.of(ctx);
                            Widget btn(IconData icon, String label, VoidCallback onTap, {bool main = false}) => InkWell(
                                  onTap: onTap,
                                  borderRadius: BorderRadius.circular(12),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                                      Icon(icon, size: 17, color: main ? pal.accentPrimary : pal.textSecondary),
                                      const SizedBox(width: 6),
                                      Text(label,
                                          style: TextStyle(
                                              color: main ? pal.accentPrimary : pal.textPrimary,
                                              fontSize: 13.5,
                                              fontWeight: main ? FontWeight.w700 : FontWeight.w600)),
                                    ]),
                                  ),
                                );
                            return TextSelectionToolbar(
                              anchorAbove: st.contextMenuAnchors.primaryAnchor,
                              anchorBelow: st.contextMenuAnchors.secondaryAnchor ?? st.contextMenuAnchors.primaryAnchor,
                              toolbarBuilder: (c, child) => Material(
                                color: pal.bgSurfaceElevated,
                                elevation: 6,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(14),
                                  side: BorderSide(color: pal.borderSubtle),
                                ),
                                child: child,
                              ),
                              children: [
                                btn(Icons.edit_note_rounded, 'حفظ الفائدة', () {
                                  final t = _selectedText;
                                  st.hideToolbar();
                                  st.clearSelection();
                                  _saveQuote(t);
                                }, main: true),
                                Container(width: 1, height: 22, color: pal.borderSubtle),
                                btn(Icons.copy_rounded, 'نسخ', () {
                                  Clipboard.setData(ClipboardData(text: _selectedText));
                                  st.hideToolbar();
                                  st.clearSelection();
                                }),
                              ],
                            );
                          },
                          child: SizedBox(
                          width: innerW,
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              for (var i = 0; i < pg.paragraphs.length; i++) ...() {
                                final para = pg.paragraphs[i];
                                if (para.startsWith('[IMG:') && para.endsWith(']')) {
                                  return [
                                    Padding(
                                      padding: EdgeInsets.only(bottom: i == pg.paragraphs.length - 1 ? 0 : paraGap),
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(10),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            border: Border.all(color: c.border),
                                            borderRadius: BorderRadius.circular(10),
                                          ),
                                          child: Image.asset(
                                            para.substring(5, para.length - 1),
                                            fit: BoxFit.contain,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ];
                                }
                                if (_isPoetryLine(para)) {
                                  // Skip non-first lines of a consecutive poem block (already grouped with first line!)
                                  if (i > 0 && _isPoetryLine(pg.paragraphs[i - 1])) return const <Widget>[];
                                  final group = <String>[para];
                                  var endIdx = i;
                                  while (endIdx + 1 < pg.paragraphs.length && _isPoetryLine(pg.paragraphs[endIdx + 1])) {
                                    endIdx++;
                                    group.add(pg.paragraphs[endIdx]);
                                  }
                                  return [
                                    _buildPoetryGroupCard(
                                      group,
                                      sz,
                                      lh,
                                      c,
                                      bottomGap: endIdx == pg.paragraphs.length - 1 ? 0 : paraGap,
                                    ),
                                  ];
                                }
                                if (!pg.headings.contains(i) && _isStandaloneOpeningVerse(para)) {
                                  return [
                                    _buildOpeningVerseCard(
                                      para,
                                      sz,
                                      lh,
                                      c,
                                      bottomGap: i == pg.paragraphs.length - 1 ? 0 : paraGap,
                                    ),
                                  ];
                                }
                                return [
                                  Padding(
                                    padding: EdgeInsets.only(bottom: i == pg.paragraphs.length - 1 ? 0 : paraGap),
                                    child: Text.rich(
                                      _buildRichParagraph(
                                        para,
                                        sz,
                                        lh,
                                        c.ink,
                                        c.verseInk,
                                        c.accent,
                                        pg.headings.contains(i),
                                      ),
                                      textAlign: _paragraphAlign(pg, i, isCoverLike),
                                    ),
                                  ),
                                ];
                              }(),
                            ],
                          ),
                          ),
                        ),
                      ),
                    ),
                  ),
                  ),

                  // Bottom footnotes (numbered 1..N strictly for this printed page)
                  if (pg.footnotes.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Container(width: 96, height: 0.8, color: c.border),
                    ),
                    const SizedBox(height: 5),
                    for (var i = 0; i < pg.footnotes.length; i++)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 2.5),
                        child: Text.rich(
                          _buildRichParagraph(
                            '(${pg.footnoteStart + i}) ${pg.footnotes[i]}',
                            fnSz,
                            1.42,
                            c.muted,
                            c.verseInk,
                            c.accent,
                            false,
                            isFootnoteLine: true,
                          ),
                        ),
                      ),
                  ],

                  const SizedBox(height: 6),
                  Text(
                    '— ${pg.number} / ${b.pages.isEmpty ? total : b.pages.last.number} —',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontFamily: fam, color: c.muted, fontSize: 11.2),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPagedTextView(_ReaderPalette c) {
    // Fixed static padding — toggling top/bottom floating chrome NEVER changes page size or resets page!
    return LayoutBuilder(
      builder: (ctx, box) {
        final pageW = (box.maxWidth - 20).clamp(280.0, 680.0);
        final pageH = (box.maxHeight - 20).clamp(420.0, 1400.0);
        return PageView.builder(
          controller: _pageCtrl,
          physics: _isZoomed ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
          itemCount: widget.book.pages.length,
          onPageChanged: (i) {
            setState(() {
              _pageIndex = i;
              _isZoomed = false;
            });
            _svc.updatePosition(widget.book.id, i, 0.5, pageCount: widget.book.pages.length);
          },
          itemBuilder: (ctx, i) => _GalleryZoomWrapper(
            key: ValueKey('txt_zoom_${widget.book.id}_$i'),
            onZoomChanged: (zoomed) {
              if (_isZoomed != zoomed) setState(() => _isZoomed = zoomed);
            },
            onSingleTap: _toggleChrome,
            child: Padding(
              padding: const EdgeInsets.all(10),
              child: Center(
                child: _buildAutoFitPageLeaf(
                  widget.book.pages[i],
                  i,
                  c,
                  pageWidth: pageW,
                  pageHeight: pageH,
                ),
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildVerticalTextView(_ReaderPalette c) {
    return LayoutBuilder(
      builder: (ctx, box) {
        final pageW = (box.maxWidth - 20).clamp(280.0, 680.0);
        final pageH = (box.maxHeight - 24).clamp(420.0, 1200.0);
        if (_pendingTextScrollPage != null) {
          final target = _pendingTextScrollPage!.clamp(0, (widget.book.pages.length - 1).clamp(0, 999999));
          _pendingTextScrollPage = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted || !_scrollCtrl.hasClients) return;
            final maxExt = _scrollCtrl.position.maxScrollExtent;
            final offset = (target * (pageH + 14.0)).clamp(0.0, maxExt);
            _scrollCtrl.jumpTo(offset);
          });
        }
        return ListView.separated(
          controller: _scrollCtrl,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
          itemCount: widget.book.pages.length,
          separatorBuilder: (_, _) => const SizedBox(height: 14),
          itemBuilder: (ctx, i) => GestureDetector(
            onTap: _toggleChrome,
            child: Center(
              child: _buildAutoFitPageLeaf(
                widget.book.pages[i],
                i,
                c,
                pageWidth: pageW,
                pageHeight: pageH,
              ),
            ),
          ),
        );
      },
    );
  }

  /// Width/height of a PNG from its header (pages come back cropped to the book's text block).
  static double? _pngAspect(Uint8List b) {
    if (b.length < 24 || b[1] != 0x50 || b[2] != 0x4E || b[3] != 0x47) return null;
    final w = (b[16] << 24) | (b[17] << 16) | (b[18] << 8) | b[19];
    final h = (b[20] << 24) | (b[21] << 16) | (b[22] << 8) | b[23];
    return (w > 0 && h > 0) ? w / h : null;
  }

  Widget _buildPdfPageSurface(int i, int renderW, _ReaderPalette c, {double? fixedHeight}) {
    final bytes = _pdfPageCache[i];
    if (bytes == null) {
      _requestPdfPage(i, renderW);
    } else if (_lastPdfRenderW != renderW) {
      _lastPdfRenderW = renderW;
    }
    final provider = bytes != null ? (_pdfImageCache[i] ??= MemoryImage(bytes)) : null;
    // The sheet takes the page's own shape (fit to width, capped by the screen) instead of a screen-tall
    // white frame with the page floating in the middle.
    final aspect = bytes != null ? _pngAspect(bytes) : null;
    if (bytes != null && provider != null && aspect != null) {
      final sheet = Container(
        decoration: BoxDecoration(
          color: c.pageBg,
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: c.border),
          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, 4))],
        ),
        clipBehavior: Clip.antiAlias,
        child: AspectRatio(
          aspectRatio: aspect,
          child: Stack(fit: StackFit.expand, children: [
            Image(image: provider, fit: BoxFit.fill, gaplessPlayback: true),
            PdfSelectLayer(controller: _sel, pageIndex: i, accent: c.accent, onNoText: _pdfQuote),
          ]),
        ),
      );
      return Center(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: 720, maxHeight: fixedHeight ?? double.infinity),
          child: fixedHeight != null ? FittedBox(fit: BoxFit.contain, child: SizedBox(width: 720, child: sheet)) : sheet,
        ),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: Container(
          height: fixedHeight,
          width: double.infinity,
          decoration: BoxDecoration(
            color: c.pageBg,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: c.border),
            boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, 4))],
          ),
          clipBehavior: Clip.antiAlias,
          child: provider != null
              ? Image(
                  image: provider,
                  fit: BoxFit.contain,
                  gaplessPlayback: true,
                )
              : SizedBox(
                  height: fixedHeight ?? 520,
                  child: Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        CircularProgressIndicator(strokeWidth: 2, color: c.accent),
                        const SizedBox(height: 8),
                        Text('${i + 1} / $_pdfPageCount', style: TextStyle(color: c.muted, fontSize: 12)),
                      ],
                    ),
                  ),
                ),
        ),
      ),
    );
  }

  /// A linked book that could not be downloaded: why, and one button to try again. While it tries, the loading
  /// view (and the data plan question, when there is one) replaces this card, so the two never show together.
  Widget _buildLoadFailed(_ReaderPalette c, MihrabI18n i18n) {
    final declined = _pdfError == 'network';
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(26),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 400),
          child: Container(
            padding: const EdgeInsets.fromLTRB(24, 28, 24, 22),
            decoration: BoxDecoration(
              color: c.pageBg,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: c.border),
              boxShadow: const [BoxShadow(color: Color(0x1A000000), blurRadius: 24, offset: Offset(0, 8))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: c.accent.withValues(alpha: .12),
                  border: Border.all(color: c.accent.withValues(alpha: .35)),
                ),
                child: Icon(declined ? Icons.signal_cellular_off_rounded : Icons.cloud_off_rounded, size: 30, color: c.accent),
              ),
              const SizedBox(height: 16),
              Text(
                i18n.tr('تعذّر تحميل الكتاب', 'The book could not be loaded'),
                textAlign: TextAlign.center,
                style: TextStyle(fontFamily: kFontDisplay, color: c.ink, fontSize: 19, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 8),
              Text(
                declined
                    ? i18n.tr('لم يُنزَّل الكتاب لأن استخدام الباقة لم يُؤذن به، أو لأن الاتصال ممنوع في الإعدادات.',
                        'The book was not downloaded: the data plan was not allowed, or the connection is blocked in settings.')
                    : i18n.tr('تحقّق من اتصالك بالإنترنت ثم أعد المحاولة.', 'Check your internet connection, then try again.'),
                textAlign: TextAlign.center,
                style: TextStyle(color: c.muted, fontSize: 13.5, height: 1.6),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: c.accent,
                    foregroundColor: c.pageBg.computeLuminance() > .4 ? Colors.white : c.pageBg,
                    minimumSize: const Size(0, 48),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: _pdfLoading ? null : () => _ensurePdfLoaded(),
                  icon: const Icon(Icons.refresh_rounded, size: 20),
                  label: Text(i18n.tr('إعادة المحاولة', 'Try again'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// The reading tools (notes, search, contents) need pages: off while a PDF book has none.
  bool get _toolsReady => !_isPdf || (_pdfPath != null && _pdfPageCount > 0);

  Widget _buildPdfView(_ReaderPalette c, MihrabI18n i18n) {
    if (_pdfLoading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_pdfProgress == null) ...[
              CircularProgressIndicator(color: c.accent),
              const SizedBox(height: 12),
              Text(i18n.tr('جارٍ فتح الكتاب…', 'Opening the book…'), style: TextStyle(color: c.ink, fontSize: 13.5)),
            ] else ...[
              // The download itself, with its size: a large book on a slow network is not mistaken for a hang.
              SizedBox(
                width: 220,
                child: LinearProgressIndicator(
                  value: _pdfProgress!.$2 > 0 ? _pdfProgress!.$1 / _pdfProgress!.$2 : null,
                  color: c.accent,
                  minHeight: 6,
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                '${i18n.tr('جارٍ تنزيل الكتاب', 'Downloading the book')}  ${formatSize(i18n, _pdfProgress!.$1)}'
                '${_pdfProgress!.$2 > 0 ? ' / ${formatSize(i18n, _pdfProgress!.$2)}' : ''}',
                style: TextStyle(color: c.ink, fontSize: 13.5),
              ),
            ],
          ],
        ),
      );
    }

    final noLink = _svc.localPdfOf(widget.book.id).ifEmpty(widget.book.pdfUrl).isEmpty;
    if ((_pdfPath == null || _pdfPageCount == 0) && !noLink) return _buildLoadFailed(c, i18n);
    if (_pdfPath == null || _pdfPageCount == 0) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Container(
              padding: const EdgeInsets.all(22),
              decoration: BoxDecoration(
                color: c.pageBg,
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: c.border),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.picture_as_pdf_rounded, size: 42, color: c.accent),
                  const SizedBox(height: 12),
                  Text(
                    i18n.tr('قراءة ملف PDF الأصلي', 'Original PDF Reading'),
                    style: TextStyle(fontFamily: kFontDisplay, color: c.ink, fontSize: 17, fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    i18n.tr('لا يتوفر رابط PDF مرفق لهذا الكتاب حالياً. يمكنك فتح ملف PDF من جهازك مباشرة.',
                            'No PDF is linked to this book yet. Pick a local PDF file from your device.'),
                    textAlign: TextAlign.center,
                    style: TextStyle(color: c.muted, fontSize: 13, height: 1.55),
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(backgroundColor: c.accent, foregroundColor: Colors.white),
                    onPressed: _pickAndAttachPdf,
                    icon: const Icon(Icons.folder_open_rounded, size: 18),
                    label: Text(i18n.tr('اختيار ملف PDF من الجهاز', 'Open PDF from device')),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    final perf = MihrabPerfConfig.of(context);
    final dpr = MediaQuery.devicePixelRatioOf(context).clamp(1.0, perf.pdfMaxDpr);
    final renderW = ((MediaQuery.sizeOf(context).width - 20).clamp(320.0, 720.0) * dpr).round();

    if (_isPaged) {
      return LayoutBuilder(
        builder: (ctx, box) {
          final fixedH = (box.maxHeight - 20).clamp(400.0, 1400.0);
          return PageView.builder(
            controller: _pdfPageCtrl,
            physics: _isZoomed || _sel.active ? const NeverScrollableScrollPhysics() : const BouncingScrollPhysics(),
            itemCount: _pdfPageCount,
            onPageChanged: (i) {
              _onZoomState(false);
              _setPdfPage(i);
            },
            itemBuilder: (ctx, i) => _GalleryZoomWrapper(
              key: ValueKey('pdf_zoom_${widget.book.id}_$i'),
              onZoomChanged: _onZoomState,
              onSingleTap: _tapPdf,
              locked: _sel.active,
              // Zoomed and already at the page edge: a further swipe turns the page.
              onEdgeSwipe: (next) => _goToPage(_pdfCurrentPage + (next ? 1 : -1)),
              child: Padding(
                padding: const EdgeInsets.all(10),
                child: _buildPdfPageSurface(i, renderW, c, fixedHeight: fixedH),
              ),
            ),
          );
        },
      );
    }

    return _buildVerticalPdf(c, renderW);
  }

  /// Vertical mode: the whole column zooms together and pans freely in both directions.
  Widget _buildVerticalPdf(_ReaderPalette c, int renderW) {
    return LayoutBuilder(
      builder: (ctx, box) {
        final w = box.maxWidth;
        final pageW = (w - 20).clamp(200.0, 720.0);
        final pageH = pageW / (_docAspect ?? 0.7);
        final extent = pageH + _vGap;
        _vViewportH = box.maxHeight;
        if (extent != _vExtent) {
          if (_vExtent > 0) _vPendingPage ??= _pdfCurrentPage;
          _vExtent = extent;
        }
        if (_vPendingPage != null) {
          final target = _vPendingPage!;
          _vPendingPage = null;
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && !_isPaged) _vJumpTo(target);
          });
        }
        final totalH = _vGap + _pdfPageCount * extent;
        return GestureDetector(
          behavior: HitTestBehavior.translucent,
          onTap: _tapPdf,
          onDoubleTapDown: (d) => _vDoubleTapPos = d.localPosition,
          onDoubleTap: () {
            final m = _vCtrl.value;
            if (m.getMaxScaleOnAxis() > 1.04) {
              final y = -m.getTranslation().y / m.getMaxScaleOnAxis();
              _vCtrl.value = Matrix4.translationValues(0, -y, 0);
            } else {
              const s = 2.2;
              final t = m.getTranslation();
              final px = _vDoubleTapPos.dx, py = _vDoubleTapPos.dy;
              _vCtrl.value = Matrix4.identity()
                ..translateByDouble(px - (px - t.x) * s, py - (py - t.y) * s, 0, 1)
                ..scaleByDouble(s, s, 1, 1);
            }
          },
          child: InteractiveViewer.builder(
            transformationController: _vCtrl,
            minScale: 1,
            maxScale: 4,
            boundaryMargin: EdgeInsets.zero,
            panEnabled: !_sel.active,
            builder: (ctx, quad) {
              final ys = [quad.point0.y, quad.point1.y, quad.point2.y, quad.point3.y];
              final top = ys.reduce((a, b) => a < b ? a : b);
              final bottom = ys.reduce((a, b) => a > b ? a : b);
              final first = ((top - _vGap) / extent).floor().clamp(0, _pdfPageCount - 1);
              final last = ((bottom - _vGap) / extent).floor().clamp(0, _pdfPageCount - 1);
              return SizedBox(
                width: w,
                height: totalH,
                child: Stack(
                  children: [
                    for (var i = first; i <= last; i++)
                      Positioned(
                        key: ValueKey('vpdf_$i'),
                        top: _vGap + i * extent,
                        left: (w - pageW) / 2,
                        width: pageW,
                        height: pageH,
                        child: _buildPdfPageSurface(i, renderW, c, fixedHeight: pageH),
                      ),
                  ],
                ),
              );
            },
          ),
        );
      },
    );
  }

  Offset _vDoubleTapPos = Offset.zero;

  Widget _buildAudioDock(_ReaderPalette c, MihrabI18n i18n) {
    final matched = _svc.findMatchingAudioSeries(widget.book);
    final isPlaying = _lib.isPlaying && _lib.playing != null;
    return Container(
      margin: const EdgeInsets.fromLTRB(14, 0, 14, 8),
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: c.chromeBg,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.border),
        boxShadow: const [BoxShadow(color: Color(0x28000000), blurRadius: 16, offset: Offset(0, 4))],
      ),
      child: Row(
        children: [
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () async {
              if (_lib.playing != null) {
                await _lib.toggle();
              } else if (matched != null && matched.chapters.isNotEmpty) {
                await _lib.open(matched, 0);
              } else {
                showMihrabFeedback(
                  context,
                  i18n.tr('افتح قسم الشروح الصوتية لتحميل فهرس الصوتيات أولاً.', 'Open Audio Lessons to load the audio catalog first.'),
                );
              }
            },
            icon: Icon(
              isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_filled_rounded,
              size: 32,
              color: c.accent,
            ),
          ),
          const SizedBox(width: 6),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  _lib.playing?.displayTitle ?? matched?.displayTitle ?? widget.book.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.ink, fontSize: 12.6, fontWeight: FontWeight.w700),
                ),
                Text(
                  matched != null
                      ? i18n.tr('القراءة مع السماع الصوتي', 'Reading with audio')
                      : i18n.tr('جاهز للاستماع عند توفر الاتصال', 'Ready for audio when connected'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: c.muted, fontSize: 11),
                ),
              ],
            ),
          ),
          IconButton(
            visualDensity: VisualDensity.compact,
            onPressed: () => setState(() => _audioBarOpen = false),
            icon: Icon(Icons.close_rounded, size: 18, color: c.muted),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = _paperColors(context);
    final i18n = MihrabI18n.of(context);
    // The data plan question for this book takes the book's paper colours.
    NetGuard.instance.useStyle(
      NetFeature.books,
      NetDialogStyle(
        surface: c.pageBg,
        ink: c.ink,
        muted: c.muted,
        accent: c.accent,
        onAccent: c.pageBg.computeLuminance() > .4 ? Colors.white : c.pageBg,
        border: c.border,
        dark: c.pageBg.computeLuminance() < .4,
      ),
    );
    final total = _isPdf ? (_pdfPageCount > 0 ? _pdfPageCount : 1) : widget.book.pages.length.clamp(1, 999999);
    final current = (_isPdf ? _pdfCurrentPage : _pageIndex).clamp(0, total - 1);
    final pct = (((current + 1) / total) * 100).round().clamp(0, 100);
    final canPrev = current > 0;
    final canNext = current < total - 1;

    return Scaffold(
      backgroundColor: c.outerBg,
      body: SafeArea(
        child: Stack(
          children: [
            // Static full-screen reading canvas (never resizes when floating chrome toggles!)
            Positioned.fill(
              child: _isPdf
                  ? _buildPdfView(c, i18n)
                  : (_isPaged ? _buildPagedTextView(c) : _buildVerticalTextView(c)),
            ),
            if (_isPdf && _sel.active)
              Positioned(
                left: 12,
                right: 12,
                bottom: 18,
                child: Center(child: _selectionBar(c)),
              ),

            // Floating Top Pill Chrome (Reading Settings at the very END)
            AnimatedPositioned(
              duration: const Duration(milliseconds: 200),
              curve: Curves.easeOutCubic,
              top: _chromeVisible ? 8 : -76,
              left: 12,
              right: 12,
              child: Center(
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 680),
                  child: Container(
                    height: 50,
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    decoration: BoxDecoration(
                      color: c.chromeBg,
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: c.border),
                      boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 14, offset: Offset(0, 4))],
                    ),
                    child: Row(
                      children: [
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.pop(context),
                          icon: Icon(Icons.arrow_back_rounded, size: 20, color: c.ink),
                        ),
                        Expanded(
                          child: Text(
                            widget.book.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: c.ink, fontSize: 14, fontWeight: FontWeight.w700),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: i18n.tr('الفوائد', 'Notes'),
                          onPressed: _toolsReady ? _openNotesSheet : null,
                          icon: Icon(Icons.edit_note_rounded, size: 20, color: _toolsReady ? c.ink : c.muted.withValues(alpha: .4)),
                        ),
                        if (widget.book.hasAudio)
                          IconButton(
                            visualDensity: VisualDensity.compact,
                            onPressed: () => setState(() => _audioBarOpen = !_audioBarOpen),
                            icon: Icon(
                              Icons.headphones_rounded,
                              size: 19,
                              color: _audioBarOpen ? c.accent : c.ink,
                            ),
                          ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: _toolsReady ? _openSearchSheet : null,
                          icon: Icon(Icons.search_rounded, size: 19, color: _toolsReady ? c.ink : c.muted.withValues(alpha: .4)),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: _toolsReady ? _openTocSheet : null,
                          icon: Icon(Icons.toc_rounded, size: 20, color: _toolsReady ? c.ink : c.muted.withValues(alpha: .4)),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          tooltip: i18n.tr('إعدادات القراءة', 'Reading Settings'),
                          onPressed: _openAppearanceSheet,
                          icon: MihrabSvgIcon(
                            innerSvg: MihrabIcons.readerSliders,
                            color: c.ink,
                            size: 20,
                            strokeWidth: 1.7,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),

            // Floating Bottom Pill Chrome (Prev / Tappable Jump-to-Page & Progress / Next)
            Positioned(
              left: 0,
              right: 0,
              bottom: 8,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  if (_audioBarOpen) _buildAudioDock(c, i18n),
                  AnimatedOpacity(
                    duration: const Duration(milliseconds: 180),
                    opacity: _chromeVisible ? 1.0 : 0.0,
                    child: IgnorePointer(
                      ignoring: !_chromeVisible,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 12),
                        child: Center(
                          child: ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 680),
                            child: Container(
                              height: 48,
                              padding: const EdgeInsets.symmetric(horizontal: 6),
                              decoration: BoxDecoration(
                                color: c.chromeBg,
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(color: c.border),
                                boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 12, offset: Offset(0, 3))],
                              ),
                              child: Row(
                                children: [
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                    ),
                                    onPressed: canPrev ? () => _goToPage(current - 1) : null,
                                    icon: Text(
                                      Directionality.of(context) == TextDirection.rtl ? '‹' : '›',
                                      style: TextStyle(
                                        fontSize: 20,
                                        height: 1,
                                        fontWeight: FontWeight.w700,
                                        color: canPrev ? c.accent : c.muted.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    label: Text(
                                      i18n.tr('السابق', 'Prev'),
                                      style: TextStyle(
                                        color: canPrev ? c.ink : c.muted.withValues(alpha: 0.4),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  Expanded(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () => _openJumpToPageDialog(total, current),
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                        child: Column(
                                          mainAxisAlignment: MainAxisAlignment.center,
                                          children: [
                                            Row(
                                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                              children: [
                                                Row(
                                                  mainAxisSize: MainAxisSize.min,
                                                  children: [
                                                    Text(
                                                      '${current + 1} / $total',
                                                      style: TextStyle(color: c.ink, fontSize: 11.5, fontWeight: FontWeight.w700),
                                                    ),
                                                    const SizedBox(width: 3),
                                                    Icon(Icons.unfold_more_rounded, size: 12.5, color: c.muted),
                                                  ],
                                                ),
                                                Text(
                                                  '$pct%',
                                                  style: TextStyle(color: c.accent, fontSize: 11, fontWeight: FontWeight.w700),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 4),
                                            ClipRRect(
                                              borderRadius: BorderRadius.circular(99),
                                              child: LinearProgressIndicator(
                                                value: (current + 1) / total,
                                                minHeight: 4,
                                                color: c.accent,
                                                backgroundColor: c.outerBg,
                                              ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 4),
                                  TextButton.icon(
                                    style: TextButton.styleFrom(
                                      visualDensity: VisualDensity.compact,
                                      padding: const EdgeInsets.symmetric(horizontal: 8),
                                    ),
                                    iconAlignment: IconAlignment.end,
                                    onPressed: canNext ? () => _goToPage(current + 1) : null,
                                    icon: Text(
                                      Directionality.of(context) == TextDirection.rtl ? '›' : '‹',
                                      style: TextStyle(
                                        fontSize: 20,
                                        height: 1,
                                        fontWeight: FontWeight.w700,
                                        color: canNext ? c.accent : c.muted.withValues(alpha: 0.35),
                                      ),
                                    ),
                                    label: Text(
                                      i18n.tr('التالي', 'Next'),
                                      style: TextStyle(
                                        color: canNext ? c.accent : c.muted.withValues(alpha: 0.4),
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Phone-gallery-style temporary pinch-to-zoom & double-tap zoom wrapper.
/// Locks parent PageView swipe only while zoomed in (> 1.04x).
class _GalleryZoomWrapper extends StatefulWidget {
  const _GalleryZoomWrapper({
    super.key,
    required this.child,
    required this.onZoomChanged,
    required this.onSingleTap,
    this.onEdgeSwipe,
    this.locked = false,
  });
  final bool locked;

  final Widget child;
  final ValueChanged<bool> onZoomChanged;
  final VoidCallback onSingleTap;

  /// Called (once per gesture) when a zoomed page is pushed past its edge: true = next page.
  final ValueChanged<bool>? onEdgeSwipe;

  @override
  State<_GalleryZoomWrapper> createState() => _GalleryZoomWrapperState();
}

class _GalleryZoomWrapperState extends State<_GalleryZoomWrapper> {
  final _ctrl = TransformationController();
  Offset _doubleTapPos = Offset.zero;
  bool _zoomed = false;

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  void _syncZoomState() {
    final s = _ctrl.value.getMaxScaleOnAxis();
    final nowZoomed = s > 1.04;
    if (nowZoomed != _zoomed) {
      _zoomed = nowZoomed;
      widget.onZoomChanged(nowZoomed);
    }
  }

  double _edgePush = 0;
  bool _edgeFired = false;

  void _checkEdge(ScaleUpdateDetails d) {
    if (!_zoomed || _edgeFired || d.pointerCount != 1 || widget.onEdgeSwipe == null) return;
    final box = context.findRenderObject() as RenderBox?;
    if (box == null) return;
    final w = box.size.width;
    final s = _ctrl.value.getMaxScaleOnAxis();
    final tx = _ctrl.value.getTranslation().x;
    final dx = d.focalPointDelta.dx;
    final atLeft = tx >= -1.0; // showing the page's left edge
    final atRight = tx <= w - w * s + 1.0;
    if ((dx > 0 && atLeft) || (dx < 0 && atRight)) {
      _edgePush += dx;
    } else {
      _edgePush = 0;
    }
    if (_edgePush.abs() > 56) {
      _edgeFired = true;
      final rtl = Directionality.of(context) == TextDirection.rtl;
      // Dragging right shows what lies to the left: the next page in a right-to-left book.
      final next = _edgePush > 0 ? rtl : !rtl;
      widget.onEdgeSwipe!(next);
    }
  }

  void _handleDoubleTap() {
    if (_zoomed) {
      _ctrl.value = Matrix4.identity();
    } else {
      const targetScale = 2.2;
      final dx = -_doubleTapPos.dx * (targetScale - 1.0);
      final dy = -_doubleTapPos.dy * (targetScale - 1.0);
      _ctrl.value = Matrix4.identity()
        ..translateByDouble(dx, dy, 0.0, 1.0)
        ..scaleByDouble(targetScale, targetScale, 1.0, 1.0);
    }
    _syncZoomState();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onTap: widget.onSingleTap,
      onDoubleTapDown: (d) => _doubleTapPos = d.localPosition,
      onDoubleTap: _handleDoubleTap,
      child: InteractiveViewer(
        transformationController: _ctrl,
        minScale: 1.0,
        maxScale: 3.5,
        panEnabled: _zoomed && !widget.locked,
        onInteractionStart: (_) {
          _edgePush = 0;
          _edgeFired = false;
        },
        onInteractionUpdate: (d) {
          _syncZoomState();
          _checkEdge(d);
        },
        onInteractionEnd: (_) => _syncZoomState(),
        child: widget.child,
      ),
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}

class _PaperOrbSwatch extends StatelessWidget {
  const _PaperOrbSwatch({
    required this.label,
    required this.primaryColor,
    required this.accentColor,
    required this.ringColor,
    required this.surfaceBg,
    required this.textColor,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final Color primaryColor;
  final Color accentColor;
  final Color ringColor;
  final Color surfaceBg;
  final Color textColor;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Stack(
            clipBehavior: Clip.none,
            children: [
              Container(
                width: 48,
                height: 48,
                padding: const EdgeInsets.all(2.5),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: selected ? ringColor : textColor.withValues(alpha: 0.35),
                    width: selected ? 2.2 : 1.2,
                  ),
                ),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [primaryColor, primaryColor, accentColor],
                      stops: const [0.0, 0.58, 1.0],
                    ),
                  ),
                ),
              ),
              if (selected)
                PositionedDirectional(
                  bottom: -2,
                  end: -2,
                  child: Container(
                    width: 18,
                    height: 18,
                    decoration: BoxDecoration(
                      color: ringColor,
                      shape: BoxShape.circle,
                      border: Border.all(color: surfaceBg, width: 1.5),
                    ),
                    child: const Icon(Icons.check_rounded, size: 11, color: Colors.white),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            label,
            style: TextStyle(
              color: textColor,
              fontSize: 11.5,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeBtn extends StatelessWidget {
  const _ModeBtn({
    required this.label,
    required this.icon,
    required this.active,
    required this.c,
    required this.onTap,
  });
  final String label;
  final IconData icon;
  final bool active;
  final _ReaderPalette c;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: active ? c.accent : c.outerBg.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: active ? c.accent : c.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, size: 15.5, color: active ? Colors.white : c.muted),
              const SizedBox(width: 5),
              Flexible(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: active ? Colors.white : c.ink,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}


// The wird reader, ported from mihrab-phone/src/ui/quran-reader.js (start, setEdition, render, turn, the ayah
// bar, goToSavedBookmark, leave, the index, the translation sheet, the vertical view and the reader settings).
// The reader opens on the wird of [MushafScreen.kind] only: its pages are the wird's pages, clipped at its bounds
// (QuranReaderModel.open), in the riwaya of the wird settings. Changing the riwaya here converts the wird like the
// wird settings do (wird_convert), so the wird page and the reader always show the same riwaya.
//
// Appearance: the reader settings card, the vertical font-size bar with its
// tajweed button. Recitation: the footer's audio button opens the recitation panel (recitation_panel.dart).
import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../core/net_guard.dart';
import '../core/ramadan.dart';
import '../i18n.dart';
import '../lessons/library_service.dart';
import '../perf/performance_mode.dart';
import '../nabra/contracts.dart';
import '../nabra/nabra_runtime.dart';
import '../nabra/ui/nabra_chat_tab.dart';
import '../nabra/ui/provider_settings.dart';
import '../recitation/editor/recitation_editor.dart';
import '../recitation/recitation_engine.dart';
import '../recitation/recitation_downloads.dart';
import '../recitation/recitation_panel.dart';
import '../core/hifz_plan.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import 'mushaf_engine.dart';
import 'mushaf_reader_ui.dart';
import 'mushaf_sheets.dart';
import 'wird_rewards.dart';

export 'mushaf_engine.dart' show MushafPageBuilder, QuranCorpus;

class MushafScreen extends StatefulWidget {
  const MushafScreen({super.key, required this.state, this.kind = 'reading', this.from, this.fromEnd = false, this.review});
  /// kind 'review': these verses only (`{'unit': 'verse', 'startNumber', 'endNumber'}`), no bookmark or advance.
  final Map? review;

  final AppState state;
  /// 'reading', 'hifz', or 'full' (the whole mushaf, its own position in `fullMushaf`, no wird).
  final String kind;
  /// Full mushaf only: start at the wird of this kind ('reading' / 'hifz'), at its first verse or, with
  /// [fromEnd], right after its last one. The position then belongs to the full mushaf.
  final String? from;
  final bool fromEnd;

  static Future<void> open(BuildContext context, AppState state, String kind, {String? from, bool fromEnd = false, Map? review}) =>
      Navigator.of(context).push(MaterialPageRoute<void>(
          builder: (_) => MushafScreen(state: state, kind: kind, from: from, fromEnd: fromEnd, review: review)));

  @override
  State<MushafScreen> createState() => _MushafScreenState();
}

class _VItem {
  const _VItem(this.kind, this.value);
  final int kind; // 0 title, 1 basmala, 2 verse
  final int value; // surah number, or verse index
}

class _MushafScreenState extends State<MushafScreen> with WidgetsBindingObserver {
  static const _chromeAutoHide = Duration(milliseconds: 25000);
  static const _unitNames = {'juz': 'جزء', 'hizb': 'حزب', 'rub': 'ربع', 'surah': 'سورة', 'page': 'صفحة'};

  AppState get _state => widget.state;

  // quran-reader.js `preferences` (mihrab.quran-reader.v1).
  Map<String, dynamic> _prefs = {};

  // Session.
  QuranCorpus? _corpus;
  MushafPages? _pages;
  StreamSubscription<int>? _pagesSub;
  ReaderRange? _range;
  Map? _assignment;
  Map? _bookmark;
  String _riwaya = 'hafs';
  int? _saved;
  int? _selected;
  final Map<String, int> _drafts = {};
  int _viewStart = 0;
  int _pageIndex = 0;
  int? _surahAnchor;
  bool _loading = true;
  bool _updating = false;
  String _status = '';
  PageController? _controller;
  /// Landscape (tablet or turned phone): two pages side by side, turning one page at a time.
  bool _spread = false;

  // Chrome (header tools and footer).
  bool _chrome = true;
  bool _settingsOpen = false;
  int _modals = 0;
  Timer? _chromeTimer;

  // Ayah bar and toast.
  Rect? _annotationRect;
  String? _toast;
  Timer? _toastTimer;

  // Page rendering.
  final Map<String, PageLayout> _layouts = {};
  final Map<String, ui.Image> _images = {};
  Size? _textSize;
  double _dpr = 1;
  Timer? _idle;
  final _stackKey = GlobalKey();

  // Recitation (quran-reader.js setAudioPanel / createMihrabRecitation).
  late final RecitationController _recitation = RecitationController(
    scope: _recitationScope,
    highlight: _onRecitationHighlight,
    confirmDownload: _confirmDownload,
  );
  bool _audioPanel = false;
  final _footerKey = GlobalKey();
  double _footerHeight = 120;

  void _measureFooter() {
    final h = (_footerKey.currentContext?.findRenderObject() as RenderBox?)?.size.height;
    if (h != null && (h - _footerHeight).abs() > .5 && mounted) setState(() => _footerHeight = h);
  }

  /// «أوامر التكرار»: the editor | Nabra sheet (recitation.js openEditor). Memorization/review Wird only.
  Future<void> _openEditor() async {
    if (widget.kind == 'reading' || _ramadan || _recitationScope() == null) return;
    final c = _recitation;
    final lang = MihrabI18n.of(context).language.code;
    final runtime = await NabraRuntime.instance();
    if (!mounted) return;
    final reload = ValueNotifier(0);
    var source = c.editorSource;
    final sheetKey = GlobalKey<RecitationEditorSheetState>();
    Future<bool> putInEditor(String code) async {
      source = code;
      c.editorSource = code;
      sheetKey.currentState?.setSource(code, switchToEditor: true);
      return true;
    }

    Future<void> openSettings() async {
      final initial = await runtime.vault.initialState();
      if (!mounted) return;
      await NabraProviderSettingsSheet.show(context, vault: runtime.vault, initialState: initial, onSaved: runtime.vault.save);
      reload.value++;
    }

    await _modal(() => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          backgroundColor: Colors.transparent,
          // The sheet ends above the keyboard so the focused field (code or Nabra composer) stays visible.
          builder: (sheetContext) => Padding(
            padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(sheetContext).bottom),
            child: FractionallySizedBox(
            heightFactor: 1,
            child: RecitationEditorSheet(
              key: sheetKey,
              initialSource: source,
              compile: (code) async {
                try {
                  return DslCompileResult.fromJson(c.compileCode(code));
                } catch (e) {
                  return DslCompileResult(valid: false, errors: [DslDiagnostic(line: 1, column: 1, code: 'CORE', message: '$e')]);
                }
              },
              onSourceChanged: (v) {
                source = v;
                c.editorSource = v;
              },
              onApply: (code, _) async {
                Navigator.of(sheetContext).pop();
                final r = await c.runCode(code);
                if (r['valid'] != true && mounted) {
                  final e = (r['errors'] as List?)?.cast<Map>().firstOrNull;
                  ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: Text('${e?['message'] ?? 'الكود غير صالح'}')));
                }
              },
              onClose: () => Navigator.of(sheetContext).pop(),
              nabraTab: ValueListenableBuilder<int>(
                valueListenable: reload,
                builder: (_, _, _) => FutureBuilder(
                  future: runtime.chat(
                    recitation: c,
                    uiLanguage: lang,
                    editorSource: () => source,
                    applyCode: putInEditor,
                    openSettings: openSettings,
                    prayerDay: () async {
                      await _state.refreshDay();
                      return _state.day;
                    },
                  ),
                  builder: (_, snap) => snap.hasData
                      ? NabraChatTab(controller: snap.data!, onOpenSettings: openSettings, getEditorSource: () => source)
                      : const Center(child: CircularProgressIndicator()),
                ),
              ),
            ),
          ),
          ),
        ));
    reload.dispose();
  }

  Future<void> _openDownloads() => _modal(() => showDialog<void>(
        context: context,
        barrierColor: const Color(0x7A000000),
        builder: (_) => RecitationDownloadsDialog(
          paper: _palette(),
          edition: _riwaya,
          surahName: (_, chapter) => MihrabI18n.of(context).surahName(chapter, '${_corpus?.surah(chapter)['name'] ?? chapter}'),
        ),
      ));
  int? _reciting;

  // Vertical view.
  final ScrollController _vScroll = ScrollController();
  List<_VItem> _vItems = const [];
  final Map<int, GlobalKey> _vKeys = {};
  CoreMarks? _mainMarks;

  // --- preferences -----------------------------------------------------------------------------------------

  MushafPaperTheme get _theme => switch (_prefs['theme']) {
        'night' => MushafPaperTheme.night,
        'app' => MushafPaperTheme.app,
        _ => MushafPaperTheme.ivory,
      };
  bool get _frame => _prefs['pageFrame'] != false;
  bool get _hafs => _riwaya == 'hafs';
  bool get _tajweed => _hafs && _prefs['tajweed'] == true;
  bool get _vertical => _range != null && (_forcedVertical || _prefs['translationView'] == 'vertical');
  /// Phone only, device turned sideways (landscape): the vertical view is forced without being saved, and the
  /// saved view comes back when the phone is turned upright. Tablets show two-page spreads instead; cars and
  /// TV will get their own behaviour.
  bool _forcedVertical = false;

  void _syncForcedVertical(Size screen) {
    final forced = screen.shortestSide < 600 && screen.width > screen.height;
    final range = _range;
    if (forced == _forcedVertical || range == null || _controller == null) {
      _forcedVertical = forced;
      return;
    }
    final was = _vertical;
    final anchor = was ? (_verticalAnchor() ?? _viewStart) : _viewStart;
    _forcedVertical = forced;
    if (was == _vertical) return;
    _annotationRect = null;
    _viewStart = anchor;
    _pageIndex = range.pageIndexAt(anchor);
    final old = _controller;
    _controller = PageController(initialPage: _viewOf(_pageIndex));
    WidgetsBinding.instance.addPostFrameCallback((_) {
      old?.dispose();
      if (_vertical && mounted) _jumpVertical(anchor);
    });
  }
  bool get _translationEnabled => _prefs['translationEnabled'] == true;
  String get _translationLanguage {
    final l = _prefs['translationLanguage'];
    return translationLanguages.any((e) => e.$1 == l) ? l as String : 'en';
  }

  int get _verticalSize {
    final v = (_prefs['verticalTextSize'] as num?)?.toInt() ?? 100;
    return v < 90 ? 100 : v.clamp(90, 125);
  }

  void _persist(Map<String, Object?> patch) {
    setState(() => _prefs = {..._prefs, ...patch});
    _state.saveReaderPrefs(patch).catchError((_) => _notify('تعذر حفظ مظهر المصحف.'));
  }

  // --- lifecycle -------------------------------------------------------------------------------------------

  @override
  void initState() {
    super.initState();
    _prefs = _state.readerPrefs;
    if (_prefs['theme'] == 'ivory') _prefs['theme'] = 'paper';
    _armChrome();
    _start();
    WidgetsBinding.instance.addObserver(this);
    // The reciter and a lesson must not play over each other; the other pages' decoded images are freed.
    LibraryService.instance.pauseIfPlaying();
    PaintingBinding.instance.imageCache.clear();
  }

  /// The system is short of memory: keep only the page on screen.
  @override
  void didHaveMemoryPressure() {
    clearMushafFrameCache();
    final current = _range != null && _pageIndex < _range!.pages.length ? _range!.pages[_pageIndex].number : null;
    for (final k in _images.keys.toList()) {
      if (current == null || int.parse(k.split('|')[1].split(':').first) != current) _images.remove(k)?.dispose();
    }
  }

  @override
  void dispose() {
    NetGuard.instance.useStyle(NetFeature.recitation, null);
    _chromeTimer?.cancel();
    _fullSave?.cancel();
    _toastTimer?.cancel();
    _idle?.cancel();
    _pagesSub?.cancel();
    _pages?.dispose();
    _controller?.dispose();
    _vScroll.dispose();
    _recitation.dispose();
    _clearRenders();
    clearMushafFrameCache();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _clearRenders() {
    for (final i in _images.values) {
      i.dispose();
    }
    _images.clear();
    for (final l in _layouts.values) {
      l.dispose();
    }
    _layouts.clear();
  }

  void _notify([String message = '']) {
    if (mounted) setState(() => _status = message);
  }

  bool get _full => widget.kind == 'full';
  static const _fullAssignment = {'unit': 'juz', 'startNumber': 1, 'endNumber': 30};
  Timer? _fullSave;
  bool _fromApplied = false;

  /// The Ramadan khatma: today's portion of `ramadanKhatma`, its own place, apart from the wird.
  bool get _ramadan => widget.kind == 'ramadan' || widget.kind == 'review';
  bool get _review => widget.kind == 'review';
  RamadanInfo? get _ramadanInfo => ramadanNow(_state);
  Map<String, Object?>? get _khatma => _ramadanInfo == null ? null : ramadanKhatma(_state, _ramadanInfo!);

  /// The range that is not a wird of the core: the whole mushaf, or today's Ramadan portion.
  Map? get _ownAssignment => _full
      ? _fullAssignment
      : _review
          ? widget.review
          : _ramadan
          ? (_khatma == null ? null : ramadanAssignment(_khatma!, _ramadanInfo!))
          : null;

  Map? _storedBookmark() => _full
      ? ((_state.config['fullMushaf'] as Map?)?['bookmark'] as Map?)
      : _review
          ? null
          : _ramadan
          ? (_khatma?['bookmark'] as Map?)
          : ((_state.config['quranWird'] as Map?)?[widget.kind] as Map?)?['bookmark'] as Map?;

  Future<void> _advance() async {
    if (_review) return;
    if (_ramadan) {
      final info = _ramadanInfo;
      if (info != null) await advanceRamadanKhatma(_state, info);
      return;
    }
    await _state.advanceWird(widget.kind);
    if (_state.wirdError != null) throw _state.wirdError!;
  }

  Future<void> _putBookmark(Map<String, Object?>? mark) async {
    if (_review) return;
    if (_ramadan) {
      final k = _khatma;
      if (k != null) await _state.save({'ramadanKhatma': {...k, 'bookmark': mark}});
      return;
    }
    if (_full) {
      await _state.save({'fullMushaf': {'bookmark': mark}});
    } else {
      await _state.saveWirdBookmark(widget.kind, mark);
    }
  }

  /// Full mushaf: the page being read is its own position, saved a moment after each turn.
  void _trackFull() {
    if (!_full || _corpus == null || _range == null) return;
    _fullSave?.cancel();
    final index = _viewStart;
    _fullSave = Timer(const Duration(milliseconds: 1200), () {
      if (_corpus == null) return;
      _state.save({'fullMushaf': {'bookmark': _mark(index)}});
    });
  }

  /// The page after the wird's last one: «هل أتممت الورد؟».
  bool get _hasEndPage => !_full;
  int get _lead => _hasEndPage ? 1 : 0;
  bool _viewingPrev = false;

  /// Memorizing from An-Nas upward: the next wird lies before (to the right), so the pages at the two edges swap.
  // From An-Nas the units go downward, but inside each one the portions follow the mushaf: no edge swap.
  bool get _reverseWird => false;

  /// The previous wird's start number, or null at the mushaf's edge.
  int? get _prevStart {
    if (_ramadan) return null;
    final a = _state.wird?['${widget.kind}Summary'] as Map?;
    final start = (a?['startNumber'] as num?)?.toInt(), amount = (a?['amount'] as num?)?.toInt() ?? 1;
    final min = ((a?['progress'] as Map?)?['min'] as num?)?.toInt() ?? 1;
    final max = ((a?['progress'] as Map?)?['max'] as num?)?.toInt() ?? 1;
    if (start == null) return null;
    final prev = _reverseWird ? start + amount : start - amount;
    return prev < min || prev + amount - 1 > max ? null : prev;
  }

  /// «الورد السابق؟»: look at it (today's progress kept), or go back to it.
  Widget _prevPage(MushafPaperPalette paper) {
    final i18n = MihrabI18n.of(context);
    final prev = _prevStart;
    return Container(
      color: paper.paper,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.history_rounded, size: 52, color: paper.accent),
        const SizedBox(height: 16),
        Text(prev == null ? i18n.tr('هذا أول ورد', 'This is the first wird') : i18n.tr('الورد السابق', 'The previous wird'),
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: kFontDisplay, fontSize: 28, fontWeight: FontWeight.w700, color: paper.ink)),
        if (prev != null) ...[
          const SizedBox(height: 8),
          Text(i18n.tr('تقدّمك الحالي محفوظ ما لم تختر الرجوع إليه.', 'Your progress stays unless you go back to it.'),
              textAlign: TextAlign.center, style: TextStyle(color: paper.muted, fontSize: 14)),
          const SizedBox(height: 24),
          SizedBox(
            width: 260,
            height: 50,
            child: FilledButton(
              onPressed: _updating ? null : () => _openPrev(prev),
              style: FilledButton.styleFrom(
                backgroundColor: paper.accent,
                foregroundColor: paper.paper,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
              ),
              child: Text(i18n.tr('راجِعه', 'Review it'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
            ),
          ),
          const SizedBox(height: 10),
          OutlinedButton(
            onPressed: _updating ? null : () => _goBackTo(prev),
            style: OutlinedButton.styleFrom(
              backgroundColor: paper.paper,
              foregroundColor: paper.accent,
              side: BorderSide(color: paper.accent.withValues(alpha: .6)),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
              minimumSize: const Size(260, 44),
            ),
            child: Text(i18n.tr('اجعله وردي', 'Make it my wird'), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
          ),
        ],
      ]),
    );
  }

  /// Shows the previous wird without moving the saved position.
  Future<void> _openPrev(int start) async {
    final a = _state.wird?['${widget.kind}Summary'] as Map?;
    if (a == null) return;
    final span = ((a['endNumber'] as num?)?.toInt() ?? start) - ((a['startNumber'] as num?)?.toInt() ?? start);
    _assignment = {...a, 'startNumber': start, 'endNumber': start + span};
    _viewingPrev = true;
    try {
      await _setEdition(_riwaya, switching: false);
    } catch (e) {
      _notify('$e');
    }
  }

  /// Moves the wird back to the previous portion (to memorize it again).
  Future<void> _goBackTo(int start) async {
    setState(() => _updating = true);
    try {
      await _state.setWirdUnitPosition(widget.kind, start);
      _viewingPrev = false;
      if (mounted) setState(() => _updating = false);
      await _start();
    } catch (e) {
      _notify('$e');
      if (mounted) setState(() => _updating = false);
    }
  }

  Widget _edgeLead(MushafPaperPalette paper) => _reverseWird ? _endPage(paper) : _prevPage(paper);
  Widget _edgeTail(MushafPaperPalette paper) => _reverseWird ? _prevPage(paper) : _endPage(paper);

  Widget _endPage(MushafPaperPalette paper) {
    final i18n = MihrabI18n.of(context);
    if (_viewingPrev) {
      return Container(
        color: paper.paper,
        alignment: Alignment.center,
        child: FilledButton(
          onPressed: () {
            _viewingPrev = false;
            _start();
          },
          style: FilledButton.styleFrom(backgroundColor: paper.accent, foregroundColor: paper.paper, minimumSize: const Size(260, 50)),
          child: Text(i18n.tr('عُد إلى ورد اليوم', "Back to today's wird"), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
        ),
      );
    }
    return Container(
      color: paper.paper,
      alignment: Alignment.center,
      padding: const EdgeInsets.all(28),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(Icons.check_circle_outline_rounded, size: 56, color: paper.accent),
        const SizedBox(height: 16),
        Text(_review ? i18n.tr('انتهت المراجعة', 'Review done') : i18n.tr('هل أتممت الورد؟', 'Did you finish the wird?'),
            textAlign: TextAlign.center,
            style: TextStyle(fontFamily: kFontDisplay, fontSize: 30, fontWeight: FontWeight.w700, color: paper.ink)),
        const SizedBox(height: 8),
        Text(_review ? i18n.tr('عُد إلى حفظ اليوم.', "Back to today's memorization.") : i18n.tr('يُفتح لك الورد التالي مباشرة.', 'The next wird opens right away.'),
            textAlign: TextAlign.center, style: TextStyle(color: paper.muted, fontSize: 14)),
        const SizedBox(height: 26),
        SizedBox(
          width: 260,
          height: 50,
          child: FilledButton(
            onPressed: _updating ? null : (_review ? () => Navigator.of(context).maybePop() : _completeAndContinue),
            style: FilledButton.styleFrom(
              backgroundColor: paper.accent,
              foregroundColor: paper.paper,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(25)),
            ),
            child: _updating
                ? SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.2, color: paper.paper))
                : Text(_review ? i18n.tr('رجوع', 'Back') : i18n.tr('نعم، الورد التالي', 'Yes, next wird'), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w700)),
          ),
        ),
        if (!_ramadan) const SizedBox(height: 10),
        if (!_ramadan) OutlinedButton(
          onPressed: _updating
              ? null
              : () => Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
                  builder: (_) => MushafScreen(state: _state, kind: 'full', from: widget.kind, fromEnd: true))),
          style: OutlinedButton.styleFrom(
            backgroundColor: paper.paper,
            foregroundColor: paper.accent,
            side: BorderSide(color: paper.accent.withValues(alpha: .6)),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
            minimumSize: const Size(260, 44),
          ),
          child: Text(i18n.tr('أكمل في المصحف', 'Keep reading the mushaf'),
              style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600)),
        ),
        const SizedBox(height: 4),
        TextButton(
          onPressed: _updating ? null : _backToLastPage,
          child: Text(i18n.tr('ليس بعد', 'Not yet'), style: TextStyle(color: paper.muted, fontSize: 15)),
        ),
      ]),
    );
  }

  void _backToLastPage() {
    final range = _range;
    if (range == null) return;
    if (_vertical) {
      _vScroll.animateTo(_vScroll.position.maxScrollExtent - 420, duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
      return;
    }
    _controller?.animateToPage(_viewOf(_reverseWird ? 0 : range.pages.length - 1), duration: const Duration(milliseconds: 300), curve: Curves.easeOut);
  }

  /// Marks the wird done and opens the next one in place.
  Future<void> _completeAndContinue() async {
    if (_updating || _loading || _assignment == null) return;
    setState(() => _updating = true);
    try {
      await _advance();
      _drafts.clear();
      if (!mounted) return;
      if (_state.lastReward != null) await showWirdReward(context, _state);
      if (!mounted) return;
      setState(() => _updating = false);
      await _start();
    } catch (e) {
      _notify('$e'.isEmpty ? 'تعذّر إتمام الورد.' : '$e');
      if (mounted) setState(() => _updating = false);
    }
  }

  /// quran-reader.js start(): the wird status, then the riwaya of the wird settings.
  Future<void> _start() async {
    _notify('جارٍ فتح الورد…');
    try {
      await _state.refreshWird();
      final status = _state.wird;
      if (status == null) throw _state.wirdError ?? 'تعذر فتح الورد.';
      _assignment = _full || _ramadan ? _ownAssignment : (status['${widget.kind}Summary'] as Map?);
      _bookmark = _storedBookmark();
      final riwaya = '${(_state.config['quranWird'] as Map?)?['riwaya'] ?? status['riwaya'] ?? 'hafs'}';
      await _setEdition(riwaya, switching: false);
    } catch (e) {
      if (mounted) setState(() => _loading = false);
      _notify('$e');
    }
  }

  /// quran-reader.js setEdition(): loads the riwaya, (when switching) converts the wird to it, opens the range
  /// and resumes at the draft, the saved mark, or the same page / ayah as before the switch.
  Future<void> _setEdition(String riwaya, {required bool switching}) async {
    final convertFailed = MihrabI18n.of(context).t('ui.aa2283699af602ad', 'تعذر تحويل الورد إلى الرواية المختارة.');
    setState(() => _loading = true);
    _notify('جارٍ فتح المصحف…');
    try {
      final corpus = await QuranCorpus.load(riwaya);
      int? mapped;
      int? previousPage;
      if (switching) {
        final old = _corpus!;
        final position = _vertical ? (_verticalAnchor() ?? _viewStart) : _viewStart;
        final ref = old.reference(position);
        previousPage = _vertical ? null : _range!.pages[_pageIndex].number;
        await _state.saveWirdSettings({'riwaya': riwaya});
        final summary = _full || _ramadan ? _ownAssignment : (_state.wird?['${widget.kind}Summary'] as Map?);
        if (summary == null || (!_full && !_ramadan && summary['riwaya'] != riwaya)) {
          throw convertFailed;
        }
        _assignment = summary;
        _bookmark = _storedBookmark();
        if (ref != null) {
          final s = corpus.surah(ref.surah);
          mapped = math.min(s['end'] as int, (s['start'] as int) + ref.ayah - 1);
        }
      }
      final assignment = _assignment;
      if (assignment == null) throw 'تعذر فتح الورد.';
      // Hifz: to the verse, a page shared with the memorized run cut where the run begins.
      final hv = widget.kind == 'hifz' ? hifzVerses(corpus, _state.config['wirdPlan'] as Map?, assignment) : null;
      final range = openRange(corpus, hv == null ? assignment : {...assignment, 'unit': 'verse', 'startNumber': hv.$1, 'endNumber': hv.$2});
      final fromKind = widget.from;
      if (_full && fromKind != null && !_fromApplied) {
        _fromApplied = true;
        final wird = _state.wird?['${fromKind}Summary'] as Map?;
        if (wird != null) {
          final w = openRange(corpus, wird);
          final index = (widget.fromEnd ? w.end + 1 : w.start).clamp(range.start, range.end);
          final ref = corpus.reference(index)!;
          _bookmark = {'riwaya': riwaya, 'surah': ref.surah, 'ayah': ref.ayah, 'rangeStart': range.start, 'rangeEnd': range.end};
          unawaited(_state.save({'fullMushaf': {'bookmark': _bookmark}}));
        }
      }
      final stored = _bookmark?['riwaya'] == riwaya ? _bookmark : null;
      final saved = resumeIndex(range, stored);
      final draft = _drafts[riwaya];
      final selected = draft != null && draft >= range.start && draft <= range.end ? draft : saved;
      int anchor;
      if (switching) {
        final same = previousPage == null ? null : range.pages.where((p) => p.number == previousPage).firstOrNull;
        anchor = same?.start ?? (mapped ?? range.start).clamp(range.start, range.end);
      } else {
        anchor = selected ?? range.start;
      }
      final pages = _pages?.corpus == corpus ? _pages! : await MushafPages.start(corpus);
      if (!mounted) {
        if (!identical(pages, _pages)) pages.dispose();
        return;
      }
      if (!identical(pages, _pages)) {
        _pagesSub?.cancel();
        _pages?.dispose();
        _pages = pages;
        _pagesSub = pages.changes.listen((number) {
          final r = _range;
          if (r == null || !mounted) return;
          final i = r.pages.indexWhere((p) => p.number == number);
          if (i >= 0 && (i - _pageIndex).abs() <= 3) {
            setState(() {});
            _scheduleRender();
          }
        });
      }
      _clearRenders();
      _mainMarks = riwaya == 'hafs' ? (_mainMarks ?? CoreMarks(corpus.verses)) : null;
      final index = range.pageIndexAt(anchor);
      setState(() {
        _corpus = corpus;
        _riwaya = riwaya;
        _range = range;
        _saved = saved;
        _selected = selected;
        _pageIndex = index;
        _viewStart = anchor;
        _surahAnchor = anchor;
        _controller?.dispose();
        _controller = PageController(initialPage: _viewOf(index));
        _vItems = _buildVerticalItems(range, corpus);
        _vKeys.clear();
        _loading = false;
        _status = '';
      });
      _prepareAround();
      _recitation.syncScope();
      if (_vertical) WidgetsBinding.instance.addPostFrameCallback((_) => _jumpVertical(anchor));
    } catch (e) {
      if (mounted) setState(() => _loading = false);
      _notify('$e');
      if (switching) rethrow;
    }
  }

  // --- references ------------------------------------------------------------------------------------------

  String _refText(int index) {
    final i18n = MihrabI18n.of(context);
    final s = _corpus!.surahAt(index)!;
    final ayah = index - (s['start'] as int) + 1;
    return i18n.tParams('reader.verseReference', {
      'surah': i18n.surahName(s['number'] as int? ?? 1, '${s['name']}'),
      'ayah': i18n.language.code == 'ar' ? toArabicDigits(ayah) : '$ayah',
    }, '{surah}، الآية {ayah}');
  }

  String _bookmarkText() {
    final i18n = MihrabI18n.of(context);
    final saved = _saved;
    return saved != null
        ? i18n.tParams('reader.savedPosition', {'verse': _refText(saved)}, 'موضع المتابعة المحفوظ · {verse}')
        : i18n.t('reader.noNewSavedPosition', 'لم تحفظ نقطة جديدة بعد');
  }

  /// updatePageHeading: the wird unit the page belongs to.
  String _headingLabel(ReaderPage page) {
    final unit = '${_assignment?['unit'] ?? 'juz'}';
    final number = unit == 'page'
        ? page.number
        : (_corpus!.units[unit] ?? const []).indexWhere((u) => u[0] <= page.start && page.start <= u[1]) + 1;
    return '${_unitNames[unit] ?? unit} ${toArabicDigits(number)}';
  }

  /// The range cut note of the folio (renderFixedPage / renderPage boundary).
  String _footerNote(ReaderPage page) {
    final i18n = MihrabI18n.of(context);
    final src = _corpus!.sourcePage(page.number);
    return [
      if (page.start > src[0]) i18n.t('reader.rangeStartsHere', 'بداية الورد من هذه الصفحة'),
      if (page.end < src[1]) i18n.t('reader.rangeEndsHere', 'بقية الصفحة خارج الورد'),
    ].join(' · ');
  }

  // --- chrome ----------------------------------------------------------------------------------------------

  bool get _pinned => _settingsOpen || _modals > 0 || _audioPanel;

  void _armChrome() {
    _chromeTimer?.cancel();
    if (!_chrome) return;
    _chromeTimer = Timer(_chromeAutoHide, () {
      if (!mounted || !_chrome) return;
      if (_pinned) {
        _armChrome();
        return;
      }
      _setChrome(false);
    });
  }

  void _setChrome(bool visible) {
    setState(() {
      _chrome = visible;
      if (!visible) _settingsOpen = false;
    });
    _armChrome();
  }

  Future<T?> _modal<T>(Future<T?> Function() open) async {
    _modals++;
    try {
      return await open();
    } finally {
      _modals--;
      _armChrome();
    }
  }

  // --- navigation ------------------------------------------------------------------------------------------

  ReaderPage? get _currentPage => _range == null ? null : _range!.pages[_pageIndex.clamp(0, _range!.pages.length - 1)];

  void _goToVerse(int index) {
    final range = _range;
    if (range == null) return;
    setState(() {
      _annotationRect = null;
      _viewStart = index;
      _surahAnchor = index;
    });
    if (_vertical) {
      _jumpVertical(index);
      return;
    }
    final target = range.pageIndexAt(index);
    if (target != _pageIndex && _controller?.hasClients == true) {
      _controller!.jumpToPage(_viewOf(target));
    }
    setState(() => _pageIndex = target);
    _prepareAround();
    _scheduleRender();
  }

  /// Landscape spreads as in a printed mushaf: an odd page on the right with the even page after it on the left.
  /// Each entry holds the page indices of one spread (one page when its pair lies outside the range).
  List<List<int>> _spreadsOf(ReaderRange range) {
    final out = <List<int>>[];
    for (var i = 0; i < range.pages.length; i++) {
      if (out.isEmpty || out.last.length == 2 || range.pages[i].number.isOdd) {
        out.add([i]);
      } else {
        out.last.add(i);
      }
    }
    return out;
  }

  /// The PageView index showing page index [page].
  int _viewOf(int page) {
    if (!_spread || _range == null) return page + _lead;
    final spreads = _spreadsOf(_range!);
    final at = spreads.indexWhere((s) => s.contains(page));
    return (at < 0 ? 0 : at) + _lead;
  }

  void _onPageChanged(int raw) {
    final view = raw - _lead;
    if (view < 0 || view >= (_spread ? _spreadsOf(_range!).length : _range!.pages.length)) return; // the edge pages
    final i = _spread ? _spreadsOf(_range!)[view].first : view;
    final page = _range!.pages[i];
    setState(() {
      _pageIndex = i;
      _viewStart = page.start;
      _surahAnchor = page.start;
      _annotationRect = null;
    });
    _prepareAround();
    _scheduleRender();
    _trackFull();
  }

  // --- named points ----------------------------------------------------------------------------------------

  List<Map> get _points => [...?(_state.config['quranPoints'] as List?)?.whereType<Map>()];

  Future<void> _openPoints({int? saving}) async {
    final corpus = _corpus, range = _range;
    if (corpus == null || range == null || _loading) return;
    setState(() => _annotationRect = null);
    final result = await _modal(() => showModalBottomSheet<(String, String, int)>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          barrierColor: const Color(0x66000000),
          builder: (_) => ReaderPointsSheet(
            paper: _palette(),
            saving: saving != null,
            points: _points,
            surahName: (n) => MihrabI18n.of(context).surahName(n, '${corpus.surah(n)['name'] ?? n}'),
            onRemove: (i) => _state.save({'quranPoints': _points..removeAt(i)}),
          ),
        ));
    if (result == null || !mounted) return;
    final (action, name, position) = result;
    if (action == 'go') {
      final point = _points.elementAtOrNull(position);
      final s = point == null ? null : corpus.surah((point['surah'] as num).toInt());
      if (s == null) return;
      final index = ((s['start'] as int) + (point!['ayah'] as num).toInt() - 1).clamp(s['start'] as int, s['end'] as int);
      if (index < range.start || index > range.end) return _notify('هذا المرجع خارج نطاق هذا الورد.');
      setState(() => _selected = index);
      _goToVerse(index);
      return;
    }
    final ref = corpus.reference(saving!)!;
    final point = {'name': name, 'riwaya': _riwaya, 'surah': ref.surah, 'ayah': ref.ayah, 'at': DateTime.now().millisecondsSinceEpoch};
    final list = _points;
    if (position >= 0 && position < list.length) {
      list[position] = point;
    } else {
      list.insert(0, point);
    }
    await _state.save({'quranPoints': list});
    if (!mounted) return;
    setState(() => _selected = null);
    _toastTimer?.cancel();
    setState(() => _toast = MihrabI18n.of(context).tParams('reader.pointSaved', {'name': name}, 'حُفظت في {name}'));
    _toastTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _toast = null);
    });
  }

  // --- taps, the ayah bar and the mark ---------------------------------------------------------------------

  /// A tap on the reader (pointerdown + click handlers of quran-reader.js, touch).
  void _onTap(int? verse) {
    if (_loading || _updating) return;
    setState(() => _settingsOpen = false);
    if (verse == null) {
      setState(() {
        _annotationRect = null;
        _selected = null;
      });
      _setChrome(!_chrome);
    } else if (_annotationRect != null) {
      setState(() {
        _annotationRect = null;
        _selected = null;
      });
    } else {
      _setChrome(!_chrome);
    }
  }

  /// The 450 ms hold on an ayah: select it, keep a draft, show the ayah bar over it.
  void _onHold(int verse, Rect globalRect) {
    if (_loading || _updating) return;
    final origin = (_stackKey.currentContext?.findRenderObject() as RenderBox?)?.localToGlobal(Offset.zero) ?? Offset.zero;
    setState(() {
      _settingsOpen = false;
      _selected = verse;
      _surahAnchor = verse;
      if (verse == _saved) {
        _drafts.remove(_riwaya);
      } else {
        _drafts[_riwaya] = verse;
      }
      _annotationRect = globalRect.shift(-origin);
    });
    HapticFeedback.selectionClick();
  }

  Map<String, Object?> _mark(int index) {
    final ref = _corpus!.reference(index)!;
    return {
      'riwaya': _riwaya,
      'surah': ref.surah,
      'ayah': ref.ayah,
      'rangeStart': _range!.start,
      'rangeEnd': _range!.end,
    };
  }

  Future<void> _openTranslation(int index) async {
    final corpus = _corpus, range = _range;
    if (corpus == null || range == null || !_hafs) return;
    setState(() {
      _annotationRect = null;
      _selected = null;
    });
    await _modal(() => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          barrierColor: const Color(0x7A000000),
          builder: (_) => TranslationSheet(
            paper: _palette(),
            corpus: corpus,
            range: range,
            index: index.clamp(range.start, range.end),
            language: _translationLanguage,
            onLanguage: (l) => _persist({'translationLanguage': l}),
            onNavigate: (i) {
              setState(() => _selected = i);
              if (!_vertical && (i < _currentPage!.start || i > _currentPage!.end)) _goToVerse(i);
            },
          ),
        ));
  }

  Future<void> _openIndex(String mode) async {
    final corpus = _corpus, range = _range;
    if (corpus == null || range == null || _loading) return;
    final target = await _modal(() => showModalBottomSheet<int>(
          context: context,
          isScrollControlled: true,
          backgroundColor: Colors.transparent,
          barrierColor: const Color(0x66000000),
          builder: (_) => ReaderIndexSheet(
            paper: _palette(),
            mode: mode,
            corpus: corpus,
            range: range,
            currentSurah: corpus.surahAt(_surahAnchor ?? _viewStart)?['number'] as int?,
            refText: _refText,
          ),
        ));
    if (target != null && mounted) _goToVerse(target);
  }

  // --- settings --------------------------------------------------------------------------------------------

  Future<void> _changeRiwaya(String riwaya) async {
    if (_assignment == null || _loading || riwaya == _riwaya) return;
    try {
      await _setEdition(riwaya, switching: true);
    } catch (e) {
      _notify('$e');
    }
  }

  /// quran-reader.js #quran-reader-complete.
  Future<void> _complete() async {
    if (_updating || _loading || _assignment == null) return;
    setState(() => _updating = true);
    try {
      await _advance();
      if (!mounted) return;
      Navigator.of(context).pop();
      showMihrabFeedback(context, 'تم إتمام الورد وتحديث نطاق المتابعة.');
    } catch (e) {
      _notify('$e'.isEmpty ? 'تعذّر إتمام الورد.' : '$e');
    } finally {
      if (mounted) setState(() => _updating = false);
    }
  }

  void _toggleView() {
    final range = _range;
    if (range == null || _loading || _updating) return;
    final anchor = _vertical ? (_verticalAnchor() ?? _viewStart) : _viewStart;
    final toVertical = !_vertical;
    _persist({'translationView': toVertical ? 'vertical' : 'pages'});
    final index = range.pageIndexAt(anchor);
    setState(() {
      _annotationRect = null;
      _viewStart = anchor;
      _pageIndex = index;
      _controller?.dispose();
      _controller = PageController(initialPage: _viewOf(index));
    });
    if (toVertical) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _jumpVertical(anchor));
    } else {
      _prepareAround();
      _scheduleRender();
    }
  }

  // --- recitation ------------------------------------------------------------------------------------------

  /// quran-reader.js context(): what the player needs from the open wird.
  RecitationScope? _recitationScope() {
    final corpus = _corpus, range = _range, assignment = _assignment;
    if (corpus == null || range == null || assignment == null || _loading) return null;
    final chapters = [
      for (final s in range.surahs)
        (number: s['number'] as int, name: '${s['name']}', start: s['start'] as int, end: s['end'] as int),
    ];
    List<List<int>> rows(String unit) => unit == 'surah'
        ? [for (final s in corpus.surahs) [s['start'] as int, s['end'] as int]]
        : unit == 'page'
            ? [for (var i = 1; i <= corpus.units['page']!.length; i++) corpus.sourcePage(i)]
            : (corpus.units[unit] ?? const []);
    return RecitationScope(
      kind: widget.kind,
      edition: _riwaya,
      first: range.start,
      last: range.end,
      unit: '${assignment['unit']}',
      chapters: chapters,
      verseText: (i) => corpus.verses[i],
      rangeUnits: (unit) {
        final out = <({int start, int end, int number})>[];
        final list = rows(unit);
        for (var i = 0; i < list.length; i++) {
          final a = math.max(list[i][0], range.start), b = math.min(list[i][1], range.end);
          if (a <= b) out.add((start: a, end: b, number: i + 1));
        }
        return out;
      },
      unitRows: rows,
      surahName: (n) => n >= 1 && n <= corpus.surahs.length ? '${corpus.surahs[n - 1]['name']}' : '',
    );
  }

  /// updateRecitationHighlight: mark the ayah and keep it in view.
  void _onRecitationHighlight(int? ayah, int? basmalaChapter) {
    if (!mounted) return;
    final changed = ayah != _reciting;
    setState(() => _reciting = ayah);
    if (!changed || ayah == null) return;
    if (_vertical) {
      _jumpVertical(ayah);
    } else if (_currentPage != null && (ayah < _currentPage!.start || ayah > _currentPage!.end)) {
      _goToVerse(ayah);
    }
  }

  Future<({bool download, bool cleanup})?> _confirmDownload({
    required List<String> names,
    required int bytes,
    required RecitationDownloadProgress progress,
  }) {
    if (!_audioPanel) setState(() => _audioPanel = true);
    return _modal(() => showDialog<({bool download, bool cleanup})>(
          context: context,
          barrierDismissible: false,
          barrierColor: const Color(0x88000000),
          builder: (_) => RecitationDownloadDialog(
            paper: _palette(),
            names: names,
            bytes: bytes,
            progress: progress,
            onDownload: (cleanup) => _recitation.runDownloads(cleanup: cleanup),
          ),
        ));
  }

  /// quran-reader.js setAudioPanel.
  void _setAudioPanel(bool open) {
    setState(() => _audioPanel = open);
    if (open) _recitation.openSetup();
    _armChrome();
  }

  // --- leaving ---------------------------------------------------------------------------------------------

  Future<void> _leave() async {
    if (_updating) return;
    setState(() {
      _annotationRect = null;
      _settingsOpen = false;
    });
    // No question on leaving: the place is the first verse of the page reached. The wird itself only
    // counts as done when the reader confirms it.
    if (_range != null && _corpus != null && !_review) {
      setState(() => _updating = true);
      try {
        await _putBookmark(_mark(_vertical ? (_verticalAnchor() ?? _viewStart) : _viewStart));
      } catch (_) {}
      if (mounted) setState(() => _updating = false);
    }
    if (mounted) Navigator.of(context).pop();
  }

  /// Back (Escape in quran-reader.js): close the settings, then the ayah bar, then leave.
  void _onBack() {
    if (_settingsOpen) {
      setState(() => _settingsOpen = false);
    } else if (_annotationRect != null) {
      setState(() {
        _annotationRect = null;
      });
    } else {
      _leave();
    }
  }

  // --- page rendering --------------------------------------------------------------------------------------

  MushafPaperPalette _palette() {
    final p = MushafPaperPalette.resolve(_theme, MihrabPalette.of(context));
    if (_theme == MushafPaperTheme.ivory && _tajweed) {
      // #quran-reader-dialog[data-paper="paper"][data-tajweed-active="true"] { --reader-paper: #fffbf2 }
      return MushafPaperPalette(
        background: p.background, paper: const Color(0xFFFFFBF2), ink: p.ink, muted: p.muted, accent: p.accent,
        line: p.line, selection: p.selection, tajweed: p.tajweed, isDark: p.isDark,
      );
    }
    return p;
  }

  void _prepareAround() {
    final range = _range, pages = _pages;
    if (range == null || pages == null) return;
    final w = MihrabPerfConfig.mushafWindow;
    for (final d in [0, for (var k = 1; k <= w; k++) ...[k, -k]]) {
      final i = _pageIndex + d;
      if (i >= 0 && i < range.pages.length) pages.prepare(range.pages[i]);
    }
  }

  List<PageRow> _rowsFor(ReaderPage page, {required bool opening}) {
    final pages = _pages!;
    // The opening title is drawn in the circle with the verses (renderPage), never stripped.
    return pages.ready(page) ?? pages.plain(page);
  }

  String _layoutKey(ReaderPage page, Size size, MushafPaperPalette paper, bool ready) =>
      '$_riwaya|${page.number}:${page.start}:${page.end}|${size.width.round()}x${size.height.round()}|$_dpr|'
      '${_tajweed && ready}|${toneOf(_theme, paper).index}|${paper.ink.toARGB32()}|${paper.accent.toARGB32()}|$_frame';

  PageLayout _layoutFor(ReaderPage page, Size size, MushafPaperPalette paper) {
    final opening = _corpus!.layoutOf(page.number) == null;
    final ready = _pages!.ready(page) != null;
    final key = _layoutKey(page, size, paper, ready);
    final hit = _layouts[key];
    if (hit != null) return hit;
    final tone = toneOf(_theme, paper);
    final layout = PageLayout.build(
      _rowsFor(page, opening: opening),
      size,
      _corpus!.fontFamily,
      paper,
      opening: opening,
      tajweed: _tajweed && ready ? tajweedColors[tone] : null,
      tone: tone,
    );
    _layouts[key] = layout;
    // Prepared rows: a wider band than the bitmaps, so turning pages never waits; the rest is dropped.
    _pages!.trim({for (var d = -8; d <= 8; d++) if (_pageIndex + d >= 0 && _pageIndex + d < _range!.pages.length) _range!.pages[_pageIndex + d].number});
    final keep = {
      for (var d = -MihrabPerfConfig.mushafWindow; d <= MihrabPerfConfig.mushafWindow; d++)
        if (_pageIndex + d >= 0 && _pageIndex + d < _range!.pages.length) _range!.pages[_pageIndex + d].number,
    };
    for (final k in _layouts.keys.toList()) {
      final number = int.parse(k.split('|')[1].split(':').first);
      if (!keep.contains(number) && k != key) _layouts.remove(k)?.dispose();
    }
    return layout;
  }

  /// Hard cap on rendered page bitmaps (by hardware): the farthest pages from the current one go first.
  int _imageBytes() => _images.values.fold(0, (sum, i) => sum + i.width * i.height * 4);

  void _enforceImageBudget() {
    int distance(String k) {
      final number = int.parse(k.split('|')[1].split(':').first);
      final current = _range!.pages[_pageIndex].number;
      return (number - current).abs();
    }
    while (_images.length > 1 && _imageBytes() > MihrabPerfConfig.mushafImageBudgetBytes) {
      final far = _images.keys.reduce((a, b) => distance(a) >= distance(b) ? a : b);
      _images.remove(far)?.dispose();
    }
  }

  void _scheduleRender() {
    _idle?.cancel();
    _idle = Timer(const Duration(milliseconds: 30), _renderNext);
  }

  Future<void> _renderNext() async {
    final range = _range, size = _textSize;
    if (!mounted || range == null || size == null || _vertical || _loading) return;
    if (_controller?.hasClients == true && _controller!.position.isScrollingNotifier.value) {
      _scheduleRender();
      return;
    }
    final paper = _palette();
    for (final d in [0, 1, -1, 2, -2, 3, -3]) {
      final i = _pageIndex + d;
      if (i < 0 || i >= range.pages.length) continue;
      final page = range.pages[i];
      if (_pages!.ready(page) == null) continue;
      final key = _layoutKey(page, size, paper, true);
      if (_images.containsKey(key)) continue;
      // Budget full: the neighbours wait (they are drawn live if reached); only the current page is forced.
      final dpr = math.min(_dpr, MihrabPerfConfig.mushafMaxDpr);
      final estimate = (size.width * dpr).ceil() * (size.height * dpr).ceil() * 4;
      if (d != 0 && _imageBytes() + estimate > MihrabPerfConfig.mushafImageBudgetBytes) return;
      final image = await _layoutFor(page, size, paper).toImage(math.min(_dpr, MihrabPerfConfig.mushafMaxDpr));
      if (!mounted) {
        image.dispose();
        return;
      }
      _images[key]?.dispose();
      _images[key] = image;
      for (final k in _images.keys.toList()) {
        if (!_layouts.containsKey(k)) _images.remove(k)?.dispose();
      }
      _enforceImageBudget();
      if (d.abs() <= 1) setState(() {});
      _idle = Timer(const Duration(milliseconds: 16), _renderNext);
      return;
    }
  }

  Widget _pageCell(ReaderPage page, MushafPaperPalette paper, MihrabPalette app) {
    final corpus = _corpus!;
    final opening = corpus.layoutOf(page.number) == null;
    if (_pages!.ready(page) == null) _pages!.prepare(page);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => _onTap(null),
      child: RepaintBoundary(
        child: MushafPage(
          paper: paper,
          pageNumber: page.number,
          surahName: '${corpus.surahAt(page.start)?['name'] ?? ''}',
          headingLabel: _headingLabel(page),
          bookPatternAsset: app.bookPatternAsset,
          showFrame: _frame,
          opening: opening,
          footerNote: _footerNote(page),
          child: LayoutBuilder(builder: (context, box) {
            final size = Size(box.maxWidth, box.maxHeight);
            if (_textSize != size) {
              _textSize = size;
              WidgetsBinding.instance.addPostFrameCallback((_) => _scheduleRender());
            }
            final layout = _layoutFor(page, size, paper);
            final image = _images[_layoutKey(page, size, paper, _pages!.ready(page) != null)];
            return RawGestureDetector(
              behavior: HitTestBehavior.opaque,
              gestures: {
                TapGestureRecognizer: GestureRecognizerFactoryWithHandlers<TapGestureRecognizer>(
                  TapGestureRecognizer.new,
                  (r) => r.onTapUp = (d) => _onTap(layout.verseAt(d.localPosition)),
                ),
                LongPressGestureRecognizer: GestureRecognizerFactoryWithHandlers<LongPressGestureRecognizer>(
                  () => LongPressGestureRecognizer(duration: const Duration(milliseconds: 450)),
                  (r) => r.onLongPressStart = (d) {
                    final verse = layout.verseAt(d.localPosition);
                    if (verse == null) return;
                    final boxes = layout.boxesOf(verse);
                    if (boxes.isEmpty) return;
                    final y = d.localPosition.dy;
                    final box = boxes.firstWhere((b) => y >= b.top && y <= b.bottom, orElse: () => boxes.first);
                    _onHold(verse, box.shift(d.globalPosition - d.localPosition));
                  },
                ),
              },
              child: Stack(
                children: [
                  Positioned.fill(child: CustomPaint(painter: VerseMarksPainter(layout, _selected, _saved, paper, _reciting))),
                  Positioned.fill(
                    child: image != null
                        ? RawImage(image: image, width: size.width, height: size.height, fit: BoxFit.fill)
                        : CustomPaint(painter: PageLayoutPainter(layout)),
                  ),
                ],
              ),
            );
          }),
        ),
      ),
    );
  }

  // --- vertical view ---------------------------------------------------------------------------------------

  List<_VItem> _buildVerticalItems(ReaderRange range, QuranCorpus corpus) => [
        for (final s in range.surahs) ...[
          if (range.start <= (s['start'] as int)) _VItem(0, s['number'] as int),
          if (range.start <= (s['start'] as int) && s['number'] != 9 && '${s['basmala']}'.isNotEmpty)
            _VItem(1, s['number'] as int),
          for (var i = math.max(range.start, s['start'] as int); i <= math.min(range.end, s['end'] as int); i++) _VItem(2, i),
        ],
      ];

  double get _verticalTop => (_chrome ? 52.0 : 0) + 6 + 30;

  int? _verticalAnchor() {
    if (!_vScroll.hasClients) return null;
    final threshold = (_stackKey.currentContext?.findRenderObject() as RenderBox?)?.localToGlobal(Offset.zero).dy ?? 0;
    int? best;
    double bestTop = double.infinity;
    _vKeys.forEach((i, key) {
      final item = _vItems[i];
      if (item.kind != 2) return;
      final box = key.currentContext?.findRenderObject() as RenderBox?;
      if (box == null || !box.attached) return;
      final top = box.localToGlobal(Offset.zero).dy;
      final bottom = top + box.size.height;
      if (bottom > threshold + _verticalTop && top < bestTop) {
        bestTop = top;
        best = item.value;
      }
    });
    return best;
  }

  void _jumpVertical(int index, [int tries = 4]) {
    if (!mounted || !_vScroll.hasClients) {
      if (tries > 0) WidgetsBinding.instance.addPostFrameCallback((_) => _jumpVertical(index, tries - 1));
      return;
    }
    var target = _vItems.indexWhere((it) => it.kind == 2 && it.value == index);
    if (target < 0) return;
    if (target > 0 && _vItems[target - 1].kind == 0) {
      target -= 1;
    } else if (target > 1 && _vItems[target - 1].kind == 1 && _vItems[target - 2].kind == 0) {
      target -= 2;
    }
    final ctx = _vKeys[target]?.currentContext;
    if (ctx != null) {
      Scrollable.ensureVisible(ctx, alignment: 0);
      final offset = (_vScroll.offset - _verticalTop + 6).clamp(0.0, _vScroll.position.maxScrollExtent);
      _vScroll.jumpTo(offset);
      setState(() => _viewStart = index);
      return;
    }
    if (tries <= 0) return;
    final max = _vScroll.position.maxScrollExtent;
    _vScroll.jumpTo((max * target / math.max(1, _vItems.length - 1)).clamp(0.0, max));
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpVertical(index, tries - 1));
  }

  bool _onVerticalScroll(ScrollNotification n) {
    if (n is ScrollUpdateNotification || n is ScrollEndNotification) {
      final top = _verticalAnchor();
      if (top != null && top != _viewStart) {
        setState(() {
          
          _viewStart = top;
          _surahAnchor = top;
        });
      }
    }
    return false;
  }

  List<InlineSpan>? _verseSpans(int verse, MushafPaperPalette paper) {
    final marks = _mainMarks;
    if (!_tajweed || marks == null) return null;
    final text = _corpus!.verses[verse];
    final tone = toneOf(_theme, paper);
    final colors = tajweedColors[tone]!;
    final spans = <InlineSpan>[];
    var at = 0;
    for (final m in marks(verse)) {
      final slot = m[2 + tone.index];
      final a = m[0].clamp(at, text.length), b = m[1].clamp(a, text.length);
      if (a > at) spans.add(TextSpan(text: text.substring(at, a)));
      if (b > a) spans.add(TextSpan(text: text.substring(a, b), style: slot >= 0 ? TextStyle(color: colors[slot]) : null));
      at = b;
    }
    if (at < text.length) spans.add(TextSpan(text: text.substring(at)));
    return spans;
  }

  Widget _verticalView(MushafPaperPalette paper) {
    final corpus = _corpus!;
    final scale = _verticalSize / 100;
    final media = MediaQuery.of(context);
    return NotificationListener<ScrollNotification>(
      onNotification: _onVerticalScroll,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => _onTap(null),
        child: ListView.builder(
          controller: _vScroll,
          padding: EdgeInsets.fromLTRB(0, _verticalTop + 6, 0, 67 + media.padding.bottom + 80),
          itemCount: _vItems.length + (_hasEndPage ? 1 : 0),
          itemBuilder: (context, i) {
            if (i >= _vItems.length) return SizedBox(height: 460, child: _edgeTail(paper));
            final item = _vItems[i];
            final key = _vKeys.putIfAbsent(i, GlobalKey.new);
            switch (item.kind) {
              case 0:
                return Center(
                  key: key,
                  child: Container(
                    constraints: BoxConstraints(maxWidth: math.min(media.size.width - 19.2, 400)),
                    margin: const EdgeInsets.fromLTRB(0, 15.2, 0, 8),
                    padding: const EdgeInsets.symmetric(horizontal: 19.2, vertical: 8.3),
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topCenter,
                        end: Alignment.bottomCenter,
                        colors: [Color.lerp(paper.paper, paper.accent, .09)!, paper.paper],
                      ),
                      border: Border.all(color: Color.lerp(paper.line, paper.accent, .42)!, width: 1.5),
                      borderRadius: const BorderRadius.only(
                        topLeft: Radius.circular(17.6),
                        bottomRight: Radius.circular(17.6),
                        topRight: Radius.circular(5.6),
                        bottomLeft: Radius.circular(5.6),
                      ),
                      boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 14, offset: Offset(0, 4))],
                    ),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '❖  ', style: TextStyle(fontSize: 12.7, color: paper.accent.withValues(alpha: .75))),
                        TextSpan(text: 'سورة ${corpus.surah(item.value)['name']}'),
                        TextSpan(text: '  ❖', style: TextStyle(fontSize: 12.7, color: paper.accent.withValues(alpha: .75))),
                      ]),
                      textAlign: TextAlign.center,
                      textDirection: TextDirection.rtl,
                      style: TextStyle(fontFamily: kFontDisplay, fontSize: 20.5, height: 1.45, fontWeight: FontWeight.w700, color: paper.accent),
                    ),
                  ),
                );
              case 1:
                return Padding(
                  key: key,
                  padding: const EdgeInsets.fromLTRB(10, 4.8, 10, 14.4),
                  child: Text(
                    '${corpus.surah(item.value)['basmala']}',
                    textAlign: TextAlign.center,
                    textDirection: TextDirection.rtl,
                    style: TextStyle(fontFamily: corpus.fontFamily, fontSize: 24 * scale, height: 1.85, color: paper.ink),
                  ),
                );
              default:
                final verse = item.value;
                final selected = verse == _selected;
                final saved = verse == _saved && !selected;
                return Container(
                  key: key,
                  margin: const EdgeInsets.symmetric(horizontal: 7.2, vertical: 4.8),
                  decoration: BoxDecoration(
                    color: paper.paper,
                    border: Border.all(color: paper.line),
                    borderRadius: BorderRadius.circular(10.4),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14.4),
                  child: Builder(builder: (cellContext) {
                    return GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: () => _onTap(verse),
                      onLongPressStart: (d) {
                        final box = cellContext.findRenderObject() as RenderBox;
                        _onHold(verse, box.localToGlobal(Offset.zero) & box.size);
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 5.6, vertical: 3.2),
                        decoration: BoxDecoration(
                          color: selected
                              ? paper.selection
                              : verse == _reciting
                                  ? paper.accent.withValues(alpha: .22)
                                  : saved
                                      ? paper.accent.withValues(alpha: .11)
                                      : null,
                          // quran-reader.css [data-bookmarked]: accent fill, glow and underline (a one-sided border cannot be rounded).
                          boxShadow: saved
                              ? [BoxShadow(color: paper.accent.withValues(alpha: .10), blurRadius: 4, offset: const Offset(0, 1))]
                              : null,
                          border: saved
                              ? Border(bottom: BorderSide(color: paper.accent.withValues(alpha: .38), width: 2))
                              : null,
                        ),
                        child: Text.rich(
                          TextSpan(text: _verseSpans(verse, paper) == null ? corpus.verses[verse] : null, children: _verseSpans(verse, paper)),
                          textDirection: TextDirection.rtl,
                          textAlign: TextAlign.start,
                          style: TextStyle(fontFamily: corpus.fontFamily, fontSize: 21.6 * scale, height: 1.9, color: paper.ink),
                        ),
                      ),
                    );
                  }),
                );
            }
          },
        ),
      ),
    );
  }

  // --- build -----------------------------------------------------------------------------------------------

  Widget _bar({required Widget child, required bool top}) => Align(
        alignment: top ? Alignment.topCenter : Alignment.bottomCenter,
        child: Listener(
          onPointerDown: (_) => _armChrome(),
          child: IgnorePointer(
            ignoring: !_chrome,
            child: AnimatedSlide(
              offset: _chrome ? Offset.zero : Offset(0, top ? -1 : 1),
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeOutCubic,
              child: AnimatedOpacity(
                opacity: _chrome ? 1 : 0,
                duration: const Duration(milliseconds: 220),
                child: child,
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final app = MihrabPalette.of(context);
    final paper = _palette();
    final i18n = MihrabI18n.of(context);
    // Recitation downloads ask on the mushaf's own paper.
    NetGuard.instance.useStyle(
      NetFeature.recitation,
      NetDialogStyle(
        surface: paper.paper,
        ink: paper.ink,
        muted: paper.muted,
        accent: paper.accent,
        onAccent: paper.isDark ? paper.background : Colors.white,
        border: paper.line,
        dark: paper.isDark,
      ),
    );
    _dpr = MediaQuery.devicePixelRatioOf(context);
    WidgetsBinding.instance.addPostFrameCallback((_) => _measureFooter());
    final range = _range, corpus = _corpus;
    _syncForcedVertical(MediaQuery.sizeOf(context));
    final ready = range != null && corpus != null && _pages != null && _controller != null;
    final currentSurah = ready ? corpus.surahAt(_surahAnchor ?? _viewStart) : null;
    final surahNameAr = '${currentSurah?['name'] ?? ''}';
    final surahNameUi = ready && currentSurah != null
        ? i18n.surahName(currentSurah['number'] as int? ?? 1, surahNameAr)
        : i18n.t('reader.surah', 'السورة');
    final tone = toneOf(_theme, paper);

    Widget content;
    if (!ready) {
      content = Center(
        child: _loading
            ? CircularProgressIndicator(color: paper.accent)
            : Padding(
                padding: const EdgeInsets.all(24),
                child: Text(_status, textAlign: TextAlign.center, style: TextStyle(color: paper.accent)),
              ),
      );
    } else if (_vertical) {
      content = _verticalView(paper);
    } else {
      final spread = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
      if (spread != _spread) {
        _spread = spread;
        final old = _controller;
        _controller = PageController(initialPage: _viewOf(_pageIndex));
        WidgetsBinding.instance.addPostFrameCallback((_) => old?.dispose());
      }
      final spreads = spread ? _spreadsOf(range) : null;
      content = Directionality(
        textDirection: TextDirection.rtl,
        child: PageView.builder(
          key: ValueKey('pages-$_riwaya-${range.start}-${range.end}-$_spread'),
          controller: _controller,
          allowImplicitScrolling: true,
          itemCount: (spreads?.length ?? range.pages.length) + 2 * _lead,
          onPageChanged: _onPageChanged,
          itemBuilder: (context, raw) {
            final i = raw - _lead;
            if (i < 0) return _edgeLead(paper);
            if (i >= (spreads?.length ?? range.pages.length)) return _edgeTail(paper);
            return spreads == null
              ? _pageCell(range.pages[i], paper, app)
              : Row(
                  // RTL: the odd page first, on the right.
                  children: [
                    // A lone even page (range start) keeps its left place; a lone odd page its right one.
                    if (spreads[i].length == 1 && range.pages[spreads[i].first].number.isEven) const Spacer(),
                    for (final p in spreads[i]) Expanded(child: _pageCell(range.pages[p], paper, app)),
                    if (spreads[i].length == 1 && range.pages[spreads[i].first].number.isOdd) const Spacer(),
                  ],
                );
          },
        ),
      );
    }

    final annotation = _annotationRect;
    final screen = MediaQuery.sizeOf(context);
    const pillHeight = 50.0;

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _onBack();
      },
      child: Scaffold(
        backgroundColor: paper.background,
        body: SafeArea(
          child: Stack(
            key: _stackKey,
            children: [
              Positioned.fill(child: content),

              // Vertical view: the sticky surah pill (.quran-reader-vertical-surah).
              if (ready && _vertical)
                AnimatedPositioned(
                  duration: const Duration(milliseconds: 200),
                  top: (_chrome ? 52.0 : 0) + 6,
                  left: 0,
                  right: 0,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 13.6, vertical: 3.5),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(999),
                          color: paper.paper.withValues(alpha: .95),
                          border: Border.all(color: Color.lerp(paper.line, paper.accent, .28)!),
                          boxShadow: const [BoxShadow(color: Color(0x0F000000), blurRadius: 10, offset: Offset(0, 3))],
                        ),
                        child: Text(
                          'سورة $surahNameAr · ${toArabicDigits(currentSurah?['number'] as int? ?? 1)}',
                          textDirection: TextDirection.rtl,
                          style: TextStyle(color: paper.accent, fontSize: 13.1, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ),
                  ),
                ),

              // Vertical view: the font size bar with the tajweed button.
              if (ready && _vertical)
                Positioned(
                  // Above the measured footer: the tajweed legend makes it taller than a fixed offset.
                  bottom: _chrome ? math.max(96.0, _footerHeight + 8) : 16,
                  left: 12,
                  right: 12,
                  child: Center(
                    child: MushafFloatingToolbar(
                      paper: paper,
                      min: 21.6 * .9,
                      max: 21.6 * 1.25,
                      divisions: 7,
                      fontSize: 21.6 * _verticalSize / 100,
                      tajweedEnabled: _tajweed,
                      showTajweed: _hafs,
                      onFontSizeChanged: (v) => _persist({'verticalTextSize': ((v / 21.6 * 100) / 5).round() * 5}),
                      onTajweedToggle: (v) => _persist({'tajweed': v}),
                    ),
                  ),
                ),

              // Header tools.
              _bar(
                top: true,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    MushafTopBar(
                      paper: paper,
                      surahName: surahNameUi,
                      viewMode: _vertical ? MushafViewMode.cards : MushafViewMode.page,
                      isNightPaper: _theme == MushafPaperTheme.night,
                      onExit: _leave,
                      onSurahTap: () => _openIndex('surah'),
                      onToggleViewMode: _forcedVertical ? null : _toggleView,
                      onToggleNightPaper: () => _persist({'theme': _theme == MushafPaperTheme.night ? 'paper' : 'night'}),
                      onOpenSettings: () {
                        setState(() => _settingsOpen = !_settingsOpen);
                        _armChrome();
                      },
                    ),
                    if (_status.isNotEmpty && ready)
                      Container(
                        color: paper.paper,
                        padding: const EdgeInsets.fromLTRB(12, 2, 12, 4),
                        child: Text(_status, textAlign: TextAlign.center, style: TextStyle(color: paper.accent, fontSize: 12.5)),
                      ),
                  ],
                ),
              ),

              // Reader settings card.
              if (_settingsOpen && _chrome)
                Positioned(
                  top: 52,
                  left: 0,
                  right: 0,
                  child: Listener(
                    onPointerDown: (_) => _armChrome(),
                    child: MushafSettingsSheet(
                      paper: paper,
                      paperTheme: _theme,
                      showFrame: _frame,
                      tajweed: _tajweed,
                      riwaya: _riwaya,
                      hafs: _hafs,
                      translationEnabled: _translationEnabled,
                      translationLanguage: _translationLanguage,
                      busy: _updating || _loading,
                      completeLabel: widget.kind == 'hifz'
                          ? i18n.tr('أتممت ورد الحفظ والمراجعة', 'Completed memorization')
                          : i18n.tr('أتممت ورد القراءة', 'Completed reading'),
                      onPaperThemeChanged: (m) => _persist({
                        'theme': switch (m) {
                          MushafPaperTheme.night => 'night',
                          MushafPaperTheme.app => 'app',
                          _ => 'paper',
                        },
                      }),
                      onShowFrameChanged: (v) => _persist({'pageFrame': v}),
                      onTajweedChanged: (v) => _persist({'tajweed': v}),
                      onRiwayaChanged: _changeRiwaya,
                      onTranslationEnabled: (v) => _persist({'translationEnabled': v}),
                      onTranslationLanguage: (v) => _persist({'translationLanguage': v}),
                      onCompleteWird: _full ? null : _complete,
                    ),
                  ),
                ),

              // Footer: legend, bookmark line, find verse, go to the saved bookmark.
              _bar(
                top: false,
                child: MushafBottomBar(
                  key: _footerKey,
                  paper: paper,
                  statusText: ready ? _bookmarkText() : '',
                  hasBookmark: _points.isNotEmpty,
                  legend: ready && _tajweed ? TajweedLegend(tone: tone, paper: paper) : null,
                  onSearch: () => _openIndex('ayah'),
                  onBookmark: _openPoints,
                  onPlay: ready ? () => _setAudioPanel(!_audioPanel) : null,
                  audioOpen: _audioPanel,
                ),
              ),

              // The recitation panel floats above the footer and hides with the chrome
              // (#quran-reader-dialog > .recitation-pilot, [data-hide-chrome] > .recitation-pilot { display: none }).
              if (ready && _audioPanel && _chrome)
                Positioned(
                  left: 10.4,
                  right: 10.4,
                  bottom: _footerHeight + 5.6,
                  child: Center(
                    child: RecitationPanel(
                      controller: _recitation,
                      paper: paper,
                      scope: _recitationScope(),
                      onDownloads: _openDownloads,
                      onEditor: widget.kind == 'reading' || _ramadan ? null : _openEditor,
                    ),
                  ),
                ),

              // The ayah bar over the held ayah (showAnnotation).
              if (annotation != null && _selected != null)
                Positioned(
                  top: annotation.top >= pillHeight + 10 ? annotation.top - pillHeight - 6 : annotation.bottom + 6,
                  left: 8,
                  right: 8,
                  child: Align(
                    alignment: Alignment((annotation.center.dx / screen.width * 2 - 1).clamp(-1.0, 1.0), 0),
                    child: AyahActionsPill(
                      paper: paper,
                      removeMark: false,
                      onSaveBookmark: () => _openPoints(saving: _selected),
                      onPlay: () {
                        final verse = _selected!;
                        setState(() {
                          _annotationRect = null;
                          _selected = null;
                          _audioPanel = true;
                        });
                        _recitation.playSingleAyah(verse);
                      },
                      onTafsirOrTranslation: _hafs ? () => _openTranslation(_selected!) : null,
                    ),
                  ),
                ),

              // .quran-reader-bookmark-toast
              if (_toast != null)
                Positioned(
                  bottom: 96,
                  left: 16,
                  right: 16,
                  child: IgnorePointer(
                    child: Center(
                      child: Container(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10.4),
                        decoration: BoxDecoration(
                          color: paper.ink,
                          borderRadius: BorderRadius.circular(13.6),
                          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 24, offset: Offset(0, 6))],
                        ),
                        child: Text(_toast!, textAlign: TextAlign.center, style: TextStyle(color: paper.paper)),
                      ),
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

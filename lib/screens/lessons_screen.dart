// Lessons tab ("مكتبة السماع"): curated Islamic audio library powered by IslamHouse.com & Rust core.
// Performance-first architecture across Eco, Balanced, and Full modes:
// - Lazy CustomScrollView + SliverList.builder / SliverGrid.builder (zero eager list building)
// - RepaintBoundary 3D hardcover covers (automatically 2D flat in Eco mode)
// - Isolated position updates via LibraryService.positionNotifier (zero full-page rebuilds while playing)
// - Cache-first instant launch, user-initiated offline MP3 downloads, regional filtering, & proper Arabic grammar.
import 'package:material_ui/material_ui.dart';

import '../books/books_shelf_view.dart';
import '../core/app_state.dart';
import '../i18n.dart';
import '../lessons/audio_player_widgets.dart';
import '../lessons/book_cover.dart';
import '../lessons/library_formatting.dart';
import '../lessons/library_service.dart';
import '../lessons/library_shared_widgets.dart';
import '../lessons/playlist_sheets.dart';
import '../perf/performance_mode.dart';
import '../fawaid/fawaid_pages.dart';
import '../fawaid/fawaid_service.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';

LibraryService get _lib => LibraryService.instance;

class LessonsScreen extends StatefulWidget {
  const LessonsScreen({super.key, required this.state});
  final AppState state;

  @override
  State<LessonsScreen> createState() => LessonsScreenState();
}

enum _View { home, series, scholar, bookmarks, downloads, playlists, playlistDetail }
enum _LibrarySection { audio, books }

class LessonsScreenState extends State<LessonsScreen> {
  _View _view = _View.home;
  _LibrarySection _section = _LibrarySection.audio;
  int? _seriesId;
  int? _scholarId;
  String? _playlistId;
  final List<(_View, Object?)> _stack = [];

  // Home search & filter state
  final TextEditingController _searchCtrl = TextEditingController();
  String _searchQuery = '';
  String? _selectedField;
  bool _onlyFavorites = false;

  // "How much time do you have?" inline studio selector
  int _fitMinutes = 20;

  // Hidden developer toggle tap counter (5 rapid taps on IslamHouse footer)
  int _footerTaps = 0;
  DateTime? _lastFooterTap;

  @override
  void initState() {
    super.initState();
    _syncRegion();
    widget.state.addListener(_syncRegion);
    _lib.addListener(_onLibChanged);
    _lib.loadHome();
    FawaidService.instance.ensureLoaded();
    FawaidService.instance.addListener(_onLibChanged);
    FawaidNav.audioCover = (id, w, h) {
      final s = _lib.series[int.tryParse(id) ?? -1];
      return MihrabBookCover(
        title: s?.displayTitle ?? '',
        authorShort: s == null ? '' : (_lib.scholar(s.authorId ?? -1)?.short ?? s.authorName),
        field: s?.field ?? '',
        editionNote: s?.editionNote,
        width: w,
        height: h,
      );
    };
    FawaidNav.openAudio = (ctx, f) {
      final s = _lib.series[int.tryParse(f.targetId) ?? -1];
      if (s != null && f.chapter < s.chapters.length) {
        _play(s, f.chapter, startMs: f.scope == FaidahScope.time ? (f.posMs - 3000).clamp(0, 1 << 31) : null);
      }
    };
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _lib.setPerformanceEco(MihrabPerfConfig.lowResources);
  }

  @override
  void dispose() {
    widget.state.removeListener(_syncRegion);
    _lib.removeListener(_onLibChanged);
    FawaidService.instance.removeListener(_onLibChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _syncRegion() {
    final loc = widget.state.location;
    final net = widget.state.networkSwitches;
    _lib.updateNetworkPolicy(net['allowInternet'] != false && net['audio'] != false);
    _lib.updateRegion(
      countryCode: loc['countryCode'] as String?,
      lat: (loc['lat'] as num?)?.toDouble(),
      lng: (loc['lng'] as num?)?.toDouble(),
    );
  }

  void _onLibChanged() {
    if (mounted) setState(() {});
  }

  bool get _hasActiveSearch =>
      _searchQuery.trim().isNotEmpty || _selectedField != null || _onlyFavorites;

  bool handleBack() {
    if (_stack.isNotEmpty) {
      final prev = _stack.removeLast();
      setState(() {
        _view = prev.$1;
        _seriesId = prev.$1 == _View.series ? prev.$2 as int? : null;
        _scholarId = prev.$1 == _View.scholar ? prev.$2 as int? : null;
        _playlistId = prev.$1 == _View.playlistDetail ? prev.$2 as String? : null;
      });
      return true;
    }
    if (_view != _View.home) {
      setState(() {
        _view = _View.home;
        _seriesId = null;
        _scholarId = null;
        _playlistId = null;
      });
      return true;
    }
    if (_hasActiveSearch) {
      _clearSearch();
      return true;
    }
    return false;
  }

  void _clearSearch() {
    _searchCtrl.clear();
    setState(() {
      _searchQuery = '';
      _selectedField = null;
      _onlyFavorites = false;
    });
  }

  void _push(_View view, [Object? arg]) {
    final currentArg = switch (_view) {
      _View.series => _seriesId,
      _View.scholar => _scholarId,
      _View.playlistDetail => _playlistId,
      _ => null,
    };
    _stack.add((_view, currentArg));
    setState(() {
      _view = view;
      _seriesId = view == _View.series ? arg as int? : null;
      _scholarId = view == _View.scholar ? arg as int? : null;
      _playlistId = view == _View.playlistDetail ? arg as String? : null;
    });
    if (view == _View.scholar && arg is int && _lib.scholarSeries(arg).isEmpty) {
      _lib.loadScholar(arg);
    }
  }

  /// Public navigation entry for the Global Full Player sheet.
  void openSeriesById(int id) {
    if (_lib.series.containsKey(id)) {
      _push(_View.series, id);
    }
  }

  /// Public navigation entry for the Global Full Player sheet.
  void openScholarById(int id) {
    if (_lib.scholar(id) != null) {
      _push(_View.scholar, id);
    }
  }

  Future<void> _play(LibrarySeries s, int ch, {int? startMs}) async {
    try {
      await _lib.open(s, ch, startMs: startMs);
    } catch (_) {
      if (mounted) {
        showMihrabFeedback(
          context,
          MihrabI18n.of(context).tr('تعذر تشغيل الدرس.', 'Could not play the lesson.'),
        );
      }
    }
  }

  Future<void> _handleFooterTap() async {
    final now = DateTime.now();
    if (_lastFooterTap == null || now.difference(_lastFooterTap!).inSeconds > 2) {
      _footerTaps = 1;
    } else {
      _footerTaps++;
    }
    _lastFooterTap = now;
    if (_footerTaps >= 5) {
      _footerTaps = 0;
      final i18n = MihrabI18n.of(context);
      if (_lib.devIncludeRestricted) {
        await _lib.disableDeveloperMode();
        if (!mounted) return;
        showMihrabFeedback(
          context,
          i18n.tr('أُغلق وضع المطوّر وأُعيدت التصفية الافتراضية.', 'Developer mode locked; regional filter restored.'),
        );
        return;
      }
      showMihrabFeedback(
        context,
        i18n.tr('جارٍ التحقق المشفّر من حاسوب المطوّر…', 'Verifying developer workstation cryptographically…'),
      );
      final res = await _lib.authenticateDeveloperMode();
      if (!mounted) return;
      if (res.verified) {
        showMihrabFeedback(
          context,
          i18n.tr('تم التحقق من بصمة حاسوب المطوّر — فُتح وضع المطوّر.', 'Developer workstation verified — Developer mode unlocked.'),
        );
      } else {
        final msg = switch (res.reason) {
          'pc_unreachable' => i18n.tr('تعذّر الوصول إلى حاسوب المطوّر على الشبكة المحلية.', 'Developer workstation unreachable on local network.'),
          'signature_invalid' || 'fingerprint_mismatch' =>
            i18n.tr('رُفضت المصادقة: بصمة الحاسوب غير مطابقة.', 'Attestation rejected: invalid workstation signature.'),
          _ => i18n.tr('رُفض فتح وضع المطوّر — يتطلب تحققًا من حاسوب المطوّر.', 'Developer attestation failed.'),
        };
        showMihrabFeedback(context, msg);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final p = MihrabPalette.of(context);
    final modeSwitcher = _LibraryModeSwitcher(
      section: _section,
      onChanged: (next) => setState(() => _section = next),
    );

    final body = switch (_view) {
      _View.home when _section == _LibrarySection.books => BooksShelfView(
          modeSwitcher: modeSwitcher,
        ),
      _View.home => _HomeView(
          modeSwitcher: modeSwitcher,
          searchCtrl: _searchCtrl,
          searchQuery: _searchQuery,
          selectedField: _selectedField,
          onlyFavorites: _onlyFavorites,
          fitMinutes: _fitMinutes,
          onSearchChanged: (v) => setState(() => _searchQuery = v),
          onFieldSelected: (f) => setState(() {
            _selectedField = f;
            if (f != null) _onlyFavorites = false;
          }),
          onFavoritesToggle: () => setState(() {
            _onlyFavorites = !_onlyFavorites;
            if (_onlyFavorites) _selectedField = null;
          }),
          onClearSearch: _clearSearch,
          onFitMinutesChanged: (m) => setState(() => _fitMinutes = m),
          onOpenSeries: (id) => _push(_View.series, id),
          onOpenScholar: (id) => _push(_View.scholar, id),
          onOpenBookmarks: () => _push(_View.bookmarks),
          onOpenDownloads: () => _push(_View.downloads),
          onOpenPlaylists: () => _push(_View.playlists),
          onPlay: _play,
          onFooterTap: _handleFooterTap,
          onShowAllFit: () => _showAllFitSheet(context, i18n),
        ),
      _View.series => _SeriesPage(
          series: _lib.series[_seriesId]!,
          onBack: handleBack,
          onOpenScholar: (id) => _push(_View.scholar, id),
          onPlay: _play,
        ),
      _View.scholar => _ScholarPage(
          scholar: _lib.scholar(_scholarId) ?? _lib.scholars.first,
          onBack: handleBack,
          onOpenSeries: (id) => _push(_View.series, id),
        ),
      _View.bookmarks => FawaidSection(kind: kFaidahAudio, onBack: handleBack),
      _View.downloads => _DownloadsPage(
          onBack: handleBack,
          onPlay: _play,
          onOpenSeries: (id) => _push(_View.series, id),
        ),
      _View.playlists => _PlaylistsHubPage(
          onBack: handleBack,
          onOpenPlaylist: (id) => _push(_View.playlistDetail, id),
        ),
      _View.playlistDetail => _PlaylistDetailPage(
          playlistId: _playlistId ?? '',
          onBack: handleBack,
          onOpenSeries: (id) => _push(_View.series, id),
          onPlay: _play,
        ),
    };

    if (!_lib.isOffline || (_view == _View.home && _section == _LibrarySection.books)) return body;

    final warnBg = p.isClassic
        ? (p.isDark ? const Color(0xFF2B2B2B) : const Color(0xFF222222))
        : (p.isDark ? const Color(0xFF3A2318) : const Color(0xFFFFF3E6));
    final warnBorder = p.isClassic
        ? p.accentPrimary
        : (p.isDark ? const Color(0xFFE58A4E) : const Color(0xFFD97736));
    final warnFg = p.isClassic
        ? Colors.white
        : (p.isDark ? const Color(0xFFFFE6D1) : const Color(0xFF5A2B0C));

    return Stack(
      children: [
        Padding(
          padding: const EdgeInsets.only(top: 56),
          child: body,
        ),
        Positioned(
          top: 8,
          left: 14,
          right: 14,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Material(
                color: warnBg,
                elevation: MihrabPerfConfig.of(context).isEco ? 0 : 6,
                shadowColor: Colors.black.withValues(alpha: 0.35),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(color: warnBorder, width: 1.4),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: _lib.appNetworkDisabled ? null : () => _lib.checkConnectivity(autoReloadIfEmpty: true),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: warnBorder.withValues(alpha: 0.22),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            _lib.appNetworkDisabled ? Icons.signal_wifi_off_rounded : Icons.wifi_off_rounded,
                            size: 16,
                            color: warnBorder,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                _lib.appNetworkDisabled
                                    ? i18n.tr('الإنترنت متوقف من إعدادات التطبيق', 'Internet disabled in app settings')
                                    : i18n.tr('غير متصل بالإنترنت', 'No internet connection'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: warnFg, fontSize: 12.6, fontWeight: FontWeight.w800),
                              ),
                              Text(
                                i18n.tr('تعمل الدروس المحفوظة على جهازك فقط', 'Only downloaded offline lessons are available'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: warnFg.withValues(alpha: 0.82), fontSize: 11),
                              ),
                            ],
                          ),
                        ),
                        if (!_lib.appNetworkDisabled)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: warnBorder.withValues(alpha: 0.22),
                              borderRadius: BorderRadius.circular(99),
                            ),
                            child: Text(
                              i18n.tr('فحص', 'Retry'),
                              style: TextStyle(color: warnFg, fontSize: 11, fontWeight: FontWeight.w700),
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
    );
  }

  void _showAllFitSheet(BuildContext context, MihrabI18n i18n) {
    final p = MihrabPalette.of(context);
    final items = _lib.fit(_fitMinutes);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.bgSurfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.9,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: Row(
                children: [
                  Icon(Icons.schedule_rounded, size: 20, color: p.accentPrimary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      i18n.tParams('lessonsscreen.LessonsFittingFitminutesMinb1ee4cc', {'fitMinutes': '${_fitMinutes}'}, 'دروس تناسب {fitMinutes} دقيقة', 'Lessons fitting {fitMinutes} min'),
                      style: mihrabDisplayStyle(ctx, fontSize: 17, color: p.textPrimary),
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(ctx),
                    icon: Icon(Icons.close_rounded, color: p.textSecondary, size: 20),
                  ),
                ],
              ),
            ),
            Divider(height: 1, color: p.borderSubtle),
            Expanded(
              child: items.isEmpty
                  ? Center(
                      child: Text(
                        i18n.tr('لا توجد دروس بهذه المدة الآن.', 'No matching lessons right now.'),
                        style: TextStyle(color: p.textSecondary),
                      ),
                    )
                  : ListView.separated(
                      controller: scrollCtrl,
                      padding: const EdgeInsets.all(14),
                      itemCount: items.length,
                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                      itemBuilder: (_, i) {
                        final it = items[i] as Map;
                        final s = _lib.series[(it['seriesId'] as num).toInt()];
                        if (s == null) return const SizedBox.shrink();
                        final ch = (it['chapter'] as num).toInt();
                        final mins = (it['minutes'] as num).toInt();
                        final isResume = it['started'] == true;
                        return _FitLessonTile(
                          series: s,
                          chapterIndex: ch,
                          minutes: mins,
                          isResume: isResume,
                          onPlay: () {
                            Navigator.pop(ctx);
                            _play(s, ch);
                          },
                          onOpenSeries: () {
                            Navigator.pop(ctx);
                            _push(_View.series, s.id);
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
}

// =============================================================================
// 1. HOME VIEW (Lazy CustomScrollView + Search/Filter + Mature Fit Studio + Shelves)
// =============================================================================

class _HomeView extends StatelessWidget {
  const _HomeView({
    required this.modeSwitcher,
    required this.searchCtrl,
    required this.searchQuery,
    required this.selectedField,
    required this.onlyFavorites,
    required this.fitMinutes,
    required this.onSearchChanged,
    required this.onFieldSelected,
    required this.onFavoritesToggle,
    required this.onClearSearch,
    required this.onFitMinutesChanged,
    required this.onOpenSeries,
    required this.onOpenScholar,
    required this.onOpenBookmarks,
    required this.onOpenDownloads,
    required this.onOpenPlaylists,
    required this.onPlay,
    required this.onFooterTap,
    required this.onShowAllFit,
  });

  final Widget modeSwitcher;
  final TextEditingController searchCtrl;
  final String searchQuery;
  final String? selectedField;
  final bool onlyFavorites;
  final int fitMinutes;
  final ValueChanged<String> onSearchChanged;
  final ValueChanged<String?> onFieldSelected;
  final VoidCallback onFavoritesToggle;
  final VoidCallback onClearSearch;
  final ValueChanged<int> onFitMinutesChanged;
  final ValueChanged<int> onOpenSeries;
  final ValueChanged<int> onOpenScholar;
  final VoidCallback onOpenBookmarks;
  final VoidCallback onOpenDownloads;
  final VoidCallback onOpenPlaylists;
  final Future<void> Function(LibrarySeries, int, {int? startMs}) onPlay;
  final VoidCallback onFooterTap;
  final VoidCallback onShowAllFit;

  bool get _filtering =>
      searchQuery.trim().isNotEmpty || selectedField != null || onlyFavorites;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= 720;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    if (_lib.homeLoading && _lib.home == null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircularProgressIndicator(color: p.accentPrimary, strokeWidth: 2.5),
              const SizedBox(height: 16),
              Text(
                i18n.tr('جارٍ تجهيز مكتبة السماع…', 'Preparing audio library…'),
                style: mihrabDisplayStyle(context, fontSize: 16, color: p.textPrimary),
              ),
              const SizedBox(height: 4),
              Text(
                i18n.tr('تُحفظ الفهارس محليًا لتفتح فورًا في المرات القادمة', 'Catalog is cached locally for instant launches'),
                textAlign: TextAlign.center,
                style: TextStyle(color: p.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      );
    }

    if (_lib.homeError != null && _lib.series.isEmpty) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 28),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            modeSwitcher,
            const Spacer(),
            MihrabCardPanel(
              padding: const EdgeInsets.all(22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.cloud_off_rounded, size: 42, color: p.accentPrimary),
                  const SizedBox(height: 12),
                  Text(
                    i18n.tr('تعذر الاتصال بمكتبة السماع', 'Could not reach the audio library'),
                    textAlign: TextAlign.center,
                    style: mihrabDisplayStyle(context, fontSize: 17, color: p.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    i18n.tr('تحتاج المكتبة اتصالًا بالإنترنت أول مرة أو عند البث، بينما تعمل الدروس المحفوظة دون اتصال.',
                      'An internet connection is needed for catalog sync and streaming; downloaded lessons play offline.'),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.5),
                ),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    MihrabPrimaryButton(
                      label: i18n.tr('إعادة المحاولة', 'Retry'),
                      height: 40,
                      onPressed: () => _lib.loadHome(force: true),
                    ),
                    if (_lib.downloadsCount > 0)
                      MihrabSecondaryButton(
                        label: i18n.tParams('lessonsscreen.DownloadsArg1a25a0d', {'arg1': '${_lib.downloadsCount}'}, 'التنزيلات ({arg1})', 'Downloads ({arg1})'),
                        height: 40,
                        onPressed: onOpenDownloads,
                      ),
                  ],
                ),
                ],
              ),
            ),
            const Spacer(),
          ],
        ),
      );
    }

    final home = _lib.home ?? const <String, dynamic>{};
    final contList = (home['continue'] as List?) ?? const [];
    final todayMap = home['daily'] as Map?;
    final shelves = (home['shelves'] as List?) ?? const [];

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        // Unified Top Header Surface Panel (Title + Hub Pills + Mode Switcher + Search + Filters)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 10),
          sliver: SliverToBoxAdapter(
            child: MihrabCardPanel(
              padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
              radius: 20,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            i18n.tr('المكتبة العلمية', 'Knowledge Library'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: mihrabDisplayStyle(context, fontSize: 20, color: p.textPrimary),
                          ),
                          if (_lib.refreshingInBackground)
                            Text(
                              i18n.tr('جارٍ تحديث الفهرس في الخلفية…', 'Refreshing catalog quietly…'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.accentPrimary, fontSize: 11),
                            ),
                        ],
                      ),
                      Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          LibraryHeaderPillButton(
                            icon: Icons.bookmark_rounded,
                            label: i18n.tr('القوائم', 'Lists'),
                            count: _lib.playlistsCount,
                            onTap: onOpenPlaylists,
                          ),
                          LibraryHeaderPillButton(
                            icon: Icons.edit_note_rounded,
                            label: i18n.tr('الفوائد', 'Notes'),
                            count: FawaidService.instance.countKind(kFaidahAudio),
                            onTap: onOpenBookmarks,
                          ),
                          LibraryHeaderPillButton(
                            icon: Icons.download_done_rounded,
                            label: i18n.tr('التنزيلات', 'Offline'),
                            count: _lib.downloadsCount,
                            onTap: onOpenDownloads,
                          ),
                          IconButton(
                            tooltip: i18n.tr('تحديث المكتبة', 'Refresh library'),
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            padding: EdgeInsets.zero,
                            onPressed: _lib.homeLoading
                                ? null
                                : () {
                                    showMihrabFeedback(
                                      context,
                                      i18n.tr('جارٍ تحديث فهرس الشروح الصوتية…', 'Refreshing audio library catalog…'),
                                    );
                                    _lib.loadHome(force: true);
                                  },
                            icon: Icon(Icons.refresh_rounded, size: 19, color: p.textSecondary),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  modeSwitcher,
                  const SizedBox(height: 10),

                  // Search bar
                  LibrarySearchBar(
                    controller: searchCtrl,
                    hint: i18n.tr('ابحث عن كتاب، شيخ، أو درس…', 'Search books, scholars, or lessons…'),
                    hasValue: searchQuery.isNotEmpty,
                    onChanged: onSearchChanged,
                    onClear: () {
                      searchCtrl.clear();
                      onSearchChanged('');
                    },
                  ),
                  const SizedBox(height: 10),

                  // Horizontal Field & Favorites Filter Chips
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        LibraryFilterPill(
                          label: i18n.tr('الكل', 'All'),
                          selected: selectedField == null && !onlyFavorites,
                          onTap: () {
                            onFieldSelected(null);
                            if (onlyFavorites) onFavoritesToggle();
                          },
                        ),
                        const SizedBox(width: 6),
                        LibraryFilterPill(
                          icon: Icons.favorite_rounded,
                          label: i18n.tr('المفضلة', 'Favorites'),
                          count: _lib.favoritesCount,
                          selected: onlyFavorites,
                          onTap: onFavoritesToggle,
                        ),
                        for (final f in _lib.fields) ...[
                          const SizedBox(width: 6),
                          LibraryFilterPill(
                            label: i18n.lessonFieldName(f.id, f.ar, f.en),
                            selected: selectedField == f.id,
                            onTap: () => onFieldSelected(selectedField == f.id ? null : f.id),
                          ),
                        ],
                        const SizedBox(width: 6),
                        LibraryFilterPill(
                          icon: Icons.add_rounded,
                          label: i18n.tr('قائمة جديدة', 'New playlist'),
                          selected: false,
                          onTap: () async {
                            final name = await showPlaylistNameDialog(context);
                            if (name != null && name.isNotEmpty) {
                              final id = await _lib.createPlaylist(name);
                              if (id != null && context.mounted) {
                                showMihrabFeedback(
                                  context,
                                  i18n.tParams('booksshelfview.ListNameCreated91e9985', {'name': '${name}'}, 'أُنشئت القائمة «{name}».', 'Playlist "{name}" created.'),
                                );
                              }
                            }
                          },
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),

        // Either live Search/Filter results OR curated Home Shelves
        if (_filtering)
          ..._buildSearchResultSlivers(context, p, i18n, width, bottomPad)
        else ...[
          // Continue Listening + Today's Lesson Hero
          if (contList.isNotEmpty || todayMap != null)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              sliver: SliverToBoxAdapter(
                child: _ContinueAndTodaySection(
                  contList: contList,
                  todayMap: todayMap,
                  wide: wide,
                  onOpenSeries: onOpenSeries,
                  onPlay: onPlay,
                ),
              ),
            ),

          // Mature "How much time do you have?" Studio Card
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
            sliver: SliverToBoxAdapter(
              child: _TimeBudgetStudioCard(
                selectedMinutes: fitMinutes,
                onSelectMinutes: onFitMinutesChanged,
                onPlay: onPlay,
                onOpenSeries: onOpenSeries,
                onShowAll: onShowAllFit,
              ),
            ),
          ),

          // Scholars Calligraphic Medallion Strip (framed inside a clean surface card)
          if (_lib.scholars.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
              sliver: SliverToBoxAdapter(
                child: MihrabCardPanel(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  radius: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SectionHeader(
                        title: i18n.tr('العلماء والشروح', 'Scholars'),
                        subtitle: i18n.tParams('lessonsscreen.ArgScholars315d53d', {'arg1': '${_lib.scholars.length}'}, '{arg1} عالمًا', '{arg1} scholars'),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 106,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          itemCount: _lib.scholars.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (ctx, i) {
                            final sch = _lib.scholars[i];
                            return InkWell(
                              borderRadius: BorderRadius.circular(14),
                              onTap: () => onOpenScholar(sch.id),
                              child: SizedBox(
                                width: 74,
                                child: Column(
                                  children: [
                                    ScholarAvatar(
                                      shortName: sch.short,
                                      field: sch.field,
                                      size: 62,
                                    ),
                                    const SizedBox(height: 6),
                                    Text(
                                      sch.short,
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        color: p.textPrimary,
                                        fontSize: 11.2,
                                        fontWeight: FontWeight.w600,
                                        height: 1.2,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

          // Field Shelves (each category framed in a clean surface panel on the calm backdrop)
          SliverList.builder(
            itemCount: shelves.length,
            itemBuilder: (ctx, idx) {
              final shelf = shelves[idx] as Map;
              final fieldId = shelf['field'] as String;
              final fieldObj = _lib.field(fieldId);
              final ids = ((shelf['seriesIds'] as List?) ?? const []).cast<num>().map((n) => n.toInt()).toList();
              final books = [for (final id in ids) if (_lib.series[id] != null) _lib.series[id]!];
              if (books.isEmpty) return const SizedBox.shrink();

              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                child: MihrabCardPanel(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  radius: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _SectionHeader(
                        title: i18n.language.code == 'ar' ? fieldObj.ar : fieldObj.en,
                        actionLabel: i18n.tr('عرض الكل', 'See all'),
                        onAction: () => onFieldSelected(fieldId),
                      ),
                      const SizedBox(height: 12),
                      SizedBox(
                        height: 224,
                        child: ListView.separated(
                          scrollDirection: Axis.horizontal,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          itemCount: books.length,
                          separatorBuilder: (_, _) => const SizedBox(width: 12),
                          itemBuilder: (_, bIdx) => _ShelfBookCard(
                            series: books[bIdx],
                            onTap: () => onOpenSeries(books[bIdx].id),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),

          // IslamHouse Attribution Footer (2 independent lines; hidden 5-tap triggers cryptographic PC dev attestation)
          SliverPadding(
            padding: EdgeInsets.fromLTRB(12, 2, 12, bottomPad),
            sliver: SliverToBoxAdapter(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: onFooterTap,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  decoration: BoxDecoration(
                    color: p.bgSecondary.withValues(alpha: 0.52),
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(
                      color: _lib.devIncludeRestricted ? p.accentPrimary.withValues(alpha: 0.6) : p.borderSubtle,
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Icon(Icons.verified_outlined, size: 16, color: p.accentPrimary),
                      ),
                      const SizedBox(width: 9),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              i18n.tr('المصدر: IslamHouse.com', 'Source: IslamHouse.com'),
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                height: 1.4,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              i18n.tr(
                                'تُعرض المواد الصوتية كما هي دون تعديل، والحقوق محفوظة لأصحابها.',
                                'Audio materials are presented unaltered; all rights remain with their owners.',
                              ),
                              style: TextStyle(color: p.textSecondary, fontSize: 11.2, height: 1.45),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  List<Widget> _buildSearchResultSlivers(
    BuildContext context,
    MihrabPalette p,
    MihrabI18n i18n,
    double width,
    double bottomPad,
  ) {
    final res = _lib.search(
      query: searchQuery,
      field: selectedField,
      onlyFavorites: onlyFavorites,
    );
    final bookIds = ((res['seriesIds'] as List?) ?? const []).cast<num>().map((n) => n.toInt()).toList();
    final books = [for (final id in bookIds) if (_lib.series[id] != null) _lib.series[id]!];
    final chapterHits = (res['chapters'] as List?) ?? const [];
    final cols = libraryResponsiveGridColumns(width);

    if (books.isEmpty && chapterHits.isEmpty) {
      return [
        SliverFillRemaining(
          hasScrollBody: false,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    onlyFavorites ? Icons.favorite_border_rounded : Icons.search_off_rounded,
                    size: 40,
                    color: p.textSecondary,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    onlyFavorites
                        ? i18n.tr('لم تُضف شروحًا للمفضلة بعد.', 'No favorite series yet.')
                        : i18n.tr('لا توجد نتائج مطابقة لبحثك.', 'No matching books or lessons.'),
                    style: TextStyle(color: p.textSecondary, fontSize: 14),
                  ),
                  const SizedBox(height: 12),
                  MihrabSecondaryButton(
                    label: i18n.tr('مسح التصفية', 'Clear filter'),
                    height: 36,
                    onPressed: onClearSearch,
                  ),
                ],
              ),
            ),
          ),
        ),
      ];
    }

    return [
      if (books.isNotEmpty) ...[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                Text(
                  i18n.tr('الشروح والكتب', 'Books & Series'),
                  style: mihrabDisplayStyle(context, fontSize: 16.5, color: p.textPrimary),
                ),
                const SizedBox(width: 8),
                Text(
                  '(${formatSeriesCount(context, books.length)})',
                  style: TextStyle(color: p.textSecondary, fontSize: 12.5),
                ),
                const Spacer(),
                TextButton(
                  onPressed: onClearSearch,
                  child: Text(i18n.tr('مسح', 'Clear'), style: TextStyle(color: p.accentPrimary, fontSize: 12.5)),
                ),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          sliver: SliverGrid.builder(
            itemCount: books.length,
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: cols,
              mainAxisSpacing: 14,
              crossAxisSpacing: 12,
              childAspectRatio: 0.62,
            ),
            itemBuilder: (_, idx) => _GridBookCard(
              series: books[idx],
              onTap: () => onOpenSeries(books[idx].id),
            ),
          ),
        ),
      ],
      if (chapterHits.isNotEmpty) ...[
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 18, 16, 8),
          sliver: SliverToBoxAdapter(
            child: Text(
              i18n.tr('دروس مطابقة', 'Matching lessons'),
              style: mihrabDisplayStyle(context, fontSize: 16.5, color: p.textPrimary),
            ),
          ),
        ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
          sliver: SliverList.separated(
            itemCount: chapterHits.length,
            separatorBuilder: (_, _) => const SizedBox(height: 8),
            itemBuilder: (_, i) {
              final hit = chapterHits[i] as Map;
              final s = _lib.series[(hit['seriesId'] as num).toInt()];
              if (s == null) return const SizedBox.shrink();
              final chIdx = (hit['chapter'] as num).toInt();
              final ch = s.chapters[chIdx];
              return _FitLessonTile(
                series: s,
                chapterIndex: chIdx,
                minutes: _lib.chapterDisplayMinutes(s.id, chIdx, ch.minutes),
                isResume: false,
                onPlay: () => onPlay(s, chIdx),
                onOpenSeries: () => onOpenSeries(s.id),
              );
            },
          ),
        ),
      ] else
        SliverPadding(padding: EdgeInsets.only(bottom: bottomPad)),
    ];
  }
}

// =============================================================================
// 2. SERIES PAGE (Clean Title, 3 Tidy Meta Pills, Proper Plurals, Rich Lesson Cards)
// =============================================================================

class _SeriesPage extends StatefulWidget {
  const _SeriesPage({
    required this.series,
    required this.onBack,
    required this.onOpenScholar,
    required this.onPlay,
  });

  final LibrarySeries series;
  final VoidCallback onBack;
  final ValueChanged<int> onOpenScholar;
  final Future<void> Function(LibrarySeries, int, {int? startMs}) onPlay;

  @override
  State<_SeriesPage> createState() => _SeriesPageState();
}

enum _ChapterFilter { all, remaining, downloaded, favorites, noted }

class _SeriesPageState extends State<_SeriesPage> {
  final TextEditingController _filterCtrl = TextEditingController();
  String _query = '';
  _ChapterFilter _filter = _ChapterFilter.all;
  bool _batchDownloading = false;

  @override
  void dispose() {
    _filterCtrl.dispose();
    super.dispose();
  }

  Future<void> _downloadSeries() async {
    if (_batchDownloading) return;
    final i18n = MihrabI18n.of(context);
    final s = widget.series;
    final remaining = [
      for (var i = 0; i < s.chapters.length; i++)
        if (!_lib.isDownloaded(s.id, i)) i,
    ];
    if (remaining.isEmpty) {
      showMihrabFeedback(context, i18n.tr('جميع دروس الشرح محفوظة بالفعل.', 'All lessons are already downloaded.'));
      return;
    }

    // Confirm large multi-lesson download with transparent disk size (IslamHouse license friendly)
    final estMb = remaining.fold<double>(0.0, (sum, i) => sum + s.chapters[i].sizeMb);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final p = MihrabPalette.of(ctx);
        return AlertDialog(
          backgroundColor: p.bgSurfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(20),
            side: BorderSide(color: p.borderStrong),
          ),
          title: Text(
            i18n.tr('حفظ الشرح للاستماع دون اتصال', 'Download series for offline listening'),
            style: mihrabDisplayStyle(ctx, fontSize: 17, color: p.accentPrimary),
          ),
          content: Text(
            i18n.tParams('lessonsscreen.ThisWillSaveArgArgad7ded2', {'arg1': '${formatLessonsCount(ctx, remaining.length)}', 'arg2': '${formatMb(ctx, estMb)}'}, 'سيُحفظ {arg1} بحجم تقريبي {arg2} من IslamHouse.com على جهازك دون تعديل.', 'This will save {arg1} (~{arg2}) unaltered from IslamHouse.com to your device.'),
            style: TextStyle(color: p.textSecondary, fontSize: 13, height: 1.55),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: Text(i18n.t('action.cancel', 'إلغاء'), style: TextStyle(color: p.textSecondary)),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(i18n.tr('بدء الحفظ', 'Download')),
            ),
          ],
        );
      },
    );
    if (ok != true || !mounted) return;

    setState(() => _batchDownloading = true);
    showMihrabFeedback(context, i18n.tr('بدأ حفظ الدروس…', 'Downloading lessons…'));
    var saved = 0;
    try {
      for (final idx in remaining) {
        if (!mounted) break;
        try {
          await _lib.downloadChapter(s, idx);
          saved++;
        } catch (_) {}
      }
      if (mounted) {
        showMihrabFeedback(
          context,
          i18n.tParams('lessonsscreen.SavedArg6de9782', {'arg1': '${formatLessonsCount(context, saved)}'}, 'تم حفظ {arg1}.', 'Saved {arg1}.'),
        );
      }
    } finally {
      if (mounted) setState(() => _batchDownloading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.series;
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final sch = _lib.scholar(s.authorId);
    final fieldObj = _lib.field(s.field);
    final entry = _lib.entry(s.id);
    final done = ((entry?['done'] as List?) ?? const []).cast<num>().map((n) => n.toInt()).toSet();
    final resumeCh = ((entry?['chapter'] as num?)?.toInt() ?? 0).clamp(0, s.chapters.length - 1);
    final hasProgress = entry != null && (done.isNotEmpty || ((entry['positionMs'] as num?)?.toInt() ?? 0) > 0);
    final pct = s.chapters.isEmpty ? 0.0 : done.length / s.chapters.length;
    final isFavSeries = _lib.isSeriesFavorite(s.id);
    final dlCount = _lib.seriesDownloadedCount(s);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    // Filter chapters cleanly without mutating the series
    final q = _query.trim().toLowerCase();
    final visibleIndices = <int>[];
    for (var i = 0; i < s.chapters.length; i++) {
      if (_filter == _ChapterFilter.remaining && done.contains(i)) continue;
      if (_filter == _ChapterFilter.downloaded && !_lib.isDownloaded(s.id, i)) continue;
      if (_filter == _ChapterFilter.favorites && !_lib.isChapterFavorite(s.id, i)) continue;
      if (_filter == _ChapterFilter.noted && FawaidService.instance.countForLesson('${s.id}', i) == 0) continue;
      if (q.isNotEmpty && !s.chapters[i].title.toLowerCase().contains(q) && !'${i + 1}'.contains(q)) {
        continue;
      }
      visibleIndices.add(i);
    }

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        // Top navigation bar
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                IconButton(
                  tooltip: i18n.t('action.back', 'رجوع'),
                  onPressed: widget.onBack,
                  icon: Icon(Icons.arrow_back_rounded, color: p.textPrimary),
                ),
                const Spacer(),
                ListenableBuilder(
                  listenable: FawaidService.instance,
                  builder: (_, _) {
                    final n = FawaidService.instance.countFor(kFaidahAudio, '${s.id}');
                    return IconButton(
                      tooltip: i18n.tr('الفوائد', 'Notes'),
                      onPressed: () => showAddFaidahDialog(context, series: s, wholeSeries: true),
                      icon: Badge(
                        isLabelVisible: n > 0,
                        label: Text('$n'),
                        backgroundColor: p.accentPrimary,
                        textColor: p.onAccent,
                        child: Icon(Icons.edit_note_rounded, color: n > 0 ? p.accentPrimary : p.textSecondary),
                      ),
                    );
                  },
                ),
                IconButton(
                  tooltip: isFavSeries
                      ? i18n.tr('إزالة من المفضلة', 'Remove from favorites')
                      : i18n.tr('إضافة للمفضلة', 'Add to favorites'),
                  onPressed: () {
                    _lib.toggleSeriesFavorite(s.id);
                    showMihrabFeedback(
                      context,
                      isFavSeries
                          ? i18n.tr('أُزيل الشرح من المفضلة.', 'Removed from favorites.')
                          : i18n.tr('أُضيف الشرح إلى المفضلة.', 'Added to favorites.'),
                    );
                  },
                  icon: Icon(
                    isFavSeries ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: isFavSeries ? (p.isClassic ? p.accentPrimary : const Color(0xFFE56B6F)) : p.textSecondary,
                  ),
                ),
                IconButton(
                  tooltip: i18n.tr('إضافة الكتاب إلى قائمة سماع', 'Add book to playlist'),
                  onPressed: () => showAddToPlaylistSheet(context, series: s),
                  icon: Icon(
                    _lib.isSeriesInAnyPlaylist(s.id) ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
                    color: _lib.isSeriesInAnyPlaylist(s.id) ? p.accentPrimary : p.textSecondary,
                  ),
                ),
                IconButton(
                  tooltip: i18n.tr('حفظ الشرح دون إنترنت', 'Download series offline'),
                  onPressed: _batchDownloading ? null : _downloadSeries,
                  icon: _batchDownloading
                      ? SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2, color: p.accentPrimary),
                        )
                      : Icon(
                          dlCount == s.chapters.length && s.chapters.isNotEmpty
                              ? Icons.download_done_rounded
                              : Icons.download_for_offline_outlined,
                          color: dlCount > 0 ? p.accentPrimary : p.textSecondary,
                        ),
                ),
              ],
            ),
          ),
        ),

        // Book Hero Card (3D/2D cover, cleaned title, clickable scholar, 3 tidy meta pills, CTAs)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
          sliver: SliverToBoxAdapter(
            child: MihrabCardPanel(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      MihrabBookCover(
                        title: s.displayTitle,
                        authorShort: sch?.short ?? s.authorName,
                        field: s.field,
                        editionNote: s.editionNote,
                        width: 108,
                        height: 148,
                        progress: pct,
                        downloaded: dlCount == s.chapters.length && s.chapters.isNotEmpty,
                        isFavorite: isFavSeries,
                        inPlaylist: _lib.isSeriesInAnyPlaylist(s.id),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              s.displayTitle,
                              style: mihrabDisplayStyle(context, fontSize: 19, color: p.textPrimary),
                            ),
                            if (s.editionNote != null && s.editionNote!.isNotEmpty) ...[
                              const SizedBox(height: 5),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2.5),
                                decoration: BoxDecoration(
                                  color: p.accentPrimary.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  s.editionNote!,
                                  style: TextStyle(
                                    color: p.accentPrimary,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                            const SizedBox(height: 8),
                            // Clickable scholar chip
                            InkWell(
                              borderRadius: BorderRadius.circular(99),
                              onTap: s.authorId == null ? null : () => widget.onOpenScholar(s.authorId!),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 2),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    ScholarAvatar(
                                      shortName: sch?.short ?? s.authorName,
                                      field: s.field,
                                      size: 26,
                                    ),
                                    const SizedBox(width: 7),
                                    Flexible(
                                      child: Text(
                                        sch?.name ?? s.authorName,
                                        maxLines: 2,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: p.accentPrimary,
                                          fontSize: 12.8,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(height: 10),
                            // 3 Tidy Metadata Pills (Field, Proper Arabic Lesson Count, Clock + Duration)
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                LibraryMetaPill(
                                  icon: Icons.category_outlined,
                                  label: i18n.language.code == 'ar' ? fieldObj.ar : fieldObj.en,
                                ),
                                LibraryMetaPill(
                                  icon: Icons.headphones_rounded,
                                  label: formatLessonsCount(context, s.chapters.length),
                                ),
                                LibraryMetaPill(
                                  icon: Icons.schedule_rounded,
                                  label: formatDurationSmart(context, s.minutes, approx: true),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (s.description.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Text(
                      s.description,
                      maxLines: 3,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.55),
                    ),
                  ],
                  if (done.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(99),
                            child: SizedBox(
                              height: 5,
                              child: LinearProgressIndicator(
                                value: pct,
                                backgroundColor: p.borderSubtle,
                                valueColor: AlwaysStoppedAnimation(p.accentPrimary),
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          '${done.length}/${s.chapters.length}',
                          style: TextStyle(
                            color: p.accentPrimary,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: MihrabPrimaryButton(
                          label: hasProgress
                              ? i18n.tParams('lessonsscreen.ResumeLessonArg07cccee', {'arg1': '${resumeCh + 1}'}, 'متابعة · الدرس {arg1}', 'Resume · Lesson {arg1}')
                              : i18n.tr('ابدأ الاستماع', 'Start listening'),
                          height: 44,
                          onPressed: () => widget.onPlay(s, resumeCh),
                        ),
                      ),
                      const SizedBox(width: 10),
                      MihrabSecondaryButton(
                        label: dlCount > 0
                            ? i18n.tParams('lessonsscreen.SavedDlcountArg8ed51a9', {'dlCount': '${dlCount}', 'arg2': '${s.chapters.length}'}, 'محفوظ {dlCount}/{arg2}', 'Saved {dlCount}/{arg2}')
                            : i18n.tParams('lessonsscreen.SaveArg6cfc6d2', {'arg1': '${formatMb(context, s.totalMb)}'}, 'حفظ ({arg1})', 'Save ({arg1})'),
                        height: 44,
                        onPressed: _batchDownloading ? null : _downloadSeries,
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),

        // In-series Search & Chapter Filter Bar (only show search when > 6 chapters)
        if (s.chapters.length > 6)
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            sliver: SliverToBoxAdapter(
              child: Column(
                children: [
                  LibrarySearchBar(
                    controller: _filterCtrl,
                    hint: i18n.tr('ابحث داخل دروس الشرح…', 'Search within lessons…'),
                    hasValue: _query.isNotEmpty,
                    onChanged: (v) => setState(() => _query = v),
                    onClear: () {
                      _filterCtrl.clear();
                      setState(() => _query = '');
                    },
                  ),
                  const SizedBox(height: 8),
                  SizedBox(
                    height: 34,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        LibraryFilterPill(
                          label: i18n.tParams('lessonsscreen.AllArg2ee4482', {'arg1': '${s.chapters.length}'}, 'الكل ({arg1})', 'All ({arg1})'),
                          selected: _filter == _ChapterFilter.all,
                          onTap: () => setState(() => _filter = _ChapterFilter.all),
                        ),
                        const SizedBox(width: 6),
                        LibraryFilterPill(
                          label: i18n.tr('غير مكتمل', 'Remaining'),
                          selected: _filter == _ChapterFilter.remaining,
                          onTap: () => setState(() => _filter = _ChapterFilter.remaining),
                        ),
                        const SizedBox(width: 6),
                        LibraryFilterPill(
                          label: i18n.tParams('lessonsscreen.OfflineDlcount2037f1d', {'dlCount': '${dlCount}'}, 'المحفوظ ({dlCount})', 'Offline ({dlCount})'),
                          selected: _filter == _ChapterFilter.downloaded,
                          onTap: () => setState(() => _filter = _ChapterFilter.downloaded),
                        ),
                        const SizedBox(width: 6),
                        LibraryFilterPill(
                          label: i18n.tr('المفضلة', 'Favorites'),
                          selected: _filter == _ChapterFilter.favorites,
                          onTap: () => setState(() => _filter = _ChapterFilter.favorites),
                        ),
                        const SizedBox(width: 6),
                        LibraryFilterPill(
                          label: i18n.tr('فيه فوائد', 'With notes'),
                          selected: _filter == _ChapterFilter.noted,
                          onTap: () => setState(() => _filter = _ChapterFilter.noted),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),

        // Lazy Rich Audiobook Lesson Cards
        if (visibleIndices.isEmpty)
          SliverPadding(
            padding: const EdgeInsets.all(28),
            sliver: SliverToBoxAdapter(
              child: Center(
                child: Text(
                  i18n.tr('لا توجد دروس مطابقة للتصفية الحالية.', 'No lessons match this filter.'),
                  style: TextStyle(color: p.textSecondary),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 2, 16, bottomPad),
            sliver: SliverList.separated(
              itemCount: visibleIndices.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (ctx, listIdx) {
                final i = visibleIndices[listIdx];
                final ch = s.chapters[i];
                final isActive = _lib.playing?.id == s.id && _lib.chapter == i;
                final isDone = done.contains(i);
                final isOffline = _lib.isDownloaded(s.id, i);
                final dlProg = _lib.chapterDownloadProgress(s.id, i);
                final isFav = _lib.isChapterFavorite(s.id, i);
                final mins = _lib.chapterDisplayMinutes(s.id, i, ch.minutes);

                // Saved partial progress for non-active chapter
                final savedCh = (entry?['chapter'] as num?)?.toInt();
                final savedPos = (entry?['positionMs'] as num?)?.toInt() ?? 0;
                final savedDur = ((entry?['durations'] as Map?)?['$i'] as num?)?.toInt() ?? 0;
                final partialFrac = (savedCh == i && savedPos > 0 && savedDur > 0)
                    ? (savedPos / savedDur).clamp(0.0, 1.0)
                    : 0.0;

                return _RichLessonCard(
                  series: s,
                  chapterIndex: i,
                  chapter: ch,
                  minutes: mins,
                  isActive: isActive,
                  isPlaying: isActive && _lib.isPlaying,
                  isDone: isDone,
                  isOffline: isOffline,
                  downloadProgress: dlProg,
                  isFavorite: isFav,
                  inPlaylist: _lib.isChapterInAnyPlaylist(s.id, i),
                  partialFraction: partialFrac,
                  onTap: () => isActive ? _lib.toggle() : widget.onPlay(s, i),
                  onToggleFavorite: () => _lib.toggleChapterFavorite(s.id, i),
                  onAddToPlaylist: () => showAddToPlaylistSheet(ctx, series: s, chapterIndex: i),
                  onDownloadTap: () async {
                    if (isOffline) {
                      await _lib.removeDownload(s.id, i);
                      if (ctx.mounted) {
                        showMihrabFeedback(ctx, i18n.tr('أُزيل الملف المحفوظ.', 'Offline file removed.'));
                      }
                    } else if (dlProg == null) {
                      try {
                        await _lib.downloadChapter(s, i);
                        if (ctx.mounted) {
                          showMihrabFeedback(ctx, i18n.tr('تم حفظ الدرس على جهازك.', 'Lesson saved offline.'));
                        }
                      } catch (_) {
                        if (ctx.mounted) {
                          showMihrabFeedback(ctx, i18n.tr('تعذر تحميل الدرس.', 'Download failed.'));
                        }
                      }
                    }
                  },
                  onAddNote: () => showAddFaidahDialog(ctx, series: s, chapterIndex: i),
                );
              },
            ),
          ),
      ],
    );
  }
}

// =============================================================================
// 3. SCHOLAR PAGE (Adaptive Responsive Centered SliverGrid)
// =============================================================================

class _ScholarPage extends StatefulWidget {
  const _ScholarPage({
    required this.scholar,
    required this.onBack,
    required this.onOpenSeries,
  });

  final LibraryScholar scholar;
  final VoidCallback onBack;
  final ValueChanged<int> onOpenSeries;

  @override
  State<_ScholarPage> createState() => _ScholarPageState();
}

class _ScholarPageState extends State<_ScholarPage> {
  String? _fieldFilter;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final sch = widget.scholar;
    final all = _lib.scholarSeries(sch.id);
    final books = _fieldFilter == null ? all : all.where((b) => b.field == _fieldFilter).toList();
    final presentFields = {for (final b in all) b.field};
    final width = MediaQuery.sizeOf(context).width;
    final cols = libraryResponsiveGridColumns(width);
    final total = _lib.scholarTotal(sch.id);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                IconButton(
                  tooltip: i18n.t('action.back', 'رجوع'),
                  onPressed: widget.onBack,
                  icon: Icon(Icons.arrow_back_rounded, color: p.textPrimary),
                ),
                const Spacer(),
              ],
            ),
          ),
        ),
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 14),
          sliver: SliverToBoxAdapter(
            child: MihrabCardPanel(
              padding: const EdgeInsets.all(16),
              child: Column(
                children: [
                  Row(
                    children: [
                      ScholarAvatar(shortName: sch.short, field: sch.field, size: 68, highlighted: true),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              sch.name,
                              style: mihrabDisplayStyle(context, fontSize: 18.5, color: p.textPrimary),
                            ),
                            const SizedBox(height: 5),
                            Text(
                              formatSeriesCount(context, total > 0 ? total : all.length),
                              style: TextStyle(color: p.accentPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  if (presentFields.length > 1) ...[
                    const SizedBox(height: 12),
                    SizedBox(
                      height: 34,
                      child: ListView(
                        scrollDirection: Axis.horizontal,
                        children: [
                          LibraryFilterPill(
                            label: i18n.tr('الكل', 'All'),
                            selected: _fieldFilter == null,
                            onTap: () => setState(() => _fieldFilter = null),
                          ),
                          for (final fid in presentFields) ...[
                            const SizedBox(width: 6),
                            LibraryFilterPill(
                              label: i18n.language.code == 'ar' ? _lib.field(fid).ar : _lib.field(fid).en,
                              selected: _fieldFilter == fid,
                              onTap: () => setState(() => _fieldFilter = _fieldFilter == fid ? null : fid),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (books.isEmpty && _lib.scholarLoading(sch.id))
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(child: CircularProgressIndicator(color: p.accentPrimary, strokeWidth: 2.5)),
          )
        else
          SliverPadding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            sliver: SliverGrid.builder(
              itemCount: books.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 14,
                crossAxisSpacing: 12,
                childAspectRatio: 0.62,
              ),
              itemBuilder: (_, idx) => _GridBookCard(
                series: books[idx],
                onTap: () => widget.onOpenSeries(books[idx].id),
              ),
            ),
          ),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 16, 16, bottomPad),
          sliver: SliverToBoxAdapter(
            child: _lib.scholarHasMore(sch.id)
                ? Center(
                    child: _lib.scholarLoading(sch.id)
                        ? CircularProgressIndicator(color: p.accentPrimary, strokeWidth: 2.2)
                        : MihrabSecondaryButton(
                            label: i18n.tr('تحميل المزيد من الشروح', 'Load more series'),
                            height: 40,
                            onPressed: () => _lib.loadScholar(sch.id),
                          ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

// =============================================================================
// 4. BOOKMARKS ("الفوائد") & DOWNLOADS ("التنزيلات") PAGES
// =============================================================================

class _DownloadsPage extends StatelessWidget {
  const _DownloadsPage({
    required this.onBack,
    required this.onPlay,
    required this.onOpenSeries,
  });

  final VoidCallback onBack;
  final Future<void> Function(LibrarySeries, int, {int? startMs}) onPlay;
  final ValueChanged<int> onOpenSeries;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final items = _lib.downloads.values.toList()
      ..sort((a, b) => a.seriesId == b.seriesId ? a.chapter.compareTo(b.chapter) : a.seriesId.compareTo(b.seriesId));
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 10),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                IconButton(
                  onPressed: onBack,
                  icon: Icon(Icons.arrow_back_rounded, color: p.textPrimary),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i18n.tr('التنزيلات دون إنترنت', 'Offline downloads'),
                        style: mihrabDisplayStyle(context, fontSize: 19, color: p.textPrimary),
                      ),
                      Text(
                        '${formatLessonsCount(context, items.length)} · ${formatBytes(context, _lib.totalDownloadedBytes)}',
                        style: TextStyle(color: p.accentPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                if (items.isNotEmpty)
                  TextButton.icon(
                    onPressed: () async {
                      await _lib.clearAllDownloads();
                      if (context.mounted) {
                        showMihrabFeedback(context, i18n.tr('تم مسح جميع التنزيلات.', 'All downloads cleared.'));
                      }
                    },
                    icon: Icon(Icons.delete_sweep_rounded, size: 18, color: p.textSecondary),
                    label: Text(i18n.tr('مسح الكل', 'Clear all'), style: TextStyle(color: p.textSecondary, fontSize: 12)),
                  ),
              ],
            ),
          ),
        ),
        if (items.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.download_for_offline_outlined, size: 42, color: p.textSecondary),
                    const SizedBox(height: 10),
                    Text(
                      i18n.tr('لا توجد دروس محفوظة على جهازك بعد.', 'No lessons downloaded yet.'),
                      style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      i18n.tr('يمكنك حفظ أي درس أو شرح للاستماع إليه لاحقًا دون اتصال بالإنترنت.',
                          'Download any lesson or series to listen offline anytime.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textSecondary, fontSize: 12.5),
                    ),
                  ],
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
            sliver: SliverList.separated(
              itemCount: items.length,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: (_, idx) {
                final d = items[idx];
                final s = _lib.series[d.seriesId];
                final isActive = _lib.playing?.id == d.seriesId && _lib.chapter == d.chapter;
                return MihrabCardPanel(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  radius: 16,
                  child: Row(
                    children: [
                      LessonThumbBadge(
                        index: d.chapter,
                        field: s?.field ?? 'general',
                        isActive: isActive,
                        isPlaying: isActive && _lib.isPlaying,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: InkWell(
                          onTap: s == null ? null : () => onPlay(s, d.chapter),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                d.chapterTitle,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${d.seriesTitle} · ${formatBytes(context, d.bytes)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                      ),
                      if (s != null)
                        IconButton(
                          tooltip: i18n.tr('فتح الشرح', 'Open series'),
                          visualDensity: VisualDensity.compact,
                          onPressed: () => onOpenSeries(s.id),
                          icon: Icon(Icons.open_in_new_rounded, size: 18, color: p.textSecondary),
                        ),
                      IconButton(
                        tooltip: i18n.t('action.delete', 'حذف'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _lib.removeDownload(d.seriesId, d.chapter),
                        icon: Icon(Icons.delete_outline_rounded, size: 18, color: p.textSecondary),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
      ],
    );
  }
}

// =============================================================================
// 5. REUSABLE HIGH-CRAFT SUB-WIDGETS
// =============================================================================

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.title,
    this.subtitle,
    this.actionLabel,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                Flexible(
                  child: Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: mihrabDisplayStyle(context, fontSize: 17.5, color: p.textPrimary),
                  ),
                ),
                if (subtitle != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2.5),
                    decoration: BoxDecoration(
                      color: p.accentPrimary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      subtitle!,
                      style: TextStyle(color: p.accentPrimary, fontSize: 11.2, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (actionLabel != null && onAction != null)
            Material(
              color: p.accentPrimary.withValues(alpha: 0.12),
              borderRadius: BorderRadius.circular(999),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: onAction,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        actionLabel!,
                        style: TextStyle(color: p.accentPrimary, fontSize: 11.8, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.arrow_forward_rounded, size: 13.5, color: p.accentPrimary),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _ContinueAndTodaySection extends StatelessWidget {
  const _ContinueAndTodaySection({
    required this.contList,
    required this.todayMap,
    required this.wide,
    required this.onOpenSeries,
    required this.onPlay,
  });

  final List contList;
  final Map? todayMap;
  final bool wide;
  final ValueChanged<int> onOpenSeries;
  final Future<void> Function(LibrarySeries, int, {int? startMs}) onPlay;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    Widget? contCard;
    if (contList.isNotEmpty) {
      final first = contList.first as Map;
      final sid = int.tryParse('${first['seriesId']}');
      final s = sid == null ? null : _lib.series[sid];
      if (s != null && s.chapters.isNotEmpty) {
        final ch = ((first['chapter'] as num?)?.toInt() ?? 0).clamp(0, s.chapters.length - 1);
        final done = (first['done'] as num?)?.toInt() ?? 0;
        final total = (first['chapters'] as num?)?.toInt() ?? s.chapters.length;
        final posMs = (first['positionMs'] as num?)?.toInt() ?? 0;
        final totalChMin = _lib.chapterDisplayMinutes(s.id, ch, s.chapters[ch].minutes);
        final remMin = (totalChMin - (posMs / 60000).floor()).clamp(1, totalChMin);
        final sch = _lib.scholar(s.authorId);

        contCard = MihrabCardPanel(
          padding: const EdgeInsets.all(14),
          elevated: true,
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onOpenSeries(s.id),
            child: Row(
              children: [
                MihrabBookCover(
                  title: s.displayTitle,
                  authorShort: sch?.short ?? s.authorName,
                  field: s.field,
                  width: 72,
                  height: 98,
                  progress: total > 0 ? done / total : 0,
                  compact: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i18n.tr('تابع الاستماع', 'Continue listening'),
                        style: TextStyle(color: p.accentPrimary, fontSize: 11.2, fontWeight: FontWeight.w700),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        s.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mihrabDisplayStyle(context, fontSize: 16, color: p.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${s.chapters[ch].title} · ${i18n.tf('بقي {n}', '{n} left', {'n': formatDurationSmart(context, remMin)})}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.textSecondary, fontSize: 11.8),
                      ),
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          MihrabPrimaryButton(
                            label: i18n.tr('متابعة', 'Resume'),
                            height: 34,
                            radius: 10,
                            onPressed: () => onPlay(s, ch),
                          ),
                          Text(
                            '$done/$total',
                            style: TextStyle(
                              color: p.textSecondary,
                              fontSize: 11.5,
                              fontFeatures: const [FontFeature.tabularFigures()],
                            ),
                          ),
                        ],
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

    Widget? todayCard;
    final tm = todayMap;
    if (tm != null) {
      final sid = int.tryParse('${tm['seriesId']}');
      final s = sid == null ? null : _lib.series[sid];
      if (s != null && s.chapters.isNotEmpty) {
        final ch = ((tm['chapter'] as num?)?.toInt() ?? 0).clamp(0, s.chapters.length - 1);
        final mins = _lib.chapterDisplayMinutes(s.id, ch, s.chapters[ch].minutes);
        final sch = _lib.scholar(s.authorId);

        todayCard = MihrabCardPanel(
          padding: const EdgeInsets.all(14),
          child: InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: () => onOpenSeries(s.id),
            child: Row(
              children: [
                MihrabBookCover(
                  title: s.displayTitle,
                  authorShort: sch?.short ?? s.authorName,
                  field: s.field,
                  width: 68,
                  height: 92,
                  compact: true,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(Icons.menu_book_rounded, size: 13.5, color: p.accentPrimary),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              i18n.tr('درس اليوم المختار', "Today's pick"),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(color: p.accentPrimary, fontSize: 11.2, fontWeight: FontWeight.w700),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Text(
                        s.displayTitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mihrabDisplayStyle(context, fontSize: 16, color: p.textPrimary),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        '${i18n.scholarName(sch?.short ?? s.authorName)} · ${formatDurationSmart(context, mins)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.textSecondary, fontSize: 11.8),
                      ),
                      const SizedBox(height: 8),
                      MihrabSecondaryButton(
                        label: i18n.tr('استمع الآن', 'Listen now'),
                        height: 34,
                        radius: 10,
                        onPressed: () => onPlay(s, ch),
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

    if (wide && contCard != null && todayCard != null) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: contCard),
          const SizedBox(width: 12),
          Expanded(child: todayCard),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ?contCard,
        if (contCard != null && todayCard != null) const SizedBox(height: 10),
        ?todayCard,
      ],
    );
  }
}

/// Mature "كم عندك من الوقت؟" widget with inline duration chips + live top-3 lesson suggestions.
class _TimeBudgetStudioCard extends StatelessWidget {
  const _TimeBudgetStudioCard({
    required this.selectedMinutes,
    required this.onSelectMinutes,
    required this.onPlay,
    required this.onOpenSeries,
    required this.onShowAll,
  });

  final int selectedMinutes;
  final ValueChanged<int> onSelectMinutes;
  final Future<void> Function(LibrarySeries, int, {int? startMs}) onPlay;
  final ValueChanged<int> onOpenSeries;
  final VoidCallback onShowAll;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final matches = _lib.fit(selectedMinutes);
    final preview = matches.take(3).toList();

    return MihrabCardPanel(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.schedule_rounded, size: 18, color: p.accentPrimary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  i18n.tr('كم عندك من الوقت؟', 'How much time do you have?'),
                  style: mihrabDisplayStyle(context, fontSize: 16.5, color: p.textPrimary),
                ),
              ),
              if (matches.length > 3)
                TextButton(
                  style: TextButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                    minimumSize: Size.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onShowAll,
                  child: Text(
                    i18n.tParams('lessonsscreen.SeeAllArg40081b0', {'arg1': '${matches.length}'}, 'عرض الكل ({arg1})', 'See all ({arg1})'),
                    style: TextStyle(color: p.accentPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          SizedBox(
            height: 34,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [
                for (final m in const [10, 20, 30, 45, 60]) ...[
                  LibraryFilterPill(
                    label: i18n.tf('{m} د', '{m}m', {'m': m}),
                    selected: selectedMinutes == m,
                    onTap: () => onSelectMinutes(m),
                  ),
                  const SizedBox(width: 6),
                ],
              ],
            ),
          ),
          if (preview.isNotEmpty) ...[
            const SizedBox(height: 10),
            for (var idx = 0; idx < preview.length; idx++) ...[
              if (idx > 0) Divider(height: 10, color: p.borderSubtle),
              Builder(builder: (_) {
                final it = preview[idx] as Map;
                final s = _lib.series[(it['seriesId'] as num).toInt()];
                if (s == null) return const SizedBox.shrink();
                final ch = (it['chapter'] as num).toInt();
                final mins = (it['minutes'] as num).toInt();
                final isResume = it['started'] == true;
                return _FitLessonTile(
                  series: s,
                  chapterIndex: ch,
                  minutes: mins,
                  isResume: isResume,
                  compact: true,
                  onPlay: () => onPlay(s, ch),
                  onOpenSeries: () => onOpenSeries(s.id),
                );
              }),
            ],
          ],
        ],
      ),
    );
  }
}

class _FitLessonTile extends StatelessWidget {
  const _FitLessonTile({
    required this.series,
    required this.chapterIndex,
    required this.minutes,
    required this.isResume,
    required this.onPlay,
    required this.onOpenSeries,
    this.compact = false,
  });

  final LibrarySeries series;
  final int chapterIndex;
  final int minutes;
  final bool isResume;
  final VoidCallback onPlay;
  final VoidCallback onOpenSeries;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final sch = _lib.scholar(series.authorId);
    final ch = series.chapters[chapterIndex.clamp(0, series.chapters.length - 1)];

    final row = Row(
      children: [
        LessonThumbBadge(
          index: chapterIndex,
          field: series.field,
          size: compact ? 40 : 44,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (isResume) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                      margin: const EdgeInsetsDirectional.only(end: 6),
                      decoration: BoxDecoration(
                        color: p.accentPrimary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(6),
                      ),
                      child: Text(
                        i18n.tr('متابعة', 'Resume'),
                        style: TextStyle(color: p.accentPrimary, fontSize: 10, fontWeight: FontWeight.w700),
                      ),
                    ),
                  ],
                  Expanded(
                    child: Text(
                      ch.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 2),
              Text(
                '${series.displayTitle} · ${i18n.scholarName(sch?.short ?? series.authorName)} · ${formatDurationSmart(context, minutes)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.textSecondary, fontSize: 11.4),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: i18n.tr('تشغيل', 'Play'),
          visualDensity: VisualDensity.compact,
          onPressed: onPlay,
          icon: Icon(Icons.play_circle_fill_rounded, size: 28, color: p.accentPrimary),
        ),
      ],
    );

    if (compact) {
      return InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onOpenSeries,
        child: Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: row),
      );
    }

    return MihrabCardPanel(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      radius: 14,
      child: InkWell(onTap: onOpenSeries, child: row),
    );
  }
}

class _ShelfBookCard extends StatelessWidget {
  const _ShelfBookCard({required this.series, required this.onTap});
  final LibrarySeries series;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final sch = _lib.scholar(series.authorId);
    final entry = _lib.entry(series.id);
    final doneCount = ((entry?['done'] as List?) ?? const []).length;
    final pct = series.chapters.isEmpty ? 0.0 : doneCount / series.chapters.length;

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: SizedBox(
        width: 122,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MihrabBookCover(
              title: series.displayTitle,
              authorShort: sch?.short ?? series.authorName,
              field: series.field,
              editionNote: series.editionNote,
              width: 122,
              height: 162,
              progress: pct,
              downloaded: _lib.isSeriesDownloaded(series),
              isFavorite: _lib.isSeriesFavorite(series.id),
              inPlaylist: _lib.isSeriesInAnyPlaylist(series.id),
            ),
            const SizedBox(height: 7),
            Text(
              series.displayTitle,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 12.2,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              '${sch?.short ?? series.authorName} · ${formatLessonsCount(context, series.chapters.length)}',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.textSecondary, fontSize: 10.8),
            ),
          ],
        ),
      ),
    );
  }
}

class _GridBookCard extends StatelessWidget {
  const _GridBookCard({required this.series, required this.onTap});
  final LibrarySeries series;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final sch = _lib.scholar(series.authorId);
    final entry = _lib.entry(series.id);
    final doneCount = ((entry?['done'] as List?) ?? const []).length;
    final pct = series.chapters.isEmpty ? 0.0 : doneCount / series.chapters.length;

    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth;
        final coverH = (w * 1.28).clamp(110.0, 210.0);
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: MihrabBookCover(
                  title: series.displayTitle,
                  authorShort: sch?.short ?? series.authorName,
                  field: series.field,
                  editionNote: series.editionNote,
                  width: w,
                  height: coverH,
                  progress: pct,
                  downloaded: _lib.isSeriesDownloaded(series),
                  isFavorite: _lib.isSeriesFavorite(series.id),
                  inPlaylist: _lib.isSeriesInAnyPlaylist(series.id),
                ),
              ),
              const SizedBox(height: 6),
              Text(
                series.displayTitle,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 12.2,
                  fontWeight: FontWeight.w700,
                  height: 1.24,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                '${formatLessonsCount(context, series.chapters.length)} · ${formatDurationSmart(context, series.minutes)}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: p.textSecondary, fontSize: 10.8),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RichLessonCard extends StatelessWidget {
  const _RichLessonCard({
    required this.series,
    required this.chapterIndex,
    required this.chapter,
    required this.minutes,
    required this.isActive,
    required this.isPlaying,
    required this.isDone,
    required this.isOffline,
    required this.downloadProgress,
    required this.isFavorite,
    required this.inPlaylist,
    required this.partialFraction,
    required this.onTap,
    required this.onToggleFavorite,
    required this.onAddToPlaylist,
    required this.onDownloadTap,
    required this.onAddNote,
  });

  final LibrarySeries series;
  final int chapterIndex;
  final LibraryChapter chapter;
  final int minutes;
  final bool isActive;
  final bool isPlaying;
  final bool isDone;
  final bool isOffline;
  final double? downloadProgress;
  final bool isFavorite;
  final bool inPlaylist;
  final double partialFraction;
  final VoidCallback onTap;
  final VoidCallback onToggleFavorite;
  final VoidCallback onAddToPlaylist;
  final VoidCallback onDownloadTap;
  final VoidCallback onAddNote;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    return Material(
      color: isActive ? p.accentPrimary.withValues(alpha: 0.11) : p.bgSurface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: isActive ? p.accentPrimary : p.borderSubtle, width: isActive ? 1.2 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(11, 10, 8, 10),
          child: Column(
            children: [
              Row(
                children: [
                  LessonThumbBadge(
                    index: chapterIndex,
                    field: series.field,
                    isActive: isActive,
                    isPlaying: isPlaying,
                    isDone: isDone,
                  ),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          chapter.title,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: isActive ? p.accentPrimary : p.textPrimary,
                            fontSize: 13.5,
                            fontWeight: isActive ? FontWeight.w700 : FontWeight.w600,
                            height: 1.32,
                          ),
                        ),
                        const SizedBox(height: 4),
                        // Wraps to a second line on narrow rows instead of spilling over the thumbnail.
                        Wrap(
                          crossAxisAlignment: WrapCrossAlignment.center,
                          spacing: 4,
                          runSpacing: 2,
                          children: [
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              Icon(Icons.schedule_rounded, size: 12.5, color: p.textSecondary),
                              const SizedBox(width: 4),
                              Text(
                                formatDurationSmart(context, minutes),
                                style: TextStyle(color: p.textSecondary, fontSize: 11.4),
                              ),
                            ]),
                            Row(mainAxisSize: MainAxisSize.min, children: [
                              Text(
                                '· ${formatMb(context, chapter.sizeMb)}',
                                style: TextStyle(color: p.textSecondary, fontSize: 11.2),
                              ),
                              if (isOffline) ...[
                                const SizedBox(width: 6),
                                Icon(Icons.offline_pin_rounded, size: 13, color: p.accentPrimary),
                              ],
                            ]),
                          ],
                        ),
                      ],
                    ),
                  ),
                  ListenableBuilder(
                    listenable: FawaidService.instance,
                    builder: (_, _) {
                      final n = FawaidService.instance.countForLesson('${series.id}', chapterIndex);
                      return Badge(
                        isLabelVisible: n > 0,
                        label: Text('$n'),
                        backgroundColor: p.accentPrimary,
                        textColor: p.onAccent,
                        offset: const Offset(-2, 2),
                        child: _CompactRowIcon(
                          tooltip: i18n.tr('قيد فائدة', 'Save note'),
                          icon: Icons.edit_note_rounded,
                          color: n > 0 ? p.accentPrimary : p.textSecondary,
                          onTap: onAddNote,
                        ),
                      );
                    },
                  ),
                  _CompactRowIcon(
                    tooltip: isFavorite ? i18n.tr('إزالة من المفضلة', 'Unfavorite') : i18n.tr('مفضلة', 'Favorite'),
                    icon: isFavorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                    color: isFavorite ? (p.isClassic ? p.accentPrimary : const Color(0xFFE56B6F)) : p.textSecondary,
                    onTap: onToggleFavorite,
                  ),
                  _CompactRowIcon(
                    tooltip: i18n.tr('إضافة إلى قائمة سماع', 'Add to playlist'),
                    icon: inPlaylist ? Icons.bookmark_rounded : Icons.bookmark_add_outlined,
                    color: inPlaylist ? p.accentPrimary : p.textSecondary,
                    onTap: onAddToPlaylist,
                  ),
                  IconButton(
                    tooltip: isOffline
                        ? i18n.tr('حذف الملف المحفوظ', 'Delete offline file')
                        : i18n.tr('حفظ دون إنترنت', 'Download offline'),
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    padding: EdgeInsets.zero,
                    onPressed: onDownloadTap,
                    icon: downloadProgress != null
                        ? SizedBox(
                            width: 17,
                            height: 17,
                            child: CircularProgressIndicator(
                              value: downloadProgress,
                              strokeWidth: 2.2,
                              color: p.accentPrimary,
                            ),
                          )
                        : Icon(
                            isOffline ? Icons.download_done_rounded : Icons.download_rounded,
                            size: 18.5,
                            color: isOffline ? p.accentPrimary : p.textSecondary,
                          ),
                  ),
                ],
              ),
              if (partialFraction > 0.01 && !isDone) ...[
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(99),
                  child: SizedBox(
                    height: 3,
                    child: LinearProgressIndicator(
                      value: partialFraction,
                      backgroundColor: p.borderSubtle,
                      valueColor: AlwaysStoppedAnimation(p.accentPrimary),
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _CompactRowIcon extends StatelessWidget {
  const _CompactRowIcon({
    required this.tooltip,
    required this.icon,
    required this.color,
    required this.onTap,
  });

  final String tooltip;
  final IconData icon;
  final Color color;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      tooltip: tooltip,
      visualDensity: VisualDensity.compact,
      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
      padding: EdgeInsets.zero,
      onPressed: onTap,
      icon: Icon(icon, size: 18.5, color: color),
    );
  }
}

// =============================================================================
// 6. CUSTOM PLAYLISTS HUB & DETAIL (Clearly Distinguishes Full Books vs Individual Clips)
// =============================================================================

class _PlaylistsHubPage extends StatelessWidget {
  const _PlaylistsHubPage({
    required this.onBack,
    required this.onOpenPlaylist,
  });

  final VoidCallback onBack;
  final ValueChanged<String> onOpenPlaylist;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final lists = _lib.playlists;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 10),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                IconButton(
                  onPressed: onBack,
                  icon: Icon(Icons.arrow_back_rounded, color: p.textPrimary),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        i18n.tr('قوائم السماع الخاصة', 'Custom playlists'),
                        style: mihrabDisplayStyle(context, fontSize: 19, color: p.textPrimary),
                      ),
                      Text(
                        i18n.tr('اجمع الكتب الكاملة والمقاطع المتفرقة في قوائم مرتّبة', 'Organize full books and individual audio clips'),
                        style: TextStyle(color: p.textSecondary, fontSize: 11.8),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        if (lists.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: EdgeInsets.fromLTRB(28, 20, 28, bottomPad),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.bookmarks_outlined, size: 44, color: p.textSecondary),
                    const SizedBox(height: 10),
                    Text(
                      i18n.tr('لم تُنشئ قائمة سماع بعد.', 'No custom playlists yet.'),
                      style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      i18n.tr(
                        'اضغط أيقونة الإشارة المرجعية على أي كتاب أو درس لإضافته إلى قائمتك الخاصة.',
                        'Tap the bookmark icon on any book or lesson to organize it into a custom playlist.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.5),
                    ),
                    const SizedBox(height: 18),
                    MihrabPrimaryButton(
                      label: i18n.tr('+ إنشاء قائمة سماع جديدة', '+ Create new playlist'),
                      height: 42,
                      radius: 12,
                      onPressed: () async {
                        final name = await showPlaylistNameDialog(context);
                        if (name != null && name.isNotEmpty) {
                          final id = await _lib.createPlaylist(name);
                          if (id != null && context.mounted) {
                            showMihrabFeedback(context, i18n.tParams('booksshelfview.ListNameCreated91e9985', {'name': '${name}'}, 'أُنشئت القائمة «{name}».', 'Playlist "{name}" created.'));
                          }
                        }
                      },
                    ),
                  ],
                ),
              ),
            ),
          )
        else ...[
          SliverPadding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 14),
            sliver: SliverList.separated(
              itemCount: lists.length,
              separatorBuilder: (_, _) => const SizedBox(height: 10),
              itemBuilder: (ctx, idx) {
                final pl = lists[idx];
                final booksCount = pl.bookItems.length;
                final clipsCount = pl.chapterItems.length;
                return MihrabCardPanel(
                  padding: const EdgeInsets.all(14),
                  radius: 16,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => onOpenPlaylist(pl.id),
                    child: Row(
                      children: [
                        Container(
                          width: 48,
                          height: 48,
                          decoration: BoxDecoration(
                            color: p.accentPrimary.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(14),
                            border: Border.all(color: p.accentPrimary.withValues(alpha: 0.35)),
                          ),
                          child: Icon(Icons.bookmarks_rounded, color: p.accentPrimary, size: 22),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                pl.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: mihrabDisplayStyle(ctx, fontSize: 16.5, color: p.textPrimary),
                              ),
                              const SizedBox(height: 4),
                              Wrap(
                                spacing: 8,
                                runSpacing: 4,
                                children: [
                                  LibraryMetaPill(
                                    icon: Icons.menu_book_rounded,
                                    label: i18n.tParams('lessonsscreen.BookscountBooks8fe31ce', {'booksCount': '${booksCount}'}, '{booksCount} كتب كاملة', '{booksCount} books'),
                                  ),
                                  LibraryMetaPill(
                                    icon: Icons.audiotrack_rounded,
                                    label: i18n.tParams('lessonsscreen.ClipscountClips65d8351', {'clipsCount': '${clipsCount}'}, '{clipsCount} مقاطع صوتية', '{clipsCount} clips'),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ),
                        PopupMenuButton<String>(
                          icon: Icon(Icons.more_vert_rounded, color: p.textSecondary, size: 20),
                          color: p.bgSurfaceElevated,
                          onSelected: (action) async {
                            if (action == 'rename') {
                              final next = await showPlaylistNameDialog(ctx, initialName: pl.name);
                              if (next != null && next.isNotEmpty) {
                                await _lib.renamePlaylist(pl.id, next);
                              }
                            } else if (action == 'delete') {
                              await _lib.deletePlaylist(pl.id);
                            }
                          },
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              value: 'rename',
                              child: Text(i18n.tr('إعادة تسمية', 'Rename'), style: TextStyle(color: p.textPrimary)),
                            ),
                            PopupMenuItem(
                              value: 'delete',
                              child: Text(i18n.tr('حذف القائمة', 'Delete'), style: TextStyle(color: p.textSecondary)),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
            sliver: SliverToBoxAdapter(
              child: MihrabPrimaryButton(
                label: i18n.tr('+ إنشاء قائمة سماع جديدة', '+ Create new playlist'),
                height: 44,
                radius: 14,
                onPressed: () async {
                  final name = await showPlaylistNameDialog(context);
                  if (name != null && name.isNotEmpty) {
                    final id = await _lib.createPlaylist(name);
                    if (id != null && context.mounted) {
                      showMihrabFeedback(context, i18n.tParams('booksshelfview.ListNameCreated91e9985', {'name': '${name}'}, 'أُنشئت القائمة «{name}».', 'Playlist "{name}" created.'));
                    }
                  }
                },
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _PlaylistDetailPage extends StatelessWidget {
  const _PlaylistDetailPage({
    required this.playlistId,
    required this.onBack,
    required this.onOpenSeries,
    required this.onPlay,
  });

  final String playlistId;
  final VoidCallback onBack;
  final ValueChanged<int> onOpenSeries;
  final Future<void> Function(LibrarySeries, int, {int? startMs}) onPlay;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final pl = _lib.playlistById(playlistId);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    if (pl == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(i18n.tr('لم تعد القائمة موجودة.', 'Playlist not found.'), style: TextStyle(color: p.textSecondary)),
            const SizedBox(height: 10),
            MihrabSecondaryButton(label: i18n.t('action.back', 'رجوع'), height: 36, onPressed: onBack),
          ],
        ),
      );
    }

    final fullBooks = [
      for (final item in pl.bookItems)
        if (_lib.series[item.seriesId] != null) _lib.series[item.seriesId]!,
    ];
    final clips = <(LibrarySeries, int)>[
      for (final item in pl.chapterItems)
        if (_lib.series[item.seriesId] != null &&
            item.chapter != null &&
            item.chapter! < _lib.series[item.seriesId]!.chapters.length)
          (_lib.series[item.seriesId]!, item.chapter!),
    ];

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(12, 8, 16, 10),
          sliver: SliverToBoxAdapter(
            child: Row(
              children: [
                IconButton(
                  onPressed: onBack,
                  icon: Icon(Icons.arrow_back_rounded, color: p.textPrimary),
                ),
                const SizedBox(width: 4),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        pl.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mihrabDisplayStyle(context, fontSize: 19, color: p.textPrimary),
                      ),
                      Text(
                        i18n.tParams('lessonsscreen.ArgFullBooksArgAudio215ecaa', {'arg1': '${fullBooks.length}', 'arg2': '${clips.length}'}, '{arg1} كتب كاملة · {arg2} مقاطع صوتية', '{arg1} full books · {arg2} audio clips'),
                        style: TextStyle(color: p.accentPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: i18n.tr('إعادة تسمية', 'Rename'),
                  onPressed: () async {
                    final next = await showPlaylistNameDialog(context, initialName: pl.name);
                    if (next != null && next.isNotEmpty) {
                      await _lib.renamePlaylist(pl.id, next);
                    }
                  },
                  icon: Icon(Icons.edit_outlined, size: 20, color: p.textSecondary),
                ),
              ],
            ),
          ),
        ),
        if (fullBooks.isEmpty && clips.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  i18n.tr(
                    'القائمة فارغة حاليًا — أضف كتبًا كاملة أو مقاطع صوتية باستخدام أيقونة الإشارة المرجعية.',
                    'This playlist is empty — use the bookmark icon on any book or lesson to add it here.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textSecondary, fontSize: 13, height: 1.55),
                ),
              ),
            ),
          )
        else ...[
          // SECTION 1: Full Books & Complete Series (clearly distinguished with 3D/2D book covers!)
          if (fullBooks.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 6, 16, 10),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Icon(Icons.menu_book_rounded, size: 18, color: p.accentPrimary),
                    const SizedBox(width: 7),
                    Text(
                      i18n.tParams('lessonsscreen.FullBooksArga7c73df', {'arg1': '${fullBooks.length}'}, 'الكتب والشروح الكاملة ({arg1})', 'Full Books ({arg1})'),
                      style: mihrabDisplayStyle(context, fontSize: 16.5, color: p.textPrimary),
                    ),
                  ],
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: SizedBox(
                height: 230,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  itemCount: fullBooks.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 12),
                  itemBuilder: (_, idx) {
                    final s = fullBooks[idx];
                    return Stack(
                      children: [
                        _ShelfBookCard(
                          series: s,
                          onTap: () => onOpenSeries(s.id),
                        ),
                        PositionedDirectional(
                          top: 4,
                          start: 4,
                          child: Material(
                            color: Colors.black.withValues(alpha: 0.56),
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _lib.togglePlaylistSeries(pl.id, s.id),
                              child: const Padding(
                                padding: EdgeInsets.all(4),
                                child: Icon(Icons.close_rounded, size: 13, color: Colors.white),
                              ),
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ],

          // SECTION 2: Individual Audio Clips (clearly distinguished with sequential Play Queue!)
          if (clips.isNotEmpty) ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Icon(Icons.audiotrack_rounded, size: 18, color: p.accentPrimary),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        i18n.tParams('lessonsscreen.IndividualAudioClipsArg087282e', {'arg1': '${clips.length}'}, 'المقاطع الصوتية المتفرقة ({arg1})', 'Individual Audio Clips ({arg1})'),
                        style: mihrabDisplayStyle(context, fontSize: 16.5, color: p.textPrimary),
                      ),
                    ),
                    MihrabPrimaryButton(
                      label: i18n.tr('تشغيل الكل', 'Play clips'),
                      height: 34,
                      radius: 10,
                      onPressed: () => _lib.playPlaylistClips(clips),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
              sliver: SliverList.separated(
                itemCount: clips.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (_, idx) {
                  final (s, chIdx) = clips[idx];
                  final ch = s.chapters[chIdx];
                  final sch = _lib.scholar(s.authorId);
                  final active = _lib.playing?.id == s.id && _lib.chapter == chIdx;
                  final mins = _lib.chapterDisplayMinutes(s.id, chIdx, ch.minutes);

                  return Material(
                    color: active ? p.accentPrimary.withValues(alpha: 0.11) : p.bgSurface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(15),
                      side: BorderSide(color: active ? p.accentPrimary : p.borderSubtle),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _lib.playPlaylistClips(clips, startIndex: idx),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
                        child: Row(
                          children: [
                            LessonThumbBadge(
                              index: chIdx,
                              field: s.field,
                              isActive: active,
                              isPlaying: active && _lib.isPlaying,
                              size: 42,
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    ch.title,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: active ? p.accentPrimary : p.textPrimary,
                                      fontSize: 13.2,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  Text(
                                    '${s.displayTitle} · ${i18n.scholarName(sch?.short ?? s.authorName)} · ${formatDurationSmart(context, mins)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.textSecondary, fontSize: 11.4),
                                  ),
                                ],
                              ),
                            ),
                            IconButton(
                              tooltip: i18n.tr('فتح الكتاب', 'Open book'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => onOpenSeries(s.id),
                              icon: Icon(Icons.menu_book_outlined, size: 18, color: p.textSecondary),
                            ),
                            IconButton(
                              tooltip: i18n.tr('إزالة من القائمة', 'Remove'),
                              visualDensity: VisualDensity.compact,
                              onPressed: () => _lib.togglePlaylistChapter(pl.id, s.id, chIdx),
                              icon: Icon(Icons.remove_circle_outline_rounded, size: 18, color: p.textSecondary),
                            ),
                          ],
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
          ] else
            SliverPadding(padding: EdgeInsets.only(bottom: bottomPad)),
        ],
      ],
    );
  }
}

/// Sleek 2-mode pill switcher for the unified Knowledge Library ("الشروح الصوتية" | "الكتب والمتون"),
/// structured so the upcoming 3rd section ("الكتب المترجمة") slots in cleanly without changing the layout.
class _LibraryModeSwitcher extends StatelessWidget {
  const _LibraryModeSwitcher({required this.section, required this.onChanged});
  final _LibrarySection section;
  final ValueChanged<_LibrarySection> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    Widget pill(_LibrarySection target, IconData icon, String label) {
      final active = section == target;
      return Expanded(
        child: Material(
          color: active ? p.accentPrimary : Colors.transparent,
          borderRadius: BorderRadius.circular(11),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: active ? null : () => onChanged(target),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 16, color: active ? p.onAccent : p.textSecondary),
                  const SizedBox(width: 6),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? p.onAccent : p.textPrimary,
                        fontSize: 13,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: p.bgSecondary.withValues(alpha: 0.78),
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Row(
        children: [
          pill(_LibrarySection.audio, Icons.headphones_rounded, i18n.tr('الشروح الصوتية', 'Audio Lessons')),
          const SizedBox(width: 5),
          pill(_LibrarySection.books, Icons.auto_stories_rounded, i18n.tr('الكتب والمتون', 'Books & Mutun')),
        ],
      ),
    );
  }
}

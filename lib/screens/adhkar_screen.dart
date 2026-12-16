// Adhkar tab — typography-first editorial design inheriting 100% of Mihrab's active theme:
// - Level 1: Two clean tabs ("رئيسي" 9 + "أحوال ومناسبات" 13) with crisp editorial cards
//   (title + short description + context pill + directional arrow).
// - Direct-open daily sections (Morning, Evening, After Prayer) open the full-screen reader in 1 tap.
// - Level 2 (multi-occasion sections): Clean list of occasion cards (Option A: title + dhikr count pill
//   + arrow), opening the full-screen reader directly at that occasion while allowing continuous swiping
//   across the entire section with dynamic occasion breadcrumbs.
// - Exposes `handleBack()` on public [AdhkarScreenState] for Android/phone `PopScope`.
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../i18n.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import '../widgets/mihrab_chrome.dart';
import 'adhkar_flow.dart';
import 'adhkar_sections.dart';
import 'adhkar_titles.dart';

class AdhkarScreen extends StatefulWidget {
  const AdhkarScreen({super.key, required this.state});
  final AppState state;

  @override
  State<AdhkarScreen> createState() => AdhkarScreenState();
}

class _LoadedSection {
  const _LoadedSection({required this.occasions, required this.allEntries});
  final List<_OccasionItem> occasions;
  final List<Map<String, dynamic>> allEntries;
}

class _OccasionItem {
  const _OccasionItem({
    required this.chapterId,
    required this.title,
    required this.entryCount,
    required this.startIndex,
  });

  final int chapterId;
  final String title;
  final int entryCount;
  final int startIndex;
}

class AdhkarScreenState extends State<AdhkarScreen> {
  int _tab = 0; // 0 = رئيسي, 1 = أحوال ومناسبات
  AdhkarSectionSpec? _activeSection;
  bool _loadingSection = false;
  final Map<String, _LoadedSection> _sectionCache = {};

  /// Uniform internal-back hook for Android/phone PopScope.
  /// Returns `true` if navigated back a level inside Adhkar, `false` if already at root.
  /// Opens a section from outside (a tapped adhkar notification): `morning`, `evening`, `sleep`.
  /// From outside the reader opens at once at the section's first occasion (sleep opens «النوم» itself, not the
  /// list of its occasions), as the site's adhkar/#sleep/0.
  void openSectionById(String id) {
    for (final s in kAdhkarSections) {
      if (s.id == id) {
        _onSectionTap(s, direct: true);
        return;
      }
    }
  }

  bool handleBack() {
    if (_activeSection != null) {
      _goBack();
      return true;
    }
    return false;
  }

  Future<void> _onSectionTap(AdhkarSectionSpec section, {bool direct = false}) async {
    final i18n = MihrabI18n.of(context);
    final rootTitle = i18n.t('nav.adhkar', 'الأذكار');
    final sectionTitle = _sectionTitle(i18n, section);

    if (section.directOpen || direct) {
      await _readerReturn(openAdhkarFullScreenReader(
        context,
        state: widget.state,
        chapterId: section.chapterIds.first,
        trail: [rootTitle, sectionTitle],
      ));
      return;
    }

    setState(() {
      _activeSection = section;
      _loadingSection = !_sectionCache.containsKey(section.id);
    });
    if (_sectionCache.containsKey(section.id)) return;

    try {
      final chapters = await Future.wait([
        for (final id in section.chapterIds) widget.state.adhkarChapter(id),
      ]);
      final occasions = <_OccasionItem>[];
      final allEntries = <Map<String, dynamic>>[];

      for (var i = 0; i < chapters.length; i++) {
        final ch = chapters[i];
        final chId = section.chapterIds[i];
        final chTitle = '${ch['title'] ?? ''}'.trim();
        final rawEntries = (ch['entries'] as List?) ?? const [];
        final validEntries = <Map<String, dynamic>>[];

        for (final raw in rawEntries) {
          if (raw is! Map) continue;
          final map = Map<String, dynamic>.from(raw);
          if (chTitle.isNotEmpty) map['occasion'] = i18n.tr(adhkarOccasionTitle(chId, chTitle));
          map['_chapterId'] = chId;
          validEntries.add(map);
        }

        if (validEntries.isEmpty) continue;
        occasions.add(_OccasionItem(
          chapterId: chId,
          title: chTitle.isEmpty ? sectionTitle : i18n.tr(adhkarOccasionTitle(chId, chTitle)),
          entryCount: validEntries.length,
          startIndex: allEntries.length,
        ));
        allEntries.addAll(validEntries);
      }

      if (!mounted) return;
      setState(() {
        _sectionCache[section.id] = _LoadedSection(occasions: occasions, allEntries: allEntries);
        _loadingSection = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _sectionCache[section.id] = const _LoadedSection(occasions: [], allEntries: []);
        _loadingSection = false;
      });
    }
  }

  void _openOccasion(
    AdhkarSectionSpec section,
    _LoadedSection loaded,
    _OccasionItem occ,
    String rootTitle,
    String sectionTitle,
  ) {
    _readerReturn(openAdhkarFullScreenReader(
      context,
      state: widget.state,
      chapterId: occ.chapterId,
      initialEntries: loaded.allEntries,
      startIndex: occ.startIndex,
      trail: [rootTitle, sectionTitle],
    ));
  }

  /// Goes to the breadcrumb level tapped in the reader (0 = home, 1 = level 2 occasions list).
  Future<void> _readerReturn(Future<int?> reader) async {
    final level = await reader;
    if (level != null && mounted) _toLevel(level);
  }

  void _toLevel(int level) {
    if (level == 0 && _activeSection != null) {
      setState(() {
        _activeSection = null;
        _loadingSection = false;
      });
    }
  }

  void _goBack() {
    setState(() {
      _activeSection = null;
      _loadingSection = false;
    });
  }

  String _sectionTitle(MihrabI18n i18n, AdhkarSectionSpec s) =>
      i18n.adhkarSectionTitle(s.id, s.titleAr, s.titleEn);

  String _sectionDesc(MihrabI18n i18n, AdhkarSectionSpec s) =>
      i18n.adhkarSectionDesc(s.id, s.descAr, s.descEn);

  String _sectionTag(MihrabI18n i18n, AdhkarSectionSpec s) =>
      i18n.adhkarSectionTag(s.id, s.tagAr, s.tagEn);

  String _formatDhikrCount(MihrabI18n i18n, int n) {
    switch (i18n.language.code) {
      case 'ar':
        if (n == 1) return 'ذكر واحد';
        if (n == 2) return 'ذكران';
        if (n >= 3 && n <= 10) return '$n أذكار';
        return '$n ذكراً';
      case 'fr':
        return n == 1 ? '1 dhikr' : '$n adhkâr';
      case 'tr':
        return '$n zikir';
      case 'id':
        return '$n zikir';
      case 'ur':
        return n == 1 ? '1 ذکر' : '$n اذکار';
      case 'bn':
        return '$nটি যিকির';
      default:
        return n == 1 ? '1 dhikr' : '$n adhkar';
    }
  }

  String _formatSectionCount(MihrabI18n i18n, int n) {
    switch (i18n.language.code) {
      case 'ar':
        if (n >= 3 && n <= 10) return '$n أقسام';
        return '$n قسماً';
      case 'fr':
        return '$n sections';
      case 'tr':
        return '$n bölüm';
      case 'id':
        return '$n bagian';
      case 'ur':
        return '$n ابواب';
      case 'bn':
        return '$nটি বিভাগ';
      default:
        return '$n sections';
    }
  }

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final perf = MihrabPerfConfig.of(context);
    final rootTitle = i18n.t('nav.adhkar', 'الأذكار');
    final isWide = MediaQuery.sizeOf(context).width >= 820;
    final isRtl = Directionality.of(context) == TextDirection.rtl;

    final Widget content = _activeSection != null
        ? _buildOccasionsView(context, rootTitle, _activeSection!, isWide)
        : _buildHomeView(context, rootTitle, isWide);

    return Center(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: isWide ? 1140 : 720),
        child: ListView(
          padding: EdgeInsets.fromLTRB(12, 0, 12, 20 + MediaQuery.paddingOf(context).bottom),
          children: [
            // Only animate Level 1 <-> Level 2 (never on inner tab switch), and ALWAYS top-aligned
            // so cards never jump vertically or overlap in the center!
            AnimatedSwitcher(
              duration: !perf.isEco ? const Duration(milliseconds: 170) : Duration.zero,
              switchInCurve: Curves.fastOutSlowIn,
              switchOutCurve: Curves.fastOutSlowIn,
              layoutBuilder: (currentChild, previousChildren) => Stack(
                alignment: Alignment.topCenter,
                children: [
                  ...previousChildren,
                  ?currentChild,
                ],
              ),
              transitionBuilder: (child, animation) {
                if (perf.isEco) return child;
                final goingDeeper = _activeSection != null;
                final beginX = goingDeeper ? (isRtl ? -0.05 : 0.05) : (isRtl ? 0.05 : -0.05);
                return SlideTransition(
                  position: Tween<Offset>(begin: Offset(beginX, 0), end: Offset.zero).animate(animation),
                  child: FadeTransition(opacity: animation, child: child),
                );
              },
              child: KeyedSubtree(
                key: ValueKey(_activeSection?.id ?? 'home'),
                child: content,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildHomeView(BuildContext context, String rootTitle, bool isWide) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final items = [for (final s in kAdhkarSections) if (_tab == 0 ? s.isMain : !s.isMain) s];

    return MihrabCardPanel(
      padding: const EdgeInsets.all(14),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Text(
                rootTitle,
                style: TextStyle(color: p.textPrimary, fontSize: 16.5, fontWeight: FontWeight.w700),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                decoration: BoxDecoration(
                  color: p.accentPrimary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  _formatSectionCount(i18n, items.length),
                  style: TextStyle(
                    color: p.accentPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          _FullWidthTabSwitcher(
            activeIndex: _tab,
            labels: [
              i18n.tr('رئيسي', 'Main'),
              i18n.tr('أحوال ومناسبات', 'Occasions'),
            ],
            onChanged: (idx) {
              if (idx == _tab) return;
              setState(() => _tab = idx);
              final sc = PrimaryScrollController.maybeOf(context);
              if (sc != null && sc.hasClients && sc.offset > 0) {
                sc.jumpTo(0);
              }
            },
          ),
          const SizedBox(height: 14),
          if (isWide)
            _buildTwoColumnEditorialGrid(i18n, items)
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < items.length; i++) ...[
                  if (i > 0) const SizedBox(height: 10),
                  _AdhkarEditorialCard(
                    title: _sectionTitle(i18n, items[i]),
                    description: _sectionDesc(i18n, items[i]),
                    tag: _sectionTag(i18n, items[i]),
                    onTap: () => _onSectionTap(items[i]),
                  ),
                ],
              ],
            ),
          const SizedBox(height: 16),
          Text(
            i18n.tr(
              'حصن المسلم لسعيد بن علي بن وهف القحطاني · النسخة الرقمية\nasellam/HisnElMuslim',
              'Hisn al-Muslim by Sa’id ibn Ali ibn Wahf al-Qahtani · Digital edition\nasellam/HisnElMuslim',
            ),
            textAlign: TextAlign.start,
            style: TextStyle(color: p.textSecondary, fontSize: 11.5, height: 1.55),
          ),
        ],
      ),
    );
  }

  Widget _buildTwoColumnEditorialGrid(MihrabI18n i18n, List<AdhkarSectionSpec> items) {
    final rows = <Widget>[];
    for (var i = 0; i < items.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 12));
      final first = items[i];
      final second = i + 1 < items.length ? items[i + 1] : null;
      rows.add(
        IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(
                child: _AdhkarEditorialCard(
                  title: _sectionTitle(i18n, first),
                  description: _sectionDesc(i18n, first),
                  tag: _sectionTag(i18n, first),
                  onTap: () => _onSectionTap(first),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: second != null
                    ? _AdhkarEditorialCard(
                        title: _sectionTitle(i18n, second),
                        description: _sectionDesc(i18n, second),
                        tag: _sectionTag(i18n, second),
                        onTap: () => _onSectionTap(second),
                      )
                    : const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }

  /// Level 2 (Option A): Clean occasion cards with Title + Dhikr Count Pill + Directional Arrow.
  Widget _buildOccasionsView(
    BuildContext context,
    String rootTitle,
    AdhkarSectionSpec section,
    bool isWide,
  ) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final sectionTitle = _sectionTitle(i18n, section);
    final loaded = _sectionCache[section.id];
    final occasions = loaded?.occasions ?? const <_OccasionItem>[];
    final trail = [rootTitle, sectionTitle];

    return MihrabCardPanel(
      padding: const EdgeInsets.all(14),
      radius: 20,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(child: AdhkarBreadcrumb(trail: trail, onTap: _toLevel)),
              const SizedBox(width: 8),
              MihrabSecondaryButton(
                label: i18n.t('action.back', 'رجوع'),
                height: 34,
                radius: 11,
                onPressed: _goBack,
              ),
            ],
          ),
          const SizedBox(height: 10),
          Divider(height: 1, color: p.borderSubtle),
          const SizedBox(height: 12),
          if (_loadingSection)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 42),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (occasions.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 42),
              child: Center(
                child: Text(
                  i18n.tr('لا توجد أذكار في هذا القسم حالياً.', 'No adhkar entries available in this section.'),
                  style: TextStyle(color: p.textSecondary, fontSize: 14),
                ),
              ),
            )
          else if (isWide)
            _buildTwoColumnOccasionGrid(i18n, section, loaded!, occasions, rootTitle, sectionTitle)
          else
            Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < occasions.length; i++) ...[
                  if (i > 0) const SizedBox(height: 9),
                  _AdhkarOccasionCard(
                    title: occasions[i].title,
                    countLabel: _formatDhikrCount(i18n, occasions[i].entryCount),
                    onTap: () => _openOccasion(section, loaded!, occasions[i], rootTitle, sectionTitle),
                  ),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildTwoColumnOccasionGrid(
    MihrabI18n i18n,
    AdhkarSectionSpec section,
    _LoadedSection loaded,
    List<_OccasionItem> occasions,
    String rootTitle,
    String sectionTitle,
  ) {
    final rows = <Widget>[];
    for (var i = 0; i < occasions.length; i += 2) {
      if (rows.isNotEmpty) rows.add(const SizedBox(height: 10));
      final first = occasions[i];
      final second = i + 1 < occasions.length ? occasions[i + 1] : null;
      rows.add(
        Row(
          children: [
            Expanded(
              child: _AdhkarOccasionCard(
                title: first.title,
                countLabel: _formatDhikrCount(i18n, first.entryCount),
                onTap: () => _openOccasion(section, loaded, first, rootTitle, sectionTitle),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: second != null
                  ? _AdhkarOccasionCard(
                      title: second.title,
                      countLabel: _formatDhikrCount(i18n, second.entryCount),
                      onTap: () => _openOccasion(section, loaded, second, rootTitle, sectionTitle),
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows);
  }
}

class _FullWidthTabSwitcher extends StatelessWidget {
  const _FullWidthTabSwitcher({
    required this.activeIndex,
    required this.labels,
    required this.onChanged,
  });

  final int activeIndex;
  final List<String> labels;
  final ValueChanged<int> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Container(
      padding: const EdgeInsets.all(3.5),
      decoration: BoxDecoration(
        color: p.bgPrimary,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => onChanged(i),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  curve: Curves.easeOutCubic,
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: activeIndex == i ? p.accentPrimary : Colors.transparent,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    labels[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: activeIndex == i ? p.onAccent : p.textSecondary,
                      fontSize: 13,
                      fontWeight: activeIndex == i ? FontWeight.w700 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _AdhkarEditorialCard extends StatelessWidget {
  const _AdhkarEditorialCard({
    required this.title,
    required this.description,
    required this.tag,
    required this.onTap,
  });

  final String title;
  final String description;
  final String tag;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);

    return Material(
      color: p.bgSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: p.accentPrimary.withValues(alpha: 0.12),
        highlightColor: p.accentPrimary.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 15, 16, 13),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textPrimary,
                      fontSize: 15.5,
                      fontWeight: FontWeight.w700,
                      height: 1.35,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Text(
                    description,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.textSecondary,
                      fontSize: 13,
                      height: 1.58,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 4),
                    decoration: BoxDecoration(
                      color: p.accentPrimary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      tag,
                      style: TextStyle(
                        color: p.accentPrimary,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  const Spacer(),
                  Icon(
                    Icons.arrow_forward_rounded,
                    size: 18,
                    color: p.accentPrimary.withValues(alpha: 0.85),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AdhkarOccasionCard extends StatelessWidget {
  const _AdhkarOccasionCard({
    required this.title,
    required this.countLabel,
    required this.onTap,
  });

  final String title;
  final String countLabel;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);

    return Material(
      color: p.bgSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        splashColor: p.accentPrimary.withValues(alpha: 0.12),
        highlightColor: p.accentPrimary.withValues(alpha: 0.06),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 14.5,
                    fontWeight: FontWeight.w600,
                    height: 1.45,
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                decoration: BoxDecoration(
                  color: p.accentPrimary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Text(
                  countLabel,
                  style: TextStyle(
                    color: p.accentPrimary,
                    fontSize: 11.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Icon(
                Icons.arrow_forward_rounded,
                size: 17,
                color: p.accentPrimary.withValues(alpha: 0.85),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

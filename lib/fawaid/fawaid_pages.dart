// Notes inside the books / lessons sections (same header and background as Lists and Downloads):
// a grid of covers that have notes, then one target's notes arranged by place — general notes,
// then each lesson / page with its own points, timed notes and quotes shown in full.

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../lessons/book_cover.dart';
import '../lessons/library_shared_widgets.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';
import 'fawaid_editor.dart';
import 'fawaid_image.dart';
import 'fawaid_service.dart';

/// Hooks set by the books and lessons screens.
class FawaidNav {
  /// Jump to the note's page / moment.
  static void Function(BuildContext context, Faidah f)? openBook;
  static void Function(BuildContext context, Faidah f)? openAudio;

  /// Cover for a target in the notes grid.
  static Widget Function(String targetId, double w, double h)? bookCover;
  static Widget Function(String targetId, double w, double h)? audioCover;
}

/// Opens one target's notes from outside the sections (e.g. from the reader).
void openFawaidTarget(BuildContext context, String kind, String targetId, String title) {
  Navigator.of(context).push(MaterialPageRoute<void>(
    builder: (ctx) => Scaffold(
      backgroundColor: MihrabPalette.of(ctx).bgPrimary,
      body: SafeArea(
        child: FawaidSection(kind: kind, initialTarget: targetId, onBack: () => Navigator.pop(ctx)),
      ),
    ),
  ));
}

class FawaidSection extends StatefulWidget {
  const FawaidSection({super.key, required this.kind, required this.onBack, this.initialTarget});
  final String kind;
  final VoidCallback onBack;
  final String? initialTarget;
  @override
  State<FawaidSection> createState() => _FawaidSectionState();
}

class _FawaidSectionState extends State<FawaidSection> {
  final _svc = FawaidService.instance;
  late String? _target = widget.initialTarget;
  String _q = '';
  final _qCtl = TextEditingController();

  @override
  void dispose() {
    _qCtl.dispose();
    super.dispose();
  }

  static String _norm(String s) => s
      .replaceAll(RegExp('[ً-ْـ]'), '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .toLowerCase();

  bool _match(Faidah f) {
    final q = _norm(_q.trim());
    if (q.isEmpty) return true;
    return _norm([f.quote, f.chapterTitle, f.section, ...f.points].join(' ')).contains(q);
  }

  Widget _searchBar(MihrabPalette p, String hint) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
        child: TextField(
          controller: _qCtl,
          onChanged: (v) => setState(() => _q = v),
          style: TextStyle(color: p.textPrimary, fontSize: 14),
          decoration: InputDecoration(
            isDense: true,
            hintText: hint,
            hintStyle: TextStyle(color: p.textSecondary, fontSize: 13.5),
            prefixIcon: Icon(Icons.search_rounded, color: p.textSecondary, size: 20),
            suffixIcon: _q.isEmpty
                ? null
                : IconButton(
                    icon: Icon(Icons.close_rounded, color: p.textSecondary, size: 18),
                    onPressed: () => setState(() {
                      _q = '';
                      _qCtl.clear();
                    }),
                  ),
            filled: true,
            fillColor: p.bgSurface,
            contentPadding: const EdgeInsets.symmetric(vertical: 10),
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.borderSubtle)),
            enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.borderSubtle)),
          ),
        ),
      );

  @override
  void initState() {
    super.initState();
    _svc.ensureLoaded();
  }

  void _back() {
    if (_target != null && widget.initialTarget == null) {
      setState(() => _target = null);
    } else {
      widget.onBack();
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: _target == null || widget.initialTarget != null,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _back();
      },
      child: ListenableBuilder(
        listenable: _svc,
        builder: (context, _) => _target == null ? _grid(context) : _targetView(context, _target!),
      ),
    );
  }

  Widget _cover(String id, String title, double w, double h) {
    final b = widget.kind == kFaidahBook ? FawaidNav.bookCover : FawaidNav.audioCover;
    return b?.call(id, w, h) ?? MihrabBookCover(title: title, authorShort: '', field: '', width: w, height: h);
  }

  // ---------------------------------------------------------------- grid of covers
  Widget _grid(BuildContext context) {
    final p = MihrabPalette.of(context);
    final all = _svc.targets(widget.kind);
    final isBook = widget.kind == kFaidahBook;
    final nq = _norm(_q.trim());
    final targets = nq.isEmpty
        ? all
        : all.where((t) => _norm('${t.title} ${t.author}').contains(nq) || t.items.any(_match)).toList();
    final cols = libraryResponsiveGridColumns(MediaQuery.sizeOf(context).width);
    return CustomScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        SliverToBoxAdapter(
          child: LibrarySubPageHeader(
            title: 'الفوائد المقيدة',
            subtitle: targets.isEmpty ? null : '${targets.length} ${isBook ? 'كتاب' : 'شرح'}',
            onBack: widget.onBack,
          ),
        ),
        if (all.isNotEmpty) SliverToBoxAdapter(child: _searchBar(p, isBook ? 'ابحث في الكتب والفوائد' : 'ابحث في الشروح والفوائد')),
        if (targets.isEmpty && all.isNotEmpty)
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(28),
              child: Text('لا نتائج مطابقة.', textAlign: TextAlign.center, style: TextStyle(color: p.textSecondary)),
            ),
          )
        else if (targets.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.edit_note_rounded, size: 42, color: p.textSecondary),
                    const SizedBox(height: 10),
                    Text('لا توجد فوائد بعد.',
                        style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w600)),
                    const SizedBox(height: 4),
                    Text(
                      isBook
                          ? 'حدّد نصًّا أثناء القراءة، أو اضغط زر الفوائد في أعلى القارئ أو في بطاقة الكتاب.'
                          : 'اضغط «فائدة» أثناء الاستماع، أو زر الفوائد في صف الدرس أو أعلى الشرح.',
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
            padding: EdgeInsets.fromLTRB(16, 4, 16, MediaQuery.paddingOf(context).bottom + 24),
            sliver: SliverGrid(
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 14,
                crossAxisSpacing: 12,
                childAspectRatio: 0.6,
              ),
              delegate: SliverChildBuilderDelegate(
                childCount: targets.length,
                (ctx, i) {
                  final t = targets[i];
                  return GestureDetector(
                    onTap: () => setState(() => _target = t.targetId),
                    child: LayoutBuilder(
                      builder: (ctx, box) {
                        final w = box.maxWidth;
                        return Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Stack(
                              clipBehavior: Clip.none,
                              children: [
                                _cover(t.targetId, t.title, w, w * 1.3),
                                PositionedDirectional(
                                  top: -6,
                                  start: -4,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: p.accentPrimary,
                                      borderRadius: BorderRadius.circular(10),
                                    ),
                                    child: Text('${t.pointsCount}',
                                        style: TextStyle(color: p.onAccent, fontSize: 11.5, fontWeight: FontWeight.w800)),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Text(t.title,
                                maxLines: 2,
                                textAlign: TextAlign.center,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700, height: 1.3)),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------- one target
  Widget _targetView(BuildContext context, String targetId) {
    final p = MihrabPalette.of(context);
    final allItems = _svc.forTarget(widget.kind, targetId);
    final items = allItems.where(_match).toList();
    final isBook = widget.kind == kFaidahBook;
    final sample = allItems.isEmpty ? null : allItems.first;
    final title = sample?.targetTitle ?? '';
    final t = FaidahTarget(widget.kind, targetId, title, sample?.author ?? '', allItems);

    Faidah blank(FaidahScope scope, {int chapter = 0, String chapterTitle = '', int pageFrom = 0, int pageTo = 0,
            String fromLabel = '', String toLabel = '', String section = ''}) =>
        Faidah(
          id: _svc.newId(),
          kind: widget.kind,
          targetId: targetId,
          targetTitle: title,
          author: sample?.author ?? '',
          scope: scope,
          chapter: chapter,
          chapterTitle: chapterTitle,
          pageFrom: pageFrom,
          pageTo: pageTo,
          pageFromLabel: fromLabel,
          pageToLabel: toLabel,
          section: section,
        );

    // Build sections: general first, then each lesson / page in order.
    final general = items.where((f) => f.scope == FaidahScope.whole).toList();
    final groups = <String, List<Faidah>>{};
    for (final f in items.where((f) => f.scope != FaidahScope.whole)) {
      final key = isBook ? '${f.pageFrom}-${f.scope == FaidahScope.range ? f.pageTo : f.pageFrom}' : '${f.chapter}';
      groups.putIfAbsent(key, () => []).add(f);
    }

    final sections = <Widget>[
      _Section(
        title: isBook ? 'فوائد عامة للكتاب' : 'فوائد عامة للشرح',
        icon: Icons.auto_stories_rounded,
        onImage: general.any((f) => f.points.isNotEmpty)
            ? () => showFaidahPoster(
                  context,
                  FaidahPosterSpec(
                    head: PosterHead.whole,
                    title: title,
                    isBook: isBook,
                    author: sample?.author ?? '',
                    points: [for (final f in general) for (final pt in f.points) PosterPoint(pt)],
                  ),
                )
            : null,
        onEdit: () => showFaidahEditor(context, general.isEmpty ? blank(FaidahScope.whole) : general.first),
        children: [
          if (general.isEmpty || general.first.points.isEmpty)
            _Hint(text: 'لا توجد فوائد عامة بعد — اضغط لإضافتها'),
          for (final f in general) ..._points(p, f.points),
        ],
      ),
    ];

    for (final g in groups.values) {
      final head = g.first;
      final main = g.where((f) => f.scope == FaidahScope.lesson || f.scope == FaidahScope.range).toList();
      final details = g.where((f) => f.scope == FaidahScope.time || f.scope == FaidahScope.quote).toList();
      final titleText = isBook
          ? '${head.scope == FaidahScope.range ? head.locationLabel : 'ص ${head.pageFromLabel.isEmpty ? head.pageFrom + 1 : head.pageFromLabel}'}'
              '${head.section.isNotEmpty ? ' — ${head.section}' : ''}'
          : 'الدرس ${head.chapter + 1}${head.chapterTitle.isNotEmpty ? ' — ${head.chapterTitle}' : ''}';
      sections.add(_Section(
        title: titleText,
        icon: isBook ? Icons.description_outlined : Icons.headphones_rounded,
        onImage: (isBook ? main.every((f) => f.points.isEmpty) : g.every((f) => f.points.isEmpty))
            ? null
            : () {
          final pts = isBook
              ? [for (final f in main) for (final pt in f.points) PosterPoint(pt)]
              : [
                  for (final f in main) for (final pt in f.points) PosterPoint(pt),
                  for (final f in details)
                    for (final pt in f.points) PosterPoint(pt, time: formatFaidahClock(f.posMs)),
                ];
          if (pts.isEmpty) {
            showMihrabFeedback(context, isBook ? 'لا فوائد عامة لهذه الصفحات؛ للاقتباس صورته الخاصة.' : 'لا توجد فوائد لهذا الدرس.');
            return;
          }
          showFaidahPoster(
            context,
            FaidahPosterSpec(
              head: isBook ? PosterHead.range : PosterHead.lesson,
              title: title,
              isBook: isBook,
              author: head.author,
              place: isBook ? rangePlaceOf(main.isNotEmpty ? main.first : head) : lessonPlaceOf(head),
              subPlace: isBook ? head.section : fromSharhOf(title),
              points: pts,
            ),
          );
        },
        onOpen: () => (isBook ? FawaidNav.openBook : FawaidNav.openAudio)?.call(context, head),
        onEdit: () => showFaidahEditor(
          context,
          main.isNotEmpty
              ? main.first
              : isBook
                  ? blank(FaidahScope.range,
                      pageFrom: head.pageFrom,
                      pageTo: head.pageFrom,
                      fromLabel: head.pageFromLabel,
                      toLabel: head.pageFromLabel,
                      section: head.section)
                  : blank(FaidahScope.lesson, chapter: head.chapter, chapterTitle: head.chapterTitle),
        ),
        children: [
          for (final f in main) ..._points(p, f.points),
          for (final f in details..sort((a, b) => a.order.compareTo(b.order)))
            _Detail(
              f: f,
              onImage: f.scope == FaidahScope.quote
                  ? () => showFaidahPoster(
                        context,
                        FaidahPosterSpec(
                          head: PosterHead.quote,
                          title: title,
                          isBook: true,
                          author: f.author,
                          place: f.locationLabel,
                          quote: f.quote,
                          points: [for (final pt in f.points) PosterPoint(pt)],
                        ),
                      )
                  : null,
              onEdit: () => showFaidahEditor(context, f),
              onOpen: () => (isBook ? FawaidNav.openBook : FawaidNav.openAudio)?.call(context, f),
            ),
        ],
      ));
    }

    return CustomScrollView(
      physics: const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics()),
      slivers: [
        SliverToBoxAdapter(
          child: LibrarySubPageHeader(
            title: title,
            subtitle: '${t.pointsCount} فائدة',
            onBack: _back,
            trailing: PopupMenuButton<String>(
              icon: Icon(Icons.more_vert_rounded, color: p.textPrimary),
              color: p.bgSurfaceElevated,
              onSelected: (v) {
                if (v == 'copy') {
                  Clipboard.setData(ClipboardData(text: _svc.summaryText(t)));
                  showMihrabFeedback(context, 'نُسخ ملخص الفوائد.', duration: const Duration(seconds: 2));
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'copy', child: Text('نسخ الملخص', style: TextStyle(color: p.textPrimary))),
              ],
            ),
          ),
        ),
        SliverToBoxAdapter(child: _searchBar(p, 'ابحث في فوائد هذا ${isBook ? 'الكتاب' : 'الشرح'}')),
        SliverPadding(
          padding: EdgeInsets.fromLTRB(16, 0, 16, MediaQuery.paddingOf(context).bottom + 24),
          sliver: SliverList.separated(
            itemCount: sections.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (_, i) => sections[i],
          ),
        ),
      ],
    );
  }

  List<Widget> _points(MihrabPalette p, List<String> pts) => [for (final pt in pts) _Bullet(text: pt)];
}

class _Section extends StatelessWidget {
  const _Section({required this.title, required this.icon, required this.children, this.onEdit, this.onOpen, this.onImage});
  final VoidCallback? onImage;
  final String title;
  final IconData icon;
  final List<Widget> children;
  final VoidCallback? onEdit;
  final VoidCallback? onOpen;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return MihrabCardPanel(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
      radius: 18,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: onEdit,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Container(width: 4, height: 22, decoration: BoxDecoration(color: p.accentPrimary, borderRadius: BorderRadius.circular(2))),
                  const SizedBox(width: 9),
                  Icon(icon, size: 18, color: p.accentPrimary),
                  const SizedBox(width: 7),
                  Expanded(
                    child: Text(title, style: mihrabDisplayStyle(context, fontSize: 16, color: p.textPrimary)),
                  ),
                  if (onImage != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'صورة للمشاركة',
                      onPressed: onImage,
                      icon: Icon(Icons.image_outlined, size: 18, color: p.textSecondary),
                    ),
                  if (onOpen != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'افتح الموضع',
                      onPressed: onOpen,
                      icon: Icon(Icons.open_in_new_rounded, size: 17, color: p.textSecondary),
                    ),
                  Icon(Icons.edit_rounded, size: 16, color: p.textSecondary),
                ],
              ),
            ),
          ),
          if (children.isNotEmpty) ...[
            Divider(height: 14, color: p.borderSubtle),
            ...children,
          ],
        ],
      ),
    );
  }
}

class _Bullet extends StatelessWidget {
  const _Bullet({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 9),
            child: Container(width: 6, height: 6, decoration: BoxDecoration(color: p.accentPrimary, shape: BoxShape.circle)),
          ),
          const SizedBox(width: 9),
          Expanded(child: Text(text, style: TextStyle(color: p.textPrimary, fontSize: 14.5, height: 1.6))),
        ],
      ),
    );
  }
}

class _Hint extends StatelessWidget {
  const _Hint({required this.text});
  final String text;
  @override
  Widget build(BuildContext context) =>
      Text(text, style: TextStyle(color: MihrabPalette.of(context).textSecondary, fontSize: 12.5));
}

/// A timed note (with its own points) or a quote (with its comment points).
class _Detail extends StatelessWidget {
  const _Detail({required this.f, required this.onEdit, required this.onOpen, this.onImage});
  final VoidCallback? onImage;
  final Faidah f;
  final VoidCallback onEdit;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final isTime = f.scope == FaidahScope.time;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: onEdit,
        child: Container(
          padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
          decoration: BoxDecoration(
            color: p.accentPrimary.withValues(alpha: 0.06),
            borderRadius: BorderRadius.circular(12),
            border: BorderDirectional(start: BorderSide(color: p.accentPrimary.withValues(alpha: 0.7), width: 3)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (isTime)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: InkWell(
                    onTap: onOpen,
                    borderRadius: BorderRadius.circular(8),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: p.accentPrimary.withValues(alpha: 0.16),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.play_arrow_rounded, size: 15, color: p.accentPrimary),
                          const SizedBox(width: 3),
                          Text(formatFaidahClock(f.posMs),
                              style: TextStyle(
                                color: p.accentPrimary,
                                fontSize: 12.5,
                                fontWeight: FontWeight.w800,
                                fontFeatures: const [FontFeature.tabularFigures()],
                              )),
                        ],
                      ),
                    ),
                  ),
                )
              else
                Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Expanded(
                    child: Text('«${f.quote}»',
                        style: TextStyle(fontFamily: kFontDisplay, fontSize: 15.5, height: 1.7, color: p.textPrimary)),
                  ),
                  if (onImage != null)
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: 'صورة الاقتباس',
                      onPressed: onImage,
                      icon: Icon(Icons.image_outlined, size: 18, color: p.textSecondary),
                    ),
                ]),
              if (f.points.isEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: _Hint(text: isTime ? 'موضع بلا تعليق — اضغط للإضافة' : 'بلا تعليق — اضغط للإضافة'),
                ),
              for (final pt in f.points) _Bullet(text: pt),
            ],
          ),
        ),
      ),
    );
  }
}

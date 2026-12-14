// Readable Books & Mutun shelf view ("الكتب والمتون") — unified with Audio Library ("الشروح الصوتية"):
// - Header hubs: Lists ("القوائم"), Notes/Fawaid ("الفوائد"), Offline Downloads ("التنزيلات")
// - Filter bar: All, Favorites, 7 canonical Islamic categories, and "+ New List"
// - Horizontal category shelves matching Audio Library layout & MihrabBookCover badges
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../lessons/book_cover.dart';
import '../lessons/library_formatting.dart';
import '../lessons/library_service.dart';
import '../lessons/library_shared_widgets.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';
import '../fawaid/fawaid_editor.dart';
import '../fawaid/fawaid_pages.dart';
import '../fawaid/fawaid_service.dart';
import 'book_reader_screen.dart';
import 'books_service.dart';
import 'extra_sources.dart';
import 'text_readers.dart';

class BooksShelfView extends StatefulWidget {
  const BooksShelfView({
    super.key,
    required this.modeSwitcher,
    this.section = 'mutun',
  });

  final Widget modeSwitcher;
  final String section;

  @override
  State<BooksShelfView> createState() => _BooksShelfViewState();
}

enum _BooksSubPage { home, lists, listDetail, notes, downloads }

class _BooksShelfViewState extends State<BooksShelfView> {
  final _searchCtrl = TextEditingController();
  _BooksSubPage _subPage = _BooksSubPage.home;
  String? _selectedListId;
  String _query = '';
  String? _selectedField;
  bool _onlyFavorites = false;

  BooksService get _svc => BooksService.instance;

  bool get _filtering => _query.trim().isNotEmpty || _selectedField != null || _onlyFavorites;

  @override
  void initState() {
    super.initState();
    _svc.ensureLoaded();
    _svc.addListener(_onChanged);
    FawaidService.instance.ensureLoaded();
    FawaidService.instance.addListener(_onChanged);
    FawaidNav.openBook = (ctx, f) {
      final book = _svc.bookById(f.targetId);
      if (book != null) _openReader(book, pageIndex: f.pageFrom);
    };
    FawaidNav.bookCover = (id, w, h) {
      final b = _svc.bookById(id);
      return MihrabBookCover(title: b?.title ?? '', authorShort: b?.authorShort ?? '', field: b?.field ?? '', width: w, height: h);
    };
  }

  void _openBookFawaid(ReadableBook book) {
    final fs = FawaidService.instance;
    final f = Faidah(
      id: fs.newId(),
      kind: kFaidahBook,
      targetId: book.id,
      targetTitle: book.title,
      author: book.author,
      scope: FaidahScope.whole,
    );
    showFaidahEditor(
      context,
      f,
      onOpenAll: fs.countFor(kFaidahBook, book.id) == 0
          ? null
          : () => openFawaidTarget(context, kFaidahBook, book.id, book.title),
    );
  }

  @override
  void dispose() {
    _svc.removeListener(_onChanged);
    FawaidService.instance.removeListener(_onChanged);
    _searchCtrl.dispose();
    super.dispose();
  }

  void _onChanged() {
    if (mounted) setState(() {});
  }

  void _openReader(ReadableBook book, {int? pageIndex, bool startAudio = false}) {
    final startPage = pageIndex ?? _svc.progressOf(book.id).pageIndex;
    if (isOpenItiBook(book) || isTafsirBook(book)) {
      Navigator.of(context).push(MaterialPageRoute<void>(
        builder: (_) => GeneratedBookScreen(book: book, initialPage: startPage),
      ));
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BookReaderScreen(
          book: book,
          initialPage: startPage,
          openAudioBar: startAudio,
        ),
      ),
    );
  }

  Future<String?> _showListNameDialog({String? initial}) async {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final ctrl = TextEditingController(text: initial ?? '');
    return showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.bgSecondary,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Text(
          initial == null ? i18n.tr('قائمة قراءة جديدة', 'New reading list') : i18n.tr('إعادة تسمية القائمة', 'Rename list'),
          style: mihrabDisplayStyle(ctx, fontSize: 18, color: p.textPrimary),
        ),
        content: TextField(
          controller: ctrl,
          autofocus: true,
          style: TextStyle(color: p.textPrimary, fontSize: 14),
          decoration: InputDecoration(
            hintText: i18n.tr('مثال: متون العقيدة، ورد الحفظ…', 'e.g. Aqeedah Mutun, Study List…'),
            hintStyle: TextStyle(color: p.textSecondary),
            filled: true,
            fillColor: p.bgPrimary.withValues(alpha: 0.5),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(12),
              borderSide: BorderSide(color: p.borderSubtle),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text(i18n.tr('إلغاء', 'Cancel'), style: TextStyle(color: p.textSecondary)),
          ),
          TextButton(
            onPressed: () {
              final v = ctrl.text.trim();
              if (v.isNotEmpty) Navigator.pop(ctx, v);
            },
            child: Text(i18n.tr('حفظ', 'Save'), style: TextStyle(color: p.accentPrimary, fontWeight: FontWeight.w700)),
          ),
        ],
      ),
    );
  }

  void _openAddToListSheet(ReadableBook book) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.bgSecondary,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => ListenableBuilder(
        listenable: _svc,
        builder: (ctx, _) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Icon(Icons.bookmark_add_rounded, color: p.accentPrimary, size: 20),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        i18n.tr('إضافة إلى قائمة', 'Add to list'),
                        style: mihrabDisplayStyle(ctx, fontSize: 17, color: p.textPrimary),
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () async {
                        final name = await _showListNameDialog();
                        if (name != null && name.isNotEmpty) {
                          final id = _svc.createList(name);
                          _svc.toggleBookInList(id, book.id);
                        }
                      },
                      icon: Icon(Icons.add_rounded, size: 17, color: p.accentPrimary),
                      label: Text(i18n.tr('قائمة جديدة', 'New list'), style: TextStyle(color: p.accentPrimary, fontWeight: FontWeight.w700)),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                if (_svc.lists.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 18),
                    child: Text(
                      i18n.tr('لا توجد قوائم بعد. أنشئ قائمة جديدة لحفظ هذا الكتاب فيها.', 'No lists yet. Create a new list to save this book.'),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textSecondary, fontSize: 13),
                    ),
                  )
                else
                  Flexible(
                    child: ListView.separated(
                      shrinkWrap: true,
                      itemCount: _svc.lists.length,
                      separatorBuilder: (_, _) => Divider(height: 1, color: p.borderSubtle),
                      itemBuilder: (ctx, i) {
                        final list = _svc.lists[i];
                        final checked = list.bookIds.contains(book.id);
                        return CheckboxListTile(
                          value: checked,
                          activeColor: p.accentPrimary,
                          checkColor: p.onAccent,
                          title: Text(list.name, style: TextStyle(color: p.textPrimary, fontSize: 14, fontWeight: FontWeight.w600)),
                          subtitle: Text(
                            i18n.tParams('booksshelfview.ArgBooks61c18d4', {'arg1': '${list.bookIds.length}'}, '{arg1} كتاب', '{arg1} books'),
                            style: TextStyle(color: p.textSecondary, fontSize: 12),
                          ),
                          onChanged: (_) => _svc.toggleBookInList(list.id, book.id),
                        );
                      },
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openListsHub() => setState(() {
        _selectedListId = null;
        _subPage = _BooksSubPage.lists;
      });

  void _openListDetail(String listId) => setState(() {
        _selectedListId = listId;
        _subPage = _BooksSubPage.listDetail;
      });

  void _openNotesHub() => setState(() => _subPage = _BooksSubPage.notes);

  void _openDownloadsHub() => setState(() => _subPage = _BooksSubPage.downloads);

  void _clearFilters() {
    _searchCtrl.clear();
    setState(() {
      _query = '';
      _selectedField = null;
      _onlyFavorites = false;
    });
  }

  void _handleSubPageBack() {
    if (_subPage == _BooksSubPage.listDetail) {
      setState(() {
        _selectedListId = null;
        _subPage = _BooksSubPage.lists;
      });
    } else if (_subPage != _BooksSubPage.home) {
      setState(() => _subPage = _BooksSubPage.home);
    }
  }

  Widget _buildListsSubPage(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final lists = _svc.lists;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: LibrarySubPageHeader(
            title: i18n.tr('قوائم القراءة الخاصة', 'Custom reading lists'),
            subtitle: i18n.tr('اجمع الكتب والمتون في قوائم مرتّبة', 'Organize your books and mutun into lists'),
            onBack: () => setState(() => _subPage = _BooksSubPage.home),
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
                      i18n.tr('لم تُنشئ قائمة قراءة بعد.', 'No reading lists yet.'),
                      style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      i18n.tr(
                        'اضغط أيقونة الإشارة المرجعية على أي كتاب لإضافته إلى قائمتك الخاصة.',
                        'Tap the bookmark icon on any book to organize it into a custom list.',
                      ),
                      textAlign: TextAlign.center,
                      style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.5),
                    ),
                    const SizedBox(height: 18),
                    MihrabPrimaryButton(
                      label: i18n.tr('+ إنشاء قائمة قراءة جديدة', '+ Create new reading list'),
                      height: 42,
                      radius: 12,
                      onPressed: () async {
                        final name = await _showListNameDialog();
                        if (name != null && name.isNotEmpty) {
                          _svc.createList(name);
                          if (context.mounted) {
                            showMihrabFeedback(context, i18n.tParams('booksshelfview.ListNameCreated91e9985', {'name': '${name}'}, 'أُنشئت القائمة «{name}».', 'List "{name}" created.'));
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
              itemBuilder: (ctx, i) {
                final list = lists[i];
                final booksCount = list.bookIds.where((id) => _svc.bookById(id) != null).length;
                return MihrabCardPanel(
                  padding: const EdgeInsets.all(14),
                  radius: 16,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => _openListDetail(list.id),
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
                                list.name,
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
                                    label: formatBooksCount(ctx, booksCount),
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
                              final renamed = await _showListNameDialog(initial: list.name);
                              if (renamed != null && renamed.isNotEmpty) {
                                _svc.renameList(list.id, renamed);
                              }
                            } else if (action == 'delete') {
                              _svc.deleteList(list.id);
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
                label: i18n.tr('+ إنشاء قائمة قراءة جديدة', '+ Create new reading list'),
                height: 44,
                radius: 14,
                onPressed: () async {
                  final name = await _showListNameDialog();
                  if (name != null && name.isNotEmpty) {
                    _svc.createList(name);
                    if (context.mounted) {
                      showMihrabFeedback(context, i18n.tParams('booksshelfview.ListNameCreated91e9985', {'name': '${name}'}, 'أُنشئت القائمة «{name}».', 'List "{name}" created.'));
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

  Widget _buildListDetailSubPage(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final list = _svc.lists.where((l) => l.id == _selectedListId).firstOrNull;
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    if (list == null) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(i18n.tr('لم تعد القائمة موجودة.', 'List not found.'), style: TextStyle(color: p.textSecondary)),
            const SizedBox(height: 10),
            MihrabSecondaryButton(
              label: i18n.t('action.back', 'رجوع'),
              height: 36,
              onPressed: _handleSubPageBack,
            ),
          ],
        ),
      );
    }

    final books = [
      for (final id in list.bookIds)
        if (_svc.bookById(id) != null) _svc.bookById(id)!,
    ];
    final width = MediaQuery.sizeOf(context).width;
    final cols = libraryResponsiveGridColumns(width);

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: LibrarySubPageHeader(
            title: list.name,
            subtitle: formatBooksCount(context, books.length),
            subtitleColor: p.accentPrimary,
            onBack: _handleSubPageBack,
            trailing: IconButton(
              tooltip: i18n.tr('إعادة تسمية', 'Rename'),
              onPressed: () async {
                final renamed = await _showListNameDialog(initial: list.name);
                if (renamed != null && renamed.isNotEmpty) {
                  _svc.renameList(list.id, renamed);
                }
              },
              icon: Icon(Icons.edit_outlined, size: 20, color: p.textSecondary),
            ),
          ),
        ),
        if (books.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Text(
                  i18n.tr(
                    'القائمة فارغة حاليًا — أضف كتبًا باستخدام أيقونة الإشارة المرجعية من بطاقة أي كتاب.',
                    'This list is empty — use the bookmark icon on any book to add it here.',
                  ),
                  textAlign: TextAlign.center,
                  style: TextStyle(color: p.textSecondary, fontSize: 13, height: 1.55),
                ),
              ),
            ),
          )
        else
          SliverPadding(
            padding: EdgeInsets.fromLTRB(16, 6, 16, bottomPad),
            sliver: SliverGrid.builder(
              itemCount: books.length,
              gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: cols,
                mainAxisSpacing: 14,
                crossAxisSpacing: 12,
                childAspectRatio: 0.61,
              ),
              itemBuilder: (_, idx) {
                final b = books[idx];
                return _buildGridBookCard(
                  b,
                  onRemoveFromList: () => _svc.toggleBookInList(list.id, b.id),
                );
              },
            ),
          ),
      ],
    );
  }

  Widget _buildDownloadsSubPage(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final items = _svc.downloads;
    final totalBytes = items.fold<int>(0, (sum, d) => sum + d.bytes);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 24;

    return CustomScrollView(
      physics: const ClampingScrollPhysics(),
      slivers: [
        SliverToBoxAdapter(
          child: LibrarySubPageHeader(
            title: i18n.tr('التنزيلات دون إنترنت', 'Offline downloads'),
            subtitle: '${formatBooksCount(context, items.length)} · ${formatBytes(context, totalBytes)}',
            subtitleColor: p.accentPrimary,
            onBack: () => setState(() => _subPage = _BooksSubPage.home),
            trailing: items.isNotEmpty
                ? TextButton.icon(
                    onPressed: () async {
                      for (final dl in items.toList()) {
                        await _svc.removeDownload(dl.bookId);
                      }
                      if (context.mounted) {
                        showMihrabFeedback(context, i18n.tr('تم مسح جميع التنزيلات.', 'All downloads cleared.'));
                      }
                    },
                    icon: Icon(Icons.delete_sweep_rounded, size: 18, color: p.textSecondary),
                    label: Text(i18n.tr('مسح الكل', 'Clear all'), style: TextStyle(color: p.textSecondary, fontSize: 12)),
                  )
                : null,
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
                      i18n.tr('لا توجد كتب محفوظة على جهازك بعد.', 'No books downloaded yet.'),
                      style: TextStyle(color: p.textPrimary, fontSize: 15, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      i18n.tr(
                        'يمكنك حفظ أي كتاب للرجوع إليه لاحقًا دون اتصال بالإنترنت.',
                        'Download any book to read offline anytime.',
                      ),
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
              itemBuilder: (ctx, i) {
                final dl = items[i];
                final b = _svc.bookById(dl.bookId);
                if (b == null) return const SizedBox.shrink();
                return MihrabCardPanel(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  radius: 16,
                  child: Row(
                    children: [
                      MihrabBookCover(
                        title: b.title,
                        authorShort: b.authorShort,
                        field: b.field,
                        width: 42,
                        height: 56,
                        compact: true,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: InkWell(
                          onTap: () => _openReader(b),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                b.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
                              ),
                              const SizedBox(height: 3),
                              Text(
                                '${b.authorShort} · ${formatBytes(context, dl.bytes)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: i18n.tr('فتح الكتاب', 'Open book'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _openBookOverview(b),
                        icon: Icon(Icons.open_in_new_rounded, size: 18, color: p.textSecondary),
                      ),
                      IconButton(
                        tooltip: i18n.t('action.delete', 'حذف'),
                        visualDensity: VisualDensity.compact,
                        onPressed: () => _svc.removeDownload(b.id),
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

  void _openBookOverview(ReadableBook book) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final prog = _svc.progressOf(book.id);
    final pct = (_svc.completionOf(book) * 100).round();
    final hasStarted = prog.lastOpenedMs > 0;
    _svc.prefetchPdf(book);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => ListenableBuilder(
        listenable: _svc,
        builder: (ctx, _) {
          final liveProg = _svc.progressOf(book.id);
          final inList = _svc.isInAnyList(book.id);
          final downloaded = _svc.isDownloaded(book.id);
          final relatedAudio = _svc.relatedAudioSeries(book);
          final byAuthor = _svc.moreByAuthor(book);
          final family = _svc.matnAndShuruh(book);
          final desc = cleanBookDescription(i18n.language.code == 'ar' ? book.descriptionAr : book.descriptionEn);
          // Height follows the content, up to 92% of the screen.
          return ConstrainedBox(
            constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.92),
            child: Container(
              decoration: BoxDecoration(
                color: p.bgSecondary,
                borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
                border: Border(top: BorderSide(color: p.borderSubtle)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const SizedBox(height: 10),
                  Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(
                      color: p.textSecondary.withValues(alpha: 0.35),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            MihrabBookCover(
                              title: book.title,
                              authorShort: book.authorShort,
                              field: book.field,
                              width: 100,
                              height: 138,
                              progress: _svc.completionOf(book),
                              hasAudio: book.hasAudio,
                              downloaded: downloaded,
                              inPlaylist: inList,
                              isFavorite: liveProg.favorite,
                              devVisibility: LibraryService.instance.devIncludeRestricted ? !book.hidden : null,
                            ),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    book.title,
                                    style: mihrabDisplayStyle(ctx, fontSize: 19, color: p.textPrimary),
                                  ),
                                  const SizedBox(height: 4),
                                  Text(
                                    book.author,
                                    style: TextStyle(color: p.accentPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                                  ),
                                  if (book.editor.isNotEmpty || book.edition.isNotEmpty) ...[
                                    const SizedBox(height: 4),
                                    Text(
                                      [
                                        if (book.editor.isNotEmpty) '${i18n.tr('تحقيق', 'Ed.')}: ${book.editor}',
                                        if (book.edition.isNotEmpty) book.edition,
                                      ].join(' • '),
                                      style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                                    ),
                                  ],
                                  const SizedBox(height: 8),
                                  Wrap(
                                    spacing: 6,
                                    runSpacing: 6,
                                    children: [
                                      if (liveProg.pageCount > 0)
                                        _MetaChip(
                                          icon: Icons.menu_book_rounded,
                                          label: '${liveProg.pageCount} ${i18n.tr('صفحة', 'pages')}',
                                        ),
                                      if (book.sizeLabel.isNotEmpty)
                                        _MetaChip(icon: Icons.picture_as_pdf_rounded, label: book.sizeLabel),
                                      if (book.hasAudio)
                                        _MetaChip(
                                          icon: Icons.headphones_rounded,
                                          label: i18n.tr('يدعم السماع', 'Audio ready'),
                                          highlight: true,
                                        ),
                                      if (pct > 0)
                                        _MetaChip(
                                          icon: Icons.check_circle_outline_rounded,
                                          label: '$pct%',
                                          highlight: true,
                                        ),
                                    ],
                                  ),
                                ],
                              ),
                            ),
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: i18n.tr('المفضلة', 'Favorite'),
                                  onPressed: () => _svc.toggleFavorite(book.id),
                                  icon: Icon(
                                    liveProg.favorite ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                                    color: liveProg.favorite ? const Color(0xFFE57373) : p.textSecondary,
                                  ),
                                ),
                                ListenableBuilder(
                                  listenable: FawaidService.instance,
                                  builder: (_, _) {
                                    final n = FawaidService.instance.countFor(kFaidahBook, book.id);
                                    return IconButton(
                                      visualDensity: VisualDensity.compact,
                                      tooltip: i18n.tr('الفوائد', 'Notes'),
                                      onPressed: () => _openBookFawaid(book),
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
                                  visualDensity: VisualDensity.compact,
                                  tooltip: i18n.tr('إضافة إلى قائمة', 'Add to list'),
                                  onPressed: () => _openAddToListSheet(book),
                                  icon: Icon(
                                    inList ? Icons.bookmark_rounded : Icons.bookmark_border_rounded,
                                    color: inList ? p.accentPrimary : p.textSecondary,
                                  ),
                                ),
                                IconButton(
                                  visualDensity: VisualDensity.compact,
                                  tooltip: downloaded ? i18n.tr('حذف من التنزيلات', 'Remove download') : i18n.tr('تنزيل محلي', 'Download offline'),
                                  onPressed: () async {
                                    if (downloaded) {
                                      await _svc.removeDownload(book.id);
                                      if (ctx.mounted) {
                                        showMihrabFeedback(ctx, i18n.tr('أُزيل من التنزيلات.', 'Removed from downloads.'));
                                      }
                                    } else {
                                      await _svc.downloadBook(book);
                                      if (ctx.mounted) {
                                        showMihrabFeedback(ctx, i18n.tr('حُفظ الكتاب في التنزيلات المحلية.', 'Book saved offline.'));
                                      }
                                    }
                                  },
                                  icon: Icon(
                                    downloaded ? Icons.download_done_rounded : Icons.download_outlined,
                                    color: downloaded ? p.accentPrimary : p.textSecondary,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        if (desc.isNotEmpty) _ExpandableText(text: desc),
                        if (hasStarted && liveProg.pageCount > 0) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: ClipRRect(
                                  borderRadius: BorderRadius.circular(99),
                                  child: LinearProgressIndicator(
                                    value: _svc.completionOf(book),
                                    minHeight: 5,
                                    backgroundColor: p.borderSubtle,
                                    color: p.accentPrimary,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Text(
                                '${i18n.tr('توقفت عند صفحة', 'Stopped at page')} ${liveProg.pageIndex + 1} / ${liveProg.pageCount}',
                                style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: MihrabPrimaryButton(
                                label: hasStarted
                                    ? i18n.tr('أكمل القراءة', 'Continue Reading')
                                    : i18n.tr('ابدأ القراءة', 'Start Reading'),
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  _openReader(book);
                                },
                              ),
                            ),
                            if (book.hasAudio) ...[
                              const SizedBox(width: 10),
                              MihrabSecondaryButton(
                                label: i18n.tr('سماع', 'Listen'),
                                height: 46,
                                radius: 14,
                                onPressed: () {
                                  Navigator.pop(ctx);
                                  final matched = _svc.findMatchingAudioSeries(book);
                                  if (matched != null && matched.chapters.isNotEmpty) {
                                    LibraryService.instance.open(matched, 0);
                                  } else {
                                    showMihrabFeedback(
                                      context,
                                      i18n.tr('يمكنك القراءة مع فتح شريط الصوت داخل القارئ.', 'Open the reader to read alongside audio.'),
                                    );
                                  }
                                  _openReader(book, startAudio: true);
                                },
                              ),
                            ],
                          ],
                        ),
                        if (book.toc.isNotEmpty && !isTafsirBook(book) && !isOpenItiBook(book)) ...[
                          const SizedBox(height: 20),
                          Text(
                            i18n.tr('فهرس الكتاب', 'Table of Contents'),
                            style: TextStyle(color: p.accentPrimary, fontSize: 14.5, fontWeight: FontWeight.w700),
                          ),
                          const SizedBox(height: 8),
                          Container(
                            decoration: BoxDecoration(
                              color: p.bgPrimary.withValues(alpha: 0.35),
                              borderRadius: BorderRadius.circular(14),
                              border: Border.all(color: p.borderSubtle),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: Column(
                              children: [
                                for (var i = 0; i < book.toc.length; i++) ...[
                                  if (i > 0) Divider(height: 1, color: p.borderSubtle),
                                  InkWell(
                                    onTap: () {
                                      Navigator.pop(ctx);
                                      _openReader(book, pageIndex: book.toc[i].pageIndex);
                                    },
                                    child: Padding(
                                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
                                      child: Row(
                                        children: [
                                          Container(
                                            // Same width for all, fitted to the longest page number.
                                            width: () {
                                              final d = book.toc.fold<int>(1, (m, e) => '${e.pageIndex + 1}'.length > m ? '${e.pageIndex + 1}'.length : m);
                                              final w = 14.0 + d * 7.5;
                                              return w < 28 ? 28.0 : w;
                                            }(),
                                            height: 26,
                                            decoration: BoxDecoration(
                                              color: (hasStarted && liveProg.pageIndex == book.toc[i].pageIndex)
                                                  ? p.accentPrimary
                                                  : p.accentPrimary.withValues(alpha: 0.12),
                                              borderRadius: BorderRadius.circular(8),
                                            ),
                                            alignment: Alignment.center,
                                            child: Text(
                                              '${book.toc[i].pageIndex + 1}',
                                              style: TextStyle(
                                                color: (hasStarted && liveProg.pageIndex == book.toc[i].pageIndex)
                                                    ? p.onAccent
                                                    : p.accentPrimary,
                                                fontSize: 11.5,
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                          ),
                                          const SizedBox(width: 11),
                                          Expanded(
                                            child: Text(
                                              book.toc[i].title,
                                              style: TextStyle(
                                                color: p.textPrimary,
                                                fontSize: 13.6,
                                                fontWeight: (hasStarted && liveProg.pageIndex == book.toc[i].pageIndex)
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                              ),
                                            ),
                                          ),
                                          Icon(Icons.chevron_right_rounded, size: 18, color: p.textSecondary),
                                        ],
                                      ),
                                    ),
                                  ),
                                ],
                              ],
                            ),
                          ),
                        ],
                        _SheetSection(
                          title: i18n.tr('عن الكتاب', 'About'),
                          child: Column(
                            children: [
                              _InfoRow(label: i18n.tr('المؤلف', 'Author'), value: book.author),
                              _InfoRow(label: i18n.tr('الفن', 'Field'), value: i18n.language.code == 'ar' ? book.fieldLabelAr : book.fieldLabelEn),
                              if (book.editor.isNotEmpty) _InfoRow(label: i18n.tr('التحقيق', 'Editor'), value: book.editor),
                              if (book.edition.isNotEmpty) _InfoRow(label: i18n.tr('الطبعة', 'Edition'), value: book.edition),
                              if (liveProg.pageCount > 0) _InfoRow(label: i18n.tr('الصفحات', 'Pages'), value: '${liveProg.pageCount}'),
                              _InfoRow(label: i18n.tr('المصدر', 'Source'), value: switch (book.publisher) {
                                'IslamHouse' => i18n.tr('دار الإسلام (IslamHouse)', 'IslamHouse'),
                                kSourceOpenIti => i18n.tr('OpenITI — نص تراثي رقمي (CC BY-NC-SA)', 'OpenITI (CC BY-NC-SA)'),
                                kSourceQuranpedia => i18n.tr('الموسوعة القرآنية Quranpedia — مركز أصول', 'Quranpedia (Osoul Center)'),
                                _ => book.publisher,
                              }),
                            ],
                          ),
                        ),
                        if (relatedAudio.isNotEmpty)
                          _SheetSection(
                            title: i18n.tr('شروح صوتية', 'Audio explanations'),
                            child: Column(
                              children: [
                                for (final s in relatedAudio.take(3)) _audioTile(ctx, s),
                                if (relatedAudio.length > 3)
                                  Align(
                                    alignment: AlignmentDirectional.centerStart,
                                    child: TextButton(
                                      onPressed: () => _openAllAudio(book, relatedAudio),
                                      child: Text('${i18n.tr('عرض الكل', 'Show all')} (${relatedAudio.length})'),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        if (family.isNotEmpty)
                          _SheetSection(
                            title: i18n.tr('المتن وشروحه', 'Matn and commentaries'),
                            child: _BookStrip(books: family, onTap: (b) { Navigator.pop(ctx); _openBookOverview(b); }),
                          ),
                        if (byAuthor.isNotEmpty)
                          _SheetSection(
                            title: i18n.tr('للمؤلف أيضًا', 'More by this author'),
                            child: _BookStrip(books: byAuthor, onTap: (b) { Navigator.pop(ctx); _openBookOverview(b); }),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _audioTile(BuildContext ctx, LibrarySeries s) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return ListTile(
      dense: true,
      contentPadding: EdgeInsets.zero,
      leading: Icon(Icons.headphones_rounded, color: p.accentPrimary),
      title: Text(s.displayTitle, style: TextStyle(color: p.textPrimary, fontSize: 13.4)),
      subtitle: Text(
        [if (s.authorName.isNotEmpty) s.authorName, '${s.chapters.length} ${i18n.tr('درس', 'lessons')}'].join(' • '),
        style: TextStyle(color: p.textSecondary, fontSize: 11.5),
      ),
      onTap: () {
        Navigator.pop(ctx);
        if (s.chapters.isNotEmpty) LibraryService.instance.open(s, 0);
      },
    );
  }

  void _openAllAudio(ReadableBook book, List<LibrarySeries> all) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.bgSecondary,
      builder: (ctx) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.8),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 24),
          children: [
            Text('${i18n.tr('شروح صوتية', 'Audio explanations')}: ${book.title}',
                style: TextStyle(color: p.accentPrimary, fontSize: 15, fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final s in all) _audioTile(ctx, s),
          ],
        ),
      ),
    );
  }

  Widget _buildShelfBookCard(ReadableBook book) {
    final p = MihrabPalette.of(context);
    final prog = _svc.progressOf(book.id);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => _openBookOverview(book),
      child: SizedBox(
        width: 122,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            MihrabBookCover(
              title: book.title,
              authorShort: book.authorShort,
              field: book.field,
              width: 122,
              height: 162,
              progress: _svc.completionOf(book),
              hasAudio: book.hasAudio,
              downloaded: _svc.isDownloaded(book.id),
              inPlaylist: _svc.isInAnyList(book.id),
              isFavorite: prog.favorite,
              devVisibility: LibraryService.instance.devIncludeRestricted ? !book.hidden : null,
            ),
            const SizedBox(height: 7),
            Text(
              book.title,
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
              book.authorShort,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.textSecondary, fontSize: 10.8),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildGridBookCard(ReadableBook book, {VoidCallback? onRemoveFromList}) {
    final p = MihrabPalette.of(context);
    final prog = _svc.progressOf(book.id);
    return LayoutBuilder(
      builder: (_, box) {
        final w = box.maxWidth;
        final coverH = (w * 1.26).clamp(110.0, 205.0);
        Widget cover = MihrabBookCover(
          title: book.title,
          authorShort: book.authorShort,
          field: book.field,
          width: w,
          height: coverH,
          progress: _svc.completionOf(book),
          hasAudio: book.hasAudio,
          downloaded: _svc.isDownloaded(book.id),
          inPlaylist: _svc.isInAnyList(book.id),
          isFavorite: prog.favorite,
          devVisibility: LibraryService.instance.devIncludeRestricted ? !book.hidden : null,
        );
        if (onRemoveFromList != null) {
          cover = Stack(
            children: [
              cover,
              PositionedDirectional(
                top: 6,
                start: 6,
                child: Material(
                  color: Colors.black.withValues(alpha: 0.56),
                  shape: const CircleBorder(),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: onRemoveFromList,
                    child: const Padding(
                      padding: EdgeInsets.all(5),
                      child: Icon(Icons.close_rounded, size: 14, color: Colors.white),
                    ),
                  ),
                ),
              ),
            ],
          );
        }
        return InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => _openBookOverview(book),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(child: cover),
              const SizedBox(height: 6),
              Text(
                book.title,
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
                book.authorShort,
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

  @override
  Widget build(BuildContext context) {
    final Widget body;
    if (_subPage == _BooksSubPage.lists) {
      body = _buildListsSubPage(context);
    } else if (_subPage == _BooksSubPage.listDetail) {
      body = _buildListDetailSubPage(context);
    } else if (_subPage == _BooksSubPage.notes) {
      body = FawaidSection(kind: kFaidahBook, onBack: () => setState(() => _subPage = _BooksSubPage.home));
    } else if (_subPage == _BooksSubPage.downloads) {
      body = _buildDownloadsSubPage(context);
    } else {
      body = _buildHomeView(context);
    }

    return PopScope(
      canPop: _subPage == _BooksSubPage.home,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && _subPage != _BooksSubPage.home) {
          _handleSubPageBack();
        }
      },
      child: body,
    );
  }

  Widget _buildHomeView(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final width = MediaQuery.sizeOf(context).width;
    final cols = libraryResponsiveGridColumns(width);
    final bottomPad = MediaQuery.paddingOf(context).bottom + 36;
    final all = _svc.booksForSection(widget.section);
    final cont = _svc.continueReading(section: widget.section);

    final normQ = normalizeArabicSearch(_query);
    final filtered = all.where((b) {
      if (_onlyFavorites && !_svc.progressOf(b.id).favorite) return false;
      if (_selectedField != null && b.field != _selectedField) return false;
      if (normQ.isEmpty) return true;
      if (normalizeArabicSearch(b.title).contains(normQ)) return true;
      if (normalizeArabicSearch(b.author).contains(normQ)) return true;
      return b.toc.any((t) => normalizeArabicSearch(t.title).contains(normQ));
    }).toList();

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
                      Text(
                        i18n.tr('المكتبة العلمية', 'Knowledge Library'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: mihrabDisplayStyle(context, fontSize: 20, color: p.textPrimary),
                      ),
                      Wrap(
                        spacing: 5,
                        runSpacing: 5,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          LibraryHeaderPillButton(
                            icon: Icons.bookmark_rounded,
                            label: i18n.tr('القوائم', 'Lists'),
                            count: _svc.listsCount,
                            onTap: _openListsHub,
                          ),
                          LibraryHeaderPillButton(
                            icon: Icons.edit_note_rounded,
                            label: i18n.tr('الفوائد', 'Notes'),
                            count: FawaidService.instance.countKind(kFaidahBook),
                            onTap: _openNotesHub,
                          ),
                          LibraryHeaderPillButton(
                            icon: Icons.download_done_rounded,
                            label: i18n.tr('التنزيلات', 'Offline'),
                            count: _svc.downloadsCount,
                            onTap: _openDownloadsHub,
                          ),
                          IconButton(
                            tooltip: i18n.tr('تحديث فهرس الكتب', 'Refresh books catalog'),
                            visualDensity: VisualDensity.compact,
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            padding: EdgeInsets.zero,
                            onPressed: () async {
                              showMihrabFeedback(context, i18n.tr('جارٍ تحديث فهرس الكتب…', 'Refreshing the books catalog…'));
                              final count = await _svc.refreshCatalog();
                              if (!context.mounted) return;
                              showMihrabFeedback(
                                context,
                                count == null
                                    ? i18n.tr('تعذّر تحميل الفهرس، تحقق من الاتصال وأعد المحاولة.', 'Could not load the catalog. Check your connection and try again.')
                                    : i18n.tf('حُدّث الفهرس: {count} كتابًا.', 'Catalog updated: {count} books.', {'count': count}),
                              );
                            },
                            icon: Icon(Icons.refresh_rounded, size: 19, color: p.textSecondary),
                          ),
                        ],
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  widget.modeSwitcher,
                  const SizedBox(height: 10),

                  // Unified Search bar (exact same widget as Audio Lessons)
                  LibrarySearchBar(
                    controller: _searchCtrl,
                    hint: i18n.tr('ابحث في الكتب والمتون والمؤلفين…', 'Search books, mutun, or authors…'),
                    hasValue: _query.isNotEmpty,
                    onChanged: (v) => setState(() => _query = v),
                    onClear: () {
                      _searchCtrl.clear();
                      setState(() => _query = '');
                    },
                  ),
                  const SizedBox(height: 10),

                  // Unified Filter Chips (exact same widget as Audio Lessons)
                  SizedBox(
                    height: 36,
                    child: ListView(
                      scrollDirection: Axis.horizontal,
                      children: [
                        LibraryFilterPill(
                          label: i18n.tr('الكل', 'All'),
                          selected: _selectedField == null && !_onlyFavorites,
                          onTap: () => setState(() {
                            _selectedField = null;
                            _onlyFavorites = false;
                          }),
                        ),
                        const SizedBox(width: 6),
                        LibraryFilterPill(
                          icon: Icons.favorite_rounded,
                          label: i18n.tr('المفضلة', 'Favorites'),
                          count: _svc.favoritesCount,
                          selected: _onlyFavorites,
                          onTap: () => setState(() {
                            _onlyFavorites = !_onlyFavorites;
                            if (_onlyFavorites) _selectedField = null;
                          }),
                        ),
                        for (final cat in kBookCategories) ...[
                          const SizedBox(width: 6),
                          LibraryFilterPill(
                            label: i18n.language.code == 'ar' ? cat.ar : cat.en,
                            selected: _selectedField == cat.id,
                            onTap: () => setState(() {
                              _selectedField = _selectedField == cat.id ? null : cat.id;
                              if (_selectedField != null) _onlyFavorites = false;
                            }),
                          ),
                        ],
                        const SizedBox(width: 6),
                        LibraryFilterPill(
                          icon: Icons.add_rounded,
                          label: i18n.tr('قائمة جديدة', 'New list'),
                          selected: false,
                          onTap: () async {
                            final name = await _showListNameDialog();
                            if (name != null && name.isNotEmpty) {
                              _svc.createList(name);
                              if (context.mounted) {
                                showMihrabFeedback(context, i18n.tParams('booksshelfview.ListNameCreated91e9985', {'name': '${name}'}, 'أُنشئت القائمة «{name}».', 'List "{name}" created.'));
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

        // Either Filtered Grid OR Categorized Horizontal Shelves (matching Audio Library 1:1)
        if (_filtering) ...[
          if (filtered.isEmpty)
            SliverFillRemaining(
              hasScrollBody: false,
              child: Center(
                child: Padding(
                  padding: const EdgeInsets.all(28),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _onlyFavorites ? Icons.favorite_border_rounded : Icons.search_off_rounded,
                        size: 40,
                        color: p.textSecondary,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _onlyFavorites
                            ? i18n.tr('لم تُضف كتبًا للمفضلة بعد.', 'No favorite books yet.')
                            : i18n.tr('لا توجد نتائج مطابقة لبحثك.', 'No matching books found.'),
                        textAlign: TextAlign.center,
                        style: TextStyle(color: p.textSecondary, fontSize: 14),
                      ),
                      const SizedBox(height: 12),
                      MihrabSecondaryButton(
                        label: i18n.tr('مسح التصفية', 'Clear filter'),
                        height: 36,
                        onPressed: _clearFilters,
                      ),
                    ],
                  ),
                ),
              ),
            )
          else ...[
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
              sliver: SliverToBoxAdapter(
                child: Row(
                  children: [
                    Text(
                      i18n.tr('الكتب والمتون', 'Books & Mutun'),
                      style: mihrabDisplayStyle(context, fontSize: 16.5, color: p.textPrimary),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      '(${formatBooksCount(context, filtered.length)})',
                      style: TextStyle(color: p.textSecondary, fontSize: 12.5),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _clearFilters,
                      child: Text(i18n.tr('مسح', 'Clear'), style: TextStyle(color: p.accentPrimary, fontSize: 12.5)),
                    ),
                  ],
                ),
              ),
            ),
            SliverPadding(
              padding: EdgeInsets.fromLTRB(16, 0, 16, bottomPad),
              sliver: SliverGrid.builder(
                itemCount: filtered.length,
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: cols,
                  mainAxisSpacing: 14,
                  crossAxisSpacing: 12,
                  childAspectRatio: 0.61,
                ),
                itemBuilder: (_, i) => _buildGridBookCard(filtered[i]),
              ),
            ),
          ],
        ] else ...[
          // Continue Reading Strip
          if (cont.isNotEmpty)
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      i18n.tr('أكمل القراءة', 'Continue Reading'),
                      style: mihrabDisplayStyle(context, fontSize: 17, color: p.textPrimary),
                    ),
                    const SizedBox(height: 8),
                    SizedBox(
                      height: 82,
                      child: ListView.separated(
                        scrollDirection: Axis.horizontal,
                        itemCount: cont.length,
                        separatorBuilder: (_, _) => const SizedBox(width: 10),
                        itemBuilder: (ctx, i) {
                          final b = cont[i];
                          final prog = _svc.progressOf(b.id);
                          final pct = (_svc.completionOf(b) * 100).round();
                          final chTitle = '${i18n.tr('صفحة', 'Page')} ${prog.pageIndex + 1} • ${b.headingForPage(prog.pageIndex)}';
                          return InkWell(
                            borderRadius: BorderRadius.circular(14),
                            onTap: () => _openReader(b),
                            child: Container(
                              width: 245,
                              padding: const EdgeInsets.all(11),
                              decoration: BoxDecoration(
                                color: p.bgSecondary,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(color: p.borderSubtle),
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(
                                        child: Text(
                                          b.title,
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
                                        ),
                                      ),
                                      Text('$pct%', style: TextStyle(color: p.accentPrimary, fontSize: 11.5, fontWeight: FontWeight.w700)),
                                    ],
                                  ),
                                  Text(
                                    chTitle,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                                  ),
                                  ClipRRect(
                                    borderRadius: BorderRadius.circular(99),
                                    child: LinearProgressIndicator(
                                      value: _svc.completionOf(b),
                                      minHeight: 3.5,
                                      color: p.accentPrimary,
                                      backgroundColor: p.bgPrimary,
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

          // Categorized Horizontal Shelves (each framed in a clean surface panel matching Audio Library)
          for (final cat in kBookCategories)
            ...() {
              final catBooks = all.where((b) => b.field == cat.id).toList();
              if (catBooks.isEmpty) return const <Widget>[];
              return [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
                  sliver: SliverToBoxAdapter(
                    child: MihrabCardPanel(
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      radius: 20,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          LibrarySectionHeader(
                            title: i18n.language.code == 'ar' ? cat.ar : cat.en,
                            actionLabel: i18n.tr('عرض الكل', 'See all'),
                            onAction: () => setState(() => _selectedField = cat.id),
                          ),
                          const SizedBox(height: 12),
                          SizedBox(
                            height: 224,
                            child: ListView.separated(
                              scrollDirection: Axis.horizontal,
                              padding: const EdgeInsets.symmetric(horizontal: 14),
                              itemCount: catBooks.length,
                              separatorBuilder: (_, _) => const SizedBox(width: 12),
                              itemBuilder: (_, i) => _buildShelfBookCard(catBooks[i]),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ];
            }(),

          SliverToBoxAdapter(
            child: SizedBox(height: MediaQuery.paddingOf(context).bottom + 32),
          ),
        ],
      ],
    );
  }
}

class _MetaChip extends StatelessWidget {
  const _MetaChip({required this.icon, required this.label, this.highlight = false});
  final IconData icon;
  final String label;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: highlight ? p.accentPrimary.withValues(alpha: 0.14) : p.bgPrimary.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: highlight ? p.accentPrimary.withValues(alpha: 0.45) : p.borderSubtle),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12.5, color: highlight ? p.accentPrimary : p.textSecondary),
          const SizedBox(width: 4),
          Text(
            label,
            style: TextStyle(
              color: highlight ? p.accentPrimary : p.textSecondary,
              fontSize: 11.2,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// Tidies an IslamHouse description: joins lines broken mid-sentence, drops footnote digits glued to
/// words, and squeezes repeated spaces. Real paragraph breaks (blank lines) are kept.
String cleanBookDescription(String raw) {
  var s = raw.replaceAll('\r', '').replaceAll(RegExp(r'<[^>]+>'), ' ').replaceAll('&nbsp;', ' ');
  s = s.replaceAllMapped(RegExp(r'([ء-ي])[0-9٠-٩]{1,2}(?=[\s،.:؛)]|$)'), (m) => m[1]!);
  final paras = s.split(RegExp(r'\n\s*\n'));
  final out = <String>[];
  for (final p in paras) {
    final buf = StringBuffer();
    for (final line in p.split('\n')) {
      final t = line.trim();
      if (t.isEmpty) continue;
      if (buf.isEmpty) {
        buf.write(t);
      } else {
        final prev = buf.toString();
        final ends = RegExp(r'[.!؟?:]$').hasMatch(prev);
        buf.write(ends ? '\n$t' : ' $t');
      }
    }
    final para = buf.toString().replaceAll(RegExp(r'[ \t]{2,}'), ' ').trim();
    if (para.isNotEmpty) out.add(para);
  }
  return out.join('\n\n');
}

class _ExpandableText extends StatefulWidget {
  const _ExpandableText({required this.text});
  final String text;
  @override
  State<_ExpandableText> createState() => _ExpandableTextState();
}

class _ExpandableTextState extends State<_ExpandableText> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final long = widget.text.length > 320;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          widget.text,
          maxLines: (_open || !long) ? null : 5,
          overflow: (_open || !long) ? TextOverflow.visible : TextOverflow.ellipsis,
          style: TextStyle(color: p.textSecondary, fontSize: 13.4, height: 1.65),
        ),
        if (long)
          GestureDetector(
            onTap: () => setState(() => _open = !_open),
            child: Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                _open ? i18n.tr('أقل', 'Less') : i18n.tr('المزيد', 'More'),
                style: TextStyle(color: p.accentPrimary, fontSize: 12.5, fontWeight: FontWeight.w700),
              ),
            ),
          ),
      ],
    );
  }
}

class _SheetSection extends StatelessWidget {
  const _SheetSection({required this.title, required this.child});
  final String title;
  final Widget child;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(top: 20),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title, style: TextStyle(color: p.accentPrimary, fontSize: 14.5, fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});
  final String label;
  final String value;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    if (value.trim().isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(width: 74, child: Text(label, style: TextStyle(color: p.textSecondary, fontSize: 12.5))),
          Expanded(child: Text(value, style: TextStyle(color: p.textPrimary, fontSize: 13, fontWeight: FontWeight.w500))),
        ],
      ),
    );
  }
}

class _BookStrip extends StatelessWidget {
  const _BookStrip({required this.books, required this.onTap});
  final List<ReadableBook> books;
  final void Function(ReadableBook) onTap;
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return SizedBox(
      height: 168,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        itemCount: books.length,
        separatorBuilder: (_, _) => const SizedBox(width: 10),
        itemBuilder: (_, i) {
          final b = books[i];
          return GestureDetector(
            onTap: () => onTap(b),
            child: SizedBox(
              width: 84,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  MihrabBookCover(title: b.title, authorShort: b.authorShort, field: b.field, width: 84, height: 116),
                  const SizedBox(height: 5),
                  Text(b.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textPrimary, fontSize: 11)),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

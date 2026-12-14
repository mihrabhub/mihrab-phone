// Custom Playlists ("قوائم السماع") bottom sheets & dialogs:
// - Bookmark button opens `showAddToPlaylistSheet` to add/remove either a FULL BOOK or an INDIVIDUAL CHAPTER
//   to any custom playlist, or create a brand-new playlist inline.
// - Also provides create / rename playlist dialogs.
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import 'library_service.dart';

LibraryService get _lib => LibraryService.instance;

/// Opens a clean bottom sheet to add/remove a full book ([chapterIndex] == null)
/// OR an individual audio lesson ([chapterIndex] != null) to/from custom playlists.
Future<void> showAddToPlaylistSheet(
  BuildContext context, {
  required LibrarySeries series,
  int? chapterIndex,
}) async {
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _AddToPlaylistSheet(series: series, chapterIndex: chapterIndex),
  );
}

class _AddToPlaylistSheet extends StatefulWidget {
  const _AddToPlaylistSheet({required this.series, this.chapterIndex});
  final LibrarySeries series;
  final int? chapterIndex;

  @override
  State<_AddToPlaylistSheet> createState() => _AddToPlaylistSheetState();
}

class _AddToPlaylistSheetState extends State<_AddToPlaylistSheet> {
  final TextEditingController _newCtrl = TextEditingController();
  bool _creating = false;

  @override
  void dispose() {
    _newCtrl.dispose();
    super.dispose();
  }

  Future<void> _createAndAdd() async {
    final name = _newCtrl.text.trim();
    if (name.isEmpty) return;
    final i18n = MihrabI18n.of(context);
    final pid = await _lib.createPlaylist(name);
    if (pid != null) {
      if (widget.chapterIndex == null) {
        await _lib.togglePlaylistSeries(pid, widget.series.id);
      } else {
        await _lib.togglePlaylistChapter(pid, widget.series.id, widget.chapterIndex!);
      }
      _newCtrl.clear();
      setState(() => _creating = false);
      if (mounted) {
        showMihrabFeedback(
          context,
          i18n.tParams('playlistsheets.CreatedNameAndAddedItemd3005a3', {'name': '${name}'}, 'أُنشئت القائمة «{name}» وأُضيف العنصر إليها.', 'Created "{name}" and added item.'),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final isChapter = widget.chapterIndex != null;
    final itemLabel = isChapter
        ? widget.series.chapters[widget.chapterIndex!].title
        : widget.series.displayTitle;

    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.78),
        decoration: BoxDecoration(
          color: p.bgSurfaceElevated,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          border: Border(top: BorderSide(color: p.borderStrong)),
        ),
        child: SafeArea(
          top: false,
          child: ListenableBuilder(
            listenable: _lib,
            builder: (ctx, _) {
              final lists = _lib.playlists;
              return Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(top: 10, bottom: 8),
                      decoration: BoxDecoration(
                        color: p.borderStrong,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 4, 14, 10),
                    child: Row(
                      children: [
                        Icon(
                          isChapter ? Icons.audiotrack_rounded : Icons.menu_book_rounded,
                          size: 20,
                          color: p.accentPrimary,
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                isChapter
                                    ? i18n.tr('إضافة مقطع إلى قائمة سماع', 'Add lesson to playlist')
                                    : i18n.tr('إضافة كتاب كامل إلى قائمة سماع', 'Add full book to playlist'),
                                style: mihrabDisplayStyle(ctx, fontSize: 16.5, color: p.textPrimary),
                              ),
                              Text(
                                itemLabel,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(color: p.textSecondary, fontSize: 11.8),
                              ),
                            ],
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
                  if (_creating || lists.isEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                      child: Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _newCtrl,
                              autofocus: _creating,
                              style: TextStyle(color: p.textPrimary, fontSize: 13.5),
                              onSubmitted: (_) => _createAndAdd(),
                              decoration: InputDecoration(
                                hintText: i18n.tr('اسم القائمة الجديدة (مثل: دروس الفجر)…', 'New playlist name…'),
                                hintStyle: TextStyle(color: p.textSecondary, fontSize: 12.5),
                                isDense: true,
                                filled: true,
                                fillColor: p.bgSecondary,
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(12),
                                  borderSide: BorderSide(color: p.borderSubtle),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          FilledButton(
                            style: FilledButton.styleFrom(
                              backgroundColor: p.accentPrimary,
                              foregroundColor: p.onAccent,
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            onPressed: _createAndAdd,
                            child: Text(i18n.tr('إنشاء', 'Create')),
                          ),
                        ],
                      ),
                    )
                  else
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 10, 16, 4),
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: p.accentPrimary,
                          side: BorderSide(color: p.accentPrimary.withValues(alpha: 0.45)),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: () => setState(() => _creating = true),
                        icon: const Icon(Icons.add_rounded, size: 18),
                        label: Text(i18n.tr('إنشاء قائمة سماع جديدة', 'Create new playlist')),
                      ),
                    ),
                  if (lists.isNotEmpty)
                    Flexible(
                      child: ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.fromLTRB(14, 8, 14, 16),
                        itemCount: lists.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 6),
                        itemBuilder: (_, idx) {
                          final pl = lists[idx];
                          final has = isChapter
                              ? pl.containsChapter(widget.series.id, widget.chapterIndex!)
                              : pl.containsSeries(widget.series.id);
                          return Material(
                            color: has ? p.accentPrimary.withValues(alpha: 0.12) : p.bgSecondary.withValues(alpha: 0.65),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14),
                              side: BorderSide(color: has ? p.accentPrimary : p.borderSubtle),
                            ),
                            clipBehavior: Clip.antiAlias,
                            child: ListTile(
                              dense: true,
                              leading: Icon(
                                has ? Icons.bookmark_added_rounded : Icons.bookmark_border_rounded,
                                color: has ? p.accentPrimary : p.textSecondary,
                              ),
                              title: Text(
                                pl.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: p.textPrimary,
                                  fontWeight: has ? FontWeight.w700 : FontWeight.w600,
                                  fontSize: 13.5,
                                ),
                              ),
                              subtitle: Text(
                                i18n.tParams('playlistsheets.ArgBooksArgClips001f96e', {'arg1': '${pl.bookItems.length}', 'arg2': '${pl.chapterItems.length}'}, '{arg1} كتب · {arg2} مقاطع', '{arg1} books · {arg2} clips'),
                                style: TextStyle(color: p.textSecondary, fontSize: 11.4),
                              ),
                              trailing: Icon(
                                has ? Icons.check_circle_rounded : Icons.add_circle_outline_rounded,
                                color: has ? p.accentPrimary : p.textSecondary,
                                size: 21,
                              ),
                              onTap: () async {
                                if (isChapter) {
                                  await _lib.togglePlaylistChapter(pl.id, widget.series.id, widget.chapterIndex!);
                                } else {
                                  await _lib.togglePlaylistSeries(pl.id, widget.series.id);
                                }
                              },
                            ),
                          );
                        },
                      ),
                    ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Dialog to create or rename a custom playlist.
Future<String?> showPlaylistNameDialog(
  BuildContext context, {
  String? initialName,
}) {
  final p = MihrabPalette.of(context);
  final i18n = MihrabI18n.of(context);
  final ctrl = TextEditingController(text: initialName ?? '');
  final isRename = initialName != null;

  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: p.bgSurfaceElevated,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(color: p.borderStrong),
      ),
      title: Text(
        isRename ? i18n.tr('إعادة تسمية القائمة', 'Rename playlist') : i18n.tr('قائمة سماع جديدة', 'New playlist'),
        style: mihrabDisplayStyle(ctx, fontSize: 17.5, color: p.accentPrimary),
      ),
      content: TextField(
        controller: ctrl,
        autofocus: true,
        style: TextStyle(color: p.textPrimary, fontSize: 14),
        onSubmitted: (v) {
          if (v.trim().isNotEmpty) Navigator.pop(ctx, v.trim());
        },
        decoration: InputDecoration(
          hintText: i18n.tr('مثال: شروح العقيدة، دروس الطريق…', 'e.g. Morning commute, Aqeedah…'),
          hintStyle: TextStyle(color: p.textSecondary),
          filled: true,
          fillColor: p.bgSecondary,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: BorderSide(color: p.borderSubtle),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: Text(i18n.t('action.cancel', 'إلغاء'), style: TextStyle(color: p.textSecondary)),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: p.accentPrimary, foregroundColor: p.onAccent),
          onPressed: () {
            final name = ctrl.text.trim();
            if (name.isNotEmpty) Navigator.pop(ctx, name);
          },
          child: Text(isRename ? i18n.t('action.save', 'حفظ') : i18n.tr('إنشاء', 'Create')),
        ),
      ],
    ),
  );
}

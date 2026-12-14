// Persistent global audio mini-player (visible across all tabs) & elevated full audiobook player sheet.
// Uses LibraryService.positionNotifier (ValueNotifier) so high-frequency progress updates repaint
// ONLY the thin progress bar / slider & timer without rebuilding surrounding screens.
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../fawaid/fawaid_editor.dart';
import '../fawaid/fawaid_pages.dart';
import '../fawaid/fawaid_service.dart';
import 'book_cover.dart';
import 'library_formatting.dart';
import 'library_service.dart';
import 'playlist_sheets.dart';

LibraryService get _lib => LibraryService.instance;

/// Compact global mini-player anchored above the bottom nav (phone) or floating dock (wide).
/// Automatically hides when nothing is loaded.
class GlobalAudioMiniPlayer extends StatelessWidget {
  const GlobalAudioMiniPlayer({
    super.key,
    this.onNavigateToSeries,
    this.onNavigateToScholar,
  });

  final ValueChanged<int>? onNavigateToSeries;
  final ValueChanged<int>? onNavigateToScholar;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: _lib,
      builder: (context, _) {
        final s = _lib.playing;
        if (s == null) return const SizedBox.shrink();
        final ch = s.chapters[_lib.chapter];
        final p = MihrabPalette.of(context);
        final perf = MihrabPerfConfig.of(context);
        final i18n = MihrabI18n.of(context);
        final sch = _lib.scholar(s.authorId);
        final offline = _lib.isDownloaded(s.id, _lib.chapter);

        return RepaintBoundary(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 680),
            child: Material(
              color: p.bgSurfaceElevated,
              elevation: perf.isEco ? 0 : 8,
              shadowColor: Colors.black.withValues(alpha: p.isDark ? 0.55 : 0.22),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: p.borderStrong, width: 1),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () => showFullAudioPlayerSheet(
                  context,
                  onNavigateToSeries: onNavigateToSeries,
                  onNavigateToScholar: onNavigateToScholar,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    // Isolated high-frequency progress hairline — zero parent rebuilds!
                    ValueListenableBuilder<PlaybackPosition>(
                      valueListenable: _lib.positionNotifier,
                      builder: (_, pos, _) => SizedBox(
                        height: 3,
                        child: pos.preparing || pos.retrying
                            ? LinearProgressIndicator(
                                backgroundColor: p.borderSubtle,
                                valueColor: AlwaysStoppedAnimation(p.accentPrimary),
                              )
                            : LinearProgressIndicator(
                                value: pos.fraction,
                                backgroundColor: p.borderSubtle,
                                valueColor: AlwaysStoppedAnimation(p.accentPrimary),
                              ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
                      child: Row(
                        children: [
                          MihrabBookCover(
                            title: s.displayTitle,
                            authorShort: sch?.short ?? s.authorName,
                            field: s.field,
                            width: 36,
                            height: 46,
                            compact: true,
                            forceFlat: perf.isEco,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  ch.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: p.textPrimary,
                                    fontSize: 13,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    if (offline) ...[
                                      Icon(Icons.offline_pin_rounded, size: 12, color: p.accentPrimary),
                                      const SizedBox(width: 4),
                                    ],
                                    Expanded(
                                      child: ValueListenableBuilder<PlaybackPosition>(
                                        valueListenable: _lib.positionNotifier,
                                        builder: (_, pos, _) {
                                          final String sub;
                                          if (_lib.retrying) {
                                            sub = i18n.tr('جارٍ إعادة الاتصال…', 'Reconnecting…');
                                          } else if (_lib.playError == 'app_offline') {
                                            sub = i18n.tr('الإنترنت معطّل من إعدادات التطبيق', 'Internet disabled in app settings');
                                          } else if (_lib.playError == 'offline') {
                                            sub = i18n.tr('لا يوجد اتصال بالإنترنت — توقّف التشغيل', 'No internet connection — paused');
                                          } else if (_lib.playError != null) {
                                            sub = i18n.tr('انقطع الاتصال — اضغط لإعادة المحاولة', 'Stream interrupted — tap to retry');
                                          } else if (pos.preparing) {
                                            sub = i18n.tr('جارٍ التحميل…', 'Buffering…');
                                          } else if (pos.durationMs > 0) {
                                            sub = '${sch?.short ?? s.authorName} · ${formatClock(pos.positionMs)} / ${formatClock(pos.durationMs)}';
                                          } else {
                                            sub = '${sch?.short ?? s.authorName} · ${s.displayTitle}';
                                          }
                                          return Text(
                                            sub,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: _lib.playError != null ? p.accentPrimary : p.textSecondary,
                                              fontSize: 11.2,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          );
                                        },
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 4),
                          IconButton(
                            tooltip: i18n.tr('رجوع 15 ثانية', 'Rewind 15s'),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _lib.skip(-15),
                            icon: Stack(
                              alignment: Alignment.center,
                              children: [
                                Icon(Icons.replay_rounded, size: 22, color: p.textSecondary),
                                Padding(
                                  padding: const EdgeInsets.only(top: 2.5),
                                  child: Text(
                                    '15',
                                    style: TextStyle(fontSize: 7, fontWeight: FontWeight.w800, color: p.textSecondary),
                                  ),
                                ),
                              ],
                            ),
                          ),
                          Material(
                            color: p.accentPrimary,
                            shape: const CircleBorder(),
                            clipBehavior: Clip.antiAlias,
                            child: InkWell(
                              onTap: () => _lib.toggle(),
                              child: SizedBox(
                                width: 36,
                                height: 36,
                                child: Center(
                                  child: _lib.preparing
                                      ? SizedBox(
                                          width: 16,
                                          height: 16,
                                          child: CircularProgressIndicator(strokeWidth: 2, color: p.onAccent),
                                        )
                                      : Icon(
                                          _lib.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                          size: 21,
                                          color: p.onAccent,
                                        ),
                                ),
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: i18n.t('action.close', 'إغلاق'),
                            visualDensity: VisualDensity.compact,
                            onPressed: () => _lib.close(),
                            icon: Icon(Icons.close_rounded, size: 19, color: p.textSecondary),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Opens the elevated Full Audiobook Player bottom sheet.
Future<void> showFullAudioPlayerSheet(
  BuildContext context, {
  ValueChanged<int>? onNavigateToSeries,
  ValueChanged<int>? onNavigateToScholar,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => _FullAudioPlayerSheet(
      onNavigateToSeries: onNavigateToSeries,
      onNavigateToScholar: onNavigateToScholar,
    ),
  );
}

class _FullAudioPlayerSheet extends StatefulWidget {
  const _FullAudioPlayerSheet({
    this.onNavigateToSeries,
    this.onNavigateToScholar,
  });

  final ValueChanged<int>? onNavigateToSeries;
  final ValueChanged<int>? onNavigateToScholar;

  @override
  State<_FullAudioPlayerSheet> createState() => _FullAudioPlayerSheetState();
}

class _FullAudioPlayerSheetState extends State<_FullAudioPlayerSheet> {
  double? _scrubbingMs;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final size = MediaQuery.sizeOf(context);
    final compactHeight = size.height < 680;

    return ListenableBuilder(
      listenable: _lib,
      builder: (context, _) {
        final s = _lib.playing;
        if (s == null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && Navigator.canPop(context)) Navigator.pop(context);
          });
          return const SizedBox.shrink();
        }
        final chIndex = _lib.chapter;
        final ch = s.chapters[chIndex];
        final sch = _lib.scholar(s.authorId);
        final isOffline = _lib.isDownloaded(s.id, chIndex);
        final dlProg = _lib.chapterDownloadProgress(s.id, chIndex);
        final isFavChapter = _lib.isChapterFavorite(s.id, chIndex);
        final hasPrev = chIndex > 0;
        final hasNext = chIndex + 1 < s.chapters.length;

        final coverH = compactHeight ? 132.0 : 186.0;
        final coverW = coverH * 0.73;

        return SafeArea(
          top: false,
          child: Container(
            constraints: BoxConstraints(maxHeight: size.height * 0.92),
            decoration: BoxDecoration(
              color: p.bgSurfaceElevated,
              borderRadius: const BorderRadius.vertical(top: Radius.circular(26)),
              border: Border(top: BorderSide(color: p.borderStrong)),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // Drag handle
                  Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 10),
                    decoration: BoxDecoration(
                      color: p.borderStrong,
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),

                  // Top action bar
                  Row(
                    children: [
                      IconButton(
                        tooltip: i18n.t('action.close', 'إغلاق'),
                        onPressed: () => Navigator.pop(context),
                        icon: Icon(Icons.keyboard_arrow_down_rounded, color: p.textSecondary, size: 26),
                      ),
                      Expanded(
                        child: Column(
                          children: [
                            Text(
                              i18n.tParams('audioplayerwidgets.LessonArgOfArg3dc23b0', {'arg1': '${chIndex + 1}', 'arg2': '${s.chapters.length}'}, 'الدرس {arg1} من {arg2}', 'Lesson {arg1} of {arg2}'),
                              style: TextStyle(color: p.textSecondary, fontSize: 11.5, fontWeight: FontWeight.w600),
                            ),
                            if (isOffline)
                              Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Icon(Icons.offline_pin_rounded, size: 12, color: p.accentPrimary),
                                  const SizedBox(width: 4),
                                  Text(
                                    i18n.tr('محفوظ على الجهاز', 'Downloaded offline'),
                                    style: TextStyle(color: p.accentPrimary, fontSize: 10.5, fontWeight: FontWeight.w600),
                                  ),
                                ],
                              ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: i18n.tr('إضافة إلى قائمة سماع', 'Add to playlist'),
                        onPressed: () => showAddToPlaylistSheet(context, series: s, chapterIndex: chIndex),
                        icon: Icon(
                          _lib.isChapterInAnyPlaylist(s.id, chIndex)
                              ? Icons.bookmark_rounded
                              : Icons.bookmark_add_outlined,
                          color: _lib.isChapterInAnyPlaylist(s.id, chIndex)
                              ? p.accentPrimary
                              : p.textSecondary,
                          size: 22,
                        ),
                      ),
                      IconButton(
                        tooltip: i18n.tr('نسخ رابط المصدر', 'Copy IslamHouse link'),
                        onPressed: () {
                          Clipboard.setData(ClipboardData(text: s.link));
                          showMihrabFeedback(context, i18n.tr('نُسخ رابط الشرح من IslamHouse.', 'Source link copied.'));
                        },
                        icon: Icon(Icons.link_rounded, color: p.textSecondary, size: 20),
                      ),
                    ],
                  ),
                  SizedBox(height: compactHeight ? 8 : 14),

                  // 3D / 2D Book Cover Artwork
                  MihrabBookCover(
                    title: s.displayTitle,
                    authorShort: sch?.short ?? s.authorName,
                    field: s.field,
                    editionNote: s.editionNote,
                    width: coverW,
                    height: coverH,
                    downloaded: isOffline,
                    isFavorite: _lib.isSeriesFavorite(s.id),
                    inPlaylist: _lib.isSeriesInAnyPlaylist(s.id),
                  ),
                  SizedBox(height: compactHeight ? 12 : 18),

                  // Chapter & Series Metadata
                  Text(
                    ch.title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: mihrabDisplayStyle(context, fontSize: compactHeight ? 18 : 20, color: p.textPrimary),
                  ),
                  const SizedBox(height: 6),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 6,
                    runSpacing: 4,
                    children: [
                      InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: widget.onNavigateToSeries == null
                            ? null
                            : () {
                                Navigator.pop(context);
                                widget.onNavigateToSeries!(s.id);
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(
                            s.displayTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.accentPrimary, fontSize: 13, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                      Text('·', style: TextStyle(color: p.textSecondary)),
                      InkWell(
                        borderRadius: BorderRadius.circular(99),
                        onTap: (widget.onNavigateToScholar == null || s.authorId == null)
                            ? null
                            : () {
                                Navigator.pop(context);
                                widget.onNavigateToScholar!(s.authorId!);
                              },
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                          child: Text(
                            sch?.name ?? s.authorName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.textSecondary, fontSize: 13),
                          ),
                        ),
                      ),
                    ],
                  ),

                  if (_lib.retrying || _lib.playError != null) ...[
                    const SizedBox(height: 10),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
                      decoration: BoxDecoration(
                        color: p.accentPrimary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(color: p.accentPrimary.withValues(alpha: 0.35)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _lib.retrying ? Icons.sync_rounded : Icons.wifi_off_rounded,
                            size: 16,
                            color: p.accentPrimary,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _lib.retrying
                                ? i18n.tr('انقطع الاتصال، جارٍ إعادة المحاولة تلقائيًا…', 'Reconnecting automatically…')
                                : i18n.tr('تعذر الاتصال بالخادم — اضغط تشغيل لإعادة المحاولة', 'Connection lost — press play to retry'),
                            style: TextStyle(color: p.textPrimary, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                  ],

                  SizedBox(height: compactHeight ? 10 : 16),

                  // Isolated Scrubbable Slider + Tabular Timestamps
                  ValueListenableBuilder<PlaybackPosition>(
                    valueListenable: _lib.positionNotifier,
                    builder: (_, pos, _) {
                      final dur = pos.durationMs > 0 ? pos.durationMs.toDouble() : 1.0;
                      final val = (_scrubbingMs ?? pos.positionMs.toDouble()).clamp(0.0, dur);
                      final remainingMs = (pos.durationMs - val.round()).clamp(0, pos.durationMs);
                      return Column(
                        children: [
                          SliderTheme(
                            data: SliderTheme.of(context).copyWith(
                              trackHeight: 4,
                              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                              overlayShape: const RoundSliderOverlayShape(overlayRadius: 16),
                              activeTrackColor: p.accentPrimary,
                              inactiveTrackColor: p.borderStrong,
                              thumbColor: p.accentPrimary,
                            ),
                            child: Slider(
                              value: pos.durationMs > 0 ? val : 0,
                              max: dur,
                              onChanged: pos.durationMs > 0 ? (v) => setState(() => _scrubbingMs = v) : null,
                              onChangeEnd: pos.durationMs > 0
                                  ? (v) {
                                      setState(() => _scrubbingMs = null);
                                      _lib.seek(v.round());
                                    }
                                  : null,
                            ),
                          ),
                          Padding(
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  formatClock(val.round()),
                                  style: TextStyle(
                                    color: p.textSecondary,
                                    fontSize: 12,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                                Text(
                                  pos.durationMs > 0 ? '-${formatClock(remainingMs)}' : '--:--',
                                  style: TextStyle(
                                    color: p.textSecondary,
                                    fontSize: 12,
                                    fontFeatures: const [FontFeature.tabularFigures()],
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      );
                    },
                  ),

                  const SizedBox(height: 12),

                  // Main Transport Controls (strictly LTR per universal media-player convention: Prev | -15 | Play | +15 | Next)
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        Opacity(
                          opacity: hasPrev ? 1.0 : 0.28,
                          child: IconButton(
                            tooltip: i18n.tr('الدرس السابق', 'Previous lesson'),
                            onPressed: hasPrev ? () => _lib.open(s, chIndex - 1, startMs: 0) : null,
                            icon: Icon(
                              Icons.skip_previous_rounded,
                              size: 28,
                              color: hasPrev ? p.textPrimary : p.textSecondary,
                            ),
                          ),
                        ),
                        _SkipButton(
                          seconds: -15,
                          label: '15',
                          onTap: () => _lib.skip(-15),
                        ),
                        Material(
                          color: p.accentPrimary,
                          shape: const CircleBorder(),
                          elevation: MihrabPerfConfig.of(context).isEco ? 0 : 4,
                          clipBehavior: Clip.antiAlias,
                          child: InkWell(
                            onTap: () => _lib.toggle(),
                            child: SizedBox(
                              width: 64,
                              height: 64,
                              child: Center(
                                child: _lib.preparing
                                    ? SizedBox(
                                        width: 24,
                                        height: 24,
                                        child: CircularProgressIndicator(strokeWidth: 2.6, color: p.onAccent),
                                      )
                                    : Icon(
                                        _lib.isPlaying ? Icons.pause_rounded : Icons.play_arrow_rounded,
                                        size: 36,
                                        color: p.onAccent,
                                      ),
                              ),
                            ),
                          ),
                        ),
                        _SkipButton(
                          seconds: 15,
                          label: '15',
                          onTap: () => _lib.skip(15),
                        ),
                        Opacity(
                          opacity: hasNext ? 1.0 : 0.28,
                          child: IconButton(
                            tooltip: i18n.tr('الدرس التالي', 'Next lesson'),
                            onPressed: hasNext ? () => _lib.open(s, chIndex + 1, startMs: 0) : null,
                            icon: Icon(
                              Icons.skip_next_rounded,
                              size: 28,
                              color: hasNext ? p.textPrimary : p.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const SizedBox(height: 18),

                  // Audiobook Utility Dock: Speed, Sleep Timer, Faidah, Favorite, Download, Chapters
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 8),
                    decoration: BoxDecoration(
                      color: p.bgSecondary.withValues(alpha: 0.72),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(color: p.borderSubtle),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceAround,
                      children: [
                        _UtilityBtn(
                          icon: Icons.speed_rounded,
                          label: '${_lib.rate == _lib.rate.roundToDouble() ? _lib.rate.toInt() : _lib.rate}×',
                          active: _lib.rate != 1.0,
                          onTap: () => _showSpeedSheet(context),
                        ),
                        _UtilityBtn(
                          icon: Icons.bedtime_outlined,
                          label: _sleepLabel(i18n),
                          active: _lib.stopAtChapterEnd || _lib.sleepUntil != null,
                          onTap: () => _showSleepTimerSheet(context),
                        ),
                        _UtilityBtn(
                          icon: Icons.edit_note_rounded,
                          label: i18n.tr('فائدة', 'Note'),
                          onTap: () => showAddFaidahDialog(context),
                        ),
                        _UtilityBtn(
                          icon: isFavChapter ? Icons.favorite_rounded : Icons.favorite_border_rounded,
                          label: i18n.tr('مفضلة', 'Favorite'),
                          active: isFavChapter,
                          onTap: () => _lib.toggleChapterFavorite(s.id, chIndex),
                        ),
                        _UtilityBtn(
                          icon: isOffline
                              ? Icons.download_done_rounded
                              : (dlProg != null ? Icons.downloading_rounded : Icons.download_rounded),
                          label: isOffline
                              ? i18n.tr('محفوظ', 'Saved')
                              : (dlProg != null ? '${(dlProg * 100).round()}%' : i18n.tr('حفظ', 'Offline')),
                          active: isOffline || dlProg != null,
                          onTap: () async {
                            if (isOffline) {
                              await _lib.removeDownload(s.id, chIndex);
                              if (context.mounted) {
                                showMihrabFeedback(context, i18n.tr('أُزيل الملف المحفوظ.', 'Offline file removed.'));
                              }
                            } else if (dlProg == null) {
                              showMihrabFeedback(context, i18n.tr('بدأ حفظ الدرس للاستماع دون إنترنت…', 'Downloading lesson for offline listening…'));
                              try {
                                await _lib.downloadChapter(s, chIndex);
                                if (context.mounted) {
                                  showMihrabFeedback(context, i18n.tr('تم حفظ الدرس على جهازك.', 'Lesson saved offline.'));
                                }
                              } catch (_) {
                                if (context.mounted) {
                                  showMihrabFeedback(context, i18n.tr('تعذر تحميل الدرس.', 'Download failed.'));
                                }
                              }
                            }
                          },
                        ),
                        _UtilityBtn(
                          icon: Icons.format_list_numbered_rtl_rounded,
                          label: i18n.tr('الدروس', 'List'),
                          onTap: () => _showUpNextSheet(context, s),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  String _sleepLabel(MihrabI18n i18n) {
    if (_lib.stopAtChapterEnd) return i18n.tr('نهاية', 'End');
    if (_lib.sleepUntil != null) {
      final mins = _lib.sleepUntil!.difference(DateTime.now()).inMinutes.clamp(1, 999);
      return i18n.tf('{mins} د', '{mins}m', {'mins': mins});
    }
    return i18n.tr('مؤقت', 'Sleep');
  }

  void _showSpeedSheet(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    const presets = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
    double current = _lib.rate.clamp(0.5, 2.0);

    String fmt(double r) {
      final rounded = (r * 100).round() / 100;
      if ((rounded * 10).roundToDouble() == rounded * 10) {
        return '${rounded.toStringAsFixed(1)}×';
      }
      return '${rounded.toStringAsFixed(2)}×';
    }

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.bgSurfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheetState) {
          void apply(double next, {bool commit = true}) {
            final stepped = (((next.clamp(0.5, 2.0)) * 20).round() / 20.0);
            setSheetState(() => current = stepped);
            if (commit) _lib.setRate(stepped);
          }

          return SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 14, 20, 22),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 38,
                      height: 4,
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration: BoxDecoration(
                        color: p.borderStrong,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                  Row(
                    children: [
                      Icon(Icons.speed_rounded, size: 20, color: p.accentPrimary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          i18n.tr('سرعة التشغيل (مع حفظ نبرة الصوت)', 'Playback speed (pitch-preserved)'),
                          style: mihrabDisplayStyle(ctx, fontSize: 16.5, color: p.textPrimary),
                        ),
                      ),
                      if ((current - 1.0).abs() > 0.01)
                        TextButton(
                          style: TextButton.styleFrom(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            minimumSize: Size.zero,
                          ),
                          onPressed: () => apply(1.0),
                          child: Text(i18n.tr('إرجاع 1.0×', 'Reset'), style: TextStyle(color: p.accentPrimary, fontSize: 12)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  // Large tabular readout + fine -0.05 / +0.05 buttons
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      IconButton.outlined(
                        visualDensity: VisualDensity.compact,
                        onPressed: current > 0.5 ? () => apply(current - 0.05) : null,
                        icon: Icon(Icons.remove_rounded, size: 18, color: p.textPrimary),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 22),
                        child: Text(
                          fmt(current),
                          style: TextStyle(
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                            color: p.accentPrimary,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      IconButton.outlined(
                        visualDensity: VisualDensity.compact,
                        onPressed: current < 2.0 ? () => apply(current + 0.05) : null,
                        icon: Icon(Icons.add_rounded, size: 18, color: p.textPrimary),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  SliderTheme(
                    data: SliderTheme.of(ctx).copyWith(
                      trackHeight: 5,
                      activeTrackColor: p.accentPrimary,
                      inactiveTrackColor: p.borderStrong,
                      thumbColor: p.accentPrimary,
                      overlayColor: p.accentPrimary.withValues(alpha: 0.18),
                      thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 9),
                    ),
                    child: Slider(
                      value: current,
                      min: 0.5,
                      max: 2.0,
                      divisions: 30,
                      label: fmt(current),
                      onChanged: (v) => apply(v, commit: false),
                      onChangeEnd: (v) => apply(v, commit: true),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text('0.5×', style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
                        Text('1.0×', style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
                        Text('1.5×', style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
                        Text('2.0×', style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    alignment: WrapAlignment.center,
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (final r in presets)
                        ChoiceChip(
                          label: Text(fmt(r)),
                          selected: (current - r).abs() < 0.01,
                          selectedColor: p.accentPrimary,
                          backgroundColor: p.bgSecondary,
                          labelStyle: TextStyle(
                            color: (current - r).abs() < 0.01 ? p.onAccent : p.textPrimary,
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                          onSelected: (_) => apply(r),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  void _showSleepTimerSheet(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final options = <(String, VoidCallback, bool)>[
      (i18n.tr('إيقاف المؤقت', 'Off'), () {
        _lib.setSleepTimerMinutes(null);
        if (_lib.stopAtChapterEnd) _lib.toggleStopAtEnd();
      }, !_lib.stopAtChapterEnd && _lib.sleepUntil == null),
      (i18n.tr('توقف عند نهاية هذا الدرس', 'Stop at end of lesson'), () {
        if (!_lib.stopAtChapterEnd) _lib.toggleStopAtEnd();
      }, _lib.stopAtChapterEnd),
      for (final m in const [15, 30, 45, 60])
        (i18n.tParams('audioplayerwidgets.AfterMMinutesfbe32ef', {'m': '${m}'}, 'بعد {m} دقيقة', 'After {m} minutes'), () => _lib.setSleepTimerMinutes(m), false),
    ];

    showModalBottomSheet<void>(
      context: context,
      backgroundColor: p.bgSurfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 6),
                child: Text(
                  i18n.tr('مؤقت النوم', 'Sleep timer'),
                  style: mihrabDisplayStyle(ctx, fontSize: 17, color: p.textPrimary),
                ),
              ),
              const SizedBox(height: 10),
              for (final opt in options)
                ListTile(
                  dense: true,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  title: Text(
                    opt.$1,
                    style: TextStyle(
                      color: opt.$3 ? p.accentPrimary : p.textPrimary,
                      fontWeight: opt.$3 ? FontWeight.w700 : FontWeight.w500,
                    ),
                  ),
                  trailing: opt.$3 ? Icon(Icons.check_rounded, color: p.accentPrimary, size: 19) : null,
                  onTap: () {
                    opt.$2();
                    Navigator.pop(ctx);
                    showMihrabFeedback(context, opt.$1);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  void _showUpNextSheet(BuildContext context, LibrarySeries s) {
    final p = MihrabPalette.of(context);
    final done = ((_lib.entry(s.id)?['done'] as List?) ?? const []).cast<num>().map((n) => n.toInt()).toSet();

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: p.bgSurfaceElevated,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.65,
        maxChildSize: 0.88,
        builder: (_, scrollCtrl) => Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 18, 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${s.displayTitle} · ${formatLessonsCount(ctx, s.chapters.length)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: mihrabDisplayStyle(ctx, fontSize: 16, color: p.textPrimary),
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
              child: ListView.builder(
                controller: scrollCtrl,
                itemCount: s.chapters.length,
                padding: const EdgeInsets.all(12),
                itemBuilder: (_, idx) {
                  final ch = s.chapters[idx];
                  final active = _lib.playing?.id == s.id && _lib.chapter == idx;
                  final mins = _lib.chapterDisplayMinutes(s.id, idx, ch.minutes);
                  return ListTile(
                    dense: true,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                    tileColor: active ? p.accentPrimary.withValues(alpha: 0.12) : null,
                    leading: LessonThumbBadge(
                      index: idx,
                      field: s.field,
                      isActive: active,
                      isPlaying: active && _lib.isPlaying,
                      isDone: done.contains(idx),
                      size: 38,
                    ),
                    title: Text(
                      ch.title,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: active ? p.accentPrimary : p.textPrimary,
                        fontSize: 13.2,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                    subtitle: Text(
                      formatDurationSmart(ctx, mins),
                      style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                    ),
                    onTap: () {
                      Navigator.pop(ctx);
                      _lib.open(s, idx);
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

class _SkipButton extends StatelessWidget {
  const _SkipButton({required this.seconds, required this.label, required this.onTap});
  final int seconds;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(99),
      child: Padding(
        padding: const EdgeInsets.all(10),
        child: Stack(
          alignment: Alignment.center,
          children: [
            Icon(
              seconds < 0 ? Icons.replay_rounded : Icons.refresh_rounded,
              size: 30,
              color: p.textPrimary,
            ),
            Padding(
              padding: const EdgeInsets.only(top: 2.5),
              child: Text(
                label,
                style: TextStyle(fontSize: 8.5, fontWeight: FontWeight.w800, color: p.textPrimary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UtilityBtn extends StatelessWidget {
  const _UtilityBtn({
    required this.icon,
    required this.label,
    required this.onTap,
    this.active = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onTap;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final color = active ? p.accentPrimary : p.textSecondary;
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 20, color: color),
            const SizedBox(height: 3),
            Text(
              label,
              style: TextStyle(
                color: color,
                fontSize: 10.5,
                fontWeight: active ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Opens the notes editor for audio. Without [chapterIndex] it notes the current moment of the
/// playing lesson (time scope, playback keeps going); with [chapterIndex] it notes the whole lesson;
/// with [wholeSeries] it notes the series.
Future<void> showAddFaidahDialog(
  BuildContext context, {
  LibrarySeries? series,
  int? chapterIndex,
  int? positionMs,
  bool wholeSeries = false,
}) async {
  final s = series ?? _lib.playing;
  if (s == null) return;
  final scope = wholeSeries
      ? FaidahScope.whole
      : chapterIndex != null
          ? FaidahScope.lesson
          : FaidahScope.time;
  final ch = chapterIndex ?? _lib.chapter;
  final pos = positionMs ?? _lib.positionMs;
  final fs = FawaidService.instance;
  await fs.ensureLoaded();
  if (!context.mounted) return;
  final f = Faidah(
    id: fs.newId(),
    kind: kFaidahAudio,
    targetId: '${s.id}',
    targetTitle: s.displayTitle,
    author: s.authorName,
    scope: scope,
    chapter: scope == FaidahScope.whole ? 0 : ch,
    chapterTitle: scope == FaidahScope.whole || ch >= s.chapters.length ? '' : s.chapters[ch].title,
    posMs: scope == FaidahScope.time ? pos : 0,
  );
  await showFaidahEditor(
    context,
    f,
    onReplay: scope == FaidahScope.time && _lib.playing?.id == s.id && _lib.chapter == ch
        ? () => _lib.seek((pos - 15000).clamp(0, 1 << 31))
        : null,
    onOpenAll: fs.countFor(kFaidahAudio, '${s.id}') == 0
        ? null
        : () => openFawaidTarget(context, kFaidahAudio, '${s.id}', s.displayTitle),
  );
}

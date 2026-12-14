// Mushaf Reader visual templates (from Capacitor quran-reader.css):
// - Independent Ivory / Night / App paper themes (MushafPaperPalette)
// - Ornate MushafPage frame using `--pattern-image-book` SVG, surah/juz header & page badge
// - AyahCard + SurahBanner + FloatingSurahBadge for Card reading mode
// - MushafTopBar, MushafBottomBar, MushafFloatingToolbar
// - 3D perspective page-flip transform (disabled automatically in Eco mode)
// - AyahActionsPill, MushafIndexSheet, MushafSettingsOverlay
// Designed both for immediate use in MushafScreen and as clean typed templates.
import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../perf/mihrab_motion.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/mihrab_select.dart';
import '../widgets/svg_canvas.dart';

enum MushafPaperTheme { ivory, night, app }

enum MushafViewMode { page, cards }

/// Independent Mushaf paper color tokens copied verbatim from `mihrab-phone/src/ui/quran-reader.css`.
class MushafPaperPalette {
  const MushafPaperPalette({
    required this.background,
    required this.paper,
    required this.ink,
    required this.muted,
    required this.accent,
    required this.line,
    required this.selection,
    required this.tajweed,
    required this.isDark,
  });

  final Color background;
  final Color paper;
  final Color ink;
  final Color muted;
  final Color accent;
  final Color line;
  final Color selection;
  final List<Color> tajweed;
  final bool isDark;

  static const MushafPaperPalette ivory = MushafPaperPalette(
    background: Color(0xFFEEE6D5),
    paper: Color(0xFFFFF9EB),
    ink: Color(0xFF29271D),
    muted: Color(0xFF645942),
    accent: Color(0xFF725022),
    line: Color(0xFFCFBA92),
    selection: Color(0xFFEADAB4),
    tajweed: MihrabPalette.tajweedLight,
    isDark: false,
  );

  static const MushafPaperPalette night = MushafPaperPalette(
    background: Color(0xFF171A18),
    paper: Color(0xFF242923),
    ink: Color(0xFFF2EBD9),
    muted: Color(0xFFC6C5B3),
    accent: Color(0xFFE0C48D),
    line: Color(0xFF605744),
    selection: Color(0xFF504731),
    tajweed: MihrabPalette.tajweedDark,
    isDark: true,
  );

  static MushafPaperPalette resolve(MushafPaperTheme mode, MihrabPalette appPalette) {
    return switch (mode) {
      MushafPaperTheme.ivory => ivory,
      MushafPaperTheme.night => night,
      MushafPaperTheme.app => MushafPaperPalette(
          background: appPalette.bgPrimary,
          paper: appPalette.bgSurfaceElevated,
          ink: appPalette.textPrimary,
          muted: appPalette.textSecondary,
          accent: appPalette.accentPrimary,
          line: appPalette.borderStrong,
          selection: appPalette.accentPrimary.withValues(alpha: 0.22),
          tajweed: appPalette.tajweed,
          isDark: appPalette.isDark,
        ),
    };
  }
}

/// Converts Western digits to Arabic-Indic digits (`١٢٣`) for Mushaf page/juz badges.
String toArabicDigits(int value) {
  const map = ['٠', '١', '٢', '٣', '٤', '٥', '٦', '٧', '٨', '٩'];
  final s = '$value';
  final buf = StringBuffer();
  for (final code in s.codeUnits) {
    if (code >= 48 && code <= 57) {
      buf.write(map[code - 48]);
    } else {
      buf.writeCharCode(code);
    }
  }
  return buf.toString();
}

/// Mushaf Top Bar matching `03d-reader-page1.jpg` & `93-mushaf-ayah-cards-fatiha.jpg`:
/// Exit, Surah dropdown button, View Mode / Index toggle, Night paper moon toggle, Settings.
class MushafTopBar extends StatelessWidget {
  const MushafTopBar({
    super.key,
    required this.paper,
    required this.surahName,
    required this.viewMode,
    required this.isNightPaper,
    required this.onExit,
    required this.onSurahTap,
    required this.onToggleViewMode,
    required this.onToggleNightPaper,
    required this.onOpenSettings,
  });

  final MushafPaperPalette paper;
  final String surahName;
  final MushafViewMode viewMode;
  final bool isNightPaper;
  final VoidCallback onExit;
  final VoidCallback onSurahTap;
  /// Null disables the button (a phone turned sideways keeps the vertical view).
  final VoidCallback? onToggleViewMode;
  final VoidCallback onToggleNightPaper;
  final VoidCallback onOpenSettings;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: paper.paper,
        border: Border(bottom: BorderSide(color: paper.line)),
      ),
      child: SafeArea(
        bottom: false,
        child: SizedBox(
          height: 52,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10),
            child: Row(
              children: [
                IconButton(
                  onPressed: onExit,
                  icon: MihrabSvgIcon(innerSvg: MihrabIcons.readerExit, color: paper.ink, size: 22, strokeWidth: 1.7),
                ),
                InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onSurahTap,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          surahName,
                          style: TextStyle(
                            fontFamily: kFontUi,
                            color: paper.ink,
                            fontSize: 15,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(width: 4),
                        MihrabSvgIcon(innerSvg: MihrabIcons.readerChevronDown, color: paper.muted, size: 18, strokeWidth: 1.8),
                      ],
                    ),
                  ),
                ),
                const Spacer(),
                IconButton(
                  onPressed: onToggleViewMode,
                  tooltip: viewMode == MushafViewMode.page ? 'وضع البطاقات' : 'وضع المصحف',
                  icon: MihrabSvgIcon(
                    innerSvg: viewMode == MushafViewMode.page
                        ? MihrabIcons.readerVerticalCards
                        : MihrabIcons.readerPages,
                    color: onToggleViewMode == null ? paper.muted.withValues(alpha: .5) : paper.ink,
                    size: 22,
                    strokeWidth: 1.65,
                  ),
                ),
                IconButton(
                  onPressed: onToggleNightPaper,
                  icon: MihrabSvgIcon(
                    innerSvg: isNightPaper ? MihrabIcons.sun : MihrabIcons.readerMoon,
                    color: paper.ink,
                    size: 21,
                    strokeWidth: 1.7,
                  ),
                ),
                IconButton(
                  onPressed: onOpenSettings,
                  icon: MihrabSvgIcon(innerSvg: MihrabIcons.readerSliders, color: paper.ink, size: 20, strokeWidth: 1.7),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Mushaf Bottom Bar matching `03d-reader-page1.jpg` & `93-mushaf-ayah-cards-fatiha.jpg`:
/// Status line ("لم تحفظ نقطة جديدة بعد") + Search, Bookmark, Play buttons.
class MushafBottomBar extends StatelessWidget {
  const MushafBottomBar({
    super.key,
    required this.paper,
    this.statusText,
    this.hasBookmark = false,
    required this.onSearch,
    required this.onBookmark,
    this.onPlay,
    this.legend,
    this.player,
    this.audioOpen = false,
  });

  /// The recitation panel, docked in the footer on phones (recitation.js sync()).
  final Widget? player;
  final bool audioOpen;

  final MushafPaperPalette paper;
  final String? statusText;
  final bool hasBookmark;
  final VoidCallback onSearch;
  /// quran-reader-quick-save: go to the saved bookmark.
  final VoidCallback onBookmark;
  /// quran-reader-audio-toggle; hidden while null.
  final VoidCallback? onPlay;
  /// #quran-reader-legend, shown while tajweed colouring is on.
  final Widget? legend;

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    return Container(
      decoration: BoxDecoration(
        color: paper.paper,
        border: Border(top: BorderSide(color: paper.line)),
      ),
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ?legend,
              Text(
                statusText ?? i18n.t('reader.noNewSavedPosition', 'لم تحفظ نقطة جديدة بعد'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: paper.muted, fontSize: 12),
              ),
              const SizedBox(height: 6),
              Row(
                // .quran-reader-footer nav: centred, gap clamp(.25rem, 4vw, 1.25rem).
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 20,
                children: [
                  IconButton(
                    onPressed: onSearch,
                    icon: MihrabSvgIcon(innerSvg: MihrabIcons.readerSearch, color: paper.ink, size: 22, strokeWidth: 1.7),
                  ),
                  IconButton(
                    onPressed: onBookmark,
                    icon: MihrabSvgIcon(
                      innerSvg: MihrabIcons.readerBookmark,
                      color: hasBookmark ? paper.accent : paper.ink,
                      size: 22,
                      strokeWidth: 1.7,
                    ),
                  ),
                  if (onPlay != null)
                    IconButton(
                      onPressed: onPlay,
                      style: audioOpen ? IconButton.styleFrom(backgroundColor: Color.lerp(paper.paper, paper.accent, .12)) : null,
                      icon: MihrabSvgIcon(innerSvg: MihrabIcons.readerPlay, color: paper.ink, size: 22, strokeWidth: 1.7),
                    ),
                ],
              ),
              ?player,
            ],
          ),
        ),
      ),
    );
  }
}

/// Floating Font-Size Slider & Tajweed Strip matching `93-mushaf-ayah-cards-fatiha.jpg` & `98`.
class MushafFloatingToolbar extends StatelessWidget {
  const MushafFloatingToolbar({
    super.key,
    required this.paper,
    required this.fontSize,
    required this.tajweedEnabled,
    required this.onFontSizeChanged,
    required this.onTajweedToggle,
    this.min = 18,
    this.max = 34,
    this.divisions,
    this.showTajweed = true,
  });

  final double min, max;
  final int? divisions;
  final bool showTajweed;
  final MushafPaperPalette paper;
  final double fontSize;
  final bool tajweedEnabled;
  final ValueChanged<double> onFontSizeChanged;
  final ValueChanged<bool> onTajweedToggle;

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
      decoration: BoxDecoration(
        color: paper.paper.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: paper.line),
        boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 10, offset: Offset(0, 3))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            i18n.tr('حجم الخط', 'Font size'),
            style: TextStyle(color: paper.ink, fontSize: 11.5, fontWeight: FontWeight.w600),
          ),
          SizedBox(
            width: 108,
            child: SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 3,
                thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
                activeTrackColor: paper.accent,
                inactiveTrackColor: paper.line,
                thumbColor: paper.accent,
              ),
              child: Slider(
                value: fontSize.clamp(min, max),
                min: min,
                max: max,
                divisions: divisions,
                onChanged: onFontSizeChanged,
              ),
            ),
          ),
          if (showTajweed) const SizedBox(width: 4),
          if (showTajweed) InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => onTajweedToggle(!tajweedEnabled),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
              decoration: BoxDecoration(
                color: tajweedEnabled ? paper.accent.withValues(alpha: 0.16) : Colors.transparent,
                borderRadius: BorderRadius.circular(999),
                border: Border.all(color: tajweedEnabled ? paper.accent : paper.line),
              ),
              child: Text(
                i18n.tr('التجويد', 'Tajweed'),
                style: TextStyle(
                  color: tajweedEnabled ? paper.accent : paper.muted,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Ornate Printed Mushaf Page Template matching `03d-reader-page1.jpg` & `95-mushaf-page-tajweed.jpg`.
/// Uses `--pattern-image-book` SVG border + double inner border + surah/juz header pills + page badge.
class MushafPage extends StatelessWidget {
  const MushafPage({
    super.key,
    required this.paper,
    required this.pageNumber,
    required this.surahName,
    required this.headingLabel,
    required this.bookPatternAsset,
    required this.child,
    this.showFrame = true,
    this.opening = false,
    this.footerNote = '',
  });

  final MushafPaperPalette paper;
  final int pageNumber;
  final String surahName;
  /// The wird unit of this page (updatePageHeading: «جزء ٢», «حزب ٣» …).
  final String headingLabel;
  final String bookPatternAsset;
  final Widget child;
  final bool showFrame;
  /// Al-Fatiha / Al-Baqarah opening leaf (renderPage `quran-reader-opening`).
  final bool opening;
  /// «بداية الورد من هذه الصفحة» / «بقية الصفحة خارج الورد» after the folio (quran-reader-range-cut).
  final String footerNote;

  Widget _footer() {
    final folio = toArabicDigits(pageNumber);
    if (showFrame) {
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          _PageMetaPill(paper: paper, text: folio, minWidth: 42),
          if (footerNote.isNotEmpty)
            Flexible(
              child: Text(' · $footerNote',
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(color: paper.accent, fontSize: 12, fontFamily: kFontUi)),
            ),
        ],
      );
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.only(top: 3.5),
      decoration: footerNote.isEmpty ? null : BoxDecoration(border: Border(top: BorderSide(color: paper.line))),
      child: Text(
        footerNote.isEmpty ? folio : '$folio · $footerNote',
        textAlign: TextAlign.center,
        textDirection: TextDirection.rtl,
        style: TextStyle(color: footerNote.isEmpty ? paper.muted : paper.accent, fontSize: 12, height: 1.3, fontFamily: kFontUi),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final eco = MihrabPerfConfig.of(context).isEco;
    // quran-reader.css: phone leaf geometry (--leaf-top 18px, --leaf-bottom 10px, --leaf-band 8px).
    const top = 18.0, bottom = 10.0, band = 8.0;
    final body = opening
        ? Center(
            child: LayoutBuilder(builder: (context, box) {
              // .quran-reader-opening .quran-reader-page-flow: a circle min(100%, 30rem, 100cqh - 1.25rem),
              // its content 77 % wide.
              final d = math.min(math.min(box.maxWidth, 480.0), box.maxHeight - 20);
              return SizedBox(
                width: d,
                height: d,
                child: CustomPaint(
                  painter: _OpeningMedallionPainter(paper: paper),
                  child: Center(child: SizedBox(width: d * .7, height: d * .7, child: child)),
                ),
              );
            }),
          )
        : child;
    if (!showFrame) {
      return Container(
        color: paper.paper,
        padding: const EdgeInsets.fromLTRB(6.7, 6.7, 6.7, 2),
        child: Column(
          children: [
            Expanded(child: body),
            _footer(),
          ],
        ),
      );
    }
    final pill = TextStyle(fontFamily: kFontDisplay, color: paper.accent, fontSize: 11.2, fontWeight: FontWeight.w600, height: 1.2);
    final thread = Color.lerp(paper.line, paper.accent, .65)!;
    Widget headSpan(String text) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 8.4, vertical: .9),
          decoration: BoxDecoration(
            color: paper.paper,
            border: Border.all(color: thread),
            borderRadius: const BorderRadius.only(
              topLeft: Radius.circular(8.4),
              bottomRight: Radius.circular(8.4),
              topRight: Radius.circular(2.8),
              bottomLeft: Radius.circular(2.8),
            ),
          ),
          child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, textDirection: TextDirection.rtl, style: pill),
        );
    return Container(
      color: paper.paper,
      child: Stack(
        children: [
          Positioned.fill(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(band + 5.6, top + band + 5.6, band + 5.6, bottom + band + 5.6),
              child: Column(
                children: [
                  Expanded(child: body),
                  _footer(),
                ],
              ),
            ),
          ),
          // #quran-reader-dialog[data-page-frame="true"] .quran-reader-page::before: the woven leaf band.
          Positioned.fill(
            top: top,
            bottom: bottom,
            child: IgnorePointer(child: CustomPaint(painter: _LeafFramePainter(paper: paper, band: band, weave: !eco))),
          ),
          // .quran-reader-page-heading: the surah and the wird unit on the top edge.
          Positioned(
            top: top - 9,
            left: band + 6.4,
            right: band + 6.4,
            child: Directionality(
              textDirection: TextDirection.rtl,
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(child: headSpan(surahName)),
                  const SizedBox(width: 6.4),
                  Flexible(child: headSpan(headingLabel)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The leaf band of quran-reader.css (--leaf-weave): a ring of `band` px around the page with a 1 px thread at
/// both edges, woven with repeating-conic wedges and a thread dot in every tile.
class _LeafFramePainter extends CustomPainter {
  _LeafFramePainter({required this.paper, required this.band, required this.weave});
  final MushafPaperPalette paper;
  final double band;
  final bool weave;

  @override
  void paint(Canvas canvas, Size size) {
    final ink = Color.lerp(paper.line, paper.accent, .52)!;
    final leafPaper = Color.lerp(ink, paper.paper, .92)!;
    final thread = Color.lerp(paper.line, paper.accent, .65)!;
    final outer = Offset.zero & size;
    final inner = outer.deflate(band);
    if (weave) {
      // The weave is ~850 tiles × 11 ops; Impeller has no raster cache, so drawing it live cost every page-turn
      // frame ~20 ms of GPU time. It is drawn once per (palette, size) into an image and blitted afterwards.
      final img = _weaveImage(size, ink, leafPaper, thread);
      canvas.drawImageRect(img, Offset.zero & Size(img.width.toDouble(), img.height.toDouble()), outer, Paint()..filterQuality = FilterQuality.none);
    }
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = thread;
    canvas.drawRect(outer.deflate(.5), line);
    canvas.drawRect(inner.inflate(.5), line);
  }

  static final Map<String, ui.Image> _weaveCache = {};

  /// Frees the frame images (leaving the mushaf, or memory pressure).
  static void clearWeave() {
    for (final v in _weaveCache.values) {
      v.dispose();
    }
    _weaveCache.clear();
  }

  ui.Image _weaveImage(Size size, Color ink, Color leafPaper, Color thread) {
    final dpr = math.min(ui.PlatformDispatcher.instance.implicitView?.devicePixelRatio ?? 3.0, MihrabPerfConfig.mushafMaxDpr);
    final key = '${size.width.round()}x${size.height.round()}|$band|$dpr|${ink.toARGB32()}|${leafPaper.toARGB32()}|${thread.toARGB32()}';
    final hit = _weaveCache[key];
    if (hit != null) return hit;
    final rec = ui.PictureRecorder();
    final canvas = Canvas(rec)..scale(dpr);
    final inkPaint = Paint()..color = ink;
    final paperPaint = Paint()..color = leafPaper;
    final dot = Paint()..color = thread;
    final ringPaint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = band * .06
      ..color = leafPaper;
    void tile(Offset o) {
      final r = Rect.fromLTWH(o.dx, o.dy, band, band);
      canvas.drawRect(r, inkPaint);
      final c = r.center;
      final oval = Rect.fromCircle(center: c, radius: band * .75);
      for (var k = 0; k < 8; k++) {
        canvas.drawArc(oval, (k * 45 + 15 - 90) * math.pi / 180, 13 * math.pi / 180, true, paperPaint);
      }
      canvas.drawCircle(c, band * .21, ringPaint);
      canvas.drawCircle(c, band * .05, dot);
    }
    final outer = Offset.zero & size;
    canvas.clipPath(Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(outer)
      ..addRect(outer.deflate(band)));
    final cols = (size.width / band).floor(), rows = (size.height / band).floor();
    final dx = (size.width - cols * band) / 2, dy = (size.height - rows * band) / 2;
    for (var i = 0; i < cols; i++) {
      tile(Offset(dx + i * band, 0));
      tile(Offset(dx + i * band, size.height - band));
    }
    for (var j = 1; j < rows - 1; j++) {
      tile(Offset(0, dy + j * band));
      tile(Offset(size.width - band, dy + j * band));
    }
    final img = rec.endRecording().toImageSync((size.width * dpr).ceil(), (size.height * dpr).ceil());
    // Keep only the newest few (by hardware); the oldest go first.
    while (_weaveCache.length >= MihrabPerfConfig.mushafWeaveCap) {
      _weaveCache.remove(_weaveCache.keys.first)?.dispose();
    }
    return _weaveCache[key] = img;
  }

  @override
  bool shouldRepaint(_LeafFramePainter old) => old.paper != paper || old.band != band || old.weave != weave;
}

class _OpeningMedallionPainter extends CustomPainter {
  const _OpeningMedallionPainter({required this.paper});
  final MushafPaperPalette paper;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final outerR = math.min(size.width, size.height) / 2 - 2;
    final innerR = outerR - 11;

    canvas.drawCircle(center, outerR, Paint()..color = paper.paper);
    canvas.drawCircle(
      center,
      outerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.6
        ..color = paper.line,
    );
    canvas.drawCircle(
      center,
      innerR,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.2
        ..color = paper.line,
    );

    // Repeating geometric diamond/dot ornaments between outer & inner rings
    final midR = (outerR + innerR) / 2;
    final dotPaint = Paint()..color = paper.accent.withValues(alpha: 0.72);
    final softPaint = Paint()..color = paper.line;
    const steps = 48;
    for (var i = 0; i < steps; i++) {
      final a = (2 * math.pi * i) / steps;
      final pt = Offset(center.dx + midR * math.cos(a), center.dy + midR * math.sin(a));
      canvas.save();
      canvas.translate(pt.dx, pt.dy);
      canvas.rotate(a + math.pi / 4);
      if (i % 2 == 0) {
        canvas.drawRect(const Rect.fromLTWH(-2.0, -2.0, 4.0, 4.0), dotPaint);
      } else {
        canvas.drawCircle(Offset.zero, 1.3, softPaint);
      }
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(covariant _OpeningMedallionPainter old) => old.paper != paper;
}

class _PageMetaPill extends StatelessWidget {
  const _PageMetaPill({
    required this.paper,
    required this.text,
    this.minWidth = 0,
  });

  final MushafPaperPalette paper;
  final String text;
  final double minWidth;

  @override
  Widget build(BuildContext context) {
    return Container(
      constraints: BoxConstraints(minWidth: minWidth),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
      decoration: BoxDecoration(
        color: paper.paper,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: paper.line, width: 1.1),
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Text(
          text,
          textAlign: TextAlign.center,
          style: TextStyle(
            fontFamily: kFontDisplay,
            color: paper.accent,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Ornate Surah Title Banner matching `93-mushaf-ayah-cards-fatiha.jpg` (`❖ سورة الفاتحة ❖`).
class SurahBanner extends StatelessWidget {
  const SurahBanner({
    super.key,
    required this.surahName,
    required this.paper,
  });

  final String surahName;
  final MushafPaperPalette paper;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: paper.paper,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: paper.line, width: 1.4),
      ),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(11),
          border: Border.all(color: paper.accent.withValues(alpha: 0.45), width: 0.9),
        ),
        child: Directionality(
          textDirection: TextDirection.rtl,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Transform.rotate(
                angle: math.pi / 4,
                child: Container(width: 6.5, height: 6.5, color: paper.accent),
              ),
              const SizedBox(width: 12),
              Text(
                surahName,
                style: TextStyle(
                  fontFamily: kFontDisplay,
                  color: paper.accent,
                  fontSize: 21,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(width: 12),
              Transform.rotate(
                angle: math.pi / 4,
                child: Container(width: 6.5, height: 6.5, color: paper.accent),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Floating Surah · Page badge shown while scrolling in Card mode (`سورة البقرة · ٢٠`).
class FloatingSurahBadge extends StatelessWidget {
  const FloatingSurahBadge({
    super.key,
    required this.surahName,
    required this.pageNumber,
    required this.paper,
  });

  final String surahName;
  final int pageNumber;
  final MushafPaperPalette paper;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
      decoration: BoxDecoration(
        color: paper.paper.withValues(alpha: 0.96),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: paper.line, width: 1.2),
        boxShadow: const [BoxShadow(color: Color(0x1C000000), blurRadius: 8, offset: Offset(0, 2))],
      ),
      child: Directionality(
        textDirection: TextDirection.rtl,
        child: Text(
          '$surahName · ${toArabicDigits(pageNumber)}',
          style: TextStyle(
            fontFamily: kFontUi,
            color: paper.accent,
            fontSize: 12.5,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
    );
  }
}

/// Individual Ayah Card template matching `93-mushaf-ayah-cards-fatiha.jpg`, `94`, `97`.
/// Accepts plain [text] OR pre-colored [tajweedSpans] from `tajweed_at`.
class AyahCard extends StatelessWidget {
  const AyahCard({
    super.key,
    required this.text,
    required this.number,
    required this.paper,
    this.tajweedSpans,
    this.highlighted = false,
    this.fontSize = 24,
    this.onTap,
    this.onLongPress,
  });

  final String text;
  final int number;
  final MushafPaperPalette paper;
  final List<InlineSpan>? tajweedSpans;
  final bool highlighted;
  final double fontSize;
  final VoidCallback? onTap;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: highlighted ? paper.selection : paper.paper,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: highlighted ? paper.accent : paper.line, width: highlighted ? 1.4 : 1),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        onLongPress: onLongPress,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
          child: Directionality(
            textDirection: TextDirection.rtl,
            child: RichText(
              textAlign: TextAlign.start,
              text: TextSpan(
                style: TextStyle(
                  fontFamily: kFontQuran,
                  color: paper.ink,
                  fontSize: fontSize,
                  height: 2.0,
                ),
                children: [
                  if (tajweedSpans != null)
                    ...tajweedSpans!
                  else
                    TextSpan(text: text),
                  if (!RegExp(r'[\u06DD\u0660-\u0669\uF500-\uF8FF]\s*$').hasMatch(text))
                    TextSpan(
                      text: ' ۝${toArabicDigits(number)}',
                      style: TextStyle(
                        fontFamily: kFontQuran,
                        color: paper.accent,
                        fontSize: fontSize * 0.9,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Floating Ayah Actions Pill matching `03e-reader-ayah-actions.jpg` (Bookmark, Translation/Tafsir, Play, Copy).
class AyahActionsPill extends StatelessWidget {
  const AyahActionsPill({
    super.key,
    required this.paper,
    this.onSaveBookmark,
    this.onTafsirOrTranslation,
    this.onPlay,
    this.onCopy,
    this.removeMark = false,
  });

  /// The selected ayah is the saved one: the save button removes the mark (showAnnotation).
  final bool removeMark;
  final MushafPaperPalette paper;
  final VoidCallback? onSaveBookmark;
  final VoidCallback? onTafsirOrTranslation;
  final VoidCallback? onPlay;
  final VoidCallback? onCopy;

  @override
  Widget build(BuildContext context) {
    return MihrabModalPop(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: paper.paper,
          borderRadius: BorderRadius.circular(999),
          border: Border.all(color: paper.line, width: 1.2),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 16, offset: Offset(0, 6))],
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            IconButton(
              visualDensity: VisualDensity.compact,
              tooltip: removeMark ? 'إزالة نقطة الحفظ' : 'حفظ موضع التقدم',
              onPressed: onSaveBookmark,
              icon: MihrabSvgIcon(
                innerSvg: removeMark
                    ? '${MihrabIcons.readerSaveDisk}<path d="M3 3l18 18" stroke-width="2.2"/>'
                    : MihrabIcons.readerSaveDisk,
                color: paper.accent,
                size: 20,
                strokeWidth: 1.8,
              ),
            ),
            if (onPlay != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'تشغيل هذه الآية',
                onPressed: onPlay,
                icon: MihrabSvgIcon(innerSvg: MihrabIcons.readerPlayFilled, color: paper.accent, size: 21),
              ),
            if (onTafsirOrTranslation != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                tooltip: 'عرض الترجمة',
                onPressed: onTafsirOrTranslation,
                icon: MihrabSvgIcon(innerSvg: MihrabIcons.readerTranslate, color: paper.accent, size: 20, strokeWidth: 1.8),
              ),
            if (onCopy != null)
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: onCopy,
                icon: MihrabSvgIcon(innerSvg: MihrabIcons.copy, color: paper.accent, size: 19, strokeWidth: 1.7),
              ),
          ],
        ),
      ),
    );
  }
}

/// Surah Index Bottom Sheet matching `03f-reader-index.jpg`. Pops the selected page number (1..604).
class MushafIndexSheet extends StatefulWidget {
  const MushafIndexSheet({
    super.key,
    required this.paper,
    required this.surahs,
  });

  final MushafPaperPalette paper;
  final List<({int number, String name, int page})> surahs;

  @override
  State<MushafIndexSheet> createState() => _MushafIndexSheetState();
}

class _MushafIndexSheetState extends State<MushafIndexSheet> {
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final i18n = MihrabI18n.of(context);
    final q = _query.trim();
    final shown = q.isEmpty
        ? widget.surahs
        : widget.surahs.where((s) => s.name.contains(q) || '${s.number}' == q).toList();

    return Container(
      height: MediaQuery.sizeOf(context).height * 0.72,
      decoration: BoxDecoration(
        color: p.paper,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22)),
        border: Border(top: BorderSide(color: p.line)),
      ),
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    i18n.tr('سور الورد', 'Surah Index'),
                    style: TextStyle(color: p.ink, fontSize: 18, fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: Icon(Icons.close_rounded, color: p.ink),
                ),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
            child: TextField(
              style: TextStyle(color: p.ink),
              decoration: InputDecoration(
                filled: true,
                fillColor: p.background.withValues(alpha: 0.45),
                hintText: i18n.tr('اسم السورة أو رقمها', 'Surah name or number'),
                hintStyle: TextStyle(color: p.muted),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: p.line),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: p.accent, width: 1.5),
                ),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ListView.separated(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              itemCount: shown.length,
              separatorBuilder: (_, _) => Divider(height: 1, color: p.line.withValues(alpha: 0.6)),
              itemBuilder: (context, i) {
                final s = shown[i];
                return ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
                  title: Directionality(
                    textDirection: TextDirection.rtl,
                    child: Text(
                      s.name,
                      style: TextStyle(
                        fontFamily: kFontUi,
                        color: p.accent,
                        fontSize: 16.5,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  subtitle: Text(
                    i18n.language.code == 'ar'
                        ? 'السورة ${s.number} · الصفحة ${s.page}'
                        : 'Surah ${s.number} · Page ${s.page}',
                    style: TextStyle(color: p.muted, fontSize: 12.5),
                  ),
                  onTap: () => Navigator.pop(context, s.page),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Reader Settings Overlay Card matching `03g-reader-settings.jpg`:
/// Paper theme dropdown, Mushaf Frame toggle, Riwaya dropdown, Tajweed toggle + "حفص فقط", and "أتممت ورد القراءة".
class MushafSettingsSheet extends StatelessWidget {
  const MushafSettingsSheet({
    super.key,
    required this.paper,
    required this.paperTheme,
    required this.showFrame,
    required this.tajweed,
    required this.riwaya,
    required this.onPaperThemeChanged,
    required this.onShowFrameChanged,
    required this.onTajweedChanged,
    this.onRiwayaChanged,
    this.onCompleteWird,
    this.hafs = true,
    this.translationEnabled = false,
    this.translationLanguage = 'en',
    this.onTranslationEnabled,
    this.onTranslationLanguage,
    this.completeLabel,
    this.busy = false,
  });

  /// Tajweed and translations exist for Hafs only (refreshTajweed / updateTranslationControls).
  final bool hafs;
  final bool translationEnabled;
  final String translationLanguage;
  final ValueChanged<bool>? onTranslationEnabled;
  final ValueChanged<String>? onTranslationLanguage;
  final String? completeLabel;
  final bool busy;

  final MushafPaperPalette paper;
  final MushafPaperTheme paperTheme;
  final bool showFrame;
  final bool tajweed;
  final String riwaya;
  final ValueChanged<MushafPaperTheme> onPaperThemeChanged;
  final ValueChanged<bool> onShowFrameChanged;
  final ValueChanged<bool> onTajweedChanged;
  final ValueChanged<String>? onRiwayaChanged;
  final VoidCallback? onCompleteWird;

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    return MihrabModalPop(
      child: Container(
        margin: const EdgeInsets.fromLTRB(10, 8, 10, 12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: paper.paper,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: paper.line, width: 1.2),
          boxShadow: const [BoxShadow(color: Color(0x38000000), blurRadius: 20, offset: Offset(0, 8))],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _ReaderSettingRow(
              paper: paper,
              label: i18n.t('settings.appearance', 'المظهر'),
              control: SizedBox(
                width: 158,
                child: MihrabSelect<MushafPaperTheme>.paper(
                  paper: paper,
                  value: paperTheme,
                  options: [
                    MihrabSelectOption(value: MushafPaperTheme.ivory, label: i18n.tr('ورق عاجي', 'Ivory Paper')),
                    MihrabSelectOption(value: MushafPaperTheme.night, label: i18n.tr('قراءة ليلية', 'Night Paper')),
                    MihrabSelectOption(value: MushafPaperTheme.app, label: i18n.tr('قالب التطبيق', 'App Theme')),
                  ],
                  onChanged: onPaperThemeChanged,
                ),
              ),
            ),
            const SizedBox(height: 10),
            _ReaderSettingRow(
              paper: paper,
              label: i18n.tr('إطار المصحف', 'Mushaf Frame'),
              control: Switch(
                      value: showFrame,
                      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? paper.paper : paper.muted),
                      trackColor: WidgetStateProperty.resolveWith(
                          (s) => s.contains(WidgetState.selected) ? paper.accent : paper.line.withValues(alpha: .45)),
                      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? paper.accent : paper.line),
                      onChanged: onShowFrameChanged,
                    ),
            ),
            const SizedBox(height: 10),
            _ReaderSettingRow(
              paper: paper,
              label: i18n.tr('رواية القراءة', 'Recitation Riwaya'),
              control: SizedBox(
                width: 158,
                child: MihrabSelect<String>.paper(
                  paper: paper,
                  value: riwaya,
                  options: [
                    MihrabSelectOption(value: 'hafs', label: i18n.tr('حفص عن عاصم', 'Hafs an Asim')),
                    MihrabSelectOption(value: 'warsh', label: i18n.tr('ورش عن نافع', 'Warsh an Nafi')),
                  ],
                  onChanged: (v) => onRiwayaChanged?.call(v),
                ),
              ),
            ),
            const SizedBox(height: 10),
            _ReaderSettingRow(
              paper: paper,
              label: i18n.tr('تلوين أحكام التجويد', 'Tajweed Coloring'),
              control: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(
                      color: paper.background,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: paper.line),
                    ),
                    child: Text(
                      i18n.tr('حفص فقط', 'Hafs only'),
                      style: TextStyle(color: paper.muted, fontSize: 11),
                    ),
                  ),
                  const SizedBox(width: 6),
                  Switch(
                      value: hafs && tajweed,
                      thumbColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? paper.paper : paper.muted),
                      trackColor: WidgetStateProperty.resolveWith(
                          (s) => s.contains(WidgetState.selected) ? paper.accent : paper.line.withValues(alpha: .45)),
                      trackOutlineColor: WidgetStateProperty.resolveWith((s) => s.contains(WidgetState.selected) ? paper.accent : paper.line),
                      onChanged: hafs ? onTajweedChanged : null,
                    ),
                ],
              ),
            ),
            // Translation on/off and language are desktop settings; the phone reads translations from
            // the long-press sheet, which has its own language picker.
            if (onCompleteWird != null) ...[
              const SizedBox(height: 14),
              Material(
                color: paper.accent,
                borderRadius: BorderRadius.circular(14),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: busy ? null : onCompleteWird,
                  child: SizedBox(
                    height: 44,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(Icons.check_rounded, size: 18, color: paper.paper),
                        const SizedBox(width: 6),
                        Text(
                          completeLabel ?? i18n.tr('أتممت ورد القراءة', 'Completed Reading Routine'),
                          style: TextStyle(color: paper.paper, fontSize: 14, fontWeight: FontWeight.w700),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _ReaderSettingRow extends StatelessWidget {
  const _ReaderSettingRow({
    required this.paper,
    required this.label,
    required this.control,
  });

  final MushafPaperPalette paper;
  final String label;
  final Widget control;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
      decoration: BoxDecoration(
        color: paper.background.withValues(alpha: 0.4),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: paper.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: TextStyle(color: paper.ink, fontSize: 14, fontWeight: FontWeight.w600),
            ),
          ),
          control,
        ],
      ),
    );
  }
}

/// Applies Capacitor's 3D perspective page-turn transform (`perspective: 1500px`, `rotateY`)
/// to each PageView child when turning pages. Automatically becomes a flat zero-overhead transform in Eco mode.
class MushafFlipTransform extends StatelessWidget {
  const MushafFlipTransform({
    super.key,
    required this.delta,
    required this.child,
  });

  /// Signed offset from current page (`pageIndex - currentPageValue`).
  final double delta;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final perf = MihrabPerfConfig.of(context);
    if (!perf.enableSwipePreview || delta.abs() < 0.001) return child;
    final clamped = delta.clamp(-1.0, 1.0);
    final angle = clamped * (math.pi * 0.22);
    final matrix = Matrix4.identity()
      ..setEntry(3, 2, 0.00075)
      ..rotateY(angle);
    return Transform(
      alignment: clamped > 0 ? Alignment.centerLeft : Alignment.centerRight,
      transform: matrix,
      child: Stack(
        fit: StackFit.expand,
        children: [
          child,
          if (clamped.abs() > 0.02)
            IgnorePointer(
              child: ColoredBox(
                color: Colors.black.withValues(alpha: (clamped.abs() * 0.14).clamp(0.0, 0.18)),
              ),
            ),
        ],
      ),
    );
  }
}

/// Frees the mushaf frame images (leaving the reader, or memory pressure).
void clearMushafFrameCache() => _LeafFramePainter.clearWeave();

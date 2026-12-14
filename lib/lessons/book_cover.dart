// High-craft, GPU-friendly book covers, scholar calligraphic medallions, and lesson artwork badges.
// Features:
// - Authentic Islamic manuscript top book crest ornament (no sparkle/AI star icons!)
// - Small, refined edition stamp on cover (e.g. "الشرح القديم") without brackets
// - Heart icon for favorites & Bookmark icon for custom playlists
// - Automatically adapts to all 3 Mihrab performance tiers (Full 3D / Balanced 3D / Eco 2D flat)
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../perf/performance_mode.dart';
import '../theme.dart';
import 'library_formatting.dart';

String? _cleanEditionStamp(String? raw) {
  if (raw == null) return null;
  final s = raw.replaceAll(RegExp(r'[\[\]\(\)«»]'), '').trim();
  return s.isEmpty ? null : s;
}

/// 3D Hardcover book cover (flattens gracefully to crisp 2D in Eco mode).
/// Wrapped in [RepaintBoundary] so scrolling shelves stays locked at 60/120fps.
class MihrabBookCover extends StatelessWidget {
  const MihrabBookCover({
    super.key,
    required this.title,
    required this.authorShort,
    required this.field,
    this.editionNote,
    this.width = 122,
    this.height = 166,
    this.progress = 0.0,
    this.downloaded = false,
    this.isFavorite = false,
    this.inPlaylist = false,
    this.hasAudio = false,
    this.compact = false,
    this.forceFlat = false,
    this.devVisibility,
  });

  final String title;
  final String authorShort;
  final String field;
  final String? editionNote;
  final double width;
  final double height;
  final double progress;
  final bool downloaded;
  final bool isFavorite;
  final bool inPlaylist;
  final bool hasAudio;
  final bool compact;
  final bool forceFlat;

  /// Developer mode only: true = shown to users (eye), false = hidden from users (eye with a slash).
  final bool? devVisibility;

  /// Status badges and the edition stamp. With a stamp, the badges split to both sides of it on
  /// one line so the stamp stays at the top instead of being pushed down.
  List<Widget> _badgesAndStamp(BuildContext context, Color foil, String? stamp) {
    final p = MihrabPalette.of(context);
    final badges = <Widget>[
      if (devVisibility != null)
        _CoverBadgeDot(icon: devVisibility! ? Icons.visibility_rounded : Icons.visibility_off_rounded, color: foil),
      if (hasAudio) _CoverBadgeDot(icon: Icons.headphones_rounded, color: foil),
      if (downloaded) _CoverBadgeDot(icon: Icons.download_done_rounded, color: foil),
      if (inPlaylist) _CoverBadgeDot(icon: Icons.bookmark_rounded, color: foil),
      if (isFavorite) _CoverBadgeDot(icon: Icons.favorite_rounded, color: p.isClassic ? foil : const Color(0xFFF08A8A)),
    ];
    Widget group(List<Widget> items, MainAxisAlignment align) => Row(
          mainAxisAlignment: align,
          children: [
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(width: 3),
              items[i],
            ],
          ],
        );
    if (stamp == null) {
      return [
        if (badges.isNotEmpty)
          Padding(padding: const EdgeInsets.only(bottom: 3), child: group(badges, MainAxisAlignment.end)),
      ];
    }
    final stampChip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.32),
        borderRadius: BorderRadius.circular(99),
        border: Border.all(color: foil.withValues(alpha: 0.58), width: 0.7),
      ),
      // Never cut the stamp: shrink it a little when the cover is too narrow.
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
        stamp,
        maxLines: 1,
        style: TextStyle(
          fontSize: width >= 145 ? 9.5 : 8.2,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.1,
          color: foil,
          height: 1.15,
        ),
      ),
      ),
    );
    final half = (badges.length + 1) ~/ 2;
    // Fast O(1) width estimate (avoids synchronous TextPainter.layout during every build).
    final charW = width >= 145 ? 5.6 : 4.8;
    final stampW = stamp.length * charW + 14.0;
    final sideW = half * 15.0 + (half - 1).clamp(0, 9) * 3.0;
    // Inner usable width of the cover face (frame padding included).
    final inner = width - 30;
    final fitsOneRow = badges.isEmpty || stampW + 2 * (sideW + 4) <= inner;
    if (fitsOneRow) {
      return [
        Padding(
          padding: const EdgeInsets.only(top: 2, bottom: 4),
          child: Row(
            children: [
              Expanded(child: group(badges.sublist(0, half), MainAxisAlignment.start)),
              SizedBox(width: stampW < inner ? stampW : inner, child: stampChip),
              Expanded(child: group(badges.sublist(half), MainAxisAlignment.end)),
            ],
          ),
        ),
      ];
    }
    return [
      Padding(padding: const EdgeInsets.only(top: 2, bottom: 3), child: Center(child: stampChip)),
      Padding(padding: const EdgeInsets.only(bottom: 3), child: group(badges, MainAxisAlignment.center)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final perf = MihrabPerfConfig.of(context);
    final p = MihrabPalette.of(context);
    final rtl = Directionality.of(context) == TextDirection.rtl;
    final flat = forceFlat || perf.isEco;
    final base = fieldAccentColor(context, field);
    final foil = fieldFoilColor(context, base);
    final stamp = _cleanEditionStamp(editionNote);

    final pageDepth = flat ? 0.0 : (compact ? 4.5 : 7.5);
    final spineWidth = compact ? 6.0 : 10.0;
    final titleFontSize = compact
        ? (width < 60 ? 8.5 : 10.5)
        : (width >= 150 ? 16.5 : (width >= 120 ? 13.6 : 12.0));
    final authorFontSize = compact ? 7.5 : (width >= 150 ? 11.5 : 9.6);
    final maxLines = compact ? 2 : (stamp != null ? 3 : (width >= 145 ? 4 : 3));

    return RepaintBoundary(
      child: SizedBox(
        width: width,
        height: height,
        child: CustomPaint(
          painter: _HardcoverBookPainter(
            baseColor: base,
            foilColor: foil,
            isDark: p.isDark,
            isClassic: p.isClassic,
            rtl: rtl,
            flat: flat,
            fullDetail: perf.isFull && !compact,
            showTopCrest: !compact && width >= 88,
            pageDepth: pageDepth,
            spineWidth: spineWidth,
          ),
          child: Padding(
            // Inset text neatly away from the spine groove, top book crest, and 3D fore-edge pages.
            padding: EdgeInsets.only(
              left: rtl ? (pageDepth + (compact ? 5 : 10)) : (spineWidth + (compact ? 4 : 9)),
              right: rtl ? (spineWidth + (compact ? 4 : 9)) : (pageDepth + (compact ? 5 : 10)),
              top: compact ? 5 : 16,
              bottom: compact ? 5 : (flat ? 10 : 14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (!compact) ..._badgesAndStamp(context, foil, stamp),
                Expanded(
                  child: Center(
                    child: width < 48
                        ? Icon(
                            Icons.menu_book_rounded,
                            size: 16,
                            color: foil.withValues(alpha: 0.92),
                          )
                        : Text(
                            title,
                            maxLines: maxLines,
                            overflow: TextOverflow.ellipsis,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontFamily: kFontDisplay,
                              fontSize: titleFontSize,
                              fontWeight: FontWeight.w700,
                              height: 1.24,
                              color: const Color(0xFFFAF6EE),
                            ),
                          ),
                  ),
                ),
                if (!compact && authorShort.isNotEmpty) ...[
                  Container(
                    height: 1,
                    margin: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                    color: foil.withValues(alpha: 0.35),
                  ),
                  Text(
                    authorShort,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: authorFontSize,
                      fontWeight: FontWeight.w600,
                      color: foil.withValues(alpha: 0.92),
                    ),
                  ),
                ],
                if (progress > 0 && !compact) ...[
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(99),
                    child: SizedBox(
                      height: 3,
                      child: LinearProgressIndicator(
                        value: progress.clamp(0.0, 1.0),
                        backgroundColor: Colors.black.withValues(alpha: 0.32),
                        valueColor: AlwaysStoppedAnimation(foil),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _CoverBadgeDot extends StatelessWidget {
  const _CoverBadgeDot({required this.icon, required this.color});
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(2.5),
      decoration: BoxDecoration(
        color: Colors.black.withValues(alpha: 0.40),
        shape: BoxShape.circle,
      ),
      child: Icon(icon, size: 10, color: color),
    );
  }
}

class _HardcoverBookPainter extends CustomPainter {
  const _HardcoverBookPainter({
    required this.baseColor,
    required this.foilColor,
    required this.isDark,
    required this.isClassic,
    required this.rtl,
    required this.flat,
    required this.fullDetail,
    required this.showTopCrest,
    required this.pageDepth,
    required this.spineWidth,
  });

  final Color baseColor;
  final Color foilColor;
  final bool isDark;
  final bool isClassic;
  final bool rtl;
  final bool flat;
  final bool fullDetail;
  final bool showTopCrest;
  final double pageDepth;
  final double spineWidth;

  @override
  void paint(Canvas canvas, Size size) {
    final w = size.width;
    final h = size.height;
    final bottomLift = flat ? 0.0 : (pageDepth * 0.52);

    // Book board geometry (RTL books bind on the RIGHT, pages show on the LEFT).
    final double boardLeft = rtl ? pageDepth : 0.0;
    final double boardRight = rtl ? w : (w - pageDepth);
    final double boardBottom = h - bottomLift;

    final boardRect = Rect.fromLTRB(boardLeft, 0, boardRight, boardBottom);
    final boardRadius = BorderRadius.only(
      topLeft: Radius.circular(rtl ? 6 : 3),
      bottomLeft: Radius.circular(rtl ? 6 : 3),
      topRight: Radius.circular(rtl ? 3 : 6),
      bottomRight: Radius.circular(rtl ? 3 : 6),
    );
    final boardRRect = boardRadius.toRRect(boardRect);

    // 1. Zero-blur layered 3D drop shadow (10x faster on mobile GPUs than MaskFilter.blur; disabled in Eco mode).
    if (!flat) {
      final outerShadow = Rect.fromLTRB(
        boardLeft + (rtl ? -pageDepth * 0.72 : 2.5),
        4.5,
        boardRight + (rtl ? -1.5 : pageDepth * 0.72),
        h + 1.5,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(outerShadow, const Radius.circular(8)),
        Paint()..color = Colors.black.withValues(alpha: isDark ? 0.24 : 0.12),
      );
      if (fullDetail) {
        final innerShadow = Rect.fromLTRB(
          boardLeft + (rtl ? -pageDepth * 0.45 : 1.5),
          2.5,
          boardRight + (rtl ? -1 : pageDepth * 0.45),
          h,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(innerShadow, const Radius.circular(7)),
          Paint()..color = Colors.black.withValues(alpha: isDark ? 0.26 : 0.13),
        );
      }

      // 2. Back cover lip & ivory paper page block (authentic 3D hardcover thickness).
      final backRect = Rect.fromLTRB(
        rtl ? 0 : 2,
        3.5,
        rtl ? w - 2 : w,
        h - 1,
      );
      final backColor = Color.lerp(baseColor, Colors.black, 0.36)!;
      canvas.drawRRect(
        RRect.fromRectAndRadius(backRect, const Radius.circular(6)),
        Paint()..color = backColor,
      );

      final pagesRect = Rect.fromLTRB(
        rtl ? 1.5 : boardRight - 3,
        2.5,
        rtl ? boardLeft + 3 : w - 1.5,
        h - 2.2,
      );
      final paperLight = isClassic ? const Color(0xFFE4E4E2) : const Color(0xFFF3ECDD);
      final paperShade = isClassic ? const Color(0xFFBDBDBA) : const Color(0xFFD5C8AE);
      canvas.drawRRect(
        RRect.fromRectAndRadius(pagesRect, const Radius.circular(4)),
        Paint()
          ..shader = LinearGradient(
            begin: rtl ? Alignment.centerLeft : Alignment.centerRight,
            end: rtl ? Alignment.centerRight : Alignment.centerLeft,
            colors: [paperShade, paperLight, paperShade],
            stops: const [0.0, 0.45, 1.0],
          ).createShader(pagesRect),
      );

      final bottomPages = Rect.fromLTRB(
        rtl ? 2.5 : boardLeft + 3,
        boardBottom - 2,
        rtl ? boardRight - 3 : w - 2.5,
        h - 2.2,
      );
      canvas.drawRRect(
        RRect.fromRectAndRadius(bottomPages, const Radius.circular(3)),
        Paint()..color = paperLight.withValues(alpha: 0.92),
      );

      if (fullDetail && pageDepth >= 6) {
        final linePaint = Paint()
          ..color = Colors.black.withValues(alpha: 0.08)
          ..strokeWidth = 0.6;
        for (var dx = 2.5; dx < pageDepth - 1.5; dx += 2.0) {
          final x = rtl ? dx : (w - dx);
          canvas.drawLine(Offset(x, 5), Offset(x, h - 4), linePaint);
        }
      }
    }

    // 3. Front hardcover face with rich leather/cloth lighting gradient.
    final lighter = Color.lerp(baseColor, Colors.white, flat ? 0.04 : 0.14)!;
    final darker = Color.lerp(baseColor, Colors.black, flat ? 0.12 : 0.28)!;
    canvas.drawRRect(
      boardRRect,
      Paint()
        ..shader = LinearGradient(
          begin: rtl ? Alignment.topRight : Alignment.topLeft,
          end: rtl ? Alignment.bottomLeft : Alignment.bottomRight,
          colors: [lighter, baseColor, darker],
          stops: const [0.0, 0.45, 1.0],
        ).createShader(boardRect),
    );

    // 4. Spine highlight + recessed binding hinge groove.
    final spineX = rtl ? (boardRight - spineWidth) : (boardLeft + spineWidth);
    final spineRect = rtl
        ? Rect.fromLTRB(spineX, boardRect.top, boardRight, boardRect.bottom)
        : Rect.fromLTRB(boardLeft, boardRect.top, spineX, boardRect.bottom);
    canvas.save();
    canvas.clipRRect(boardRRect);
    canvas.drawRect(
      spineRect,
      Paint()
        ..shader = LinearGradient(
          begin: rtl ? Alignment.centerRight : Alignment.centerLeft,
          end: rtl ? Alignment.centerLeft : Alignment.centerRight,
          colors: [
            Colors.white.withValues(alpha: flat ? 0.06 : 0.14),
            Colors.black.withValues(alpha: flat ? 0.14 : 0.28),
          ],
        ).createShader(spineRect),
    );
    canvas.drawLine(
      Offset(spineX, boardRect.top),
      Offset(spineX, boardRect.bottom),
      Paint()
        ..color = Colors.black.withValues(alpha: 0.34)
        ..strokeWidth = 1.1,
    );
    canvas.drawLine(
      Offset(rtl ? spineX - 1.2 : spineX + 1.2, boardRect.top),
      Offset(rtl ? spineX - 1.2 : spineX + 1.2, boardRect.bottom),
      Paint()
        ..color = Colors.white.withValues(alpha: 0.14)
        ..strokeWidth = 0.8,
    );

    // 5. Inner Islamic manuscript frame + Top Book Crest Ornament (زخرفة الكتاب العلوية).
    if (boardRect.width >= 68) {
      final frameRect = Rect.fromLTRB(
        rtl ? boardLeft + 6 : spineX + 5.5,
        boardRect.top + 6.5,
        rtl ? spineX - 5.5 : boardRight - 6,
        boardRect.bottom - 6.5,
      );
      final framePaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.85
        ..color = foilColor.withValues(alpha: fullDetail ? 0.44 : 0.32);
      canvas.drawRRect(
        RRect.fromRectAndRadius(frameRect, const Radius.circular(3.5)),
        framePaint,
      );

      // Authentic horizontal bookbinding top finial/crest centered along the top edge.
      if (showTopCrest && frameRect.width >= 66) {
        final cx = frameRect.center.dx;
        final cy = frameRect.top + 5.5;
        final halfWing = (frameRect.width * 0.28).clamp(16.0, 32.0);
        final crestStroke = Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.9
          ..color = foilColor.withValues(alpha: 0.62);
        final crestFill = Paint()
          ..style = PaintingStyle.fill
          ..color = foilColor.withValues(alpha: 0.72);

        // Central manuscript diamond cartouche
        final diamond = Path()
          ..moveTo(cx, cy - 3.6)
          ..lineTo(cx + 4.4, cy)
          ..lineTo(cx, cy + 3.6)
          ..lineTo(cx - 4.4, cy)
          ..close();
        canvas.drawPath(diamond, crestFill);

        // Delicate flanking stepped manuscript wings + end beads
        canvas.drawLine(Offset(cx - 7, cy), Offset(cx - halfWing, cy), crestStroke);
        canvas.drawLine(Offset(cx + 7, cy), Offset(cx + halfWing, cy), crestStroke);
        canvas.drawCircle(Offset(cx - halfWing - 1.5, cy), 1.3, crestFill);
        canvas.drawCircle(Offset(cx + halfWing + 1.5, cy), 1.3, crestFill);
        if (fullDetail) {
          // Subtle inner crescent arches flanking the central diamond
          final innerArc = Path()
            ..moveTo(cx - 11, cy - 2.0)
            ..quadraticBezierTo(cx - 8, cy, cx - 11, cy + 2.0)
            ..moveTo(cx + 11, cy - 2.0)
            ..quadraticBezierTo(cx + 8, cy, cx + 11, cy + 2.0);
          canvas.drawPath(innerArc, crestStroke);
        }
      }

      // Subtle corner brackets in Full mode
      if (fullDetail && frameRect.width >= 82) {
        final cornerPaint = Paint()
          ..color = foilColor.withValues(alpha: 0.46)
          ..style = PaintingStyle.fill;
        for (final pt in [
          frameRect.topLeft,
          frameRect.topRight,
          frameRect.bottomLeft,
          frameRect.bottomRight,
        ]) {
          canvas.drawCircle(pt, 1.5, cornerPaint);
        }
      }
    }

    // 6. Subtle top-edge highlight on front board.
    if (!flat) {
      canvas.drawLine(
        Offset(boardLeft + 2, 0.6),
        Offset(boardRight - 2, 0.6),
        Paint()
          ..color = Colors.white.withValues(alpha: 0.18)
          ..strokeWidth = 1.0,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _HardcoverBookPainter old) =>
      old.baseColor != baseColor ||
      old.foilColor != foilColor ||
      old.isDark != isDark ||
      old.isClassic != isClassic ||
      old.rtl != rtl ||
      old.flat != flat ||
      old.fullDetail != fullDetail ||
      old.showTopCrest != showTopCrest ||
      old.pageDepth != pageDepth ||
      old.spineWidth != spineWidth;
}

/// Dignified calligraphic scholar medallion (unified, copyright-free, zero network overhead).
class ScholarAvatar extends StatelessWidget {
  const ScholarAvatar({
    super.key,
    required this.shortName,
    required this.field,
    this.size = 62,
    this.highlighted = false,
  });

  final String shortName;
  final String field;
  final double size;
  final bool highlighted;

  @override
  Widget build(BuildContext context) {
    final perf = MihrabPerfConfig.of(context);
    final p = MihrabPalette.of(context);
    final base = fieldAccentColor(context, field);
    final foil = fieldFoilColor(context, base);
    final emblem = size < 38
        ? (shortName.trim().isEmpty ? 'ع' : shortName.trim().characters.first)
        : scholarEmblemText(shortName);
    final fontSize = size >= 76 ? 15.0 : (size >= 58 ? 12.2 : (size < 38 ? 12.5 : 10.2));

    return RepaintBoundary(
      child: SizedBox(
        width: size,
        height: size,
        child: CustomPaint(
          painter: _ScholarMedallionPainter(
            baseColor: base,
            foilColor: highlighted ? p.accentPrimary : foil,
            eco: perf.isEco,
            fullDetail: perf.isFull,
            highlighted: highlighted,
          ),
          child: Center(
            child: Padding(
              padding: EdgeInsets.symmetric(horizontal: size * 0.14),
              child: Text(
                emblem,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: TextAlign.center,
                style: TextStyle(
                  fontFamily: kFontDisplay,
                  fontSize: fontSize,
                  fontWeight: FontWeight.w700,
                  height: 1.15,
                  color: const Color(0xFFFAF6EE),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScholarMedallionPainter extends CustomPainter {
  const _ScholarMedallionPainter({
    required this.baseColor,
    required this.foilColor,
    required this.eco,
    required this.fullDetail,
    required this.highlighted,
  });

  final Color baseColor;
  final Color foilColor;
  final bool eco;
  final bool fullDetail;
  final bool highlighted;

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.width / 2;

    if (!eco) {
      canvas.drawCircle(
        center + const Offset(0, 2.2),
        radius - 0.5,
        Paint()..color = Colors.black.withValues(alpha: 0.20),
      );
    }

    final discRect = Rect.fromCircle(center: center, radius: radius - 1.5);
    final paint = Paint();
    if (eco) {
      paint.color = baseColor;
    } else {
      paint.shader = RadialGradient(
        center: const Alignment(-0.3, -0.35),
        radius: 1.05,
        colors: [
          Color.lerp(baseColor, Colors.white, 0.16)!,
          baseColor,
          Color.lerp(baseColor, Colors.black, 0.28)!,
        ],
      ).createShader(discRect);
    }
    canvas.drawCircle(center, radius - 1.5, paint);

    if (fullDetail && radius >= 26) {
      final starPaint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.7
        ..color = foilColor.withValues(alpha: 0.14);
      final r = radius * 0.62;
      for (final rot in [0.0, math.pi / 4]) {
        canvas.save();
        canvas.translate(center.dx, center.dy);
        canvas.rotate(rot);
        canvas.drawRect(Rect.fromCenter(center: Offset.zero, width: r * 1.4, height: r * 1.4), starPaint);
        canvas.restore();
      }
    }

    canvas.drawCircle(
      center,
      radius - 1.5,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = highlighted ? 2.0 : 1.15
        ..color = foilColor.withValues(alpha: highlighted ? 0.95 : 0.55),
    );
    if (!eco) {
      canvas.drawCircle(
        center,
        radius - 4.5,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 0.65
          ..color = foilColor.withValues(alpha: 0.28),
      );
    }
  }

  @override
  bool shouldRepaint(covariant _ScholarMedallionPainter old) =>
      old.baseColor != baseColor ||
      old.foilColor != foilColor ||
      old.eco != eco ||
      old.fullDetail != fullDetail ||
      old.highlighted != highlighted;
}

/// Rich audiobook-style thumbnail badge for individual lesson rows.
class LessonThumbBadge extends StatelessWidget {
  const LessonThumbBadge({
    super.key,
    required this.index,
    required this.field,
    this.isActive = false,
    this.isPlaying = false,
    this.isDone = false,
    this.size = 46,
  });

  final int index;
  final String field;
  final bool isActive;
  final bool isPlaying;
  final bool isDone;
  final double size;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final base = fieldAccentColor(context, field);
    final foil = fieldFoilColor(context, base);
    final eco = MihrabPerfConfig.of(context).isEco;

    return RepaintBoundary(
      child: Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(12),
          color: isActive ? p.accentPrimary : base,
          gradient: (eco || isActive)
              ? null
              : LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [
                    Color.lerp(base, Colors.white, 0.12)!,
                    Color.lerp(base, Colors.black, 0.24)!,
                  ],
                ),
          border: Border.all(
            color: isActive ? p.accentPrimary : foil.withValues(alpha: 0.42),
            width: isActive ? 1.4 : 0.9,
          ),
        ),
        child: Stack(
          children: [
            PositionedDirectional(
              start: 4,
              top: 5,
              bottom: 5,
              child: Container(
                width: 1.5,
                decoration: BoxDecoration(
                  color: (isActive ? p.onAccent : foil).withValues(alpha: 0.28),
                  borderRadius: BorderRadius.circular(2),
                ),
              ),
            ),
            Center(
              child: Icon(
                isActive
                    ? (isPlaying ? Icons.graphic_eq_rounded : Icons.play_arrow_rounded)
                    : (isDone ? Icons.check_rounded : Icons.play_arrow_rounded),
                size: isActive ? 22 : 20,
                color: isActive ? p.onAccent : const Color(0xFFFAF6EE),
              ),
            ),
            PositionedDirectional(
              bottom: 2,
              end: 3,
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 0.5),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: isActive ? 0.28 : 0.44),
                  borderRadius: BorderRadius.circular(5),
                ),
                child: Text(
                  '${index + 1}',
                  style: TextStyle(
                    fontSize: 8.5,
                    fontWeight: FontWeight.w700,
                    color: isActive ? p.onAccent : foil,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

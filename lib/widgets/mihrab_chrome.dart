// Shared visual chrome (from mihrab-phone CSS):
// - 3-layer `.app-shell` backdrop with authentic per-theme/per-mode SVG pattern (respects Eco/Balanced/Full)
// - Top circular utility bar (Info, Language, Qibla) + Location/Clock pill bar
// - 6-tab bottom navigation bar (height 60, bgSecondary, active accentPrimary pill)
// - Shared `MihrabCardPanel` (with tier-aware shadow, ornament line, and full-mode interior pattern),
//   `MihrabPrimaryButton`, `MihrabSecondaryButton`, `MihrabOrnamentLine`.
import '../core/app_clock.dart';
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import 'mihrab_icons.dart';
import 'svg_canvas.dart';

/// Clean atmospheric `.app-shell` background inheriting the active Mihrab theme.
/// Decorative tiled SVG patterns have been removed for visual clarity and lower GPU overdraw.
class MihrabShellBackground extends StatelessWidget {
  const MihrabShellBackground({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: const Alignment(-0.25, -1.0),
          end: const Alignment(0.25, 1.0),
          colors: [
            Color.alphaBlend(p.accentPrimary.withValues(alpha: 0.045), p.bgPrimary),
            p.bgPrimary,
            p.bgSecondary,
          ],
          stops: const [0.0, 0.42, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// Decorative horizontal `--ornament-line` gradient rule used on cards and adhkar reader.
class MihrabOrnamentLine extends StatelessWidget {
  const MihrabOrnamentLine({super.key, this.width, this.height = 1.6});
  final double? width;
  final double height;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final perf = MihrabPerfConfig.of(context);
    if (!perf.enableCardOrnament) return const SizedBox.shrink();
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(gradient: p.ornamentGradient),
    );
  }
}

/// Exact `.card-panel` matching Capacitor style.css:
/// - Respects performance tiers (Eco: no shadow, no top ornament sheen, no interior pattern;
///   Balanced: light shadow + ornament sheen; Full: full shadow + ornament sheen + subtle card SVG pattern).
class MihrabCardPanel extends StatelessWidget {
  const MihrabCardPanel({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(14),
    this.radius = 20,
    this.elevated = false,
    this.showInteriorPattern = true,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final double radius;
  final bool elevated;
  final bool showInteriorPattern;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final perf = MihrabPerfConfig.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: elevated ? p.bgSurfaceElevated : p.bgSurface,
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: p.borderSubtle, width: 1),
        boxShadow: p.cardShadows(perf),
      ),
      child: Stack(
        children: [
          if (perf.enableCardOrnament)
            Positioned(
              top: 0,
              left: radius,
              right: radius,
              child: Container(
                height: 1.5,
                decoration: BoxDecoration(gradient: p.ornamentGradient),
              ),
            ),
          Material(
            type: MaterialType.transparency,
            borderRadius: BorderRadius.circular(radius),
            child: Padding(padding: padding, child: child),
          ),
        ],
      ),
    );
  }
}

/// Primary gradient button (height 40, radius 14, gradient-accent, 12.5 w700 onAccent text).
class MihrabPrimaryButton extends StatelessWidget {
  const MihrabPrimaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.svgIcon,
    this.height = 40,
    this.radius = 14,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? svgIcon;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final disabled = onPressed == null;
    return Opacity(
      opacity: disabled ? 0.5 : 1,
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          child: Ink(
            height: height,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              gradient: p.accentGradient,
              borderRadius: BorderRadius.circular(radius),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (svgIcon != null) ...[
                  MihrabSvgIcon(innerSvg: svgIcon!, size: 16, color: p.onAccent, strokeWidth: 1.9),
                  const SizedBox(width: 6),
                ] else if (icon != null) ...[
                  Icon(icon, size: 16, color: p.onAccent),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: p.onAccent,
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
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
}

/// Secondary button (height 40, radius 14 or 10, bgSecondary, borderSubtle, 12 w600).
class MihrabSecondaryButton extends StatelessWidget {
  const MihrabSecondaryButton({
    super.key,
    required this.label,
    required this.onPressed,
    this.icon,
    this.svgIcon,
    this.height = 40,
    this.radius = 14,
    this.borderColor,
    this.textColor,
    this.backgroundColor,
  });

  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final String? svgIcon;
  final double height;
  final double radius;
  final Color? borderColor;
  final Color? textColor;
  final Color? backgroundColor;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final fg = textColor ?? p.textPrimary;
    return Material(
      color: backgroundColor ?? p.bgSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(radius),
        side: BorderSide(color: borderColor ?? p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onPressed,
        child: SizedBox(
          height: height,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                if (svgIcon != null) ...[
                  MihrabSvgIcon(innerSvg: svgIcon!, size: 15, color: fg, strokeWidth: 1.8),
                  const SizedBox(width: 6),
                ] else if (icon != null) ...[
                  Icon(icon, size: 15, color: fg),
                  const SizedBox(width: 6),
                ],
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: fg,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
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
}

/// Top utility bar (3 circular buttons + location/clock bar) matching 01-prayers..06-settings.
class MihrabTopHeader extends StatefulWidget {
  const MihrabTopHeader({
    super.key,
    required this.place,
    this.showUtilityRow = true,
    this.onInfoTap,
    this.onLanguageTap,
    this.onQiblaTap,
    this.onLocationTap,
    this.fixedClock,
  });

  final String place;
  final bool showUtilityRow;
  final VoidCallback? onInfoTap;
  final VoidCallback? onLanguageTap;
  final VoidCallback? onQiblaTap;
  final VoidCallback? onLocationTap;
  final String? fixedClock;

  @override
  State<MihrabTopHeader> createState() => _MihrabTopHeaderState();
}

class _MihrabTopHeaderState extends State<MihrabTopHeader> {
  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final perf = MihrabPerfConfig.of(context);
    final spacious = !widget.showUtilityRow || MediaQuery.sizeOf(context).width >= 520;
    // Single ultra-compact top bar (~48dp) on phones; prominent city/country typography when space allows.
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 6, 12, 8),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: p.bgSurface,
          borderRadius: BorderRadius.circular(16),
          border: Border.all(color: p.borderSubtle),
          boxShadow: p.cardShadows(perf),
        ),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: spacious ? 10 : 7, vertical: spacious ? 7 : 5),
          child: Row(
            children: [
              Expanded(
                child: Material(
                  color: p.bgSecondary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: p.borderSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: widget.onLocationTap,
                    child: Padding(
                      padding: EdgeInsets.symmetric(horizontal: spacious ? 12 : 8, vertical: spacious ? 8 : 7),
                      child: Row(
                        children: [
                          Container(
                            width: spacious ? 9 : 7,
                            height: spacious ? 9 : 7,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: p.accentPrimary,
                            ),
                          ),
                          SizedBox(width: spacious ? 8 : 5),
                          Expanded(
                            child: Text(
                              widget.place.isEmpty ? '—' : widget.place,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: p.textPrimary,
                                fontSize: spacious ? 14.5 : 11.2,
                                fontWeight: spacious ? FontWeight.w700 : FontWeight.w600,
                              ),
                            ),
                          ),
                          SizedBox(width: spacious ? 8 : 5),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: _LiveClockText(
                              fixedClock: widget.fixedClock,
                              color: p.accentSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
              if (widget.showUtilityRow) ...[
                const SizedBox(width: 5),
                if (widget.onQiblaTap != null) ...[
                  _CircleUtilButton(svgIcon: MihrabIcons.qibla, onTap: widget.onQiblaTap),
                  const SizedBox(width: 4),
                ],
                _CircleUtilButton(svgIcon: MihrabIcons.globe, onTap: widget.onLanguageTap),
                const SizedBox(width: 4),
                _CircleUtilButton(svgIcon: MihrabIcons.info, onTap: widget.onInfoTap),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Isolated 1-second clock leaf so the rest of [MihrabTopHeader] never rebuilds every second,
/// and pauses automatically when the app goes to background to save battery.
class _LiveClockText extends StatefulWidget {
  const _LiveClockText({this.fixedClock, required this.color});
  final String? fixedClock;
  final Color color;

  @override
  State<_LiveClockText> createState() => _LiveClockTextState();
}

class _LiveClockTextState extends State<_LiveClockText> with WidgetsBindingObserver {
  Timer? _timer;
  DateTime _now = appNow();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _startTimer();
  }

  void _startTimer() {
    _timer?.cancel();
    if (widget.fixedClock != null) return;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() => _now = appNow());
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (mounted) setState(() => _now = appNow());
      _startTimer();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.hidden) {
      _timer?.cancel();
      _timer = null;
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _timer?.cancel();
    super.dispose();
  }

  String _formatClock(DateTime dt) {
    String two(int n) => n.toString().padLeft(2, '0');
    return '${two(dt.hour)}:${two(dt.minute)}:${two(dt.second)}';
  }

  @override
  Widget build(BuildContext context) {
    return Text(
      widget.fixedClock ?? _formatClock(_now),
      style: TextStyle(
        color: widget.color,
        fontSize: 12.2,
        fontWeight: FontWeight.w700,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }
}

class _CircleUtilButton extends StatelessWidget {
  const _CircleUtilButton({required this.svgIcon, this.onTap});
  final String svgIcon;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: p.bgSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(11),
        side: BorderSide(color: p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          width: 34,
          height: 34,
          child: Center(
            child: MihrabSvgIcon(
              innerSvg: svgIcon,
              size: 17,
              color: p.accentPrimary,
              strokeWidth: 1.75,
            ),
          ),
        ),
      ),
    );
  }
}

/// Exact 6-tab bottom navigation bar:
/// Exact Capacitor SVGs for Timings, Quran, Adhkar, Lessons, Settings; keeps Flutter's
/// `Icons.history_edu_outlined` for the Hadith tab per explicit user preference.
class MihrabBottomNav extends StatelessWidget {
  const MihrabBottomNav({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final items = <({String? svg, IconData? icon, String label})>[
      (svg: MihrabIcons.navPrayers, icon: null, label: i18n.t('ui.ddd68fecc645f5fa', i18n.t('nav.prayer', 'المواقيت'))),
      (svg: null, icon: Icons.history_edu_outlined, label: i18n.t('nav.hadith', 'الحديث')),
      (svg: MihrabIcons.navQuran, icon: null, label: i18n.t('nav.quran', 'القرآن')),
      (svg: MihrabIcons.navAdhkar, icon: null, label: i18n.t('nav.adhkar', 'الأذكار')),
      (svg: MihrabIcons.navLessons, icon: null, label: i18n.t('ui.c6bf78111461c7cc', i18n.t('nav.lessonsShort', 'الدروس'))),
      (svg: MihrabIcons.navSettings, icon: null, label: i18n.t('nav.settings', 'الإعدادات')),
    ];

    return Container(
      decoration: BoxDecoration(
        color: p.bgSecondary,
        border: Border(top: BorderSide(color: p.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: SizedBox(
          height: 60,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 5),
            child: Row(
              children: [
                for (var i = 0; i < items.length; i++)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 1.5),
                      child: Material(
                        color: i == selectedIndex ? p.accentPrimary : Colors.transparent,
                        borderRadius: BorderRadius.circular(12),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () => onSelected(i),
                          child: SizedBox(
                            height: 49,
                            child: Column(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                if (items[i].svg != null)
                                  MihrabSvgIcon(
                                    innerSvg: items[i].svg!,
                                    size: 20,
                                    color: i == selectedIndex ? p.onAccent : p.textSecondary,
                                    strokeWidth: i == 3 ? 1.5 : 1.7,
                                  )
                                else
                                  Icon(
                                    items[i].icon!,
                                    size: 20,
                                    color: i == selectedIndex ? p.onAccent : p.textSecondary,
                                  ),
                                const SizedBox(height: 2),
                                Text(
                                  items[i].label,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    color: i == selectedIndex ? p.onAccent : p.textSecondary,
                                    fontSize: 9.8,
                                    fontWeight: FontWeight.w600,
                                    height: 1.15,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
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
}

/// Sticky bottom Save Bar replacing [MihrabBottomNav] inside Settings sub-pages.
class MihrabSettingsSaveBar extends StatelessWidget {
  const MihrabSettingsSaveBar({
    super.key,
    required this.onSave,
    this.statusText,
  });

  final VoidCallback onSave;
  final String? statusText;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.bgSecondary,
        border: Border(top: BorderSide(color: p.borderSubtle)),
      ),
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 60),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (statusText != null && statusText!.isNotEmpty) ...[
                  Text(
                    statusText!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.accentPrimary, fontSize: 12, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 6),
                ],
                SizedBox(
                  height: 44,
                  child: MihrabPrimaryButton(
                    label: i18n.t('action.saveAll', 'حفظ جميع الإعدادات'),
                    onPressed: onSave,
                    height: 44,
                    radius: 16,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}


/// The wide layout's navigation, as on desktop: tabs in desktop order (prayers, hadith, adhkar, lessons, quran);
/// settings lives in the utility column. Indices are the app's tab indices.
const kWideNavOrder = [0, 1, 3, 4, 2];

({String? svg, IconData? icon, String label}) _navItem(MihrabI18n i18n, int tab) => switch (tab) {
      0 => (svg: MihrabIcons.navPrayers, icon: null, label: i18n.t('nav.prayers', 'مواقيت الصلاة')),
      1 => (svg: null, icon: Icons.history_edu_outlined, label: i18n.t('nav.hadithLong', 'الأحاديث')),
      3 => (svg: MihrabIcons.navAdhkar, icon: null, label: i18n.t('nav.adhkar', 'الأذكار')),
      4 => (svg: MihrabIcons.navLessons, icon: null, label: i18n.t('nav.lessons', 'الدروس والقنوات')),
      2 => (svg: MihrabIcons.navQuran, icon: null, label: i18n.t('nav.quranWird', 'ورد القرآن الكريم')),
      _ => (svg: MihrabIcons.navSettings, icon: null, label: i18n.t('nav.settings', 'الإعدادات')),
    };

Widget _navIcon(({String? svg, IconData? icon, String label}) item, Color color, double size) => item.svg != null
    ? MihrabSvgIcon(innerSvg: item.svg!, size: size, color: color, strokeWidth: 1.5)
    : Icon(item.icon, size: size, color: color);

/// Desktop's .floating-dock (styles/structural.css): a centred glass pill at the bottom, floating over the
/// content without taking its room: the light/dark buttons, a divider, then the tabs (52 px buttons, the
/// active one raised with a focus border, a glow and a dot).
class MihrabFloatingDock extends StatelessWidget {
  const MihrabFloatingDock({
    super.key,
    required this.selectedIndex,
    required this.onSelected,
    required this.dark,
    required this.onDark,
  });

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final bool dark;
  final ValueChanged<bool> onDark;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    Widget button({required bool active, required String tip, required VoidCallback onTap, required Widget icon}) =>
        Tooltip(
          message: tip,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              width: 52,
              height: 52,
              decoration: BoxDecoration(
                color: active ? p.bgSurfaceElevated : Colors.transparent,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: active ? p.accentPrimary.withValues(alpha: .6) : Colors.transparent),
                boxShadow: active ? [BoxShadow(color: p.accentPrimary.withValues(alpha: .25), blurRadius: 20)] : null,
              ),
              child: Stack(
                alignment: Alignment.center,
                clipBehavior: Clip.none,
                children: [
                  icon,
                  if (active)
                    Positioned(
                      bottom: -6,
                      child: Container(
                        width: 4,
                        height: 4,
                        decoration: BoxDecoration(color: p.accentPrimary, shape: BoxShape.circle),
                      ),
                    ),
                ],
              ),
            ),
          ),
        );
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: p.bgSecondary.withValues(alpha: .92),
        borderRadius: BorderRadius.circular(24),
        border: Border.all(color: p.borderStrong),
        boxShadow: const [BoxShadow(color: Color(0x40000000), blurRadius: 24, offset: Offset(0, 8))],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final tab in kWideNavOrder) ...[
            button(
              active: tab == selectedIndex,
              tip: _navItem(i18n, tab).label,
              onTap: () => onSelected(tab),
              icon: _navIcon(_navItem(i18n, tab), p.accentPrimary, 27),
            ),
            const SizedBox(width: 6),
          ],
          Container(width: 1, height: 30, margin: const EdgeInsets.symmetric(horizontal: 8), color: p.borderStrong),
          button(
            active: dark,
            tip: i18n.t('theme.dark', 'الوضع الليلي'),
            onTap: () => onDark(true),
            icon: MihrabSvgIcon(innerSvg: MihrabIcons.moon, size: 22, color: p.accentSecondary),
          ),
          const SizedBox(width: 6),
          button(
            active: !dark,
            tip: i18n.t('theme.light', 'الوضع النهاري'),
            onTap: () => onDark(false),
            icon: MihrabSvgIcon(innerSvg: MihrabIcons.sun, size: 22, color: p.accentSecondary),
          ),
        ],
      ),
    );
  }
}

/// Desktop's classic sidebar (#classic-sidebar): the app mark and name, the button back to the dock, the tabs
/// with labels (the active one filled with the accent) and the hint at the bottom.
class MihrabSidebar extends StatelessWidget {
  const MihrabSidebar({super.key, required this.selectedIndex, required this.onSelected, required this.onCollapse});

  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final VoidCallback onCollapse;

  static const width = 272.0;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return Container(
      width: width,
      decoration: BoxDecoration(
        color: p.bgSecondary.withValues(alpha: .94),
        border: BorderDirectional(start: BorderSide(color: p.borderSubtle)),
      ),
      padding: const EdgeInsets.fromLTRB(14, 18, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: p.bgSurface,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Center(child: MihrabSvgIcon(innerSvg: MihrabIcons.navPrayers, size: 26, color: p.accentPrimary)),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(i18n.t('app.name', 'محراب'),
                        style: TextStyle(color: p.textPrimary, fontSize: 22, fontWeight: FontWeight.w700, height: 1.1)),
                    Text(i18n.t('app.tagline', 'مواقيت الصلاة والأوراد'),
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
                  ],
                ),
              ),
              Tooltip(
                message: i18n.t('nav.dock', 'الشريط السفلي'),
                child: _CircleUtilButton(svgIcon: MihrabIcons.dockLayout, onTap: onCollapse),
              ),
            ],
          ),
          Padding(padding: const EdgeInsets.symmetric(vertical: 16), child: Divider(height: 1, color: p.borderSubtle)),
          for (final tab in kWideNavOrder)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Material(
                color: tab == selectedIndex ? p.accentPrimary : Colors.transparent,
                borderRadius: BorderRadius.circular(14),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () => onSelected(tab),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
                    child: Row(
                      children: [
                        _navIcon(_navItem(i18n, tab), tab == selectedIndex ? p.bgPrimary : p.textSecondary, 22),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            _navItem(i18n, tab).label,
                            style: TextStyle(
                              color: tab == selectedIndex ? p.bgPrimary : p.textPrimary,
                              fontSize: 15,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          const Spacer(),
          Text(
            i18n.t('ui.b5ab59ff97162050', 'لإخفاء القائمة الجانبية، قم بالنقر على الزر أعلاه.'),
            style: TextStyle(color: p.textSecondary, fontSize: 11),
          ),
        ],
      ),
    );
  }
}

/// Desktop's floating controls (.floating-control): round buttons stacked at the end edge.
class MihrabUtilityColumn extends StatelessWidget {
  const MihrabUtilityColumn({super.key, required this.buttons});

  final List<(String svg, String tip, VoidCallback? onTap)> buttons;

  @override
  Widget build(BuildContext context) => Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final (svg, tip, onTap) in buttons)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: Tooltip(message: tip, child: _CircleUtilButton(svgIcon: svg, onTap: onTap)),
            ),
        ],
      );
}

/// A round button (sidebar ↔ dock switch) for the wide layout.
class MihrabCircleButton extends StatelessWidget {
  const MihrabCircleButton({super.key, required this.svg, required this.tip, this.onTap});
  final String svg;
  final String tip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Tooltip(message: tip, child: _CircleUtilButton(svgIcon: svg, onTap: onTap));
}

/// Tablets (shortest side 600+): the whole interface is zoomed so it reads at the size it has on a phone
/// instead of shrinking into a wide empty page. Layout sees a smaller logical screen; the pixel ratio grows by
/// the same factor, so text and the rendered mushaf stay sharp. Phones are untouched.
class MihrabTabletScale extends StatelessWidget {
  const MihrabTabletScale({super.key, required this.child});

  final Widget child;

  // Upright: about a large phone; sideways: a smaller zoom keeps the desktop-like width.
  static double factorOf(Size size) => size.shortestSide < 600
      ? 1.0
      : (size.shortestSide / (size.width > size.height ? 680 : 560)).clamp(1.0, 1.6);

  @override
  Widget build(BuildContext context) {
    final mq = MediaQuery.of(context);
    final f = factorOf(mq.size);
    if (f == 1.0) return child;
    EdgeInsets div(EdgeInsets e) => e / f;
    return LayoutBuilder(builder: (context, box) {
      final size = Size(box.maxWidth / f, box.maxHeight / f);
      return ClipRect(
        child: OverflowBox(
          alignment: Alignment.topLeft,
          minWidth: 0,
          minHeight: 0,
          maxWidth: double.infinity,
          maxHeight: double.infinity,
          child: Transform.scale(
            scale: f,
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: size.width,
              height: size.height,
              child: MediaQuery(
                data: mq.copyWith(
                  size: size,
                  devicePixelRatio: mq.devicePixelRatio * f,
                  padding: div(mq.padding),
                  viewPadding: div(mq.viewPadding),
                  viewInsets: div(mq.viewInsets),
                  systemGestureInsets: div(mq.systemGestureInsets),
                ),
                child: child,
              ),
            ),
          ),
        ),
      );
    });
  }
}

// Settings hub, sub-pages (Language dropdown, Appearance with 6 modern orbs + Classic toggle + Light/Dark,
// Notifications, Device Link, Storage, Performance 3-tier selector, Bug Report), Region Settings dialog,
// and Calculation Method dialog .
// Preserves 100% of AppState's logic without modifying lib/core/.
import 'dart:async';


import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../i18n.dart';
import '../lessons/library_service.dart';
import '../perf/mihrab_motion.dart';
import 'wird_onboarding.dart';
import '../perf/performance_mode.dart';
import '../theme.dart';
import '../widgets/about_qibla_dialogs.dart';
import '../widgets/language_dialog.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/mihrab_select.dart';
import '../widgets/svg_canvas.dart';
import 'bug_report_panel.dart';
import 'device_link_page.dart';
import 'notifications_panel.dart';
import 'storage_live.dart';

const List<String> _prayerIds = [
  'fajr',
  'sunrise',
  'dhuhr',
  'asr',
  'maghrib',
  'isha',
];

enum SettingsSubPage {
  language,
  appearance,
  notifications,
  deviceLink,
  storage,
  performance,
  report,
}

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({
    super.key,
    required this.state,
    this.themeId = defaultMihrabThemeId,
    this.themeMode = ThemeMode.dark,
    this.languageCode = 'ar',
    this.perfConfig = MihrabPerfConfig.defaultBalanced,
    this.showPerfOverlay = false,
    this.activeSubPage,
    this.onThemeIdChanged,
    this.onThemeModeChanged,
    this.onLanguageChanged,
    this.onPerfConfigChanged,
    this.onPerfOverlayChanged,
    this.onSubPageChanged,
  });

  final AppState state;
  final String themeId;
  final ThemeMode themeMode;
  final String languageCode;
  final MihrabPerfConfig perfConfig;
  final bool showPerfOverlay;
  final SettingsSubPage? activeSubPage;
  final ValueChanged<String>? onThemeIdChanged;
  final ValueChanged<ThemeMode>? onThemeModeChanged;
  final ValueChanged<String>? onLanguageChanged;
  final ValueChanged<MihrabPerfConfig>? onPerfConfigChanged;
  final ValueChanged<bool>? onPerfOverlayChanged;
  final ValueChanged<SettingsSubPage?>? onSubPageChanged;

  @override
  State<SettingsScreen> createState() => SettingsScreenState();
}

class SettingsScreenState extends State<SettingsScreen> {
  SettingsSubPage? _localSubPage;
  String _lastModernTheme = defaultMihrabThemeId;

  SettingsSubPage? get _subPage => widget.activeSubPage ?? _localSubPage;

  /// Uniform internal-back hook for Android/phone PopScope.
  /// Returns `true` if a Settings sub-page was closed, `false` if already at the hub.
  bool handleBack() {
    if (_subPage != null) {
      _closeSubPage();
      return true;
    }
    return false;
  }

  @override
  void initState() {
    super.initState();
    final spec = mihrabThemeSpecById(widget.themeId);
    if (spec.isModern) _lastModernTheme = spec.id;
  }

  @override
  void didUpdateWidget(covariant SettingsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final spec = mihrabThemeSpecById(widget.themeId);
    if (spec.isModern) _lastModernTheme = spec.id;
  }

  void _openSubPage(SettingsSubPage page) {
    setState(() {
      _localSubPage = page;
    });
    widget.onSubPageChanged?.call(page);
  }

  Future<void> _closeSubPage() async {
    if (!await confirmLeaveNotifications(context) || !mounted) return;
    setState(() {
      _localSubPage = null;
    });
    widget.onSubPageChanged?.call(null);
  }

  Future<void> _openLanguageDialog() async {
    await showMihrabLanguageDialog(
      context,
      currentCode: widget.languageCode,
      onSelected: (code) => widget.onLanguageChanged?.call(code),
    );
  }

  void _toggleModernStyle(bool enableModern) {
    if (enableModern) {
      final target = _lastModernTheme.isEmpty ? defaultMihrabThemeId : _lastModernTheme;
      widget.onThemeIdChanged?.call(target);
    } else {
      final current = mihrabThemeSpecById(widget.themeId);
      if (current.isModern) _lastModernTheme = current.id;
      widget.onThemeIdChanged?.call(classicMihrabThemeId);
    }
  }

  @override
  Widget build(BuildContext context) {
    final page = _subPage;
    if (page != null) {
      return _buildSubPage(context, page);
    }
    return _buildHub(context);
  }

  Widget _buildHub(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    return MihrabAnimatedEntry(
      offsetY: 6,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680),
          child: ListView(
            padding: EdgeInsets.fromLTRB(12, 4, 12, 24 + MediaQuery.paddingOf(context).bottom),
            children: [
              Padding(
                padding: const EdgeInsetsDirectional.only(start: 4, bottom: 14),
                child: Text(
                  i18n.t('nav.settings', 'الإعدادات'),
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 29,
                    fontWeight: FontWeight.w800,
                    height: 1.2,
                  ),
                ),
              ),

              // Group 1: الواجهة
              _GroupLabel(i18n.t('settings.groupInterface', 'الواجهة')),
              _SettingsGroupCard(
                rows: [
                  _SettingsHubRow(
                    svgIcon: MihrabIcons.hubLanguage,
                    badgeColor: const Color(0xFF4F97E8),
                    label: i18n.tr('اللغة', 'Language'),
                    onTap: _openLanguageDialog,
                  ),
                  _SettingsHubRow(
                    svgIcon: MihrabIcons.hubAppearance,
                    badgeColor: const Color(0xFFE0A23A),
                    label: i18n.t('settings.appearance', 'المظهر'),
                    onTap: () => _openSubPage(SettingsSubPage.appearance),
                  ),
                  _SettingsHubRow(
                    svgIcon: MihrabIcons.hubNotifications,
                    badgeColor: const Color(0xFFE8675A),
                    label: i18n.tr('الإشعارات', 'Notifications'),
                    onTap: () => _openSubPage(SettingsSubPage.notifications),
                  ),
                ],
              ),

              const SizedBox(height: 18),

              // Group 2: التطبيق والجهاز
              _GroupLabel(i18n.t('settings.groupAppDevice', 'التطبيق والجهاز')),
              _SettingsGroupCard(
                rows: [
                  _SettingsHubRow(
                    svgIcon: MihrabIcons.hubSync,
                    badgeColor: const Color(0xFF35AEBF),
                    label: i18n.tr('ربط الأجهزة', 'Device Link'),
                    onTap: () => _openSubPage(SettingsSubPage.deviceLink),
                  ),
                  _SettingsHubRow(
                    svgIcon: MihrabIcons.hubResources,
                    badgeColor: const Color(0xFF7F7CE8),
                    label: i18n.t('settings.storageAndUsage', 'التخزين والاستهلاك'),
                    onTap: () => _openSubPage(SettingsSubPage.storage),
                  ),
                ],
              ),

              const SizedBox(height: 18),

              // Developer options (developer mode only).
              if (LibraryService.instance.devIncludeRestricted) ...[
                _GroupLabel(i18n.tr('خيارات المطوّر', 'Developer options')),
                _SettingsGroupCard(
                  rows: [
                    _SettingsHubRow(
                      svgIcon: MihrabIcons.hubPerformance,
                      badgeColor: const Color(0xFF3DB57C),
                      label: widget.showPerfOverlay
                          ? i18n.tr('شريط قياس الأداء: ظاهر', 'Performance bar: on')
                          : i18n.tr('شريط قياس الأداء: مخفي', 'Performance bar: off'),
                      onTap: () => widget.onPerfOverlayChanged?.call(!widget.showPerfOverlay),
                    ),
                    _SettingsHubRow(
                      svgIcon: MihrabIcons.navQuran,
                      badgeColor: const Color(0xFFC9A45C),
                      label: i18n.tr('إعادة تجربة الورد من البداية', 'Replay the wird setup'),
                      onTap: () => showWirdOnboarding(context, widget.state),
                    ),
                    _SettingsHubRow(
                      svgIcon: MihrabIcons.navQuran,
                      badgeColor: const Color(0xFF6C8FD6),
                      label: switch (widget.state.config['devRamadanPreview']) {
                        'day1' => i18n.tr('معاينة رمضان: أول يوم', 'Ramadan preview: first day'),
                        _ => i18n.tr('معاينة رمضان: متوقفة', 'Ramadan preview: off'),
                      },
                      onTap: () async {
                        final next = widget.state.config['devRamadanPreview'] == 'day1' ? null : 'day1';
                        await widget.state.save({'devRamadanPreview': next});
                        if (mounted) setState(() {});
                      },
                    ),
                  ],
                ),
                const SizedBox(height: 18),
              ],

              // Group 3: المساعدة
              _GroupLabel(i18n.t('settings.groupHelp', 'المساعدة')),
              _SettingsGroupCard(
                rows: [
                  _SettingsHubRow(
                    svgIcon: MihrabIcons.hubReport,
                    badgeColor: const Color(0xFFD672B0),
                    label: i18n.tr('الإبلاغ عن خطأ أو إرسال ملاحظات', 'Report a bug or send feedback'),
                    onTap: () => _openSubPage(SettingsSubPage.report),
                  ),
                  _SettingsHubRow(
                    svgIcon: MihrabIcons.info,
                    badgeColor: const Color(0xFF35AEBF),
                    label: i18n.t('about.title', 'عن محراب'),
                    onTap: () => showAboutMihrabDialog(context, onOpenExternalUrl: (url) => widget.state.openExternalUrl(url)),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildSubPage(BuildContext context, SettingsSubPage page) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final title = switch (page) {
      SettingsSubPage.language => i18n.tr('اللغة', 'Language'),
      SettingsSubPage.appearance => i18n.t('settings.appearance', 'المظهر'),
      SettingsSubPage.notifications => i18n.tr('الإشعارات', 'Notifications'),
      SettingsSubPage.deviceLink => i18n.tr('ربط الأجهزة', 'Device Link'),
      SettingsSubPage.storage => i18n.t('settings.storageAndUsage', 'التخزين والاستهلاك'),
      SettingsSubPage.performance => i18n.t('settings.performance', 'الأداء'),
      SettingsSubPage.report => i18n.tr('الإبلاغ عن خطأ', 'Report a Bug'),
    };

    return Column(
      children: [
        // Fixed native-style sub-page app bar matching 06a & 06b
        Container(
          height: 50,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          decoration: BoxDecoration(
            color: p.bgSecondary.withValues(alpha: 0.94),
            border: Border(bottom: BorderSide(color: p.borderSubtle)),
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: _closeSubPage,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.chevron_left_rounded,
                          size: 20,
                          color: p.accentPrimary,
                        ),
                        const SizedBox(width: 2),
                        Text(
                          i18n.t('nav.settings', 'الإعدادات'),
                          style: TextStyle(
                            color: p.accentPrimary,
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              Text(
                title,
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 16.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
        Expanded(
          child: MihrabAnimatedEntry(
            key: ValueKey(page),
            offsetY: 5,
            duration: const Duration(milliseconds: 200),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 680),
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(12, 14, 12, 24),
                  children: [
                    switch (page) {
                      SettingsSubPage.language => _buildLanguageBody(context),
                      SettingsSubPage.appearance => _buildAppearanceBody(context),
                      SettingsSubPage.notifications => MihrabCardPanel(
                          padding: const EdgeInsets.all(16),
                          child: NotificationsPanel(state: widget.state),
                        ),
                      SettingsSubPage.deviceLink => DeviceLinkPanel(state: widget.state),
                      SettingsSubPage.storage => _buildStorageBody(context),
                      SettingsSubPage.performance => _buildPerformanceBody(context),
                      SettingsSubPage.report => _buildReportBody(context),
                    },
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }

  /// Language sub-page fallback trigger (in normal flow, tapping «اللغة» opens the floating dialog directly).
  Widget _buildLanguageBody(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final current = mihrabLanguageByCode(widget.languageCode);

    return MihrabCardPanel(
      padding: const EdgeInsets.fromLTRB(14, 16, 14, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            i18n.t('lang.section', 'لغة الواجهة'),
            textAlign: TextAlign.center,
            style: TextStyle(
              color: p.accentPrimary,
              fontSize: 14.5,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          Material(
            color: p.bgSecondary.withValues(alpha: 0.72),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: p.borderSubtle),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: _openLanguageDialog,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                child: Row(
                  children: [
                    MihrabLanguageFlag(langCode: current.code, width: 32, height: 22),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        children: [
                          Text(
                            localizedLanguageName(current.code, i18n.language.code),
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: p.textPrimary,
                              fontSize: 15.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Directionality(
                            textDirection: current.direction,
                            child: Text(
                              current.nativeName,
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.textSecondary, fontSize: 12.5),
                            ),
                          ),
                        ],
                      ),
                    ),
                    MihrabSvgIcon(
                      innerSvg: MihrabIcons.readerChevronDown,
                      size: 16,
                      color: p.textSecondary,
                      strokeWidth: 2,
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  /// Appearance sub-page matching 06b-settings-appearance.jpg & capacitor-sand-light.jpg:
  /// - Modern style switch tied to `family` ('modern' vs 'classic-monochrome' + lastModernTheme)
  /// - 6 modern theme orbs in exact Capacitor order with Light-mode & Dark-mode orb gradients!
  /// - Dark Mode / Light Mode pill buttons
  Widget _buildAppearanceBody(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final brightness = Theme.of(context).brightness;
    final isDark = brightness == Brightness.dark;
    final activeSpec = mihrabThemeSpecById(widget.themeId);
    final modernEnabled = activeSpec.isModern;

    return MihrabCardPanel(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MihrabSvgIcon(innerSvg: MihrabIcons.palette, size: 20, color: p.accentPrimary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  i18n.t('ui.17c0d42537eddd34', i18n.t('theme.section', 'إعدادات المظهر')),
                  style: mihrabDisplayStyle(context, fontSize: 17),
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                decoration: BoxDecoration(
                  color: p.bgSecondary,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Text(
                  i18n.t('status.active', 'نشط'),
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Divider(height: 1, color: p.borderSubtle),
          ),
          Row(
            children: [
              Text(
                i18n.t('ui.658b9489f6bcf458', i18n.t('theme.modernStyle', 'المظهر العصري')),
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 14.5,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(width: 12),
              Transform.scale(
                scale: 0.76,
                child: Switch(
                  value: modernEnabled,
                  onChanged: _toggleModernStyle,
                  materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
              ),
            ],
          ),
          if (modernEnabled) ...[
            const SizedBox(height: 16),
            Text(
              i18n.t('ui.32fc2ac240194d3d', i18n.t('theme.choose', 'اختر أحد القوالب')),
              style: TextStyle(
                color: p.textSecondary,
                fontSize: 13.5,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 12),
            Wrap(
              spacing: 12,
              runSpacing: 12,
              children: [
                for (final spec in mihrabModernThemes)
                  _ThemeOrbSwatch(
                    spec: spec,
                    brightness: brightness,
                    selected: spec.id == activeSpec.id,
                    onTap: () => widget.onThemeIdChanged?.call(spec.id),
                  ),
              ],
            ),
          ],
          const SizedBox(height: 22),
          Text(
            i18n.t('ui.65f3c5d8ade6d1a8', i18n.t('theme.mode', 'الوضع اللوني')),
            style: TextStyle(
              color: p.textSecondary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: _ModePillButton(
                  label: i18n.t('settings.darkMode', i18n.t('theme.modeDark', 'الوضع الليلي')),
                  svgIcon: MihrabIcons.moon,
                  active: widget.themeMode == ThemeMode.dark ||
                      (widget.themeMode == ThemeMode.system && isDark),
                  onTap: () => widget.onThemeModeChanged?.call(ThemeMode.dark),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _ModePillButton(
                  label: i18n.t('settings.lightMode', i18n.t('theme.modeLight', 'الوضع النهاري')),
                  svgIcon: MihrabIcons.sun,
                  active: widget.themeMode == ThemeMode.light ||
                      (widget.themeMode == ThemeMode.system && !isDark),
                  onTap: () => widget.onThemeModeChanged?.call(ThemeMode.light),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStorageBody(BuildContext context) {
    return StorageLivePanel(state: widget.state);
  }

  Widget _buildPerformanceBody(BuildContext context) => const SizedBox.shrink();

  Widget _buildReportBody(BuildContext context) {
    return BugReportPanel(
      reports: () => widget.state.sentReports,
      onForget: widget.state.forgetReport,
      onRequestDeletion: widget.state.requestReportDeletion,
      onSubmit: (payload) async {
        final i18n = MihrabI18n.of(context);
        try {
          final opened = await widget.state.openBugReport(payload, i18n.language.code);
          if (!opened && context.mounted) {
            showMihrabFeedback(context, i18n.tr('تعذر فتح صفحة البلاغ.', 'Could not open the report page.'));
          }
          return opened;
        } catch (_) {
          if (context.mounted) showMihrabFeedback(context, i18n.tr('راجع تفاصيل البلاغ.', 'Check the report details.'));
          return false;
        }
      },
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Padding(
      padding: const EdgeInsetsDirectional.only(start: 10, bottom: 8),
      child: Text(
        text,
        style: TextStyle(
          color: p.textSecondary,
          fontSize: 12.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _SettingsGroupCard extends StatelessWidget {
  const _SettingsGroupCard({required this.rows});
  final List<_SettingsHubRow> rows;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final perf = MihrabPerfConfig.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.bgSurface,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: p.borderSubtle),
        boxShadow: p.cardShadows(perf),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: Column(
          children: [
            for (var i = 0; i < rows.length; i++) ...[
              if (i > 0) Divider(height: 1, color: p.borderSubtle.withValues(alpha: 0.7)),
              rows[i],
            ],
          ],
        ),
      ),
    );
  }
}

class _SettingsHubRow extends StatelessWidget {
  const _SettingsHubRow({
    required this.svgIcon,
    required this.badgeColor,
    required this.label,
    required this.onTap,
  });

  final String svgIcon;
  final Color badgeColor;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return InkWell(
      onTap: onTap,
      child: SizedBox(
        height: 57.6,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Container(
                width: 35,
                height: 35,
                decoration: BoxDecoration(
                  color: badgeColor,
                  borderRadius: BorderRadius.circular(10.4),
                ),
                alignment: Alignment.center,
                child: MihrabSvgIcon(
                  innerSvg: svgIcon,
                  size: 19,
                  color: Colors.white,
                  strokeWidth: 1.8,
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Icon(
                Icons.chevron_right_rounded,
                size: 20,
                color: p.textSecondary.withValues(alpha: 0.8),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ThemeOrbSwatch extends StatelessWidget {
  const _ThemeOrbSwatch({
    required this.spec,
    required this.brightness,
    required this.selected,
    required this.onTap,
  });

  final MihrabThemeSpec spec;
  final Brightness brightness;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final preview = spec.paletteFor(brightness);
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          Container(
            width: 48,
            height: 48,
            padding: const EdgeInsets.all(2.5),
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: selected
                    ? p.accentPrimary
                    : (p.isDark ? Colors.white.withValues(alpha: 0.45) : p.borderStrong),
                width: selected ? 2 : 1.2,
              ),
            ),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [preview.bgPrimary, preview.accentPrimary],
                ),
              ),
            ),
          ),
          if (selected)
            PositionedDirectional(
              bottom: -2,
              end: -2,
              child: Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: p.accentPrimary,
                  border: Border.all(color: p.bgPrimary, width: 1.5),
                ),
                child: Icon(Icons.check_rounded, size: 12, color: p.onAccent),
              ),
            ),
        ],
      ),
    );
  }
}

class _ModePillButton extends StatelessWidget {
  const _ModePillButton({
    required this.label,
    required this.svgIcon,
    required this.active,
    required this.onTap,
  });

  final String label;
  final String svgIcon;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: active ? p.accentPrimary : p.bgSecondary.withValues(alpha: 0.7),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: active ? p.accentPrimary : p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(
          height: 42,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              MihrabSvgIcon(
                innerSvg: svgIcon,
                size: 17,
                color: active ? p.onAccent : p.textSecondary,
                strokeWidth: 1.7,
              ),
              const SizedBox(width: 6),
              Text(
                label,
                style: TextStyle(
                  color: active ? p.onAccent : p.textPrimary,
                  fontSize: 13.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the Region Settings dialog (auto-save on selection,
/// NO legacy method dropdown and NO save button).
Future<void> showRegionSettingsDialog(BuildContext context, AppState state) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 24),
      child: MihrabModalPop(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: _RegionSettingsDialogBody(state: state),
        ),
      ),
    ),
  );
}

class _RegionSettingsDialogBody extends StatefulWidget {
  const _RegionSettingsDialogBody({required this.state});
  final AppState state;

  @override
  State<_RegionSettingsDialogBody> createState() => _RegionSettingsDialogBodyState();
}

class _RegionSettingsDialogBodyState extends State<_RegionSettingsDialogBody> {
  Timer? _adjustSave;
  Map<String, int>? _pendingAdjustments;
  String? _status;

  AppState get s => widget.state;

  Future<void> _save(Map<String, Object?> patch, String done) async {
    try {
      await s.save(patch);
      if (mounted) setState(() => _status = done);
    } catch (e) {
      if (mounted) setState(() => _status = '$e');
    }
  }

  Map<String, int> get _adjustments {
    final raw = (s.config['prayerAdjustments'] as Map?) ?? const {};
    return {for (final k in _prayerIds) k: (raw[k] is num ? (raw[k] as num).toInt() : 0)};
  }

  bool get _manual => s.location['calculationMethodSelection'] == 'manual';

  Map<String, Object?> _locationFrom(Map city, {String? method, bool? manual}) {
    final isManual = manual ?? _manual;
    return {
      'autoDetect': false,
      'source': 'manual',
      'verified': false,
      'city': city['city'],
      'country': city['country'],
      'countryCode': city['countryCode'],
      'calculationMethod': method ?? (isManual ? s.location['calculationMethod'] : city['method']),
      'calculationMethodSelection': isManual ? 'manual' : 'auto',
      'timeZone': city['timeZone'],
      'lat': city['lat'],
      'lng': city['lng'],
    };
  }

  Future<void> _pickCountry() async {
    final i18n = MihrabI18n.of(context);
    final picked = await _search<Map>(
      title: i18n.t('settings.pickCountry', 'اختر الدولة'),
      items: s.countries.cast<Map>(),
      label: (c) => i18n.countryName(c),
      keys: (c) => [c['name'], c['code'], ...?(c['aliases'] as List?)].whereType<String>().toList(),
    );
    if (picked == null) return;
    final cities = await s.cities('${picked['code']}');
    if (cities.isEmpty) {
      if (mounted) setState(() => _status = i18n.t('settings.noCities', 'لا توجد مدن لهذه الدولة.'));
      return;
    }
    await _save(
      {'location': _locationFrom(cities.first as Map, method: '${picked['method']}', manual: false)},
      i18n.t('settings.savedCountry', 'تم حفظ الدولة وتحديث المواقيت.'),
    );
  }

  Future<void> _pickCity() async {
    final i18n = MihrabI18n.of(context);
    // Older and default locations carry only the country's name (AppState.countryCode resolves it).
    final code = s.countryCode;
    if (code == null || code.isEmpty) return;
    final cities = (await s.cities(code)).cast<Map>();
    final picked = await _search<Map>(
      title: i18n.t('settings.pickCity', 'اختر المدينة'),
      items: cities,
      label: (c) => i18n.cityName(c),
      keys: (c) => [c['city'], c['asciiName'], c['nativeName']].whereType<String>().toList(),
    );
    if (picked == null) return;
    await _save(
      {'location': _locationFrom(picked)},
      i18n.t('settings.savedCity', 'تم حفظ المدينة وتحديث المواقيت.'),
    );
  }

  Future<void> _openMethod() async {
    final i18n = MihrabI18n.of(context);
    final catalog = s.methodCatalog();
    final choice = await showMethodDialog(context, catalog);
    if (choice == null) return;
    final loc = {...s.location};
    if (choice == 'auto') {
      final country = s.countries.cast<Map>().where((c) => c['code'] == loc['countryCode']).firstOrNull;
      loc['calculationMethodSelection'] = 'auto';
      if (country != null) loc['calculationMethod'] = country['method'];
      await _save({'location': loc}, i18n.t('settings.savedAuto', 'تم اعتماد المسار التلقائي.'));
    } else {
      loc['calculationMethodSelection'] = 'manual';
      loc['calculationMethod'] = choice;
      await _save(
        {'location': loc, 'prayerAdjustments': {for (final k in _prayerIds) k: 0}},
        i18n.t('settings.savedMethod', 'تم حفظ الطريقة.'),
      );
    }
  }

  void _adjust(String key, int delta) {
    final i18n = MihrabI18n.of(context);
    final next = {..._pendingAdjustments ?? _adjustments};
    next[key] = (next[key]! + delta).clamp(-30, 30);
    setState(() => _pendingAdjustments = next);
    _adjustSave?.cancel();
    _adjustSave = Timer(const Duration(milliseconds: 450), () async {
      final value = _pendingAdjustments;
      if (value == null) return;
      await _save({'prayerAdjustments': value}, i18n.t('settings.savedAdjust', 'تم حفظ التعديل.'));
      if (mounted) setState(() => _pendingAdjustments = null);
    });
  }

  Future<void> _resetAdjustments() async {
    final i18n = MihrabI18n.of(context);
    _adjustSave?.cancel();
    setState(() => _pendingAdjustments = null);
    await _save(
      {'prayerAdjustments': {for (final k in _prayerIds) k: 0}},
      i18n.t('settings.savedAdjust', 'تم حفظ التعديل.'),
    );
  }

  Future<T?> _search<T>({
    required String title,
    required List<T> items,
    required String Function(T) label,
    required List<String> Function(T) keys,
  }) {
    // Phones and tablets keep the phone settings layout at any width (tablets are wide when turned sideways).
    final isWide = MediaQuery.sizeOf(context).width >= 720 && !const {TargetPlatform.android, TargetPlatform.iOS}.contains(Theme.of(context).platform);
    if (isWide) {
      return showDialog<T>(
        context: context,
        builder: (_) => Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520, maxHeight: 620),
            child: _SearchSheet<T>(title: title, items: items, label: label, keys: keys, isDialog: true),
          ),
        ),
      );
    }
    return showModalBottomSheet<T>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: MihrabPalette.of(context).bgSecondary,
      builder: (_) => _SearchSheet<T>(title: title, items: items, label: label, keys: keys),
    );
  }

  @override
  void dispose() {
    _adjustSave?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    return ListenableBuilder(
      listenable: s,
      builder: (context, _) {
        final loc = s.location;
        final catalog = s.methodCatalog();
        final manualLabel = i18n.t('method.manual', 'يدوي');
        final autoLabel = i18n.t('method.auto', 'تلقائي');
        final selectedManual = (catalog['manual'] as List)
            .cast<Map>()
            .firstWhere((m) => m['key'] == catalog['selected'], orElse: () => const {});
        final rawMethodName = catalog['mode'] == 'manual'
            ? '${selectedManual['name'] ?? ''}'
            : '${catalog['auto']['name'] ?? ''}';
        final methodName = catalog['mode'] == 'manual'
            ? '$manualLabel: ${i18n.localize(rawMethodName)}'
            : '$autoLabel: ${i18n.localize(rawMethodName)}';
        final adjustments = _pendingAdjustments ?? _adjustments;
        final hasAnyAdjustment = adjustments.values.any((v) => v != 0);

        final placeParts = i18n.formatPlace(loc, s.countries).split(i18n.isRtl ? '، ' : ', ');
        final cityText = placeParts.isNotEmpty ? placeParts.first : '${loc['city'] ?? ''}';
        final countryText = placeParts.length > 1 ? placeParts.last : '${loc['country'] ?? ''}';

        return Container(
          decoration: BoxDecoration(
            color: p.bgSurfaceElevated,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.accentPrimary.withValues(alpha: 0.49)),
            boxShadow: const [
              BoxShadow(color: Color(0x66000000), blurRadius: 24, offset: Offset(0, 10)),
            ],
          ),
          clipBehavior: Clip.antiAlias,
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 18),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        i18n.t('settings.region', i18n.t('prayer.regionSettings', 'إعدادات المنطقة')),
                        style: TextStyle(
                          color: p.accentPrimary,
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _DialogClosePill(onTap: () => Navigator.pop(context)),
                  ],
                ),
                const SizedBox(height: 14),
                // Clean grouped settings card (replaces stacked nested boxes)
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: p.bgSecondary.withValues(alpha: 0.65),
                    borderRadius: BorderRadius.circular(16),
                    border: Border.all(color: p.borderSubtle),
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _CleanRegionRow(
                        label: i18n.t('settings.country', 'الدولة'),
                        value: countryText,
                        onTap: _pickCountry,
                      ),
                      Divider(height: 1, color: p.borderSubtle, indent: 14, endIndent: 14),
                      _CleanRegionRow(
                        label: i18n.t('settings.city', 'المدينة'),
                        value: cityText,
                        onTap: _pickCity,
                      ),
                      Divider(height: 1, color: p.borderSubtle, indent: 14, endIndent: 14),
                      _CleanRegionRow(
                        label: i18n.t('settings.method', 'طريقة الحساب'),
                        value: methodName,
                        accentValue: true,
                        onTap: _openMethod,
                      ),
                      Divider(height: 1, color: p.borderSubtle, indent: 14, endIndent: 14),
                      _CleanRegionRow(
                        label: i18n.t('settings.timeZone', 'المنطقة الزمنية'),
                        value: '${loc['timeZone'] ?? ''}',
                        ltr: true,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                _ManualLocationTile(key: ValueKey('${loc['city']}|${loc['lat']}|${loc['lng']}|${loc['timeZone']}'), state: s),
                const SizedBox(height: 12),
                Theme(
                  data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                  child: Material(
                    color: p.bgSecondary.withValues(alpha: 0.72),
                    clipBehavior: Clip.antiAlias,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                      side: BorderSide(color: p.borderSubtle),
                    ),
                    child: ExpansionTile(
                      title: Text(
                        i18n.t('settings.adjustments', 'تعديل الدقائق (+ / -)'),
                        style: TextStyle(
                          color: p.textPrimary,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      trailing: hasAnyAdjustment
                          ? TextButton(
                              onPressed: _resetAdjustments,
                              child: Text(i18n.t('settings.resetAdjustments', 'إعادة الضبط')),
                            )
                          : null,
                      childrenPadding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
                      children: [
                        for (final id in _prayerIds)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    i18n.prayerName(id),
                                    style: TextStyle(
                                      color: p.textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ),
                                Container(
                                  decoration: BoxDecoration(
                                    color: p.bgSurface,
                                    borderRadius: BorderRadius.circular(99),
                                    border: Border.all(color: p.borderSubtle),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _adjust(id, -1),
                                        icon: Icon(Icons.remove, size: 17, color: p.textPrimary),
                                      ),
                                      SizedBox(
                                        width: 38,
                                        child: Directionality(
                                          textDirection: TextDirection.ltr,
                                          child: Text(
                                            '${(adjustments[id] ?? 0) > 0 ? '+' : ''}${adjustments[id] ?? 0}',
                                            textAlign: TextAlign.center,
                                            style: TextStyle(
                                              color: (adjustments[id] ?? 0) == 0
                                                  ? p.textSecondary
                                                  : p.accentPrimary,
                                              fontSize: 14,
                                              fontWeight: FontWeight.w700,
                                              fontFeatures: const [FontFeature.tabularFigures()],
                                            ),
                                          ),
                                        ),
                                      ),
                                      IconButton(
                                        visualDensity: VisualDensity.compact,
                                        onPressed: () => _adjust(id, 1),
                                        icon: Icon(Icons.add, size: 17, color: p.textPrimary),
                                      ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                if (_status != null) ...[
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: p.accentPrimary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: p.accentPrimary.withValues(alpha: 0.35)),
                    ),
                    child: Text(
                      _status!,
                      style: TextStyle(
                        color: p.accentPrimary,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _RegionPickerRow extends StatelessWidget {
  const _RegionPickerRow({
    required this.label,
    required this.value,
    this.onTap,
    this.ltr = false,
    this.accentValue = false,
  });

  final String label, value;
  final VoidCallback? onTap;
  final bool ltr;
  final bool accentValue;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: p.bgSecondary.withValues(alpha: 0.72),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: accentValue ? p.borderStrong : p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              Text(label, style: TextStyle(color: p.textSecondary, fontSize: 13.5)),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  textDirection: ltr ? TextDirection.ltr : bidiDirectionFor(value, Directionality.of(context)),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: accentValue ? p.accentPrimary : p.textPrimary,
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              if (onTap != null) ...[
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 19,
                  color: p.textSecondary,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Opens the Calculation Method dialog matching phone/01b-method-auto.jpg & 01d-method-manual.jpg.
Future<String?> showMethodDialog(BuildContext context, Map<String, dynamic> catalog) {
  // Phones and tablets keep the phone settings layout at any width (tablets are wide when turned sideways).
    final isWide = MediaQuery.sizeOf(context).width >= 720 && !const {TargetPlatform.android, TargetPlatform.iOS}.contains(Theme.of(context).platform);
  return showDialog<String>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.65),
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: EdgeInsets.symmetric(
        horizontal: isWide ? 28 : 14,
        vertical: isWide ? 28 : 22,
      ),
      child: MihrabModalPop(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxWidth: isWide ? 620 : 360,
            maxHeight: isWide ? 700 : 720,
          ),
          child: MethodSheet(catalog: catalog, isDialog: true),
        ),
      ),
    ),
  );
}

class _DialogClosePill extends StatelessWidget {
  const _DialogClosePill({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Text(
            i18n.t('action.close', 'إغلاق'),
            style: TextStyle(
              color: p.textPrimary,
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _SearchSheet<T> extends StatefulWidget {
  const _SearchSheet({
    required this.title,
    required this.items,
    required this.label,
    required this.keys,
    this.isDialog = false,
  });

  final String title;
  final List<T> items;
  final String Function(T) label;
  final List<String> Function(T) keys;
  final bool isDialog;

  @override
  State<_SearchSheet<T>> createState() => _SearchSheetState<T>();
}

class _SearchSheetState<T> extends State<_SearchSheet<T>> {
  String _query = '';

  static String _fold(String v) => v
      .replaceAll(RegExp('[ً-ٰٟ]'), '')
      .replaceAll(RegExp('[أإآ]'), 'ا')
      .replaceAll('ى', 'ي')
      .toLowerCase();

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final q = _fold(_query.trim());
    final shown = q.isEmpty
        ? widget.items
        : widget.items.where((i) => widget.keys(i).any((k) => _fold(k).contains(q))).toList();
    return SizedBox(
      height: widget.isDialog ? 560 : MediaQuery.sizeOf(context).height * .85,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 10),
            child: TextField(
              autofocus: true,
              decoration: InputDecoration(
                labelText: widget.title,
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (v) => setState(() => _query = v),
            ),
          ),
          Expanded(
            child: ListView.separated(
              itemCount: shown.length,
              separatorBuilder: (_, _) => Divider(
                height: 1,
                indent: 16,
                endIndent: 16,
                color: p.borderSubtle.withValues(alpha: 0.45),
              ),
              itemBuilder: (_, i) => ListTile(
                title: Text(widget.label(shown[i]), style: TextStyle(color: p.textPrimary)),
                onTap: () => Navigator.pop(context, shown[i]),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// The calculation-method dialog matching phone/01b-method-auto.jpg & 01d-method-manual.jpg.
/// Pops `'auto'` or a method key. Uses IBMPlexSansArabic on all cards (never Arial).
class MethodSheet extends StatelessWidget {
  const MethodSheet({
    super.key,
    required this.catalog,
    this.isDialog = false,
  });

  final Map<String, dynamic> catalog;
  final bool isDialog;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final manual = catalog['mode'] == 'manual';

    return DefaultTabController(
      length: 2,
      initialIndex: manual ? 1 : 0,
      child: Container(
        decoration: BoxDecoration(
          color: p.bgSecondary,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: p.borderSubtle),
          boxShadow: const [
            BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 12)),
          ],
        ),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(
          height: isDialog ? 660 : MediaQuery.sizeOf(context).height * .88,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 18, 18, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        i18n.t('method.title', 'طريقة حساب المواقيت'),
                        style: TextStyle(
                          color: p.accentPrimary,
                          fontSize: 19.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    _DialogClosePill(onTap: () => Navigator.pop(context)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18),
                child: Container(
                  height: 46,
                  padding: const EdgeInsets.all(4),
                  decoration: BoxDecoration(
                    color: p.bgPrimary.withValues(alpha: 0.45),
                    borderRadius: BorderRadius.circular(23),
                    border: Border.all(color: p.borderSubtle),
                  ),
                  child: TabBar(
                    dividerColor: Colors.transparent,
                    indicatorSize: TabBarIndicatorSize.tab,
                    indicator: BoxDecoration(
                      color: p.accentPrimary.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: p.accentPrimary.withValues(alpha: 0.34)),
                    ),
                    labelColor: p.accentPrimary,
                    unselectedLabelColor: p.textSecondary,
                    labelStyle: const TextStyle(
                      fontFamily: kFontUi,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                    unselectedLabelStyle: const TextStyle(
                      fontFamily: kFontUi,
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                    onTap: (idx) {
                      if (idx == 0 && catalog['mode'] != 'auto') {
                        Navigator.pop(context, 'auto');
                      }
                    },
                    tabs: [
                      Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(i18n.tr('تلقائي', 'Auto')))),
                      Tab(child: FittedBox(fit: BoxFit.scaleDown, child: Text(i18n.t('method.tabManual', 'الطرق الموثقة')))),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 6),
              Expanded(
                child: TabBarView(
                  children: [
                    _AutoPanel(catalog: catalog),
                    _ManualPanel(catalog: catalog),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Clean, borderless key-value table with subtle hairlines (replaces cluttered nested boxes).
class _Facts extends StatelessWidget {
  const _Facts(this.facts);
  final List<(String, String?)> facts;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final visible = [
      for (final (label, value) in facts)
        if (value != null && value.isNotEmpty) (label, value),
    ];
    if (visible.isEmpty) return const SizedBox.shrink();

    return DecoratedBox(
      decoration: BoxDecoration(
        color: p.bgPrimary.withValues(alpha: 0.28),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < visible.length; i++) ...[
            if (i > 0) Divider(height: 1, color: p.borderSubtle, indent: 12, endIndent: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    visible[i].$1,
                    style: TextStyle(color: p.textSecondary, fontSize: 12.5, fontWeight: FontWeight.w500),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      visible[i].$2,
                      textAlign: TextAlign.end,
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CleanRegionRow extends StatelessWidget {
  const _CleanRegionRow({
    required this.label,
    required this.value,
    this.onTap,
    this.accentValue = false,
    this.ltr = false,
  });

  final String label;
  final String value;
  final VoidCallback? onTap;
  final bool accentValue;
  final bool ltr;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final content = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      child: Row(
        children: [
          Text(
            label,
            style: TextStyle(color: p.textSecondary, fontSize: 13, fontWeight: FontWeight.w500),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Directionality(
              textDirection: ltr ? TextDirection.ltr : Directionality.of(context),
              child: Text(
                value.isEmpty ? '—' : value,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                textAlign: ltr ? TextAlign.left : TextAlign.end,
                style: TextStyle(
                  color: accentValue ? p.accentPrimary : p.textPrimary,
                  fontSize: 13.8,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
            ),
          ),
          if (onTap != null) ...[
            const SizedBox(width: 6),
            Icon(Icons.chevron_right_rounded, size: 18, color: p.textSecondary),
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(onTap: onTap, child: content);
  }
}

const _ltr = '\u2066', _pop = '\u2069';
String _angles(Map m) => '$_ltr${m['fajr']} / ${m['isha']}$_pop';
String _madhab(Map m, MihrabI18n i18n) {
  final base = i18n.localize('${m['madhabLabel'] ?? ''}');
  final suffix = m['madhabChanged'] == true ? ' (${i18n.t('method.fromSettings', 'من إعداداتك')})' : '';
  return '$base$suffix';
}
String _minutes(num n, MihrabI18n i18n) => '${n > 0 ? '+' : ''}$n ${i18n.t('unit.min', 'د')}';

class _AutoPanel extends StatelessWidget {
  const _AutoPanel({required this.catalog});
  final Map<String, dynamic> catalog;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final a = (catalog['auto'] as Map).cast<String, dynamic>();
    final study = a['study'] as Map?;
    final offsets = ((a['offsets'] as List?) ?? const []).cast<Map>();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      children: [
        Container(
          padding: const EdgeInsets.all(15),
          decoration: BoxDecoration(
            color: p.bgSurface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: p.borderSubtle),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if ('${catalog['place']}'.isNotEmpty) ...[
                Text('${catalog['place']}', style: TextStyle(color: p.textSecondary, fontSize: 12.5)),
                const SizedBox(height: 5),
              ],
              Text(
                i18n.localize('${a['name']}'),
                style: TextStyle(
                  color: p.textPrimary,
                  fontSize: 17.5,
                  fontWeight: FontWeight.w700,
                  height: 1.35,
                ),
              ),
              const SizedBox(height: 12),
              _Facts([
                (i18n.t('method.angles', 'الزوايا'), _angles(a)),
                (i18n.t('method.asr', 'مذهب العصر'), _madhab(a, i18n)),
                (
                  i18n.t('method.within1', 'ضمن دقيقة'),
                  study?['within1'] == null ? null : '${study!['within1']}%',
                ),
              ]),
            ],
          ),
        ),
        const SizedBox(height: 12),
        if (offsets.isNotEmpty || a['horizon'] != null || study?['within1'] != null)
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: Material(
              color: p.bgPrimary.withValues(alpha: 0.35),
              clipBehavior: Clip.antiAlias,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
                side: BorderSide(color: p.borderSubtle),
              ),
              child: ExpansionTile(
                controlAffinity: ListTileControlAffinity.leading,
                title: Text(
                  i18n.t('method.details', 'تفاصيل الحساب'),
                  style: TextStyle(color: p.textPrimary, fontSize: 14.5, fontWeight: FontWeight.w700),
                ),
                childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                expandedCrossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (offsets.isNotEmpty) ...[
                    Text(i18n.t('method.offsets', 'تعديلات بالدقائق'), style: TextStyle(color: p.textSecondary, fontSize: 12)),
                    const SizedBox(height: 6),
                    _Facts([
                      for (final o in offsets)
                        (i18n.localize('${o['prayer']}'), _minutes(o['minutes'] as num, i18n)),
                    ]),
                    const SizedBox(height: 10),
                  ],
                  _Facts([
                    (i18n.t('method.horizon', 'الأفق'), a['horizon'] == null ? null : i18n.localize('${a['horizon']}')),
                    (i18n.t('method.rounding', 'التقريب'), a['rounding'] == null ? null : i18n.localize('${a['rounding']}')),
                  ]),
                  if (study?['within1'] != null) ...[
                    const SizedBox(height: 10),
                    Text(i18n.t('method.study', 'دراسة المطابقة'), style: TextStyle(color: p.textSecondary, fontSize: 12)),
                    const SizedBox(height: 6),
                    _Facts([
                      (i18n.t('method.studyCities', 'مدن الدراسة'), study!['cities']?.toString()),
                      (
                        i18n.t('method.maxDiff', 'أقصى فرق'),
                        study['maxMinutes'] == null ? null : '${study['maxMinutes']} ${i18n.t('unit.min', 'د')}',
                      ),
                      (
                        i18n.t('method.localExceptions', 'تعديلات محلية'),
                        (study['localExceptions'] ?? 0) == 0 ? null : '${study['localExceptions']}',
                      ),
                      (
                        i18n.t('method.studyPeriod', 'الفترة'),
                        study['period'] == null ? null : '$_ltr${'${study['period']}'.replaceAll(' .. ', ' → ')}$_pop',
                      ),
                    ]),
                  ],
                  for (final note in ((a['notes'] as List?) ?? const []))
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(i18n.localize('$note'), style: TextStyle(color: p.textSecondary, fontSize: 13)),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _ManualPanel extends StatelessWidget {
  const _ManualPanel({required this.catalog});
  final Map<String, dynamic> catalog;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final methods = (catalog['manual'] as List).cast<Map>();

    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 18),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: Text(
            i18n.t(
              'method.manualWarn',
              'اختيار طريقة يدويًا يتجاوز المسار التلقائي، وقد تختلف المواقيت عن الجداول الرسمية لبلدك.',
            ),
            style: TextStyle(color: p.textSecondary, fontSize: 13, height: 1.6),
          ),
        ),
        for (final m in methods) ...[
          Builder(
            builder: (context) {
              final selected = catalog['mode'] == 'manual' && catalog['selected'] == m['key'];
              return Material(
                color: selected ? p.accentPrimary.withValues(alpha: 0.12) : p.bgSurface,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                  side: BorderSide(
                    color: selected ? p.accentPrimary : p.borderSubtle,
                    width: selected ? 1.6 : 1,
                  ),
                ),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () => Navigator.pop(context, '${m['key']}'),
                  child: Padding(
                    padding: const EdgeInsets.all(15),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                i18n.localize('${m['name']}'),
                                style: TextStyle(
                                  fontFamily: kFontUi,
                                  color: p.textPrimary,
                                  fontSize: 15.5,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            if (selected)
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(99),
                                  color: p.accentPrimary.withValues(alpha: 0.16),
                                ),
                                child: Text(
                                  i18n.t('method.selectedBadge', 'مختارة'),
                                  style: TextStyle(
                                    color: p.accentPrimary,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 10),
                        _Facts([
                          (i18n.t('method.angles', 'الزوايا'), _angles(m)),
                          (i18n.t('method.asr', 'مذهب العصر'), _madhab(m, i18n)),
                        ]),
                        const SizedBox(height: 8),
                        Text(
                          i18n.localize('${m['evidence']}'),
                          style: TextStyle(
                            fontFamily: kFontUi,
                            color: p.textSecondary,
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              );
            },
          ),
          const SizedBox(height: 10),
        ],
      ],
    );
  }
}


/// «إدخال المدينة والإحداثيات يدوياً» (index.html 636, settings-ui.js collectRegionSettings and its 500 ms
/// autosave). Its styling matches `.advanced-coords-accordion`.
class _ManualLocationTile extends StatefulWidget {
  const _ManualLocationTile({super.key, required this.state});
  final AppState state;
  @override
  State<_ManualLocationTile> createState() => _ManualLocationTileState();
}

class _ManualLocationTileState extends State<_ManualLocationTile> {
  late final _city = TextEditingController(text: '${widget.state.location['city'] ?? ''}');
  late final _country = TextEditingController(text: '${widget.state.location['country'] ?? ''}');
  late final _lat = TextEditingController(text: '${widget.state.location['lat'] ?? ''}');
  late final _lng = TextEditingController(text: '${widget.state.location['lng'] ?? ''}');
  late String _zone = '${widget.state.location['timeZone'] ?? ''}';
  List<String> _zones = const [];
  Timer? _timer;
  String? _status;

  @override
  void initState() {
    super.initState();
    widget.state.timeZones().then((z) {
      if (mounted) setState(() => _zones = z);
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    for (final c in [_city, _country, _lat, _lng]) {
      c.dispose();
    }
    super.dispose();
  }

  void _changed() {
    _timer?.cancel();
    _timer = Timer(const Duration(milliseconds: 500), () async {
      final i18n = MihrabI18n.of(context);
      final error = await widget.state.saveManualLocation(
        city: _city.text,
        country: _country.text,
        timeZone: _zone,
        lat: _lat.text,
        lng: _lng.text,
      );
      if (mounted) {
        setState(() => _status = error == null
            ? i18n.tr('تم حفظ المنطقة وتحديث المواقيت.', 'Region saved and prayer times updated.')
            : i18n.tr(error, 'Choose a city or enter its name and coordinates.'));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    Widget field(String label, TextEditingController c, {bool number = false}) => Expanded(
          child: Padding(
            padding: const EdgeInsets.all(4),
            child: TextField(
              controller: c,
              keyboardType: number ? const TextInputType.numberWithOptions(decimal: true, signed: true) : null,
              textDirection: number ? TextDirection.ltr : null,
              decoration: InputDecoration(labelText: label, isDense: true),
              onChanged: (_) => _changed(),
            ),
          ),
        );
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: Material(
        color: p.bgSecondary.withValues(alpha: 0.72),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: p.borderSubtle)),
        child: ExpansionTile(
          leading: Icon(Icons.settings_outlined, size: 18, color: p.accentPrimary),
          title: Text(
            i18n.tr('إدخال المدينة والإحداثيات يدوياً', 'Enter city and coordinates manually'),
            style: TextStyle(color: p.textPrimary, fontSize: 14, fontWeight: FontWeight.w600),
          ),
          childrenPadding: const EdgeInsets.fromLTRB(8, 0, 8, 10),
          children: [
            Row(children: [
              field(i18n.tr('اسم المدينة:', 'City name:'), _city),
              field(i18n.tr('اسم الدولة:', 'Country name:'), _country),
            ]),
            Padding(
              padding: const EdgeInsets.all(4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    i18n.tr('المنطقة الزمنية للمدينة:', 'City time zone:'),
                    style: TextStyle(color: p.textSecondary, fontSize: 12),
                  ),
                  const SizedBox(height: 5),
                  MihrabSelect<String>(
                    value: _zones.contains(_zone) ? _zone : null,
                    searchable: true,
                    searchHint: i18n.tr('ابحث عن المنطقة الزمنية…', 'Search time zone…'),
                    placeholder: i18n.tr('اختر المنطقة الزمنية', 'Select time zone'),
                    options: [
                      for (final z in _zones) MihrabSelectOption(value: z, label: z),
                    ],
                    onChanged: (z) {
                      setState(() => _zone = z);
                      _changed();
                    },
                  ),
                ],
              ),
            ),
            Row(children: [
              field(i18n.tr('خط العرض (Latitude):', 'Latitude:'), _lat, number: true),
              field(i18n.tr('خط الطول (Longitude):', 'Longitude:'), _lng, number: true),
            ]),
            if (_status != null)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(_status!, style: TextStyle(color: p.accentPrimary, fontSize: 12.5)),
              ),
          ],
        ),
      ),
    );
  }
}

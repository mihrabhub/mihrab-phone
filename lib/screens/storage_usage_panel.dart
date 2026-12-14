// Storage & Usage sub-page: real disk breakdown, per-category data deletion with live sizes,
// persistent daily/weekly/monthly traffic chart, and compact advanced internet controls.
import 'dart:convert';
import 'dart:math' as math;

import 'package:flutter/services.dart';

import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../lessons/library_formatting.dart' show formatSizeBytes;
import '../perf/mihrab_motion.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/svg_canvas.dart';
import '../core/diag_log.dart';
import '../core/net_guard.dart';
import '../widgets/file_export.dart';
import '../lessons/library_service.dart';

/// A single deletable local data category with its live disk size.
class DeletableDataCategory {
  const DeletableDataCategory({
    required this.kind,
    required this.label,
    required this.sizeBytes,
    required this.sizeLabel,
    required this.icon,
    this.onOpen,
  });

  final String kind;
  final String label;
  final int sizeBytes;
  final String sizeLabel;
  final IconData icon;

  /// Opens the section's detail sheet (every item with its size and its own delete).
  final VoidCallback? onOpen;
}

/// Live metrics snapshot supplied to [StorageUsagePanel].
class StorageMetricsData {
  const StorageMetricsData({
    this.totalDiskLabel = '0 B',
    this.appFilesLabel = '0 B',
    this.savedDataLabel = '0 B',
    this.cacheLabel = '0 B',
    this.appFilesRatio = 0.05,
    this.savedDataRatio = 0.88,
    this.cacheRatio = 0.07,
    this.memoryUsedLabel = '0 B',
    this.periodTotalLabel = '0 B',
    this.appTrafficLabel = '0 B',
    this.audioLibraryTrafficLabel = '0 B',
    this.quranAudioTrafficLabel = '0 B',
    this.usageDays = const {},
    this.deletableCategories = const [],
  });

  final String totalDiskLabel;
  final String appFilesLabel;
  final String savedDataLabel;
  final String cacheLabel;
  final double appFilesRatio;
  final double savedDataRatio;
  final double cacheRatio;
  final String memoryUsedLabel;
  final String periodTotalLabel;
  final String appTrafficLabel;
  final String audioLibraryTrafficLabel;
  final String quranAudioTrafficLabel;
  final Map<String, int> usageDays;
  final List<DeletableDataCategory> deletableCategories;
}

class StorageUsagePanel extends StatefulWidget {
  const StorageUsagePanel({
    super.key,
    this.metrics = const StorageMetricsData(),
    this.initialTab = 0,
    this.onClearNetworkCache,
    this.onDeleteDataKind,
    this.onNetworkSettingChanged,
    this.networkSwitches,
  });

  final StorageMetricsData metrics;
  final int initialTab;
  final Future<void> Function()? onClearNetworkCache;
  final Future<void> Function(String kind)? onDeleteDataKind;
  final void Function(String key, bool enabled)? onNetworkSettingChanged;
  final Map<String, bool>? networkSwitches;

  @override
  State<StorageUsagePanel> createState() => _StorageUsagePanelState();
}

class _StorageUsagePanelState extends State<StorageUsagePanel> {
  late int _tab; // 0 = Storage, 1 = Usage
  bool _deleteExpanded = true;
  bool _networkExpanded = false;
  String _usagePeriod = 'week'; // 'day' | 'week' | 'month'
  bool _showChart = true;

  final Map<String, bool> _networkToggles = {
    'allowInternet': true,
    'audio': true,
    'hadith': true,
    'other': true,
  };

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab.clamp(0, 1);
    _networkToggles.addAll(widget.networkSwitches ?? const {});
  }

  String _formatBytes(num bytes) => formatSizeBytes(bytes);

  Future<void> _confirmDelete(BuildContext context, DeletableDataCategory cat) async {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: p.bgSurfaceElevated,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: p.borderStrong),
        ),
        title: Text(
          i18n.t('confirm.deleteData', i18n.tr('تأكيد حذف البيانات', 'Confirm Data Deletion')),
          style: mihrabDisplayStyle(ctx, fontSize: 17, color: p.accentPrimary),
        ),
        content: Text(
          i18n.tParams('storageusagepanel.LocallyStoredArgArgWill18e4a7b', {'arg1': '${cat.label}', 'arg2': '${cat.sizeLabel}'}, 'سيتم حذف «{arg1}» ({arg2}) المخزنة محلياً على هذا الجهاز. هل تريد المتابعة؟', 'Locally stored "{arg1}" ({arg2}) will be removed from this device. Continue?'),
          style: TextStyle(color: p.textSecondary, fontSize: 13.5, height: 1.55),
        ),
        actions: [
          MihrabSecondaryButton(
            label: i18n.t('action.cancel', 'إلغاء'),
            height: 36,
            radius: 10,
            onPressed: () => Navigator.pop(ctx, false),
          ),
          MihrabPrimaryButton(
            label: i18n.t('confirm.delete', i18n.tr('تأكيد الحذف', 'Confirm Delete')),
            height: 36,
            radius: 10,
            onPressed: () => Navigator.pop(ctx, true),
          ),
        ],
      ),
    );
    if (confirmed != true || !context.mounted) return;
    if (widget.onDeleteDataKind != null) {
      await widget.onDeleteDataKind!(cat.kind);
    } else {
      showMihrabFeedback(context, i18n.tParams('storageusagepanel.ClearedArg786124a', {'arg1': '${cat.label}'}, 'تم مسح «{arg1}».', 'Cleared "{arg1}".'));
    }
  }

  ({List<({String label, double bytes})> series, int totalBytes}) _buildPeriodSeries() {
    final days = widget.metrics.usageDays;
    final nowUtc = DateTime.now().toUtc();
    final count = switch (_usagePeriod) {
      'day' => 1,
      'month' => 30,
      _ => 7,
    };
    final out = <({String label, double bytes})>[];
    var sum = 0;
    for (var i = count - 1; i >= 0; i--) {
      final d = nowUtc.subtract(Duration(days: i));
      final key =
          '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';
      final b = days[key] ?? 0;
      sum += b;
      final shortLabel = '${d.month}/${d.day}';
      out.add((label: shortLabel, bytes: b.toDouble()));
    }
    return (series: out, totalBytes: sum);
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        MihrabCardPanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                i18n.t('settings.storageAndUsage', 'التخزين والاستهلاك'),
                style: mihrabDisplayStyle(context, fontSize: 19),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: p.bgSecondary.withValues(alpha: 0.72),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.borderSubtle),
                ),
                child: Row(
                  children: [
                    _TabPill(
                      label: i18n.tr('التخزين', 'Storage'),
                      active: _tab == 0,
                      onTap: () => setState(() => _tab = 0),
                    ),
                    const SizedBox(width: 6),
                    _TabPill(
                      label: i18n.tr('الاستهلاك', 'Usage'),
                      active: _tab == 1,
                      onTap: () => setState(() => _tab = 1),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),
              if (_tab == 0)
                _buildStorageTab(context, p, i18n)
              else
                _buildUsageTab(context, p, i18n),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // Advanced Internet Controls (collapsed by default)
        MihrabCardPanel(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(10),
                onTap: () => setState(() => _networkExpanded = !_networkExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 4),
                  child: Row(
                    children: [
                      Icon(
                        _networkExpanded ? Icons.keyboard_arrow_down_rounded : Icons.chevron_right_rounded,
                        color: p.accentPrimary,
                        size: 20,
                      ),
                      const SizedBox(width: 6),
                      Expanded(
                        child: Text(
                          i18n.tr('إعدادات متقدمة للتحكم بالإنترنت', 'Advanced Internet Controls'),
                          style: TextStyle(color: p.accentPrimary, fontSize: 14.5, fontWeight: FontWeight.w700),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              MihrabReveal(
                expanded: _networkExpanded,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 4),
                    Text(
                      i18n.tr(
                        'تغيير هذه الإعدادات قد يؤثر على الخدمات المتاحة.',
                        'Changing these settings may affect available online features.',
                      ),
                      style: TextStyle(color: p.textSecondary, fontSize: 12, height: 1.5),
                    ),
                    const SizedBox(height: 10),
                    for (final row in [
                      ('allowInternet', i18n.tr('السماح للتطبيق بالإنترنت', 'Allow app internet access')),
                      ('audio', i18n.tr('مكتبة السماع الصوتي والبث والتحميل', 'Audio library streaming & downloads')),
                      ('hadith', i18n.tr('جلب الأحاديث وشروحها', 'Fetch hadiths & commentary')),
                      ('other', i18n.tr('الاتصالات الأخرى', 'Other connections')),
                    ])
                      _NetworkSwitchRow(
                        label: row.$2,
                        value: _networkToggles[row.$1] ?? true,
                        enabled: row.$1 == 'allowInternet' || (_networkToggles['allowInternet'] ?? true),
                        onChanged: (v) {
                          setState(() => _networkToggles[row.$1] = v);
                          widget.onNetworkSettingChanged?.call(row.$1, v);
                        },
                      ),
                    if (LibraryService.instance.devIncludeRestricted)
                      Wrap(spacing: 4, children: [
                        TextButton.icon(
                          icon: const Icon(Icons.developer_mode_rounded, size: 18),
                          label: Text(i18n.tr('معاينة تنبيه استهلاك الباقة', 'Preview the data plan notice')),
                          onPressed: () => NetGuard.instance.previewUsageNotice(context),
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.restart_alt_rounded, size: 18),
                          label: Text(i18n.tr('إعادة أسئلة الباقة', 'Ask the data plan questions again')),
                          onPressed: () async {
                            await NetGuard.instance.resetAnswers();
                            if (context.mounted) showMihrabFeedback(context, i18n.tr('ستُطرح الأسئلة من جديد.', 'The questions will show again.'));
                          },
                        ),
                        TextButton.icon(
                          icon: const Icon(Icons.receipt_long_rounded, size: 18),
                          label: Text(i18n.tr('سجل التشخيص', 'Diagnostic log')),
                          onPressed: () => openDiagLog(context),
                        ),
                      ]),
                  ],
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildStorageTab(BuildContext context, MihrabPalette p, MihrabI18n i18n) {
    final m = widget.metrics;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.bgSecondary.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            i18n.tr('القرص والذاكرة', 'Disk & Memory'),
            style: TextStyle(color: p.accentPrimary, fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  m.totalDiskLabel,
                  style: TextStyle(
                    color: p.textPrimary,
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  i18n.tr('إجمالي مساحة التطبيق على القرص', 'Total app disk usage'),
                  style: TextStyle(color: p.textSecondary, fontSize: 12.5),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            i18n.tr(
              'يشمل حزمة التطبيق المثبّتة، والبيانات والمحفوظات الصوتية، وذاكرة التخزين المؤقتة.',
              'Includes installed app binary, saved local & audio data, and runtime cache.',
            ),
            style: TextStyle(color: p.textSecondary, fontSize: 11.8, height: 1.5),
          ),
          const SizedBox(height: 12),

          ClipRRect(
            borderRadius: BorderRadius.circular(999),
            child: SizedBox(
              height: 12,
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: (m.appFilesRatio * 100).round().clamp(3, 100),
                    child: const ColoredBox(color: Color(0xFF3E8BF5)),
                  ),
                  Expanded(
                    flex: (m.savedDataRatio * 100).round().clamp(3, 100),
                    child: const ColoredBox(color: Color(0xFFF3B32A)),
                  ),
                  Expanded(
                    flex: (m.cacheRatio * 100).round().clamp(3, 100),
                    child: const ColoredBox(color: Color(0xFF42B97C)),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 10),

          Wrap(
            spacing: 14,
            runSpacing: 6,
            children: [
              _LegendDot(color: const Color(0xFF3E8BF5), label: '${i18n.tr('ملفات التطبيق', 'App files')} (${m.appFilesLabel})'),
              _LegendDot(color: const Color(0xFFF3B32A), label: '${i18n.tr('البيانات المحفوظة', 'Saved data')} (${m.savedDataLabel})'),
              _LegendDot(color: const Color(0xFF42B97C), label: '${i18n.tr('الكاش', 'Cache')} (${m.cacheLabel})'),
            ],
          ),

          const SizedBox(height: 14),
          Text(
            '${i18n.tr('الذاكرة المستخدمة الآن', 'Memory used now')}: ${m.memoryUsedLabel}',
            style: TextStyle(color: p.textPrimary, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 12),

          Align(
            alignment: AlignmentDirectional.centerStart,
            child: MihrabSecondaryButton(
              label: i18n.tr('حذف الكاش', 'Clear Cache'),
              height: 36,
              radius: 11,
              onPressed: () async {
                if (widget.onClearNetworkCache != null) {
                  await widget.onClearNetworkCache!();
                } else {
                  showMihrabFeedback(context, i18n.tr('تم مسح كاش الشبكة.', 'Network cache cleared.'));
                }
              },
            ),
          ),
          const SizedBox(height: 14),

          // Collapsible "حذف بيانات أخرى" — clean informative list with per-category sizes
          InkWell(
            borderRadius: BorderRadius.circular(8),
            onTap: () => setState(() => _deleteExpanded = !_deleteExpanded),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                children: [
                  Icon(
                    _deleteExpanded ? Icons.keyboard_arrow_down_rounded : Icons.chevron_right_rounded,
                    color: p.accentPrimary,
                    size: 20,
                  ),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      i18n.tr('إدارة وحذف البيانات المحلية', 'Manage & Delete Local Data'),
                      style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
            ),
          ),
          MihrabReveal(
            expanded: _deleteExpanded,
            child: Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Container(
                decoration: BoxDecoration(
                  color: p.bgPrimary.withValues(alpha: 0.45),
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: p.borderSubtle),
                ),
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < m.deletableCategories.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: p.borderSubtle),
                      StorageItemRow(
                        icon: m.deletableCategories[i].icon,
                        label: m.deletableCategories[i].label,
                        sizeBytes: m.deletableCategories[i].sizeBytes,
                        sizeLabel: m.deletableCategories[i].sizeLabel,
                        onOpen: m.deletableCategories[i].onOpen,
                        onDelete: () => _confirmDelete(context, m.deletableCategories[i]),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildUsageTab(BuildContext context, MihrabPalette p, MihrabI18n i18n) {
    final m = widget.metrics;
    final periodData = _buildPeriodSeries();
    final hasAnyData = periodData.totalBytes > 0;
    final periodLabel = _formatBytes(periodData.totalBytes);

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: p.bgSecondary.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            i18n.tr('استهلاك الإنترنت', 'Internet Usage'),
            style: TextStyle(color: p.accentPrimary, fontSize: 15, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              for (final period in [
                ('day', i18n.tr('اليوم', 'Day')),
                ('week', i18n.tr('أسبوع', 'Week')),
                ('month', i18n.tr('شهر', 'Month')),
              ]) ...[
                _PeriodChip(
                  label: period.$2,
                  active: _usagePeriod == period.$1,
                  onTap: () => setState(() => _usagePeriod = period.$1),
                ),
                const SizedBox(width: 8),
              ],
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Text(
                  i18n.tr('استهلاك المدة المعروضة', 'Selected period usage'),
                  style: TextStyle(color: p.textSecondary, fontSize: 13),
                ),
              ),
              Directionality(
                textDirection: TextDirection.ltr,
                child: Text(
                  periodLabel,
                  style: TextStyle(
                    color: p.accentPrimary,
                    fontSize: 15.5,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            i18n.tr(
              'التوقيت العالمي UTC. يشمل كامل حركة التطبيق بما فيها بث وتحميل دروس مكتبة السماع.',
              'UTC time. Includes all app network traffic including Audio Library streaming and downloads.',
            ),
            style: TextStyle(color: p.textSecondary, fontSize: 11.8, height: 1.5),
          ),
          const SizedBox(height: 10),
          _UsageStatLine(label: i18n.tr('إجمالي الجلسة الحالية (رفع وتنزيل)', 'Current session total'), value: m.appTrafficLabel),
          _UsageStatLine(label: i18n.tr('مكتبة السماع المحفوظة', 'Saved audio library'), value: m.audioLibraryTrafficLabel),
          _UsageStatLine(label: i18n.tr('تلاوات القرآن المحفوظة', 'Saved Quran recitations'), value: m.quranAudioTrafficLabel),
          const SizedBox(height: 12),
          Center(
            child: MihrabSecondaryButton(
              label: _showChart
                  ? i18n.tr('إخفاء مبيان الاستهلاك', 'Hide Usage Chart')
                  : i18n.tr('عرض مبيان الاستهلاك', 'Show Usage Chart'),
              height: 34,
              radius: 11,
              onPressed: () => setState(() => _showChart = !_showChart),
            ),
          ),
          if (_showChart) ...[
            const SizedBox(height: 12),
            SizedBox(
              height: 170,
              child: CustomPaint(
                painter: _UsageChartPainter(
                  palette: p,
                  emptyLabel: i18n.tr('لا توجد بيانات مسجلة لهذه المدة', 'No recorded data for this period'),
                  series: hasAnyData ? periodData.series : const [],
                  formatBytes: _formatBytes,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// One storage row: icon, name, size, an optional detail chevron (tap the row) and a delete button.
class StorageItemRow extends StatelessWidget {
  const StorageItemRow({
    super.key,
    required this.icon,
    required this.label,
    required this.sizeBytes,
    required this.sizeLabel,
    this.subtitle,
    this.inUse = false,
    this.onOpen,
    this.onDelete,
  });
  final IconData icon;
  final String label;
  final int sizeBytes;
  final String sizeLabel;
  final String? subtitle;
  final bool inUse;
  final VoidCallback? onOpen;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final hasData = sizeBytes > 0;
    final canDelete = hasData && !inUse && onDelete != null;
    const danger = Color(0xFFE57373);
    return InkWell(
      onTap: onOpen,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                color: p.accentPrimary.withValues(alpha: hasData ? 0.12 : 0.05),
                borderRadius: BorderRadius.circular(10),
              ),
              alignment: Alignment.center,
              child: Icon(icon, size: 17, color: hasData ? p.accentPrimary : p.textSecondary.withValues(alpha: 0.6)),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(color: p.textPrimary, fontSize: 13, fontWeight: FontWeight.w600)),
                  if (subtitle != null && subtitle!.isNotEmpty)
                    Text(subtitle!, style: TextStyle(color: p.textSecondary, fontSize: 11.2)),
                  const SizedBox(height: 2),
                  Row(children: [
                    Directionality(
                      textDirection: TextDirection.ltr,
                      child: Text(
                        sizeLabel,
                        style: TextStyle(
                          color: hasData ? p.accentPrimary : p.textSecondary,
                          fontSize: 11.8,
                          fontWeight: FontWeight.w700,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    if (inUse) ...[
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1),
                        decoration: BoxDecoration(
                          color: p.accentPrimary.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(99),
                        ),
                        child: Text(i18n.tr('قيد الاستخدام', 'In use'),
                            style: TextStyle(color: p.accentPrimary, fontSize: 10.5, fontWeight: FontWeight.w700)),
                      ),
                    ],
                  ]),
                ],
              ),
            ),
            const SizedBox(width: 8),
            if (onDelete != null)
              Material(
                color: canDelete ? danger.withValues(alpha: 0.14) : p.bgSecondary.withValues(alpha: 0.5),
                borderRadius: BorderRadius.circular(10),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: canDelete ? onDelete : null,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(Icons.delete_outline_rounded, size: 15, color: canDelete ? danger : p.textSecondary.withValues(alpha: 0.45)),
                        const SizedBox(width: 4),
                        Text(
                          i18n.tr('حذف', 'Delete'),
                          style: TextStyle(
                            color: canDelete ? danger : p.textSecondary.withValues(alpha: 0.45),
                            fontSize: 11.8,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            if (onOpen != null) ...[
              const SizedBox(width: 2),
              Icon(Icons.chevron_left_rounded, size: 20, color: p.textSecondary),
            ],
          ],
        ),
      ),
    );
  }
}

class _TabPill extends StatelessWidget {
  const _TabPill({required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Expanded(
      child: Material(
        color: active ? p.accentPrimary : Colors.transparent,
        borderRadius: BorderRadius.circular(11),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: 36,
            child: Center(
              child: Text(
                label,
                style: TextStyle(
                  color: active ? p.onAccent : p.textSecondary,
                  fontSize: 13.5,
                  fontWeight: active ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _PeriodChip extends StatelessWidget {
  const _PeriodChip({required this.label, required this.active, required this.onTap});
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: active ? p.accentPrimary : p.bgPrimary.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: active ? p.accentPrimary : p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          child: Text(
            label,
            style: TextStyle(
              color: active ? p.onAccent : p.textSecondary,
              fontSize: 12.5,
              fontWeight: active ? FontWeight.w700 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

class _LegendDot extends StatelessWidget {
  const _LegendDot({required this.color, required this.label});
  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(color: color, shape: BoxShape.circle),
        ),
        const SizedBox(width: 6),
        Text(label, style: TextStyle(color: p.textSecondary, fontSize: 11.8)),
      ],
    );
  }
}

class _UsageStatLine extends StatelessWidget {
  const _UsageStatLine({required this.label, required this.value});
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 5),
      child: Row(
        children: [
          Expanded(
            child: Text('$label:', style: TextStyle(color: p.textSecondary, fontSize: 12.2)),
          ),
          Directionality(
            textDirection: TextDirection.ltr,
            child: Text(
              value,
              style: TextStyle(
                color: p.textPrimary,
                fontSize: 12.2,
                fontWeight: FontWeight.w700,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _NetworkSwitchRow extends StatelessWidget {
  const _NetworkSwitchRow({
    required this.label,
    required this.value,
    required this.enabled,
    required this.onChanged,
  });

  final String label;
  final bool value;
  final bool enabled;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Opacity(
      opacity: enabled ? 1.0 : 0.45,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: Row(
          children: [
            Expanded(
              child: Text(label, style: TextStyle(color: p.textPrimary, fontSize: 13.2, fontWeight: FontWeight.w500)),
            ),
            Transform.scale(
              scale: 0.76,
              child: Switch(
                value: value,
                onChanged: enabled ? onChanged : null,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _UsageChartPainter extends CustomPainter {
  const _UsageChartPainter({
    required this.palette,
    required this.emptyLabel,
    required this.series,
    required this.formatBytes,
  });

  final MihrabPalette palette;
  final String emptyLabel;
  final List<({String label, double bytes})> series;
  final String Function(num) formatBytes;

  @override
  void paint(Canvas canvas, Size size) {
    final chartRect = Rect.fromLTWH(56, 10, math.max(40, size.width - 66), math.max(40, size.height - 34));
    final maxBytes = series.fold<double>(0, (a, b) => b.bytes > a ? b.bytes : a);
    final ceilBytes = maxBytes <= 0 ? 1024.0 : maxBytes * 1.15;

    final gridPaint = Paint()
      ..color = palette.borderSubtle
      ..strokeWidth = 0.8;

    const steps = 4;
    for (var i = 0; i < steps; i++) {
      final frac = 1.0 - (i / (steps - 1));
      final y = chartRect.top + (chartRect.height * i / (steps - 1));
      canvas.drawLine(Offset(chartRect.left, y), Offset(chartRect.right, y), gridPaint);
      final tp = TextPainter(
        text: TextSpan(
          text: formatBytes(ceilBytes * frac),
          style: TextStyle(fontFamily: kFontUi, color: palette.textSecondary, fontSize: 9.8),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(0, y - tp.height / 2));
    }

    if (series.isEmpty) {
      canvas.save();
      canvas.clipRect(chartRect);
      final hatchPaint = Paint()
        ..color = palette.borderSubtle.withValues(alpha: 0.45)
        ..strokeWidth = 1;
      for (var x = chartRect.left - chartRect.height; x < chartRect.right + chartRect.height; x += 8) {
        canvas.drawLine(Offset(x, chartRect.bottom), Offset(x + chartRect.height, chartRect.top), hatchPaint);
      }
      canvas.restore();

      final tp = TextPainter(
        text: TextSpan(
          text: emptyLabel,
          style: TextStyle(fontFamily: kFontUi, color: palette.textSecondary, fontSize: 12),
        ),
        textDirection: TextDirection.rtl,
      )..layout();
      tp.paint(canvas, Offset(chartRect.center.dx - tp.width / 2, chartRect.center.dy - tp.height / 2));
      return;
    }

    if (series.length == 1) {
      // Single-day bar chart
      final v = (series.first.bytes / ceilBytes).clamp(0.05, 1.0);
      final barW = math.min(54.0, chartRect.width * 0.32);
      final barH = v * chartRect.height;
      final r = RRect.fromRectAndCorners(
        Rect.fromLTWH(chartRect.center.dx - barW / 2, chartRect.bottom - barH, barW, barH),
        topLeft: const Radius.circular(8),
        topRight: const Radius.circular(8),
      );
      canvas.drawRRect(r, Paint()..color = palette.accentPrimary.withValues(alpha: 0.85));
      _paintXLabel(canvas, series.first.label, chartRect.center.dx, chartRect.bottom + 6);
      return;
    }

    final points = <Offset>[];
    for (var i = 0; i < series.length; i++) {
      final x = chartRect.left + chartRect.width * i / (series.length - 1);
      final y = chartRect.bottom - (series[i].bytes / ceilBytes).clamp(0.0, 1.0) * chartRect.height;
      points.add(Offset(x, y));
    }

    // Area fill under curve
    final areaPath = Path()..moveTo(points.first.dx, chartRect.bottom);
    for (final pt in points) {
      areaPath.lineTo(pt.dx, pt.dy);
    }
    areaPath.lineTo(points.last.dx, chartRect.bottom);
    areaPath.close();
    canvas.drawPath(
      areaPath,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            palette.accentPrimary.withValues(alpha: 0.32),
            palette.accentPrimary.withValues(alpha: 0.02),
          ],
        ).createShader(chartRect),
    );

    // Line stroke
    final linePath = Path()..moveTo(points.first.dx, points.first.dy);
    for (var i = 1; i < points.length; i++) {
      linePath.lineTo(points[i].dx, points[i].dy);
    }
    canvas.drawPath(
      linePath,
      Paint()
        ..color = palette.accentPrimary
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.2
        ..strokeJoin = StrokeJoin.round,
    );

    // Dots for non-zero points (when <= 10 points)
    if (points.length <= 10) {
      for (var i = 0; i < points.length; i++) {
        if (series[i].bytes > 0) {
          canvas.drawCircle(points[i], 3.5, Paint()..color = palette.accentPrimary);
          canvas.drawCircle(points[i], 1.8, Paint()..color = palette.bgSurfaceElevated);
        }
      }
    }

    // Sampled X-axis labels
    final step = series.length <= 7 ? 1 : (series.length / 5).ceil();
    for (var i = 0; i < series.length; i += step) {
      _paintXLabel(canvas, series[i].label, points[i].dx, chartRect.bottom + 6);
    }
  }

  void _paintXLabel(Canvas canvas, String text, double cx, double top) {
    final tp = TextPainter(
      text: TextSpan(
        text: text,
        style: TextStyle(fontFamily: kFontUi, color: palette.textSecondary, fontSize: 9.5),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(cx - tp.width / 2, top));
  }

  @override
  bool shouldRepaint(covariant _UsageChartPainter old) =>
      old.palette != palette || old.emptyLabel != emptyLabel || old.series != series;
}

/// Small icon helper exported for Settings Hub consistency.
Widget storageSectionIcon(Color color) => MihrabSvgIcon(
      innerSvg: MihrabIcons.hubResources,
      size: 20,
      color: color,
      strokeWidth: 1.8,
    );


/// Developer mode: the diagnostic log, newest first, with copy, share (as a text file) and clear.
Future<void> openDiagLog(BuildContext context) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (ctx) {
      final p = MihrabPalette.of(ctx);
      final i18n = MihrabI18n.of(ctx);
      return StatefulBuilder(builder: (ctx, set) {
        final lines = DiagLog.instance.lines.reversed.toList();
        return Scaffold(
          backgroundColor: p.bgPrimary,
          appBar: AppBar(
            backgroundColor: p.bgPrimary,
            foregroundColor: p.textPrimary,
            title: Text(i18n.tr('سجل التشخيص', 'Diagnostic log'), style: const TextStyle(fontSize: 17)),
            actions: [
              IconButton(
                tooltip: i18n.tr('نسخ', 'Copy'),
                icon: const Icon(Icons.copy_rounded),
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: DiagLog.instance.text));
                  if (ctx.mounted) showMihrabFeedback(ctx, i18n.tr('نُسخ السجل.', 'Log copied.'));
                },
              ),
              IconButton(
                tooltip: i18n.tr('مشاركة', 'Share'),
                icon: const Icon(Icons.share_outlined),
                onPressed: () => shareExportFile(ctx, 'mihrab-diag.txt', Uint8List.fromList(utf8.encode(DiagLog.instance.text))),
              ),
              IconButton(
                tooltip: i18n.tr('مسح', 'Clear'),
                icon: const Icon(Icons.delete_outline_rounded),
                onPressed: () async {
                  await DiagLog.instance.clear();
                  set(() {});
                },
              ),
            ],
          ),
          body: lines.isEmpty
              ? Center(child: Text(i18n.tr('السجل فارغ.', 'The log is empty.'), style: TextStyle(color: p.textSecondary)))
              : ListView.separated(
                  padding: const EdgeInsets.all(12),
                  itemCount: lines.length,
                  separatorBuilder: (_, __) => Divider(height: 10, color: p.borderSubtle),
                  itemBuilder: (_, i) => Directionality(
                    textDirection: TextDirection.ltr,
                    child: SelectableText(lines[i], style: TextStyle(color: p.textPrimary, fontSize: 12, fontFamily: 'monospace')),
                  ),
                ),
        );
      });
    }));

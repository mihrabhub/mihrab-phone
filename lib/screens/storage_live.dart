// Feeds StorageUsagePanel from AppState: real APK + data + cache disk sizes, memory,
// persistent daily UTC traffic ledger, per-category deletable sizes, cache clearing, and network policy.
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../i18n.dart';
import '../widgets/action_feedback.dart';
import 'storage_usage_panel.dart';
import 'storage_details.dart';
import '../lessons/library_formatting.dart' show formatSizeBytes;

String formatBytes(num bytes) => formatSizeBytes(bytes);

class StorageLivePanel extends StatefulWidget {
  const StorageLivePanel({super.key, required this.state});
  final AppState state;
  @override
  State<StorageLivePanel> createState() => _StorageLivePanelState();
}

class _StorageLivePanelState extends State<StorageLivePanel> {
  Map<String, dynamic>? _stats;
  int _version = 0;
  final Map<String, int> _sections = {};

  /// Detailed sections: (title, icon, loader). Deleting a whole section deletes each of its items.
  static final _loaders = <String, (String, IconData, Future<List<StorageItem>> Function())>{
    'audio': ('ملفات مكتبة الدروس', Icons.headphones_rounded, lessonDownloadItems),
    'audioCache': ('كاش الصوتيات', Icons.graphic_eq_rounded, audioCacheItems),
    'books': ('الكتب', Icons.menu_book_rounded, bookItems),
    'recitation': ('التلاوات الصوتية المحفوظة', Icons.record_voice_over_rounded, recitationItems),
    'other': ('ملفات أخرى مجلوبة', Icons.folder_rounded, otherItems),
  };

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final stats = await widget.state.storageStats();
    final sections = <String, int>{};
    for (final e in _loaders.entries) {
      sections[e.key] = await sectionBytes(e.value.$3);
    }
    if (mounted) {
      setState(() {
        _stats = stats;
        _sections
          ..clear()
          ..addAll(sections);
        _version++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final st = _stats;
    final total = ((st?['total'] as num?) ?? 0).toDouble();
    double ratio(String k) => total <= 0 ? 0 : ((st?[k] as num?) ?? 0).toDouble() / total;

    final rawDays = (st?['usageDays'] as Map?) ?? const {};
    final usageDays = <String, int>{
      for (final e in rawDays.entries) '${e.key}': (e.value as num?)?.toInt() ?? 0,
    };

    final hadithBytes = (st?['hadithBytes'] as num?)?.toInt() ?? 0;
    final usageLogBytes = (st?['usageLogBytes'] as num?)?.toInt() ?? 0;

    final traffic = formatBytes((st?['traffic'] as num?) ?? 0);
    final audioTraffic = formatBytes((st?['audioTraffic'] as num?) ?? 0);
    final quranTraffic = formatBytes((st?['quranTraffic'] as num?) ?? 0);

    return StorageUsagePanel(
      key: ValueKey(_version),
      networkSwitches: widget.state.networkSwitches,
      metrics: StorageMetricsData(
        totalDiskLabel: st == null ? '—' : formatBytes(total),
        appFilesLabel: st == null ? '—' : formatBytes((st['appFiles'] as num?) ?? 0),
        savedDataLabel: st == null ? '—' : formatBytes((st['saved'] as num?) ?? 0),
        cacheLabel: st == null ? '—' : formatBytes((st['cache'] as num?) ?? 0),
        appFilesRatio: st == null ? 0 : ratio('appFiles'),
        savedDataRatio: st == null ? 0 : ratio('saved'),
        cacheRatio: st == null ? 0 : ratio('cache'),
        memoryUsedLabel: st == null ? '—' : formatBytes((st['memory'] as num?) ?? 0),
        periodTotalLabel: traffic,
        appTrafficLabel: traffic,
        audioLibraryTrafficLabel: audioTraffic,
        quranAudioTrafficLabel: quranTraffic,
        usageDays: usageDays,
        deletableCategories: [
          for (final e in _loaders.entries)
            DeletableDataCategory(
              kind: e.key,
              label: e.value.$1,
              sizeBytes: _sections[e.key] ?? 0,
              sizeLabel: formatBytes(_sections[e.key] ?? 0),
              icon: e.value.$2,
              onOpen: () => showStorageSectionSheet(context, title: e.value.$1, load: e.value.$3, onChanged: _load),
            ),
          DeletableDataCategory(
            kind: 'hadith',
            label: i18n.tr('الأحاديث المجلوبة وسجل العرض', 'Fetched hadiths & view history'),
            sizeBytes: hadithBytes,
            sizeLabel: formatBytes(hadithBytes),
            icon: Icons.auto_stories_rounded,
          ),
          DeletableDataCategory(
            kind: 'usage',
            label: i18n.tr('سجل الاستهلاك', 'Usage log'),
            sizeBytes: usageLogBytes,
            sizeLabel: formatBytes(usageLogBytes),
            icon: Icons.bar_chart_rounded,
          ),
        ],
      ),
      onClearNetworkCache: () async {
        await widget.state.clearNetworkCache();
        if (context.mounted) showMihrabFeedback(context, i18n.tr('حُذف الكاش المؤقت كله.', 'Temporary cache cleared.'));
        await _load();
      },
      onDeleteDataKind: (kind) async {
        final loader = _loaders[kind];
        if (loader != null) {
          for (final item in await loader.$3()) {
            if (!item.inUse && item.delete != null) await item.delete!();
          }
          if (context.mounted) showMihrabFeedback(context, i18n.tParams('storagelive.DeletedArg54b6855', {'arg1': '${loader.$1}'}, 'حُذف «{arg1}».', 'Deleted "{arg1}".'));
        } else {
          final message = await widget.state.deleteDataKind(kind);
          if (context.mounted) showMihrabFeedback(context, i18n.tr(message, 'Done.'));
        }
        await _load();
      },
      onNetworkSettingChanged: (key, enabled) => widget.state.setNetworkSwitch(key, enabled),
    );
  }
}

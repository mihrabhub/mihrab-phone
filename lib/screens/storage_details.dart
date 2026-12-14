// Storage sections in detail: every item of a section with its size and its own delete, shown in a sheet
// that slides up over «التخزين والاستهلاك». Sizes always use English units (B, KB, MB, GB).
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../books/books_service.dart';
import '../lessons/library_formatting.dart' show formatSizeBytes;
import '../lessons/library_service.dart';
import '../theme.dart';
import '../widgets/mihrab_chrome.dart';
import 'storage_usage_panel.dart';

const _channel = MethodChannel('mihrab/platform');

class StorageItem {
  StorageItem({
    required this.label,
    required this.bytes,
    required this.icon,
    this.subtitle,
    this.inUse = false,
    this.delete,
    this.children,
  });
  final String label;
  final int bytes;
  final IconData icon;
  final String? subtitle;
  final bool inUse;
  final Future<void> Function()? delete;

  /// A group (e.g. one lesson series): tapping it opens its own items.
  final List<StorageItem>? children;
}

Future<String> _filesDir() async => await _channel.invokeMethod<String>('filesDir') ?? Directory.systemTemp.path;
Future<String> _cacheDir() async => await _channel.invokeMethod<String>('cacheDirPath') ?? Directory.systemTemp.path;

int _size(FileSystemEntity e) {
  try {
    if (e is File) return e.lengthSync();
    if (e is Directory && e.existsSync()) {
      var n = 0;
      for (final f in e.listSync(recursive: true, followLinks: false)) {
        if (f is File) n += f.lengthSync();
      }
      return n;
    }
  } catch (_) {}
  return 0;
}

List<File> _files(String dir) {
  final d = Directory(dir);
  if (!d.existsSync()) return const [];
  return [for (final f in d.listSync()) if (f is File) f];
}

Future<void> _rm(FileSystemEntity f) async {
  try {
    if (await f.exists()) await f.delete(recursive: true);
  } catch (_) {}
}

String _safe(String s) => s.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');

/// Book title for a cache file name (`<id>.txt`, `qp_<id>_pages_v4.json`, `<id>.pdf`).
String _bookTitleFor(String fileName) {
  final base = fileName.replaceAll(RegExp(r'\.(txt|json|pdf)$'), '');
  for (final b in BooksService.instance.allBooks) {
    final s = _safe(b.id);
    if (base == s || base.startsWith('${s}_') || base.contains('_${s}_') || base == 'qp_$s') return b.title;
  }
  final qp = RegExp(r'^qp_([^_]+)').firstMatch(base);
  if (qp != null) {
    for (final b in BooksService.instance.allBooks) {
      if (b.id.endsWith(qp.group(1)!)) return b.title;
    }
  }
  return fileName;
}

// ------------------------------------------------------------------ sections

Future<List<StorageItem>> lessonDownloadItems() async {
  final lib = LibraryService.instance;
  final bySeries = <int, List<DownloadedChapterMeta>>{};
  for (final d in lib.downloads.values) {
    bySeries.putIfAbsent(d.seriesId, () => []).add(d);
  }
  return [
    for (final e in bySeries.entries)
      StorageItem(
        label: e.value.first.seriesTitle.isNotEmpty ? e.value.first.seriesTitle : (lib.series[e.key]?.displayTitle ?? '${e.key}'),
        subtitle: '${e.value.length} ${e.value.length == 1 ? 'درس' : 'دروس'}${e.value.first.authorName.isNotEmpty ? ' · ${e.value.first.authorName}' : ''}',
        bytes: e.value.fold(0, (a, d) => a + d.bytes),
        icon: Icons.library_music_rounded,
        delete: () async {
          for (final d in [...e.value]) {
            await lib.removeDownload(d.seriesId, d.chapter);
          }
        },
        children: [
          for (final d in (e.value..sort((a, b) => a.chapter.compareTo(b.chapter))))
            StorageItem(
              label: d.chapterTitle.isNotEmpty ? d.chapterTitle : 'الدرس ${d.chapter + 1}',
              bytes: d.bytes,
              icon: Icons.headphones_rounded,
              delete: () => lib.removeDownload(d.seriesId, d.chapter),
            ),
        ],
      ),
  ];
}

Future<List<StorageItem>> audioCacheItems() async {
  final raw = await _channel.invokeListMethod<dynamic>('audioCacheList') ?? const [];
  final lib = LibraryService.instance;
  final byUrl = <String, (String, String)>{};
  for (final s in lib.series.values) {
    for (final c in s.chapters) {
      byUrl[c.url] = (c.title, s.displayTitle);
    }
  }
  return [
    for (final m in raw.whereType<Map>())
      () {
        final key = '${m['key']}';
        final bytes = (m['bytes'] as num?)?.toInt() ?? 0;
        final total = (m['total'] as num?)?.toInt() ?? -1;
        final names = byUrl[key];
        final pct = total > 0 ? (bytes * 100 / total).clamp(0, 100).round() : null;
        return StorageItem(
          label: names?.$1 ?? Uri.tryParse(key)?.pathSegments.lastOrNull ?? key,
          subtitle: [if (names != null) names.$2, if (pct != null) 'خُزّن $pct٪'].join(' · '),
          bytes: bytes,
          icon: Icons.graphic_eq_rounded,
          inUse: m['inUse'] == true,
          delete: () async => _channel.invokeMethod('audioCacheRemove', {'key': key}),
        );
      }(),
  ];
}

Future<List<StorageItem>> bookItems() async {
  final files = await _filesDir();
  final cache = await _cacheDir();
  final svc = BooksService.instance;
  final offline = _files('$files/books_offline');
  final text = _files('$files/books_text');
  final pdf = _files('$cache/books_pdf');
  StorageItem group(String label, IconData icon, List<File> list, {String? note, Future<void> Function(File)? del}) {
    final kids = [
      for (final f in list)
        StorageItem(
          label: _bookTitleFor(f.uri.pathSegments.last),
          bytes: _size(f),
          icon: icon,
          delete: () => del != null ? del(f) : _rm(f),
        ),
    ];
    return StorageItem(
      label: label,
      subtitle: note,
      bytes: kids.fold(0, (a, k) => a + k.bytes),
      icon: icon,
      children: kids,
      delete: () async {
        for (final f in list) {
          await (del != null ? del(f) : _rm(f));
        }
      },
    );
  }

  return [
    group('الكتب المنزّلة للقراءة دون اتصال', Icons.download_done_rounded, offline,
        note: 'ملفات التطبيق', del: (f) => svc.removeDownload(f.uri.pathSegments.last.replaceAll(RegExp(r'\.json$'), ''))),
    group('نصوص الكتب المجلوبة', Icons.menu_book_rounded, text, note: 'كاش دائم · يُعاد جلبها عند فتح الكتاب'),
    group('ملفات PDF المجلوبة', Icons.picture_as_pdf_rounded, pdf, note: 'كاش مؤقت'),
  ];
}

Future<List<StorageItem>> recitationItems() async {
  final dir = '${await _filesDir()}/recitations';
  return [
    for (final f in _files(dir))
      if (!f.path.endsWith('cache-index.json'))
        StorageItem(label: f.uri.pathSegments.last, bytes: _size(f), icon: Icons.menu_book_rounded, delete: () => _rm(f)),
  ];
}

Future<List<StorageItem>> otherItems() async {
  final files = await _filesDir();
  return [
    StorageItem(
      label: 'نموذج قراءة الصفحات المصوّرة (OCR)',
      subtitle: 'يُنزَّل من جديد عند الحاجة',
      bytes: _size(Directory('$files/ocr')),
      icon: Icons.document_scanner_rounded,
      delete: () => _rm(Directory('$files/ocr')),
    ),
    for (final (name, label) in const [
      ('lessons-catalog-cache.json', 'فهرس مكتبة الدروس المخزّن'),
    ])
      StorageItem(label: label, bytes: _size(File('$files/$name')), icon: Icons.list_alt_rounded, delete: () => _rm(File('$files/$name'))),
  ];
}

Future<int> sectionBytes(Future<List<StorageItem>> Function() load) async {
  try {
    return (await load()).fold<int>(0, (a, i) => a + i.bytes);
  } catch (_) {
    return 0;
  }
}

// ------------------------------------------------------------------ sheet

/// Slides up over the storage page with every item of a section; [onChanged] refreshes the page behind.
Future<void> showStorageSectionSheet(
  BuildContext context, {
  required String title,
  required Future<List<StorageItem>> Function() load,
  required VoidCallback onChanged,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: MihrabPalette.of(context).bgSecondary,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
    builder: (_) => _SectionSheet(title: title, load: load, onChanged: onChanged),
  );
}

class _SectionSheet extends StatefulWidget {
  const _SectionSheet({required this.title, required this.load, required this.onChanged});
  final String title;
  final Future<List<StorageItem>> Function() load;
  final VoidCallback onChanged;
  @override
  State<_SectionSheet> createState() => _SectionSheetState();
}

class _SectionSheetState extends State<_SectionSheet> {
  List<StorageItem>? _items;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final items = await widget.load();
    items.sort((a, b) => b.bytes.compareTo(a.bytes));
    if (mounted) setState(() => _items = items);
  }

  Future<void> _run(Future<void> Function() action) async {
    await action();
    widget.onChanged();
    await _reload();
  }

  Future<bool> _confirm(String what, int bytes) async {
    final p = MihrabPalette.of(context);
    return await showDialog<bool>(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: p.bgSurfaceElevated,
            title: Text('تأكيد الحذف', style: TextStyle(color: p.accentPrimary, fontSize: 17)),
            content: Text('سيُحذف «$what» (${formatSizeBytes(bytes)}) من هذا الجهاز. هل تريد المتابعة؟',
                style: TextStyle(color: p.textSecondary, fontSize: 13.5, height: 1.55)),
            actions: [
              MihrabSecondaryButton(label: 'إلغاء', height: 36, radius: 10, onPressed: () => Navigator.pop(ctx, false)),
              MihrabPrimaryButton(label: 'تأكيد الحذف', height: 36, radius: 10, onPressed: () => Navigator.pop(ctx, true)),
            ],
          ),
        ) ==
        true;
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final items = _items;
    final total = items?.fold<int>(0, (a, i) => a + i.bytes) ?? 0;
    final deletable = items?.where((i) => i.bytes > 0 && !i.inUse && i.delete != null).toList() ?? const [];
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .82),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Center(
            child: Container(
              margin: const EdgeInsets.only(top: 10),
              width: 38,
              height: 4,
              decoration: BoxDecoration(color: p.borderSubtle, borderRadius: BorderRadius.circular(99)),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 12, 14, 10),
            child: Row(children: [
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(widget.title, style: mihrabDisplayStyle(context, fontSize: 17.5, color: p.accentPrimary)),
                  Directionality(
                    textDirection: TextDirection.ltr,
                    child: Text(items == null ? '…' : formatSizeBytes(total),
                        style: TextStyle(color: p.textSecondary, fontSize: 12.5, fontWeight: FontWeight.w700)),
                  ),
                ]),
              ),
              if (deletable.isNotEmpty)
                MihrabSecondaryButton(
                  label: 'حذف الكل',
                  height: 34,
                  radius: 10,
                  onPressed: () async {
                    if (!await _confirm(widget.title, deletable.fold(0, (a, i) => a + i.bytes))) return;
                    await _run(() async {
                      for (final i in deletable) {
                        await i.delete!();
                      }
                    });
                  },
                ),
            ]),
          ),
          Divider(height: 1, color: p.borderSubtle),
          Flexible(
            child: items == null
                ? const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator()))
                : items.isEmpty
                    ? Padding(
                        padding: const EdgeInsets.all(32),
                        child: Text('لا يوجد شيء محفوظ هنا.', textAlign: TextAlign.center, style: TextStyle(color: p.textSecondary)),
                      )
                    : ListView.separated(
                        shrinkWrap: true,
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        itemCount: items.length,
                        separatorBuilder: (_, _) => Divider(height: 1, color: p.borderSubtle),
                        itemBuilder: (_, i) {
                          final it = items[i];
                          return StorageItemRow(
                            icon: it.icon,
                            label: it.label,
                            subtitle: it.subtitle,
                            sizeBytes: it.bytes,
                            sizeLabel: formatSizeBytes(it.bytes),
                            inUse: it.inUse,
                            onOpen: it.children == null
                                ? null
                                : () => showStorageSectionSheet(
                                      context,
                                      title: it.label,
                                      // Re-read the section each time so the group reflects deletions.
                                      load: () async {
                                        final fresh = await widget.load();
                                        for (final g in fresh) {
                                          if (g.label == it.label) return [...?g.children];
                                        }
                                        return <StorageItem>[];
                                      },
                                      onChanged: () {
                                        widget.onChanged();
                                        _reload();
                                      },
                                    ),
                            onDelete: it.delete == null
                                ? null
                                : () async {
                                    // A group asks first; a single item goes at once.
                                    if (it.children != null && !await _confirm(it.label, it.bytes)) return;
                                    await _run(it.delete!);
                                  },
                          );
                        },
                      ),
          ),
        ]),
      ),
    );
  }
}

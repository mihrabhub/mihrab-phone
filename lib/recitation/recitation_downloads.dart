// `.recitation-downloads` of recitation.js (renderDownloads): the recitations and downloads dialog —
// offline summary and progress, the riwaya, the complete-mushaf download (with its exact size, a confirmation,
// a stop button and per-file progress), the all / on device / to download filter with counts, the surah search,
// and one row per surah with its size, state and download / delete button (each confirmed).
import 'package:material_ui/material_ui.dart';

import '../screens/mushaf_reader_ui.dart';
import '../widgets/svg_canvas.dart';
import 'recitation_engine.dart';

const _cloud = '<path d="M7 17H6a4 4 0 0 1-1-8 7 7 0 0 1 13-1 4.5 4.5 0 0 1 0 9h-1m-5-5v9m-3-3 3 3 3-3"/>';
const _icons = {
  'download': '<path d="M12 4v11m-4-4 4 4 4-4M5 20h14"/>',
  'delete': '<path d="M4 7h16M9 7V4h6v3m3 0-1 13H7L6 7"/>',
  'bundled': '<path d="m5 12 4 4 10-10"/>',
  'busy': '<path d="M12 3a9 9 0 1 0 9 9"/>',
  'retry': '<path d="M20 11a8 8 0 1 0-2.3 5.7M20 4v7h-7"/>',
};

/// normalizeSurahSearch.
String _norm(String v) => v
    .toLowerCase()
    .replaceAll(RegExp('[ً-ٰٟۖ-ۭـ]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .replaceAllMapped(RegExp('[٠-٩]'), (m) => '${m[0]!.codeUnitAt(0) - 0x0660}')
    .replaceAllMapped(RegExp('[۰-۹]'), (m) => '${m[0]!.codeUnitAt(0) - 0x06F0}')
    .replaceAll(RegExp(r"[-_'`ʿʾ]"), ' ')
    .replaceAll(RegExp(r'\s+'), ' ')
    .trim();

String _exact(int bytes) {
  final s = '$bytes';
  final b = StringBuffer();
  for (var i = 0; i < s.length; i++) {
    if (i > 0 && (s.length - i) % 3 == 0) b.write(',');
    b.write(s[i]);
  }
  return '$b بايت';
}

/// The riwayat whose full download is running (activeDownloads) and the stop requests.
final _activeDownloads = <String>{};
final _stopRequests = <String>{};

class RecitationDownloadsDialog extends StatefulWidget {
  const RecitationDownloadsDialog({super.key, required this.paper, required this.edition, required this.surahName, this.onChanged});
  final MushafPaperPalette paper;
  final String edition;
  final String Function(String riwaya, int chapter) surahName;
  final VoidCallback? onChanged;

  @override
  State<RecitationDownloadsDialog> createState() => _RecitationDownloadsDialogState();
}

class _Row {
  _Row(this.item, this.stored);
  final RecitationItem item;
  bool stored;
  String state = '';
}

class _RecitationDownloadsDialogState extends State<RecitationDownloadsDialog> {
  late String _riwaya = widget.edition;
  List<_Row>? _rows;
  String _filter = 'all';
  String _query = '';
  String? _fullStatus;
  double? _fullProgress;
  final Set<int> _busy = {};
  final Set<int> _failed = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final catalog = (await RecitationCatalog.load())[_riwaya] ?? const {};
    final rows = <_Row>[];
    for (final item in catalog.values) {
      final local = await RecitationCache.read(item);
      rows.add(_Row(item, local.path != null));
    }
    rows.sort((a, b) => (a.stored ? 0 : 2).compareTo(b.stored ? 0 : 2) != 0
        ? (a.stored ? 0 : 2).compareTo(b.stored ? 0 : 2)
        : a.item.chapter.compareTo(b.item.chapter));
    if (mounted) setState(() => _rows = rows);
  }

  Future<bool> _confirm({required String title, required String message, String detail = '', required String ok, bool danger = false}) async {
    final p = widget.paper;
    const red = Color(0xFFC94A54);
    final result = await showDialog<bool>(
      context: context,
      barrierColor: const Color(0x7A000000),
      builder: (context) => Dialog(
        backgroundColor: p.paper,
        clipBehavior: Clip.antiAlias,
        insetPadding: const EdgeInsets.all(16),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17.6), side: BorderSide(color: p.line)),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 416),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                padding: const EdgeInsets.fromLTRB(18.4, 16, 18.4, 12),
                decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
                child: Row(children: [
                  Container(
                    width: 36.8,
                    height: 36.8,
                    decoration: BoxDecoration(
                      color: Color.lerp(p.paper, danger ? red : p.accent, .14),
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(color: Color.lerp(p.paper, danger ? red : p.accent, .32)!),
                    ),
                    child: Center(
                      child: MihrabSvgIcon(innerSvg: danger ? _icons['delete']! : _cloud, size: 20, color: danger ? red : p.accent, strokeWidth: 1.7),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(child: Text(title, style: TextStyle(color: p.ink, fontSize: 16.3, fontWeight: FontWeight.w700))),
                ]),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(18.4, 16, 18.4, 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(message, style: TextStyle(color: p.muted, fontSize: 14.7, height: 1.65)),
                    if (detail.isNotEmpty) ...[
                      const SizedBox(height: 10.4),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 11.2, vertical: 3.5),
                        decoration: BoxDecoration(
                          color: Color.lerp(p.paper, p.ink, .08),
                          borderRadius: BorderRadius.circular(999),
                          border: Border.all(color: p.line),
                        ),
                        child: Text(detail, textDirection: TextDirection.ltr,
                            style: TextStyle(color: p.ink, fontSize: 12.8, fontWeight: FontWeight.w600)),
                      ),
                    ],
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.fromLTRB(18.4, 12.8, 18.4, 16),
                decoration: BoxDecoration(
                  color: Color.lerp(p.paper, p.ink, .05),
                  border: Border(top: BorderSide(color: p.line)),
                ),
                child: Row(children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 37.6),
                        backgroundColor: p.paper,
                        side: BorderSide(color: p.line),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.4)),
                      ),
                      onPressed: () => Navigator.pop(context, false),
                      child: Text('إلغاء', style: TextStyle(color: p.ink, fontWeight: FontWeight.w600)),
                    ),
                  ),
                  const SizedBox(width: 9.6),
                  Expanded(
                    child: FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 37.6),
                        backgroundColor: danger ? red : p.accent,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10.4)),
                      ),
                      onPressed: () => Navigator.pop(context, true),
                      child: Text(ok, style: TextStyle(color: danger ? Colors.white : p.paper, fontWeight: FontWeight.w600)),
                    ),
                  ),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
    return result ?? false;
  }

  Future<void> _fullDownload() async {
    final rows = _rows;
    if (rows == null) return;
    final riwaya = _riwaya;
    if (_activeDownloads.contains(riwaya)) {
      _stopRequests.add(riwaya);
      setState(() => _fullStatus = 'جارٍ إيقاف التحميل...');
      return;
    }
    final total = rows.fold<int>(0, (n, r) => n + r.item.bytes);
    final missing = [for (final r in rows) if (!r.stored) r];
    final bytes = missing.fold<int>(0, (n, r) => n + r.item.bytes);
    if (missing.isNotEmpty &&
        !await _confirm(
          title: 'تحميل المصحف كاملاً',
          message: 'حجم المصحف كاملًا ${_exact(total)}، والمتبقي للتنزيل ${_exact(bytes)}. هل تريد المتابعة؟',
          detail: _exact(bytes),
          ok: 'بدء التحميل',
        )) {
      return;
    }
    _stopRequests.remove(riwaya);
    _activeDownloads.add(riwaya);
    setState(() {});
    String result;
    var stopped = false;
    try {
      for (var i = 0; i < missing.length; i++) {
        if (_stopRequests.contains(riwaya)) {
          stopped = true;
          break;
        }
        final r = missing[i];
        final pct = (i / missing.length * 100).round();
        if (mounted) {
          setState(() {
            _fullStatus = 'التنزيل ${i + 1} من ${missing.length} · ${widget.surahName(riwaya, r.item.chapter)} ($pct%)';
            _fullProgress = i / missing.length;
          });
        }
        // The complete mushaf is kept whatever the 100 MB limit (x-mihrab-oversized).
        await RecitationCache.download(r.item, expiry: 0, oversized: true);
        r.stored = true;
      }
      result = stopped ? 'تم إيقاف التحميل. السور المحمّلة محفوظة على الجهاز.' : 'المصحف كاملًا متاح دون اتصال.';
    } catch (_) {
      result = 'توقّف التنزيل. أعد المحاولة لتنزيل الملفات الناقصة.';
    } finally {
      _stopRequests.remove(riwaya);
      _activeDownloads.remove(riwaya);
    }
    widget.onChanged?.call();
    if (!mounted) return;
    await _load();
    setState(() {
      _fullProgress = null;
      _fullStatus = result;
    });
  }

  Future<void> _rowAction(_Row r) async {
    if (_activeDownloads.contains(_riwaya)) return;
    final name = widget.surahName(_riwaya, r.item.chapter);
    final size = '${_lri}${(r.item.bytes / 1048576).toStringAsFixed(2)} MiB${_pdi}';
    if (r.stored) {
      if (!await _confirm(
        title: 'حذف التسجيل المحمّل',
        message: 'هل تريد حذف تسجيل سورة $name من التخزين المحلي؟',
        detail: size,
        ok: 'حذف',
        danger: true,
      )) {
        return;
      }
      await RecitationCache.remove(r.item.file);
      r.stored = false;
    } else {
      if (!await _confirm(
        title: 'تحميل تلاوة السورة',
        message: 'هل تريد تحميل تسجيل سورة $name للاستماع دون اتصال؟',
        detail: size,
        ok: 'تحميل',
      )) {
        return;
      }
      setState(() {
        _busy.add(r.item.chapter);
        _failed.remove(r.item.chapter);
      });
      try {
        await RecitationCache.download(r.item, expiry: 0, oversized: false);
        await RecitationCache.trim(_riwaya);
        r.stored = true;
      } catch (_) {
        _failed.add(r.item.chapter);
      } finally {
        _busy.remove(r.item.chapter);
      }
    }
    widget.onChanged?.call();
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final rows = _rows;
    final media = MediaQuery.of(context);
    final running = _activeDownloads.contains(_riwaya);
    final total = rows?.fold<int>(0, (n, r) => n + r.item.bytes) ?? 0;
    final ready = rows?.where((r) => r.stored).length ?? 0;
    final missingCount = (rows?.length ?? 0) - ready;
    final q = _norm(_query);
    final visible = [
      for (final r in rows ?? <_Row>[])
        if ((q.isEmpty || _norm('${r.item.chapter} ${widget.surahName(_riwaya, r.item.chapter)}').contains(q)) &&
            (_filter == 'all' || (_filter == 'saved' && r.stored) || (_filter == 'missing' && !r.stored)))
          r,
    ];

    Widget roundIconButton(String svg, VoidCallback? onTap, {double size = 52}) => Opacity(
          opacity: onTap == null ? .45 : 1,
          child: Material(
            color: p.paper,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(9.6), side: BorderSide(color: p.line)),
            child: InkWell(
              borderRadius: BorderRadius.circular(9.6),
              onTap: onTap,
              child: SizedBox(width: size, height: 36.8, child: Center(child: MihrabSvgIcon(innerSvg: svg, size: 15.8, color: p.accent, strokeWidth: 1.7))),
            ),
          ),
        );

    return Dialog(
      backgroundColor: p.paper,
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 30),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(17.6), side: BorderSide(color: p.line)),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 640, maxHeight: media.size.height * .9),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header: mark, title, offline summary and its bar, close.
            Container(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 13.6),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
              child: Row(children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(color: Color.lerp(p.paper, p.accent, .15), borderRadius: BorderRadius.circular(12.8)),
                  child: Center(child: MihrabSvgIcon(innerSvg: _cloud, size: 22, color: p.accent, strokeWidth: 1.7)),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(children: [
                    Text('التلاوات والتنزيلات', style: TextStyle(color: p.ink, fontSize: 18.4, height: 1.3, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 2),
                    Text('$ready من ${rows?.length ?? 0} سورة متاحة دون اتصال',
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: TextStyle(color: p.muted, fontSize: 13.6)),
                    const SizedBox(height: 8),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: (rows == null || rows.isEmpty) ? 0 : ready / rows.length,
                        minHeight: 4.8,
                        color: p.accent,
                        backgroundColor: Color.lerp(p.paper, p.ink, .1),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(width: 12),
                Material(
                  color: p.paper,
                  shape: CircleBorder(side: BorderSide(color: p.line)),
                  child: InkWell(
                    customBorder: const CircleBorder(),
                    onTap: () => Navigator.pop(context),
                    child: SizedBox(
                      width: 36.8,
                      height: 36.8,
                      child: Center(child: MihrabSvgIcon(innerSvg: '<path d="m6 6 12 12M18 6 6 18"/>', size: 16, color: p.ink, strokeWidth: 1.9)),
                    ),
                  ),
                ),
              ]),
            ),
            // The riwaya.
            Container(
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line))),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: _riwaya,
                  isExpanded: true,
                  dropdownColor: p.paper,
                  iconEnabledColor: p.ink,
                  style: TextStyle(color: p.ink, fontSize: 16),
                  items: const [
                    DropdownMenuItem(value: 'hafs', child: Text('حفص · Hafs')),
                    DropdownMenuItem(value: 'warsh', child: Text('ورش · Warsh')),
                  ],
                  onChanged: running
                      ? null
                      : (v) {
                          if (v == null) return;
                          setState(() {
                            _riwaya = v;
                            _rows = null;
                            _fullStatus = null;
                          });
                          _load();
                        },
                ),
              ),
            ),
            Flexible(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12.8, 16, 9.6),
                shrinkWrap: true,
                children: [
                  // The complete mushaf.
                  Container(
                    padding: const EdgeInsets.all(12.8),
                    decoration: BoxDecoration(
                      color: Color.lerp(p.paper, p.accent, .07),
                      borderRadius: BorderRadius.circular(12.8),
                      border: Border.all(color: Color.lerp(p.line, p.accent, .3)!),
                    ),
                    child: Column(children: [
                      FilledButton(
                        style: FilledButton.styleFrom(
                          minimumSize: const Size.fromHeight(36.8),
                          backgroundColor: p.accent,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        onPressed: rows == null || rows.isEmpty ? null : _fullDownload,
                        child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                          MihrabSvgIcon(innerSvg: _icons[running ? 'delete' : 'download']!, size: 18, color: p.paper, strokeWidth: 1.8),
                          const SizedBox(width: 8),
                          Text(running ? 'إيقاف التحميل' : 'تحميل المصحف كاملًا',
                              style: TextStyle(color: p.paper, fontSize: 14.4, fontWeight: FontWeight.w600)),
                        ]),
                      ),
                      if (_fullProgress != null) ...[
                        const SizedBox(height: 8),
                        LinearProgressIndicator(value: _fullProgress, color: p.accent, backgroundColor: Color.lerp(p.paper, p.ink, .1)),
                      ],
                      const SizedBox(height: 10),
                      Text(_fullStatus ?? 'حجم المصحف كاملًا ${_exact(total)}',
                          textAlign: TextAlign.center, style: TextStyle(color: p.muted, fontSize: 13.3)),
                    ]),
                  ),
                  const SizedBox(height: 14),
                  // all / on device / to download.
                  Container(
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: Color.lerp(p.paper, p.ink, .05),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: p.line),
                    ),
                    child: Row(children: [
                      for (final (value, label, count) in [
                        ('all', 'الكل', rows?.length ?? 0),
                        ('saved', 'على الجهاز', ready),
                        ('missing', 'للتحميل', missingCount),
                      ])
                        Expanded(
                          child: Material(
                            color: _filter == value ? p.accent : Colors.transparent,
                            borderRadius: BorderRadius.circular(11),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(11),
                              onTap: () => setState(() => _filter = value),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(vertical: 8.4),
                                child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                                  Text(label,
                                      style: TextStyle(color: _filter == value ? p.paper : p.muted, fontSize: 13.1, fontWeight: FontWeight.w600)),
                                  const SizedBox(width: 4),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5.6, vertical: 1),
                                    decoration: BoxDecoration(
                                      color: _filter == value ? p.paper.withValues(alpha: .22) : Color.lerp(p.paper, p.ink, .09),
                                      borderRadius: BorderRadius.circular(999),
                                    ),
                                    child: Text('$count',
                                        style: TextStyle(color: _filter == value ? p.paper : p.muted, fontSize: 10.5, fontWeight: FontWeight.w600)),
                                  ),
                                ]),
                              ),
                            ),
                          ),
                        ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    style: TextStyle(color: p.ink, fontSize: 15.2),
                    decoration: InputDecoration(
                      hintText: 'ابحث عن سورة…',
                      hintStyle: TextStyle(color: p.muted, fontSize: 15.2),
                      filled: true,
                      fillColor: Color.lerp(p.paper, p.ink, .04),
                      contentPadding: const EdgeInsets.symmetric(horizontal: 12.8, vertical: 10),
                      isDense: true,
                      enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.line)),
                      focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(14), borderSide: BorderSide(color: p.accent)),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  ),
                  const SizedBox(height: 8),
                  if (rows == null)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('جارٍ فحص التخزين…', textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
                    )
                  else ...[
                    for (final r in visible)
                      Builder(builder: (context) {
                        final chapter = r.item.chapter;
                        final busy = _busy.contains(chapter);
                        final failed = _failed.contains(chapter);
                        final state = busy ? 'busy' : failed ? 'retry' : r.stored ? 'delete' : 'download';
                        return Container(
                          padding: const EdgeInsets.symmetric(vertical: 8.8, horizontal: 8),
                          decoration: BoxDecoration(border: Border(top: BorderSide(color: p.line.withValues(alpha: .6)))),
                          child: Column(children: [
                            Row(children: [
                              Container(
                                width: 33.6,
                                height: 33.6,
                                decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: p.line)),
                                child: Center(child: Text('$chapter', style: TextStyle(color: p.muted, fontSize: 13.6))),
                              ),
                              Expanded(
                                child: Column(children: [
                                  Text(widget.surahName(_riwaya, chapter),
                                      maxLines: 1, overflow: TextOverflow.ellipsis,
                                      style: TextStyle(color: p.ink, fontSize: 16, fontWeight: FontWeight.w600)),
                                  const SizedBox(height: 2),
                                  Text(
                                    '${_lri}${(r.item.bytes / 1048576).toStringAsFixed(2)} MiB${_pdi} · '
                                    '${failed ? 'تعذّر التحميل · أعد المحاولة' : r.stored ? 'محفوظة على الجهاز' : 'غير محمّلة'}',
                                    style: TextStyle(color: p.muted, fontSize: 12.8),
                                  ),
                                ]),
                              ),
                              roundIconButton(
                                _icons[state]!,
                                busy || running ? null : () => _rowAction(r),
                                size: 40,
                              ),
                            ]),
                            if (busy) ...[
                              const SizedBox(height: 6),
                              ClipRRect(
                                borderRadius: BorderRadius.circular(999),
                                child: LinearProgressIndicator(minHeight: 5.8, color: p.accent, backgroundColor: Color.lerp(p.paper, p.ink, .12)),
                              ),
                            ],
                          ]),
                        );
                      }),
                    if (_query.isNotEmpty && visible.isEmpty)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('لا توجد سورة مطابقة للبحث.', textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
                      )
                    else if (_filter == 'saved' && ready == 0)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('لا توجد سور على الجهاز بعد.', textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
                      )
                    else if (_filter == 'missing' && missingCount == 0)
                      Padding(
                        padding: const EdgeInsets.all(16),
                        child: Text('كل السور متاحة دون اتصال.', textAlign: TextAlign.center, style: TextStyle(color: p.muted)),
                      ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Left-to-right isolate around sizes inside Arabic lines (<bdi>).
final _lri = String.fromCharCode(0x2066), _pdi = String.fromCharCode(0x2069);

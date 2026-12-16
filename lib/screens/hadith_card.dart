// Hadith tab & inline Hadith Library.
// Preserves all AppState bindings (`hadith`, `hadithError`, `refreshHadith`, `hadithLibrary`, `selectHadith`)
// and keeps `HadithLibrarySheet` exported for reuse.
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../core/app_state.dart';
import '../lessons/library_service.dart';
import '../i18n.dart';
import '../perf/mihrab_motion.dart';
import '../theme.dart';
import '../widgets/action_feedback.dart';
import '../widgets/mihrab_chrome.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/svg_canvas.dart';
import '../widgets/honorifics.dart';
import 'hadith_sharh_poster.dart' as sp;

class HadithCard extends StatefulWidget {
  const HadithCard({super.key, required this.state});
  final AppState state;

  @override
  State<HadithCard> createState() => _HadithCardState();
}

class _HadithCardState extends State<HadithCard> {
  final ScrollController _libScrollCtrl = ScrollController();
  bool _sharhOpen = false;
  bool _libraryOpen = true;
  double _fontSize = 19;
  String? _lastPrayer;

  // Inline library state
  List<Map> _libItems = const [];
  String _libQuery = '';
  int _libTotal = 0;
  int _libOffset = 0;
  static const int _pageSize = 24;

  @override
  void initState() {
    super.initState();
    _lastPrayer = _prayerKey();
    widget.state.refreshHadith();
    widget.state.addListener(_prayerChanged);
    _loadLibrary(offset: 0);
  }

  @override
  void dispose() {
    widget.state.removeListener(_prayerChanged);
    _libScrollCtrl.dispose();
    super.dispose();
  }

  String? _prayerKey() {
    final previous = widget.state.day?['previousPrayer'];
    return previous is Map ? '${previous['id']}|${previous['time']}' : null;
  }

  void _prayerChanged() {
    final key = _prayerKey();
    if (key != _lastPrayer) {
      _lastPrayer = key;
      widget.state.refreshHadith();
    }
  }

  Future<void> _loadLibrary({required int offset}) async {
    final q = _libQuery;
    final page = await widget.state.hadithLibrary(query: q, offset: offset, limit: _pageSize);
    if (!mounted || q != _libQuery) return;
    setState(() {
      _libOffset = offset;
      _libItems = ((page['items'] as List?) ?? const []).cast<Map>();
      _libTotal = (page['total'] as num?)?.toInt() ?? _libItems.length;
    });
    if (_libScrollCtrl.hasClients) {
      _libScrollCtrl.jumpTo(0);
    }
  }

  Future<void> _pickLength(BuildContext context) async {
    final i18n = MihrabI18n.of(context);
    final controller = TextEditingController(text: '300');
    final words = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(i18n.tr('حديث بطول تقريبي', 'Hadith of about')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(suffixText: i18n.tr('كلمة', 'words')),
              onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v.trim())),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 6,
              children: [
                for (final n in const [150, 200, 250, 300, 400, 500])
                  ActionChip(label: Text('$n'), onPressed: () => Navigator.pop(ctx, n)),
              ],
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, int.tryParse(controller.text.trim())),
            child: Text(i18n.tr('بحث', 'Find')),
          ),
        ],
      ),
    );
    controller.dispose();
    if (words == null || words <= 0 || !context.mounted) return;
    final got = await widget.state.showHadithNearLength(words);
    if (!context.mounted) return;
    showMihrabFeedback(
      context,
      got == null
          ? i18n.tr('لا توجد أحاديث في المكتبة.', 'No hadiths stored.')
          : i18n.tParams('hadithcard.ClosestHadithGotWords5060768', {'got': '${got}'}, 'أقرب حديث: {got} كلمة.', 'Closest hadith: {got} words.'),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);

    return ListenableBuilder(
      listenable: widget.state,
      builder: (context, _) {
        final raw = widget.state.hadith;
        final h = raw?['hadith'];
        if (h is! Map) {
          return Center(
            child: Text(
              widget.state.hadithError ?? 'جارٍ تحميل الحديث…',
              style: TextStyle(color: p.textSecondary),
            ),
          );
        }
        final totalStored = (raw?['totalCount'] as num?)?.toInt() ?? (_libTotal > 0 ? _libTotal : 369);
        final shownCount = (raw?['shownCount'] as num?)?.toInt() ?? 1;
        final remainingCount = (totalStored - shownCount).clamp(0, totalStored);

        final sharh = h['sharh'];
        final explanation = sharh is Map ? sharh['explanation'] : null;
        final vocabulary = sharh is Map ? (sharh['vocabulary'] as List?) ?? const [] : const [];
        final benefits = sharh is Map ? (sharh['benefits'] as List?) ?? const [] : const [];
        final hasExplanation = explanation is String && explanation.trim().isNotEmpty;
        final hasAnySharh = hasExplanation || vocabulary.isNotEmpty || benefits.isNotEmpty;

        final rangeStart = _libTotal == 0 ? 0 : _libOffset + 1;
        final rangeEnd = (_libOffset + _libItems.length).clamp(0, _libTotal);

        final bottomPad = 20.0 + MediaQuery.paddingOf(context).bottom;
        final outerCtrl = PrimaryScrollController.maybeOf(context);
        return Center(
          child: ConstrainedBox(
            // Wide layout (desktop, tablet sideways) uses the full width like desktop.
            constraints: BoxConstraints(maxWidth: MediaQuery.sizeOf(context).width >= 820 ? 1600 : 720),
            child: ListView(
              padding: EdgeInsets.fromLTRB(12, 0, 12, bottomPad),
              children: [
                // 1. Main Hadith Card Panel
                MihrabCardPanel(
                  padding: const EdgeInsets.all(14),
                  radius: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      // Developer mode (lessons page): jump to a hadith of a chosen length.
                      if (LibraryService.instance.devIncludeRestricted) ...[
                        Align(
                          alignment: AlignmentDirectional.centerStart,
                          child: TextButton.icon(
                            onPressed: () => _pickLength(context),
                            icon: const Icon(Icons.straighten_rounded, size: 18),
                            label: Text(i18n.tr('مطور: حديث بطول معين', 'Dev: hadith by length')),
                          ),
                        ),
                        const SizedBox(height: 6),
                      ],
                      // 3 stat pills row (exact Capacitor SVGs)
                      Row(
                        children: [
                          Expanded(child: _StatPill(svgIcon: MihrabIcons.cubeBox, text: '${i18n.tr('المخزّن', 'Saved')} $totalStored')),
                          const SizedBox(width: 6),
                          Expanded(child: _StatPill(svgIcon: MihrabIcons.eye, text: '${i18n.tr('عُرض', 'Viewed')} $shownCount')),
                          const SizedBox(width: 6),
                          Expanded(child: _StatPill(svgIcon: MihrabIcons.clock, text: '${i18n.t('ui.b2127e3a35bef73a', 'المتبقي')} $remainingCount')),
                        ],
                      ),
                      const SizedBox(height: 14),
                      Text(
                        i18n.t('hadith.todayAndPrayers', i18n.t('hadith.title', 'الأحاديث')),
                        style: mihrabDisplayStyle(context, fontSize: 19),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        i18n.tr(
                          'اختر حديثاً من مكتبتك، واقرأ معانيه وفوائده عند توفر الشرح.',
                          'Choose a hadith from your library and read its meanings and benefits when commentary is available.',
                        ),
                        style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.5),
                      ),
                      const SizedBox(height: 10),
                      Divider(height: 1, color: p.borderSubtle),
                      const SizedBox(height: 10),
                      // Font size - / + buttons
                      Row(
                        mainAxisAlignment: MainAxisAlignment.end,
                        children: [
                          _SquareIconBtn(
                            icon: Icons.add,
                            onTap: () => setState(() => _fontSize = (_fontSize + 1.5).clamp(15, 28)),
                          ),
                          const SizedBox(width: 6),
                          _SquareIconBtn(
                            icon: Icons.remove,
                            onTap: () => setState(() => _fontSize = (_fontSize - 1.5).clamp(15, 28)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      // Hadith text box: expands naturally up to 300px, scrolls cleanly for very long hadiths
                      Container(
                        constraints: const BoxConstraints(minHeight: 88, maxHeight: 300),
                        decoration: BoxDecoration(
                          color: p.bgPrimary,
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: p.borderSubtle),
                        ),
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(13),
                          child: Container(
                            decoration: BoxDecoration(
                              border: BorderDirectional(
                                start: BorderSide(color: p.accentPrimary, width: 3),
                              ),
                            ),
                            child: NotificationListener<OverscrollNotification>(
                              onNotification: (n) {
                                if (outerCtrl != null && outerCtrl.hasClients && n.overscroll != 0) {
                                  final pos = outerCtrl.position;
                                  final next = (pos.pixels + n.overscroll)
                                      .clamp(pos.minScrollExtent, pos.maxScrollExtent);
                                  if (next != pos.pixels) outerCtrl.jumpTo(next);
                                }
                                return false;
                              },
                              child: SingleChildScrollView(
                                padding: const EdgeInsets.all(14),
                                child: Directionality(
                                  textDirection: bidiDirectionFor('${h['text']}', Directionality.of(context)),
                                  child: SelectableText(
                                    '${h['text']}',
                                    textAlign: TextAlign.start,
                                    style: TextStyle(
                                      fontFamily: kFontDisplay,
                                      color: p.textPrimary,
                                      fontSize: _fontSize,
                                      height: 2.0,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Wrapped metadata pills (never clips long narrator or reference text — Section ح.7)
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          if (h['grade'] is String && '${h['grade']}'.isNotEmpty)
                            _MetaPill(text: '${i18n.t('hadith.grade', 'درجة الحديث')}: ${i18n.hadithGrade('${h['grade']}')}', highlight: true),
                          if (h['rawi'] is String && '${h['rawi']}'.isNotEmpty)
                            _MetaPill(text: '${i18n.tr('الراوي', 'Narrator')}: ${i18n.narratorName('${h['rawi']}')}'),
                          if (h['book'] is String && '${h['book']}'.isNotEmpty)
                            _MetaPill(text: '${i18n.t('hadith.reference', 'التخريج')}: ${i18n.hadithBook('${h['book']}')}'),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // Collapsible "فقه الحديث ومعانيه" with tier-aware MihrabReveal
                      Material(
                        color: p.bgSecondary,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(14),
                          side: BorderSide(color: p.borderSubtle),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            InkWell(
                              onTap: () => setState(() => _sharhOpen = !_sharhOpen),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                                child: Row(
                                  children: [
                                    MihrabSvgIcon(innerSvg: MihrabIcons.bookOpen, size: 18, color: p.accentPrimary),
                                    const SizedBox(width: 8),
                                    Expanded(
                                      child: Text(
                                        i18n.t('ui.193cd66c9ee55d2f', 'فقه الحديث ومعانيه'),
                                        style: TextStyle(
                                          color: p.accentPrimary,
                                          fontSize: 15.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Icon(
                                      _sharhOpen ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                                      color: p.accentPrimary,
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            MihrabReveal(
                              expanded: _sharhOpen,
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    if (vocabulary.isNotEmpty) ...[
                                      Text(
                                        i18n.tr('معاني الكلمات', 'Word Meanings'),
                                        style: TextStyle(
                                          color: p.accentSecondary,
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                      LayoutBuilder(
                                        builder: (context, constraints) {
                                          final w = constraints.maxWidth;
                                          final cols = w >= 820
                                              ? 4
                                              : w >= 540
                                                  ? 3
                                                  : w >= 290
                                                      ? 2
                                                      : 1;
                                          const spacing = 10.0;
                                          final validItems = [
                                            for (final item in vocabulary)
                                              if (item is Map) item,
                                          ];
                                          // Cap single-card width on phone so a lone card never looks bloated.
                                          final rawCardW = (w - spacing * (cols - 1)) / cols;
                                          final cardW = validItems.length == 1 && cols == 2
                                              ? rawCardW.clamp(160.0, 240.0)
                                              : rawCardW;
                                          return Wrap(
                                            spacing: spacing,
                                            runSpacing: spacing,
                                            children: [
                                              for (final item in validItems)
                                                SizedBox(
                                                  width: cardW,
                                                  child: Container(
                                                    padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 11),
                                                    decoration: BoxDecoration(
                                                      color: p.bgSecondary.withValues(alpha: p.isDark ? 0.72 : 0.82),
                                                      borderRadius: BorderRadius.circular(14),
                                                      border: Border.all(color: p.borderSubtle),
                                                    ),
                                                    child: Directionality(
                                                      textDirection: TextDirection.rtl,
                                                      child: Column(
                                                        crossAxisAlignment: CrossAxisAlignment.start,
                                                        mainAxisSize: MainAxisSize.min,
                                                        children: [
                                                          Text(
                                                            '${item['word'] ?? ''}',
                                                            style: TextStyle(
                                                              fontFamily: kFontUi,
                                                              color: p.accentPrimary,
                                                              fontSize: 13.8,
                                                              fontWeight: FontWeight.w700,
                                                              height: 1.4,
                                                            ),
                                                          ),
                                                          const SizedBox(height: 5),
                                                          Text(
                                                            '${item['meaning'] ?? ''}',
                                                            style: TextStyle(
                                                              fontFamily: kFontUi,
                                                              color: p.textPrimary.withValues(alpha: 0.90),
                                                              fontSize: 12.8,
                                                              height: 1.6,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                    ),
                                                  ),
                                                ),
                                            ],
                                          );
                                        },
                                      ),
                                      if (hasExplanation || benefits.isNotEmpty) const SizedBox(height: 14),
                                    ],
                                    if (hasExplanation) ...[
                                      Text(
                                        i18n.tr('الشرح والمعنى الإجمالي', 'Explanation & Overall Meaning'),
                                        style: TextStyle(
                                          color: p.accentSecondary,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      Directionality(
                                        textDirection: bidiDirectionFor(explanation, Directionality.of(context)),
                                        child: Text(
                                          explanation,
                                          style: TextStyle(color: p.textPrimary, fontSize: 14, height: 1.75),
                                        ),
                                      ),
                                    ],
                                    if (!hasAnySharh)
                                      Text(
                                        i18n.tr('لا يتوفر شرح محفوظ لهذا الحديث حالياً.', 'No saved commentary is available for this hadith yet.'),
                                        style: TextStyle(color: p.textSecondary, fontSize: 13),
                                      ),
                                    if (benefits.isNotEmpty) ...[
                                      const SizedBox(height: 12),
                                      Text(
                                        i18n.tr('الفوائد الإرشادية', 'Key Benefits'),
                                        style: TextStyle(
                                          color: p.accentSecondary,
                                          fontSize: 13.5,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      const SizedBox(height: 6),
                                      for (final b in benefits)
                                        Padding(
                                          padding: const EdgeInsets.only(bottom: 5),
                                          child: Directionality(
                                            textDirection: bidiDirectionFor('$b', Directionality.of(context)),
                                            child: Text(
                                              '• $b',
                                              style: TextStyle(color: p.textPrimary, fontSize: 13.5, height: 1.65),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 10),
                      // Source badge row
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              '${i18n.tr('موسوعة الأحاديث النبوية', 'Hadith Encyclopedia')} · HadeethEnc.com',
                              style: TextStyle(color: p.textSecondary, fontSize: 11),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                            decoration: BoxDecoration(
                              color: p.bgSecondary,
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: p.borderSubtle),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                MihrabSvgIcon(innerSvg: MihrabIcons.externalLink, size: 12, color: p.accentPrimary),
                                const SizedBox(width: 4),
                                Text(i18n.tr('صفحة الحديث', 'Hadith Page'), style: TextStyle(color: p.textPrimary, fontSize: 11)),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      // 2x2 Secondary Action Buttons (exact Capacitor SVGs)
                      Row(
                        children: [
                          Expanded(
                            child: MihrabSecondaryButton(
                              label: i18n.tr('عرض حديث آخر', i18n.t('hadith.another', 'Another Hadith')),
                              svgIcon: MihrabIcons.swapArrows,
                              radius: 10,
                              onPressed: () => widget.state.refreshHadith(rotate: true),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: MihrabSecondaryButton(
                              label: i18n.tr('نسخ الحديث', 'Copy Hadith'),
                              svgIcon: MihrabIcons.copy,
                              radius: 10,
                              onPressed: () {
                                Clipboard.setData(ClipboardData(text: '${h['text']}'));
                                showMihrabFeedback(context, i18n.tr('تم نسخ نص الحديث.', 'Hadith copied.'));
                              },
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Expanded(
                            child: MihrabSecondaryButton(
                              label: i18n.tr('تحميل صورة', 'Download Image'),
                              svgIcon: MihrabIcons.download,
                              radius: 10,
                              onPressed: () => _openHadithImageDialog(
                                context,
                                state: widget.state,
                                text: '${h['text'] ?? ''}',
                                grade: '${h['grade'] ?? ''}',
                                rawi: '${h['rawi'] ?? ''}',
                                book: '${h['book'] ?? ''}',
                                pageNumber: '${h['pageNumber'] ?? ''}',
                                sharh: sharh is Map ? sharh : null,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: MihrabSecondaryButton(
                              label: i18n.tr('تحديث بيانات الحديث', 'Refresh Hadith Data'),
                              svgIcon: MihrabIcons.refreshSingle,
                              radius: 10,
                              onPressed: () => widget.state.refreshHadith(),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),

                const SizedBox(height: 10),

                // 2. Inline "مكتبة الأحاديث" Card Panel with bounded ~2-hadith scrollable frame
                //    that seamlessly hands overscroll off to the outer page once it reaches either end.
                MihrabCardPanel(
                  padding: const EdgeInsets.all(14),
                  radius: 20,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      InkWell(
                        onTap: () => setState(() => _libraryOpen = !_libraryOpen),
                        child: Row(
                          children: [
                            MihrabSvgIcon(innerSvg: MihrabIcons.cubeBox, size: 18, color: p.accentPrimary),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(i18n.t('hadith.library', 'مكتبة الأحاديث'), style: mihrabDisplayStyle(context, fontSize: 18)),
                            ),
                            Icon(
                              _libraryOpen ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down,
                              color: p.textSecondary,
                            ),
                          ],
                        ),
                      ),
                      if (_libraryOpen) ...[
                        const SizedBox(height: 12),
                        TextField(
                          decoration: InputDecoration(
                            hintText: i18n.tr(
                              'ابحث في مكتبتك، أو اكتب موضوعاً لجلب أحاديث جديدة',
                              'Search your library, or enter a topic to fetch new hadiths',
                            ),
                          ),
                          onChanged: (v) {
                            _libQuery = v.trim();
                            _loadLibrary(offset: 0);
                          },
                        ),
                        const SizedBox(height: 10),
                        MihrabPrimaryButton(
                          label: i18n.t('ui.ab862714beb29a10', 'جلب أحاديث جديدة من موسوعة الأحاديث النبوية'),
                          svgIcon: MihrabIcons.download,
                          onPressed: () async {
                            try {
                              final added = await widget.state.fetchOnlineHadiths(_libQuery);
                              if (!mounted || added < 0) return;
                              await _loadLibrary(offset: 0);
                              if (!mounted) return;
                              showMihrabFeedback(
                                context,
                                added > 0
                                    ? i18n.tr('تمت إضافة $added حديث جديد إلى مكتبتك.', 'Added $added new hadiths to your library.')
                                    : i18n.tr('لم يُعثر على أحاديث جديدة لهذا الموضوع.', 'No new hadiths found for this topic.'),
                              );
                            } catch (_) {
                              if (mounted) {
                                showMihrabFeedback(
                                  context,
                                  i18n.tr('تعذر الاتصال بموسوعة الأحاديث الآن.', 'Could not reach HadeethEnc right now.'),
                                );
                              }
                            }
                          },
                        ),
                        const SizedBox(height: 10),
                        Text(
                          i18n.tr(
                            'البحث يصفّي مكتبتك فوراً. زر الجلب يبحث عن الموضوع المكتوب ويضيف الأحاديث الجديدة.',
                            'Search filters your library immediately. Fetch searches the entered topic and adds new hadiths.',
                          ),
                          style: TextStyle(color: p.textSecondary, fontSize: 12, height: 1.5),
                        ),
                        const SizedBox(height: 12),
                        // Bounded inner frame (~2 visible hadiths) with seamless overscroll handoff to outer page
                        Container(
                          height: _libItems.isEmpty ? 92 : 336,
                          decoration: BoxDecoration(
                            color: p.bgPrimary.withValues(alpha: 0.35),
                            borderRadius: BorderRadius.circular(16),
                            border: Border.all(color: p.borderSubtle),
                          ),
                          child: _libItems.isEmpty
                              ? Center(
                                  child: Text(
                                    i18n.tr('لا توجد أحاديث مطابقة.', 'No matching hadiths.'),
                                    style: TextStyle(color: p.textSecondary, fontSize: 13),
                                  ),
                                )
                              : NotificationListener<OverscrollNotification>(
                                  onNotification: (n) {
                                    if (outerCtrl != null && outerCtrl.hasClients && n.overscroll != 0) {
                                      final pos = outerCtrl.position;
                                      final next = (pos.pixels + n.overscroll)
                                          .clamp(pos.minScrollExtent, pos.maxScrollExtent);
                                      if (next != pos.pixels) {
                                        outerCtrl.jumpTo(next);
                                      }
                                    }
                                    return false;
                                  },
                                  child: Scrollbar(
                                    controller: _libScrollCtrl,
                                    thumbVisibility: true,
                                    radius: const Radius.circular(99),
                                    child: ListView.separated(
                                      controller: _libScrollCtrl,
                                      physics: const ClampingScrollPhysics(),
                                      padding: const EdgeInsets.all(8),
                                      itemCount: _libItems.length,
                                      separatorBuilder: (_, _) => const SizedBox(height: 8),
                                      itemBuilder: (ctx, idx) => _LibraryItemCard(
                                        item: _libItems[idx],
                                        onTap: () {
                                          widget.state.selectHadith('${_libItems[idx]['id']}');
                                          if (outerCtrl != null && outerCtrl.hasClients) {
                                            outerCtrl.animateTo(
                                              0,
                                              duration: const Duration(milliseconds: 240),
                                              curve: Curves.fastOutSlowIn,
                                            );
                                          }
                                        },
                                      ),
                                    ),
                                  ),
                                ),
                        ),
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            MihrabSecondaryButton(
                              label: i18n.tr('السابق', 'Previous'),
                              height: 36,
                              radius: 10,
                              onPressed: _libOffset > 0
                                  ? () => _loadLibrary(offset: (_libOffset - _pageSize).clamp(0, _libTotal))
                                  : null,
                            ),
                            Expanded(
                              child: Text(
                                i18n.language.code == 'ar'
                                    ? 'عرض $rangeStart–$rangeEnd من $_libTotal حديثاً'
                                    : '$rangeStart–$rangeEnd / $_libTotal',
                                textAlign: TextAlign.center,
                                style: TextStyle(color: p.textSecondary, fontSize: 12),
                              ),
                            ),
                            MihrabSecondaryButton(
                              label: i18n.tr('التالي', 'Next'),
                              height: 36,
                              radius: 10,
                              onPressed: _libOffset + _pageSize < _libTotal
                                  ? () => _loadLibrary(offset: _libOffset + _pageSize)
                                  : null,
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _StatPill extends StatelessWidget {
  const _StatPill({required this.svgIcon, required this.text});
  final String svgIcon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: p.bgSecondary,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: p.borderSubtle),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          MihrabSvgIcon(innerSvg: svgIcon, size: 13.5, color: p.accentPrimary),
          const SizedBox(width: 4),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: p.textPrimary, fontSize: 11, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      ),
    );
  }
}

class _SquareIconBtn extends StatelessWidget {
  const _SquareIconBtn({required this.icon, required this.onTap});
  final IconData icon;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: p.bgSecondary,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: SizedBox(width: 34, height: 34, child: Icon(icon, size: 16, color: p.textPrimary)),
      ),
    );
  }
}

class _MetaPill extends StatelessWidget {
  const _MetaPill({required this.text, this.highlight = false});
  final String text;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
      decoration: BoxDecoration(
        color: p.bgSecondary,
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: highlight ? p.accentPrimary : p.borderSubtle),
      ),
      child: Text(
        text,
        style: TextStyle(
          color: highlight ? p.accentPrimary : p.textSecondary,
          fontSize: 11.5,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _LibraryItemCard extends StatelessWidget {
  const _LibraryItemCard({required this.item, required this.onTap});
  final Map item;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final meta = [item['grade'], item['book']].where((v) => v is String && v.isNotEmpty).join(' — ');
    final text = '${item['text']}';
    return Material(
      color: p.bgPrimary.withValues(alpha: 0.72),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(
                  color: p.bgSecondary,
                  borderRadius: BorderRadius.circular(999),
                  border: Border.all(color: p.accentPrimary.withValues(alpha: 0.6)),
                ),
                child: Text(
                  i18n.tr('مع شرح موثّق', 'With verified commentary'),
                  style: TextStyle(color: p.accentPrimary, fontSize: 10.5, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(height: 8),
              Directionality(
                textDirection: bidiDirectionFor(text, Directionality.of(context)),
                child: Text(
                  text,
                  maxLines: 4,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontFamily: kFontDisplay,
                    color: p.textPrimary,
                    fontSize: 17,
                    height: 1.75,
                  ),
                ),
              ),
              if (meta.isNotEmpty) ...[
                const SizedBox(height: 6),
                Directionality(
                  textDirection: bidiDirectionFor(meta, Directionality.of(context)),
                  child: Text(meta, style: TextStyle(color: p.textSecondary, fontSize: 11.5)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

/// Modal library sheet retained for compatibility with existing callers/tests.
class HadithLibrarySheet extends StatefulWidget {
  const HadithLibrarySheet({super.key, required this.state});
  final AppState state;

  @override
  State<HadithLibrarySheet> createState() => _HadithLibrarySheetState();
}

class _HadithLibrarySheetState extends State<HadithLibrarySheet> {
  final _items = <Map>[];
  String _query = '';
  int _total = 0;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_loading && !reset) return;
    _loading = true;
    final query = _query;
    final page = await widget.state.hadithLibrary(query: query, offset: reset ? 0 : _items.length);
    _loading = false;
    if (!mounted || query != _query) return;
    setState(() {
      if (reset) _items.clear();
      _items.addAll(((page['items'] as List?) ?? const []).cast<Map>());
      _total = (page['total'] as num?)?.toInt() ?? _items.length;
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .85,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: TextField(
              decoration: const InputDecoration(hintText: 'ابحث في الأحاديث', prefixIcon: Icon(Icons.search)),
              onChanged: (v) {
                _query = v.trim();
                _load(reset: true);
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Align(
              alignment: AlignmentDirectional.centerStart,
              child: Text('$_total حديثًا', style: TextStyle(color: p.textSecondary, fontSize: 12)),
            ),
          ),
          Expanded(
            child: NotificationListener<ScrollNotification>(
              onNotification: (n) {
                if (n.metrics.extentAfter < 400 && _items.length < _total) _load();
                return false;
              },
              child: ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: _items.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, i) => _LibraryItemCard(
                  item: _items[i],
                  onTap: () async {
                    await widget.state.selectHadith('${_items[i]['id']}');
                    if (context.mounted) Navigator.pop(context);
                  },
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

Future<void> _openHadithImageDialog(
  BuildContext context, {
  required AppState state,
  required String text,
  required String grade,
  required String rawi,
  required String book,
  required String pageNumber,
  Map? sharh,
}) async {
  await showDialog<void>(
    context: context,
    builder: (_) => _HadithImagePreviewDialog(
      prefs: state.uiPrefs,
      savePrefs: state.saveUiPrefs,
      text: text,
      grade: grade,
      rawi: rawi,
      book: book,
      pageNumber: pageNumber,
      sharh: sharh,
    ),
  );
}

@visibleForTesting
Widget buildHadithImageDialog({
  required String text,
  required String grade,
  required String rawi,
  required String book,
  Map? sharh,
  Map<String, dynamic> prefs = const {},
}) =>
    _HadithImagePreviewDialog(prefs: prefs, savePrefs: (_) {}, text: text, grade: grade, rawi: rawi, book: book, pageNumber: '', sharh: sharh);

/// Poster aspect ratios. The canvas short side is always 360 logical px, captured at pixelRatio 3 → 1080 px,
/// so quality stays fixed and only the shape changes (1080×1920, 1080×1350, 1080×1080, 1920×1080).
enum _PosterRatio { story, portrait, square, wide }

extension _PosterRatioX on _PosterRatio {
  String get label => switch (this) {
        _PosterRatio.story => '9:16',
        _PosterRatio.portrait => '4:5',
        _PosterRatio.square => '1:1',
        _PosterRatio.wide => '16:9',
      };
  Size get canvas => switch (this) {
        _PosterRatio.story => const Size(360, 640),
        _PosterRatio.portrait => const Size(360, 450),
        _PosterRatio.square => const Size(360, 360),
        _PosterRatio.wide => const Size(640, 360),
      };
}

const _kPosterInk = Color(0xFF183E33);
const _kPosterGold = Color(0xFFC3AA73);

class _HadithImagePreviewDialog extends StatefulWidget {
  const _HadithImagePreviewDialog({
    required this.prefs,
    required this.savePrefs,
    required this.text,
    required this.grade,
    required this.rawi,
    required this.book,
    required this.pageNumber,
    this.sharh,
  });
  final Map? sharh;
  final Map<String, dynamic> prefs;
  final void Function(Map<String, Object?>) savePrefs;
  final String text;
  final String grade;
  final String rawi;
  final String book;
  final String pageNumber;

  @override
  State<_HadithImagePreviewDialog> createState() => _HadithImagePreviewDialogState();
}

class _HadithImagePreviewDialogState extends State<_HadithImagePreviewDialog> {
  static const _channel = MethodChannel('mihrab/platform');
  static const _prefKey = 'hadithImageRatio';
  final _boundaryKey = GlobalKey();
  bool _busy = false;
  bool _showRatios = false;
  bool _showSections = false;
  late _PosterRatio _saved;
  static const _secKey = 'hadithImageSections';

  /// Sharh sections drawn on the image (short explanation, vocabulary, benefits).
  bool _secSharh = false, _secVocab = false, _secBen = false;
  late final sp.H? _sharhData = _buildSharh();
  bool get _hasSharh => _sharhData != null;
  bool get _sectionsOn => _hasSharh && _sectionsShown > 0;
  int get _sectionsShown => (_secSharh && _hasExpl ? 1 : 0) + (_secVocab && _hasVocab ? 1 : 0) + (_secBen && _hasBen ? 1 : 0);
  int get _sectionsAvail => (_hasExpl ? 1 : 0) + (_hasVocab ? 1 : 0) + (_hasBen ? 1 : 0);
  bool get _hasExpl => _sharhData?.explanation.trim().isNotEmpty ?? false;
  bool get _hasVocab => _sharhData?.vocab.isNotEmpty ?? false;
  bool get _hasBen => _sharhData?.benefits.isNotEmpty ?? false;
  sp.Show get _show => sp.Show('', sharh: _secSharh && _hasExpl, vocab: _secVocab && _hasVocab, ben: _secBen && _hasBen);

  sp.H? _buildSharh() {
    final m = widget.sharh;
    if (m == null) return null;
    final expl = '${m['explanation'] ?? ''}'.trim();
    final vocab = <(String, String)>[
      for (final v in (m['vocabulary'] as List? ?? const []))
        if (v is Map && '${v['word'] ?? ''}'.trim().isNotEmpty) ('${v['word']}'.trim(), '${v['meaning'] ?? ''}'.trim()),
    ];
    final ben = [for (final b in (m['benefits'] as List? ?? const [])) if ('$b'.trim().isNotEmpty) '$b'.trim()];
    if (expl.isEmpty && vocab.isEmpty && ben.isEmpty) return null;
    final book = widget.book.trim();
    return sp.H.of(
      text: widget.text,
      grade: widget.grade.trim(),
      attribution: book.isEmpty || book == '-' ? '' : book,
      explanation: expl,
      vocab: vocab,
      benefits: ben,
    );
  }

  void _toggleSection(int i) {
    setState(() {
      if (i == 0) _secSharh = !_secSharh;
      if (i == 1) _secVocab = !_secVocab;
      if (i == 2) _secBen = !_secBen;
      _fits.clear(); // capacity depends on the sections shown
    });
    widget.savePrefs({_secKey: '${_secSharh ? 1 : 0}${_secVocab ? 1 : 0}${_secBen ? 1 : 0}'});
  }

  /// Whether the hadith text fits each format, measured off-screen as soon as the dialog opens.
  final Map<_PosterRatio, bool> _fits = {};

  /// Formats from roomiest to tightest: if one cannot hold the text, every tighter one is disabled too.
  /// 9:16 is never disabled.
  static const _byCapacity = [_PosterRatio.story, _PosterRatio.portrait, _PosterRatio.wide, _PosterRatio.square];

  bool _enabled(_PosterRatio r) {
    if (r == _PosterRatio.story) return true;
    for (final x in _byCapacity.skip(1)) {
      if (_fits[x] == false) return false;
      if (x == r) return true;
    }
    return true;
  }

  /// The format shown: the saved choice, or 9:16 when the saved one cannot hold this hadith.
  _PosterRatio get _ratio => _enabled(_saved) ? _saved : _PosterRatio.story;

  // Exact official ornament SVGs copied verbatim from Capacitor `src/engines/hadith-image.js:62`.
  static final ParsedSvg _sprigSvg = parseSvgString(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 112 26" fill="none">'
    '<path d="M2 13h25m58 0h25M26 13Q40 13 49 3L56 13 49 23Q40 13 26 13ZM86 13Q72 13 63 3L56 13 63 23Q72 13 86 13ZM33 13Q43 9 49 13Q43 17 33 13ZM79 13Q69 9 63 13Q69 17 79 13Z" stroke="#AA8A4C" stroke-width="1.35" stroke-linejoin="round"/>'
    '<circle cx="56" cy="13" r="2" fill="#AA8A4C"/>'
    '</svg>',
  );
  static final ParsedSvg _mihrabArchSvg = parseSvgString(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 60" fill="none">'
    '<path d="M6 57V28c0-12 12-15 18-24 6 9 18 12 18 24v29M2 57h44M15 57V30c0-6 6-9 9-13 3 4 9 7 9 13v27" stroke="#AA8A4C" stroke-width="1.9"/>'
    '</svg>',
  );

  @override
  void initState() {
    super.initState();
    final saved = widget.prefs[_prefKey];
    _saved = _PosterRatio.values.firstWhere((r) => r.name == saved, orElse: () => _PosterRatio.story);
    final sec = '${widget.prefs[_secKey] ?? ''}';
    if (sec.length == 3) {
      _secSharh = sec[0] == '1';
      _secVocab = sec[1] == '1';
      _secBen = sec[2] == '1';
    }
  }

  void _pickRatio(_PosterRatio r) {
    setState(() {
      _saved = r; // the picker stays open until its button is pressed again
    });
    widget.savePrefs({_prefKey: r.name});
  }

  void _onFits(_PosterRatio r, bool fits) {
    if (!mounted || _fits[r] == fits) return;
    setState(() => _fits[r] = fits);
  }

  String _detailOrMissing(String value, MihrabI18n i18n) {
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == '-' || trimmed == 'غير مسجل' || trimmed == 'غير مسجلة') {
      return i18n.tr('غير مذكور في المصدر', 'Not stated in source');
    }
    return trimmed;
  }

  Future<Uint8List?> _capturePng() async {
    final boundary = _boundaryKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
    if (boundary == null) return null;
    final image = await boundary.toImage(pixelRatio: 3.0);
    final data = await image.toByteData(format: ui.ImageByteFormat.png);
    image.dispose();
    return data?.buffer.asUint8List();
  }

  Future<void> _saveToGallery() async {
    if (_busy) return;
    setState(() => _busy = true);
    final i18n = MihrabI18n.of(context);
    try {
      final bytes = await _capturePng();
      if (bytes == null) throw StateError('Capture failed');
      final name = 'mihrab-hadith-${DateTime.now().millisecondsSinceEpoch}.png';
      final ok = await _channel.invokeMethod<bool>('saveImageToGallery', {
        'bytes': bytes,
        'filename': name,
      });
      if (!mounted) return;
      showMihrabFeedback(
        context,
        ok == true
            ? i18n.tr('تم تحميل صورة الحديث في المعرض.', 'Hadith image saved to gallery.')
            : i18n.tr('تعذر حفظ الصورة في المعرض.', 'Could not save image to gallery.'),
      );
    } catch (_) {
      if (mounted) showMihrabFeedback(context, i18n.tr('تعذر حفظ الصورة.', 'Could not save image.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _copyImage() async {
    if (_busy) return;
    setState(() => _busy = true);
    final i18n = MihrabI18n.of(context);
    try {
      final bytes = await _capturePng();
      if (bytes == null) throw StateError('Capture failed');
      final name = 'mihrab-hadith-${DateTime.now().millisecondsSinceEpoch}.png';
      final ok = await _channel.invokeMethod<bool>('copyImageToClipboard', {
        'bytes': bytes,
        'filename': name,
      });
      if (!mounted) return;
      showMihrabFeedback(
        context,
        ok == true
            ? i18n.tr('تم نسخ صورة الحديث إلى الحافظة.', 'Hadith image copied to clipboard.')
            : i18n.tr('تعذر نسخ الصورة.', 'Could not copy image.'),
      );
    } catch (_) {
      if (mounted) showMihrabFeedback(context, i18n.tr('تعذر نسخ الصورة.', 'Could not copy image.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ---------------------------------------------------------------------------------------------------------
  // Poster pieces
  // ---------------------------------------------------------------------------------------------------------

  Widget _crown({double scale = 1}) {
    Widget sprig() => Opacity(
          opacity: 0.72,
          child: SizedBox(
            width: 44 * scale,
            height: 11 * scale,
            child: CustomPaint(painter: _PosterSvgPainter(_sprigSvg)),
          ),
        );
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        sprig(),
        SizedBox(width: 8 * scale),
        SizedBox(
          width: 19 * scale,
          height: 24 * scale,
          child: CustomPaint(painter: _PosterSvgPainter(_mihrabArchSvg)),
        ),
        SizedBox(width: 8 * scale),
        Transform.flip(flipX: true, child: sprig()),
      ],
    );
  }

  Widget _brand(MihrabI18n i18n, {bool subtitle = true, double scale = 1}) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          i18n.tr('محراب', 'Mihrab'),
          textAlign: TextAlign.center,
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: kFontDisplay,
            color: const Color(0xFF406758),
            fontSize: 13 * scale,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (subtitle)
          Text(
            i18n.tr('حديث وتذكرة', 'Hadith & Reminder'),
            textAlign: TextAlign.center,
            textScaler: TextScaler.noScaling,
            style: TextStyle(fontFamily: kFontDisplay, color: const Color(0xFF8B7446), fontSize: 10.5 * scale),
          ),
      ],
    );
  }

  Widget _diamondDivider() => Center(
        child: SizedBox(
          width: 82,
          height: 8,
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(height: 0.8, color: const Color(0x88BBA36C)),
              Transform.rotate(
                angle: 0.785398,
                child: Container(width: 4.5, height: 4.5, color: const Color(0xFFB49A62)),
              ),
            ],
          ),
        ),
      );

  /// A distinctive frame for the hadith text: tinted panel, double gold rule, corner diamonds and a sprig
  /// sitting on the top and bottom edges.
  Widget _frame(Widget child) {
    const patch = Color(0xFFF6EFDD);
    Widget diamond() => Transform.rotate(
          angle: 0.785398,
          child: Container(
            width: 7,
            height: 7,
            decoration: BoxDecoration(color: patch, border: Border.all(color: _kPosterGold, width: 1)),
          ),
        );
    Widget sprig() => Container(
          color: patch,
          padding: const EdgeInsets.symmetric(horizontal: 4),
          child: SizedBox(width: 40, height: 10, child: CustomPaint(painter: _PosterSvgPainter(_sprigSvg))),
        );
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Stack(clipBehavior: Clip.none, children: [
        Positioned.fill(
          child: Container(
            decoration: BoxDecoration(
              color: patch,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: _kPosterGold, width: 1.1),
            ),
          ),
        ),
        Positioned.fill(
          child: Container(
            margin: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: const Color(0x77C3AA73), width: 0.7),
            ),
          ),
        ),
        Positioned.fill(child: Padding(padding: const EdgeInsets.fromLTRB(14, 16, 14, 16), child: child)),
        Positioned(top: -3, left: -3, child: diamond()),
        Positioned(top: -3, right: -3, child: diamond()),
        Positioned(bottom: -3, left: -3, child: diamond()),
        Positioned(bottom: -3, right: -3, child: diamond()),
        Positioned(top: -5, left: 0, right: 0, child: Center(child: sprig())),
        Positioned(bottom: -5, left: 0, right: 0, child: Center(child: sprig())),
      ]),
    );
  }

  Widget _quote(_PosterRatio r, {required double max, required double min}) => _FitText(
        text: widget.text,
        maxSize: max,
        minSize: min,
        onFits: (fits) => _onFits(r, fits),
        style: const TextStyle(fontFamily: kFontDisplay, color: _kPosterInk, height: 1.85),
      );

  Widget _gradeBox(String gradeVal, MihrabI18n i18n) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
        decoration: BoxDecoration(
          color: const Color(0xFFEDE6D0),
          borderRadius: BorderRadius.circular(9),
          border: Border.all(color: const Color(0x99BCA367), width: 0.9),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              i18n.tr('درجة الحديث', 'Hadith Grade'),
              textScaler: TextScaler.noScaling,
              style: const TextStyle(fontFamily: kFontDisplay, color: Color(0xFF5D7159), fontSize: 10),
            ),
            Text(
              gradeVal,
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontFamily: kFontDisplay,
                color: Color(0xFF244B39),
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      );

  Widget _footer(MihrabI18n i18n, {bool withSource = true}) {
    const small = TextStyle(fontFamily: kFontDisplay, color: Color(0xFF7F775F), fontSize: 9.2);
    return Container(
      padding: const EdgeInsets.only(top: 8),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: Color(0x66BBA36C), width: 0.8)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (withSource)
            Text(
              i18n.tr('المصدر: موسوعة الأحاديث النبوية — HadeethEnc.com', 'Source: HadeethEnc.com'),
              textAlign: TextAlign.center,
              textScaler: TextScaler.noScaling,
              style: small.copyWith(color: const Color(0xFF65705B)),
            ),
          Text(
            withSource
                ? '${i18n.tr('محراب', 'Mihrab')}  •  ${i18n.tr('تذكير يطمئنّ به القلب', 'A reminder that calms the heart')}'
                : '${i18n.tr('محراب', 'Mihrab')}  •  HadeethEnc.com',
            textAlign: TextAlign.center,
            textScaler: TextScaler.noScaling,
            style: small,
          ),
        ],
      ),
    );
  }

  /// Ivory sheet with a fine double gold rule — no outer green margin.
  Widget _sheet({required EdgeInsets padding, required Widget child}) {
    return DecoratedBox(
      decoration: const BoxDecoration(
        gradient: RadialGradient(
          center: Alignment.topCenter,
          radius: 1.2,
          colors: [Color(0xFFFCF9F1), Color(0xFFF3EDDD)],
        ),
      ),
      child: Stack(
        children: [
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(9),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _kPosterGold, width: 1.2),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: IgnorePointer(
              child: Container(
                margin: const EdgeInsets.all(13),
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(color: const Color(0x55C3AA73), width: 0.7),
                ),
              ),
            ),
          ),
          Positioned.fill(
            child: Padding(
              padding: padding,
              child: Directionality(textDirection: TextDirection.rtl, child: child),
            ),
          ),
        ],
      ),
    );
  }

  Widget _poster(MihrabI18n i18n, _PosterRatio ratio) {
    if (_sectionsOn) {
      final r = switch (ratio) {
        _PosterRatio.story => sp.Ratio.r916,
        _PosterRatio.portrait => sp.Ratio.r45,
        _PosterRatio.square => sp.Ratio.r11,
        _PosterRatio.wide => sp.Ratio.r169,
      };
      return sp.poster(_sharhData!, _show, r, onFits: (ok) => _onFits(ratio, ok));
    }
    final gradeVal = _detailOrMissing(i18n.hadithGrade(widget.grade), i18n);
    final rawiVal = _detailOrMissing(i18n.narratorName(widget.rawi), i18n);
    final bookVal = _detailOrMissing(i18n.hadithBook(widget.book), i18n);
    final page = widget.pageNumber.trim();
    final hasPage = page.isNotEmpty && page != '-';
    final bookFull = hasPage ? '$bookVal (${i18n.tr('رقم', 'No.')} $page)' : bookVal;
    final rawiBox = _PosterDetailBox(label: i18n.tr('الراوي', 'Narrator'), value: rawiVal);
    final bookBox = _PosterDetailBox(label: i18n.tr('التخريج', 'Source'), value: bookFull);

    switch (ratio) {
      case _PosterRatio.story:
        return _sheet(
          padding: const EdgeInsets.fromLTRB(30, 34, 30, 26),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Center(child: _crown(scale: 1.15)),
              const SizedBox(height: 6),
              _brand(i18n, scale: 1.1),
              const SizedBox(height: 10),
              _diamondDivider(),
              const SizedBox(height: 12),
              Expanded(child: _frame(_quote(ratio, max: 22, min: 8))),
              const SizedBox(height: 12),
              _gradeBox(gradeVal, i18n),
              const SizedBox(height: 7),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(child: rawiBox),
                  const SizedBox(width: 6),
                  Expanded(child: bookBox),
                ],
              ),
              const SizedBox(height: 12),
              _footer(i18n),
            ],
          ),
        );
      case _PosterRatio.portrait:
      case _PosterRatio.square:
        final square = ratio == _PosterRatio.square;
        return _sheet(
          padding: square ? const EdgeInsets.fromLTRB(24, 22, 24, 18) : const EdgeInsets.fromLTRB(26, 26, 26, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (square) ...[
                Center(child: _crown(scale: 0.8)),
                const SizedBox(height: 2),
                _brand(i18n, subtitle: false),
              ] else ...[
                Center(child: _crown()),
                const SizedBox(height: 4),
                _brand(i18n),
                const SizedBox(height: 6),
                _diamondDivider(),
              ],
              const SizedBox(height: 10),
              Expanded(child: _frame(_quote(ratio, max: square ? 17 : 19, min: 10))),
              const SizedBox(height: 10),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: _PosterDetailBox(label: i18n.tr('الدرجة', 'Grade'), value: gradeVal, strong: true),
                  ),
                  const SizedBox(width: 5),
                  Expanded(child: rawiBox),
                  const SizedBox(width: 5),
                  Expanded(child: bookBox),
                ],
              ),
              const SizedBox(height: 9),
              _footer(i18n, withSource: !square),
            ],
          ),
        );
      case _PosterRatio.wide:
        return _sheet(
          padding: const EdgeInsets.fromLTRB(28, 24, 28, 22),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _frame(_quote(ratio, max: 19, min: 10))),
              Container(
                width: 0.8,
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                color: const Color(0x66BBA36C),
              ),
              SizedBox(
                width: 178,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(child: _crown(scale: 0.9)),
                    const SizedBox(height: 3),
                    _brand(i18n),
                    const SizedBox(height: 8),
                    _gradeBox(gradeVal, i18n),
                    const SizedBox(height: 5),
                    rawiBox,
                    const SizedBox(height: 5),
                    bookBox,
                    const Spacer(),
                    _footer(i18n, withSource: false),
                  ],
                ),
              ),
            ],
          ),
        );
    }
  }

  // ---------------------------------------------------------------------------------------------------------

  Widget _ratioPicker(MihrabPalette p) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 10, 14, 0),
      child: Row(
        children: [
          for (final r in _PosterRatio.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: Opacity(
                  opacity: _enabled(r) ? 1 : 0.32,
                  child: Material(
                  color: r == _ratio ? p.accentPrimary.withValues(alpha: 0.16) : p.bgPrimary.withValues(alpha: 0.35),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(color: r == _ratio ? p.accentPrimary : p.borderSubtle, width: r == _ratio ? 1.4 : 1),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _enabled(r) ? () => _pickRatio(r) : null,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Column(
                        children: [
                          SizedBox(
                            height: 30,
                            child: Center(
                              child: Container(
                                width: r.canvas.width / r.canvas.height * 22 > 30 ? 30 : r.canvas.width / r.canvas.height * 22,
                                height: r.canvas.width / r.canvas.height * 22 > 30 ? 30 * r.canvas.height / r.canvas.width : 22,
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(3),
                                  border: Border.all(color: r == _ratio ? p.accentPrimary : p.textSecondary, width: 1.4),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            r.label,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(
                              color: r == _ratio ? p.accentPrimary : p.textPrimary,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    final canvas = _ratio.canvas;
    final canSave = !_busy;

    return Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 20),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 460, maxHeight: 720),
        child: Container(
          decoration: BoxDecoration(
            color: p.bgSecondary,
            borderRadius: BorderRadius.circular(22),
            border: Border.all(color: p.borderSubtle),
            boxShadow: const [BoxShadow(color: Color(0x66000000), blurRadius: 32, offset: Offset(0, 14))],
          ),
          clipBehavior: Clip.antiAlias,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        i18n.tr('معاينة صورة الحديث', 'Hadith Image Preview'),
                        style: mihrabDisplayStyle(context, fontSize: 18.5, color: p.accentPrimary),
                      ),
                    ),
                    Material(
                      color: p.bgPrimary.withValues(alpha: 0.35),
                      shape: StadiumBorder(side: BorderSide(color: p.borderSubtle)),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () => Navigator.pop(context),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                          child: Text(
                            i18n.t('action.close', 'إغلاق'),
                            style: TextStyle(color: p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              // The preview IS the image: a fixed-size canvas scaled down to fit, captured unscaled.
              Flexible(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 14),
                  child: Center(
                    child: AspectRatio(
                      aspectRatio: canvas.width / canvas.height,
                      child: DecoratedBox(
                        decoration: const BoxDecoration(
                          boxShadow: [BoxShadow(color: Color(0x40000000), blurRadius: 14, offset: Offset(0, 6))],
                        ),
                        child: FittedBox(
                          child: RepaintBoundary(
                            key: _boundaryKey,
                            child: SizedBox.fromSize(
                              size: canvas,
                              child: MediaQuery(
                                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                                child: _poster(i18n, _ratio),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),

              // Off-screen measurement of every format, so the picker knows at once which can hold the text.
              SizedBox(
                width: 0,
                height: 0,
                child: Offstage(
                  child: Stack(
                    children: [
                      for (final r in _PosterRatio.values)
                        OverflowBox(
                          minWidth: 0,
                          minHeight: 0,
                          maxWidth: r.canvas.width,
                          maxHeight: r.canvas.height,
                          child: SizedBox.fromSize(
                            size: r.canvas,
                            child: MediaQuery(
                              data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
                              child: _poster(i18n, r),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),

              if (_ratio != _saved)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: Text(
                    _sectionsOn
                        ? 'حُوّلت الصورة مؤقتًا إلى ${_ratio.label} لتتسع للشروح، وتعود إلى ${_saved.label} عند إخفائها.'
                        : 'حُوّلت الصورة مؤقتًا إلى ${_ratio.label} لأن الحديث لا يتسع في ${_saved.label}.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: p.textSecondary, fontSize: 11.5),
                  ),
                ),
              if (_showRatios) _ratioPicker(p),
              if (_showSections) _sectionPicker(p),
              Container(
                margin: const EdgeInsets.only(top: 10),
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 12),
                decoration: BoxDecoration(border: Border(top: BorderSide(color: p.borderSubtle))),
                child: Row(children: [
                  Opacity(
                    opacity: canSave ? 1 : 0.45,
                    child: Material(
                      color: p.accentPrimary,
                      borderRadius: BorderRadius.circular(13),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: canSave ? _saveToGallery : null,
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                          child: Text(i18n.tr('تحميل', 'Download'),
                              style: TextStyle(color: p.onAccent, fontSize: 13.5, fontWeight: FontWeight.w700)),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  _chip(p,
                      on: false,
                      onTap: canSave ? _copyImage : null,
                      child: Text(i18n.tr('نسخ', 'Copy'),
                          style: TextStyle(color: p.textPrimary, fontSize: 13.5, fontWeight: FontWeight.w600))),
                  const Spacer(),
                  if (_hasSharh) ...[
                    _chip(p,
                        on: _showSections,
                        onTap: () => setState(() {
                              _showSections = !_showSections;
                              _showRatios = false;
                            }),
                        child: Row(mainAxisSize: MainAxisSize.min, children: [
                          Icon(Icons.checklist_rounded, size: 17, color: p.textPrimary),
                          const SizedBox(width: 4),
                          Text('$_sectionsShown/$_sectionsAvail',
                              textDirection: TextDirection.ltr,
                              style: TextStyle(color: p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w700)),
                        ])),
                    const SizedBox(width: 6),
                  ],
                  _chip(p,
                      on: _showRatios,
                      onTap: () => setState(() {
                            _showRatios = !_showRatios;
                            _showSections = false;
                          }),
                      child: Row(mainAxisSize: MainAxisSize.min, children: [
                        Icon(Icons.aspect_ratio_rounded, size: 17, color: p.textPrimary),
                        const SizedBox(width: 4),
                        Text(_ratio.label,
                            textDirection: TextDirection.ltr,
                            style: TextStyle(color: p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w700)),
                      ])),
                ]),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _chip(MihrabPalette p, {required bool on, required VoidCallback? onTap, required Widget child}) => Opacity(
        opacity: onTap == null ? 0.45 : 1,
        child: Material(
          color: on ? p.accentPrimary.withValues(alpha: 0.16) : p.bgPrimary.withValues(alpha: 0.45),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(13),
            side: BorderSide(color: on ? p.accentPrimary : p.borderSubtle),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: Padding(padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9), child: child),
          ),
        ),
      );

  Widget _sectionPicker(MihrabPalette p) {
    final items = [
      (0, 'الشرح المختصر', _secSharh, _hasExpl),
      (1, 'غريب الكلمات', _secVocab, _hasVocab),
      (2, 'الفوائد', _secBen, _hasBen),
    ];
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 0),
      child: Material(type: MaterialType.transparency, child: Column(mainAxisSize: MainAxisSize.min, children: [
        for (final (i, label, on, has) in items)
          if (has)
            CheckboxListTile(
              dense: true,
              visualDensity: VisualDensity.compact,
              contentPadding: EdgeInsets.zero,
              activeColor: p.accentPrimary,
              controlAffinity: ListTileControlAffinity.leading,
              value: on,
              onChanged: (_) => _toggleSection(i),
              title: Text(label, style: TextStyle(color: p.textPrimary, fontSize: 13)),
            ),
      ])),
    );
  }
}

/// Centered RTL text that picks the largest font size (between [minSize] and [maxSize]) that fits its box.
/// Reports through [onFits] whether even [minSize] fits, so the dialog can block saving a clipped hadith.
class _FitText extends StatelessWidget {
  const _FitText({
    required this.text,
    required this.style,
    required this.maxSize,
    required this.minSize,
    required this.onFits,
  });
  final String text;
  final TextStyle style;
  final double maxSize;
  final double minSize;
  final ValueChanged<bool> onFits;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, c) {
      bool fitsAt(double size) {
        final st = style.copyWith(fontSize: size);
        final tp = TextPainter(
          text: TextSpan(children: honorificSpans(text, st, color: st.color ?? _kPosterInk, measure: true)),
          textDirection: TextDirection.rtl,
          textAlign: TextAlign.center,
        )..layout(maxWidth: c.maxWidth);
        final ok = tp.height <= c.maxHeight;
        tp.dispose();
        return ok;
      }

      double best = minSize;
      bool fits = true;
      if (fitsAt(maxSize)) {
        best = maxSize;
      } else if (!fitsAt(minSize)) {
        fits = false;
      } else {
        double lo = minSize, hi = maxSize;
        for (var i = 0; i < 12; i++) {
          final mid = (lo + hi) / 2;
          if (fitsAt(mid)) {
            lo = mid;
          } else {
            hi = mid;
          }
        }
        best = lo;
      }
      WidgetsBinding.instance.addPostFrameCallback((_) => onFits(fits));
      return ClipRect(
        child: Center(
          child: Text.rich(
            TextSpan(
              children: honorificSpans(
                text,
                style.copyWith(fontSize: best),
                color: style.color ?? _kPosterInk,
              ),
            ),
            textAlign: TextAlign.center,
            textDirection: TextDirection.rtl,
            textScaler: TextScaler.noScaling,
          ),
        ),
      );
    });
  }
}

class _PosterDetailBox extends StatelessWidget {
  const _PosterDetailBox({required this.label, required this.value, this.strong = false});
  final String label;
  final String value;
  final bool strong;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: strong ? const Color(0xFFEDE6D0) : const Color(0x66FFFDF6),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: const Color(0x66BBA36C), width: 0.8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            textScaler: TextScaler.noScaling,
            style: const TextStyle(fontFamily: kFontDisplay, color: Color(0xFF85764F), fontSize: 9.5),
          ),
          const SizedBox(height: 1),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: kFontDisplay,
              color: const Color(0xFF183E33),
              fontSize: 11,
              height: 1.45,
              fontWeight: strong ? FontWeight.w700 : FontWeight.w400,
            ),
          ),
        ],
      ),
    );
  }
}

class _PosterSvgPainter extends CustomPainter {
  const _PosterSvgPainter(this.svg);
  final ParsedSvg svg;

  @override
  void paint(Canvas canvas, Size size) => svg.paintTo(canvas, size);

  @override
  bool shouldRepaint(covariant _PosterSvgPainter old) => old.svg != svg;
}

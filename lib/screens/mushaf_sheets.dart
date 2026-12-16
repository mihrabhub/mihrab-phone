// Reader sheets ported from mihrab-phone/src/ui/quran-reader.js and quran-reader.css:
// the index sheet (surah list and ayah search, renderReaderIndex), the ayah translation sheet
// (ensureTranslationSheet / renderTranslationSheet), the named reading points and the tajweed legend.
import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../theme.dart';
import '../widgets/mihrab_icons.dart';
import '../widgets/svg_canvas.dart';
import 'mushaf_engine.dart';
import 'mushaf_reader_ui.dart';

const _platform = MethodChannel('mihrab/platform');

Color _mix(Color a, Color b, double t) => Color.lerp(b, a, t)!;

/// quran-reader.js searchText.
String readerSearchText(String value) => value
    .replaceAllMapped(RegExp('[٠-٩۰-۹]'), (m) => '${m[0]!.codeUnitAt(0) & 15}')
    .replaceAll('ٰ', 'ا')
    .replaceAll(RegExp('[ؐ-ؚـً-ٟۖ-ۭ]'), '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ى', 'ي')
    .trim()
    .toLowerCase();

// ---------------------------------------------------------------------------------------------------------
// Index sheet

class ReaderIndexSheet extends StatefulWidget {
  const ReaderIndexSheet({
    super.key,
    required this.paper,
    required this.mode,
    required this.corpus,
    required this.range,
    required this.currentSurah,
    required this.refText,
  });

  final MushafPaperPalette paper;
  final String mode; // 'surah' | 'ayah'
  final QuranCorpus corpus;
  final ReaderRange range;
  final int? currentSurah;
  final String Function(int index) refText;

  @override
  State<ReaderIndexSheet> createState() => _ReaderIndexSheetState();
}

class _ReaderIndexSheetState extends State<ReaderIndexSheet> {
  String _query = '';
  int _limit = 40;

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final i18n = MihrabI18n.of(context);
    final r = widget.range;
    final c = widget.corpus;
    final query = readerSearchText(_query);
    final rows = <Widget>[];
    var count = 0;
    var more = false;
    void add(String title, String details, int target, {bool active = false, bool quran = false}) {
      if (widget.mode == 'ayah' && count == _limit) {
        more = true;
        return;
      }
      count++;
      if (quran) {
        // A verse result reads as a verse: the mushaf's font and spacing in a soft card, the reference as a tag.
        rows.add(Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Material(
            color: _mix(p.ink, p.paper, .03),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13.6),
              side: BorderSide(color: p.line.withValues(alpha: .7)),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => Navigator.pop(context, target),
              splashColor: p.accent.withValues(alpha: .12),
              highlightColor: p.accent.withValues(alpha: .06),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.justify,
                      style: TextStyle(fontFamily: c.fontFamily, fontSize: 21, height: 2.05, color: p.ink),
                    ),
                    const SizedBox(height: 6),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 2),
                      decoration: BoxDecoration(
                        color: p.accent.withValues(alpha: .12),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(details, style: TextStyle(color: p.accent, fontSize: 12.5, fontWeight: FontWeight.w600)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ));
        return;
      }
      rows.add(InkWell(
        onTap: () => Navigator.pop(context, target),
        child: Container(
          constraints: const BoxConstraints(minHeight: 56),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10.4),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line.withValues(alpha: .55)))),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                textDirection: i18n.textDirection,
                style: TextStyle(
                  fontFamily: quran ? c.fontFamily : kFontUi,
                  fontSize: 17.6,
                  fontWeight: quran ? FontWeight.w400 : FontWeight.w700,
                  height: quran ? 1.8 : 1.4,
                  color: active ? p.accent : p.ink,
                ),
              ),
              const SizedBox(height: 4),
              Text(details, style: TextStyle(color: p.muted, fontSize: 13)),
            ],
          ),
        ),
      ));
    }

    if (widget.mode == 'surah') {
      for (final s in r.surahs) {
        final nameAr = '${s['name']}';
        final num = s['number'] as int? ?? 1;
        final name = i18n.surahName(num, nameAr);
        if (query.isNotEmpty && ![name, nameAr, '$num'].any((n) => readerSearchText(n).contains(query))) continue;
        final target = (s['start'] as int) < r.start ? r.start : s['start'] as int;
        final page = r.pages[r.pageIndexAt(target)];
        add(
          name,
          i18n.tParams('reader.indexDetails', {'surah': '$num', 'page': '${page.number}'},
              'السورة {surah} · الصفحة {page}'),
          target,
          active: num == widget.currentSurah,
        );
      }
    } else if (query.isNotEmpty) {
      final reference = RegExp(r'^(?:(\d+)\s*:\s*)?(\d+)$').firstMatch(query);
      outer:
      for (final s in r.surahs) {
        if (reference != null && s['number'] != int.parse(reference[1] ?? '${widget.currentSurah}')) continue;
        final from = (s['start'] as int) < r.start ? r.start : s['start'] as int;
        final to = (s['end'] as int) > r.end ? r.end : s['end'] as int;
        for (var i = from; i <= to; i++) {
          final verse = c.verses[i];
          final hit = reference != null
              ? i - (s['start'] as int) + 1 == int.parse(reference[2]!)
              : readerSearchText(verse).contains(query) || readerSearchText(verse.replaceAll('ٰ', '')).contains(query);
          if (!hit) continue;
          add(verse, widget.refText(i), i, quran: true);
          if (more) break outer;
        }
      }
    }
    if (more) {
      rows.add(TextButton(
        onPressed: () => setState(() => _limit += 40),
        child: Text(i18n.t('reader.moreSearchResults', 'عرض مزيد من النتائج'), style: TextStyle(color: p.accent)),
      ));
    } else if (query.isNotEmpty && count == 0) {
      rows.add(Padding(
        padding: const EdgeInsets.all(12),
        child: Text(i18n.t('reader.noSearchResults', 'لا توجد نتائج في هذا الورد.'), style: TextStyle(color: p.muted)),
      ));
    }

    final media = MediaQuery.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Container(
        height: (media.size.height * .72).clamp(0, 624),
        padding: EdgeInsets.fromLTRB(13.6, 10.4, 13.6, 11.2 + media.padding.bottom),
        decoration: BoxDecoration(
          color: p.paper,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 28, offset: Offset(0, -8))],
        ),
        child: Column(
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    widget.mode == 'surah'
                        ? i18n.t('reader.surahIndex', 'سور الورد')
                        : i18n.t('reader.findVerse', 'البحث عن آية'),
                    style: TextStyle(color: p.ink, fontSize: 20, fontWeight: FontWeight.w700),
                  ),
                ),
                SizedBox(
                  width: 44,
                  height: 44,
                  child: IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: MihrabSvgIcon(innerSvg: MihrabIcons.close, color: p.ink, size: 22, strokeWidth: 1.8),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 9.6),
            TextField(
              autofocus: widget.mode == 'ayah',
              textInputAction: TextInputAction.search,
              style: TextStyle(color: p.ink),
              cursorColor: p.accent,
              decoration: InputDecoration(
                isDense: true,
                contentPadding: const EdgeInsets.symmetric(horizontal: 10.4, vertical: 13),
                filled: true,
                fillColor: p.background,
                hintText: widget.mode == 'surah'
                    ? i18n.t('reader.searchSurah', 'اسم السورة أو رقمها')
                    : i18n.t('reader.searchAyah', 'كلمات من الآية أو رقمها (مثل 2:255)'),
                hintStyle: TextStyle(color: p.muted),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9.6), borderSide: BorderSide(color: p.ink)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9.6), borderSide: BorderSide(color: p.accent, width: 1.5)),
              ),
              onChanged: (v) => setState(() {
                _query = v;
                _limit = 40;
              }),
            ),
            const SizedBox(height: 9.6),
            Expanded(child: ListView(padding: EdgeInsets.zero, children: rows)),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------
// Translation sheet

const translationLanguages = [
  ('en', 'English'),
  ('id', 'Bahasa Indonesia'),
  ('ur', 'اردو'),
  ('bn', 'বাংলা'),
  ('fr', 'Français'),
  ('tr', 'Türkçe'),
];

class _Pack {
  _Pack(this.credit, this.url, this.version, this.surahs);
  final String credit, url, version;
  final List surahs;
}

final Map<String, Future<_Pack>> _packs = {};
Future<_Pack> _loadPack(String lang) => _packs.putIfAbsent(lang, () async {
      final j = jsonDecode(await rootBundle.loadString('assets/quran/translations/$lang.json')) as Map;
      return _Pack('${j['credit']}', '${j['url']}', '${j['version']}', j['surahs'] as List);
    });

class TranslationSheet extends StatefulWidget {
  const TranslationSheet({
    super.key,
    required this.paper,
    required this.corpus,
    required this.range,
    required this.index,
    required this.language,
    required this.onLanguage,
    required this.onNavigate,
  });

  final MushafPaperPalette paper;
  final QuranCorpus corpus;
  final ReaderRange range;
  final int index;
  final String language;
  final ValueChanged<String> onLanguage;
  final ValueChanged<int> onNavigate; // selects the verse in the reader and turns to its page

  @override
  State<TranslationSheet> createState() => _TranslationSheetState();
}

class _TranslationSheetState extends State<TranslationSheet> {
  late int _index = widget.index;
  late String _lang = widget.language;

  void _go(int index) {
    final clamped = index.clamp(widget.range.start, widget.range.end);
    setState(() => _index = clamped);
    widget.onNavigate(clamped);
  }

  Future<void> _copy(String text) async {
    if (text.isEmpty) return;
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(const SnackBar(content: Text('تم النسخ.'), duration: Duration(seconds: 2)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final i18n = MihrabI18n.of(context);
    final c = widget.corpus;
    final r = widget.range;
    final ref = c.reference(_index);
    final surah = ref == null ? null : c.surah(ref.surah);
    final label = translationLanguages.firstWhere((l) => l.$1 == _lang, orElse: () => translationLanguages.first).$2;
    final rtl = _lang == 'ur';
    final media = MediaQuery.of(context);
    final ink = TextStyle(color: p.ink);

    Widget miniButton(String svg, VoidCallback onTap, {String? label}) => Tooltip(
          message: label ?? '',
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(9.6),
            child: Container(
              width: 32,
              height: 32,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(9.6),
                border: Border.all(color: p.line.withValues(alpha: .8)),
                color: p.accent.withValues(alpha: .07),
              ),
              child: MihrabSvgIcon(innerSvg: svg, color: p.accent, size: 15, strokeWidth: 1.9),
            ),
          ),
        );

    Widget navButton(String text, VoidCallback? onTap) => Opacity(
          opacity: onTap == null ? .38 : 1,
          child: InkWell(
            onTap: onTap,
            borderRadius: BorderRadius.circular(13.6),
            child: Container(
              constraints: const BoxConstraints(minHeight: 41.6),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12.8, vertical: 7.2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(13.6),
                border: Border.all(color: _mix(p.accent, p.line, .3)),
                color: _mix(p.accent, p.paper, .12),
              ),
              child: Text(text, style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 13.8)),
            ),
          ),
        );

    return Container(
      constraints: BoxConstraints(maxHeight: (media.size.height * .86).clamp(0, 736)),
      decoration: BoxDecoration(
        color: p.background,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(22.4)),
        border: Border(top: BorderSide(color: _mix(p.accent, p.line, .3))),
        boxShadow: const [BoxShadow(color: Color(0x57000000), blurRadius: 44, offset: Offset(0, -14))],
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 41.6,
            height: 4.2,
            margin: const EdgeInsets.fromLTRB(0, 8.8, 0, 3.2),
            decoration: BoxDecoration(color: p.muted.withValues(alpha: .42), borderRadius: BorderRadius.circular(999)),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 5.6, 16, 10.4),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line.withValues(alpha: .75)))),
            child: Row(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(10.4),
                    color: _mix(p.accent, p.paper, .14),
                    border: Border.all(color: _mix(p.accent, p.line, .26)),
                  ),
                  child: MihrabSvgIcon(innerSvg: MihrabIcons.readerTranslate, color: p.accent, size: 18, strokeWidth: 1.8),
                ),
                const SizedBox(width: 8.8),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(i18n.t('reader.showVerseTranslation', 'ترجمة الآية'),
                          style: TextStyle(color: p.ink, fontSize: 15.4, fontWeight: FontWeight.w700)),
                      Text(
                        surah == null
                            ? ''
                            : i18n.tParams(
                                'reader.verseReference',
                                {
                                  'surah': i18n.surahName(ref!.surah, '${surah['name']}'),
                                  'ayah': i18n.language.code == 'ar' ? toArabicDigits(ref.ayah) : '${ref.ayah}',
                                },
                                '{surah}، الآية {ayah}',
                              ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: p.accent, fontSize: 12.5, fontWeight: FontWeight.w600),
                      ),
                    ],
                  ),
                ),
                InkWell(
                  onTap: () => Navigator.pop(context),
                  customBorder: const CircleBorder(),
                  child: Container(
                    width: 36,
                    height: 36,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(shape: BoxShape.circle, color: p.paper, border: Border.all(color: p.line)),
                    child: MihrabSvgIcon(innerSvg: MihrabIcons.close, color: p.ink, size: 18, strokeWidth: 2),
                  ),
                ),
              ],
            ),
          ),
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13.6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _card(
                    p,
                    target: false,
                    tag: 'العربية · النص القرآني',
                    actions: [miniButton(MihrabIcons.copy, () => _copy(c.verses[_index]), label: 'نسخ الآية')],
                    child: Text(
                      c.verses[_index],
                      textDirection: TextDirection.rtl,
                      textAlign: TextAlign.right,
                      style: TextStyle(fontFamily: c.fontFamily, fontSize: (media.size.width * .052).clamp(21.6, 29.6), height: 2, color: p.ink),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10.4, vertical: 6.7),
                    decoration: BoxDecoration(
                      color: p.paper,
                      borderRadius: BorderRadius.circular(999),
                      border: Border.all(color: _mix(p.accent, p.line, .26)),
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text('العربية',
                              textAlign: TextAlign.center,
                              style: TextStyle(color: p.ink, fontSize: 13.4, fontWeight: FontWeight.w700)),
                        ),
                        Container(
                          width: 28,
                          height: 28,
                          alignment: Alignment.center,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: p.accent.withValues(alpha: .14)),
                          child: MihrabSvgIcon(innerSvg: '<path d="M5 12h14m-6-6 6 6-6 6"/>', color: p.accent, size: 15, strokeWidth: 2),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          flex: 5,
                          child: Container(
                            height: 33.6,
                            padding: const EdgeInsets.symmetric(horizontal: 10.4),
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(999),
                              border: Border.all(color: _mix(p.accent, p.line, .32)),
                              color: _mix(p.accent, p.paper, .10),
                            ),
                            child: DropdownButtonHideUnderline(
                              child: DropdownButton<String>(
                                value: _lang,
                                isExpanded: true,
                                dropdownColor: p.paper,
                                iconEnabledColor: p.accent,
                                style: TextStyle(color: p.ink, fontWeight: FontWeight.w700, fontSize: 13.4, fontFamily: kFontUi),
                                items: [
                                  for (final (code, name) in translationLanguages)
                                    DropdownMenuItem(value: code, child: Center(child: Text(name))),
                                ],
                                onChanged: (v) {
                                  if (v == null) return;
                                  setState(() => _lang = v);
                                  widget.onLanguage(v);
                                },
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  FutureBuilder<_Pack>(
                    future: _loadPack(_lang),
                    builder: (context, snap) {
                      final pack = snap.data;
                      final row = pack == null || ref == null
                          ? null
                          : ((pack.surahs.length >= ref.surah ? pack.surahs[ref.surah - 1] as List : const [])
                                  .elementAtOrNull(ref.ayah - 1) as List?);
                      final text = snap.hasError
                          ? i18n.t('reader.translationLoadFailed', 'تعذر فتح ملف الترجمة المحلي.')
                          : pack == null
                              ? 'جارٍ تحميل الترجمة…'
                              : row == null
                                  ? 'الترجمة غير متوفرة لهذه الآية.'
                                  : '${row[0] ?? ''}';
                      final notes = row != null && row.length > 1 && '${row[1] ?? ''}'.isNotEmpty ? '${row[1]}' : null;
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          _card(
                            p,
                            target: true,
                            tag: label,
                            actions: [miniButton(MihrabIcons.copy, () => _copy(row == null ? '' : '${row[0] ?? ''}'), label: 'نسخ الترجمة')],
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.stretch,
                              children: [
                                Text(
                                  text,
                                  textDirection: rtl ? TextDirection.rtl : TextDirection.ltr,
                                  style: ink.copyWith(fontSize: 16.3, height: rtl ? 2.05 : 1.75, fontWeight: FontWeight.w500),
                                ),
                                if (notes != null) _Notes(paper: p, title: i18n.t('reader.translationNotes', 'الحواشي'), text: notes, rtl: rtl),
                              ],
                            ),
                          ),
                          if (pack != null) ...[
                            const SizedBox(height: 12),
                            Wrap(
                              alignment: WrapAlignment.center,
                              children: [
                                Text('${i18n.t('reader.translationSourceLabel', 'المصدر')} · ',
                                    style: TextStyle(color: p.muted, fontSize: 11.8)),
                                InkWell(
                                  onTap: () => _platform.invokeMethod('openUrl', {'url': pack.url}).catchError((_) => null),
                                  child: Text(
                                    '${pack.credit} · QuranEnc · ${pack.version}',
                                    textDirection: TextDirection.ltr,
                                    style: TextStyle(color: p.accent, fontSize: 11.8, decoration: TextDecoration.underline, decorationColor: p.accent),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
          Container(
            padding: EdgeInsets.fromLTRB(16, 11.2, 16, 13.6 + media.padding.bottom),
            decoration: BoxDecoration(
              color: p.paper,
              border: Border(top: BorderSide(color: p.line.withValues(alpha: .85))),
            ),
            child: Row(
              children: [
                Expanded(child: navButton('الآية السابقة', _index <= r.start ? null : () => _go(_index - 1))),
                const SizedBox(width: 8.8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 11.2, vertical: 4.5),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    color: _mix(p.accent, p.background, .09),
                    border: Border.all(color: p.line),
                  ),
                  child: Text(
                    '${toArabicDigits(_index - r.start + 1)} / ${toArabicDigits(r.end - r.start + 1)}',
                    style: TextStyle(color: p.muted, fontSize: 12.8, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8.8),
                Expanded(child: navButton('الآية التالية', _index >= r.end ? null : () => _go(_index + 1))),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _card(MushafPaperPalette p, {required bool target, required String tag, required List<Widget> actions, required Widget child}) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14.4),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16.8),
        color: target ? _mix(p.accent, p.paper, .07) : p.paper,
        border: Border.all(color: target ? _mix(p.accent, p.line, .3) : p.line.withValues(alpha: .85)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(tag,
                    style: TextStyle(color: target ? p.accent : p.muted, fontSize: 11.8, fontWeight: FontWeight.w700)),
              ),
              ...actions,
            ],
          ),
          const SizedBox(height: 8.8),
          child,
        ],
      ),
    );
  }
}

class _Notes extends StatefulWidget {
  const _Notes({required this.paper, required this.title, required this.text, required this.rtl});
  final MushafPaperPalette paper;
  final String title, text;
  final bool rtl;
  @override
  State<_Notes> createState() => _NotesState();
}

class _NotesState extends State<_Notes> {
  bool _open = false;
  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.only(top: 8),
      decoration: BoxDecoration(border: Border(top: BorderSide(color: p.line.withValues(alpha: .75)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          InkWell(
            onTap: () => setState(() => _open = !_open),
            child: Text('${_open ? '▾' : '▸'} ${widget.title}',
                style: TextStyle(color: p.accent, fontWeight: FontWeight.w700, fontSize: 13.8)),
          ),
          if (_open)
            Padding(
              padding: const EdgeInsets.only(top: 5.6),
              child: Text(
                widget.text,
                textDirection: widget.rtl ? TextDirection.rtl : TextDirection.ltr,
                style: TextStyle(color: p.muted, fontSize: 13.8, height: 1.65),
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------
// Named reading points: the bottom bookmark button lists them; «احفظ» on an ayah saves into one.

/// Pops ('go', position) to open a point, or ('save', name, position) — position -1 for a new point.
class ReaderPointsSheet extends StatefulWidget {
  const ReaderPointsSheet({super.key, required this.paper, required this.saving, required this.points, required this.surahName, required this.onRemove});

  final MushafPaperPalette paper;
  final bool saving;
  final List<Map> points;
  final String Function(int surah) surahName;
  final ValueChanged<int> onRemove;

  @override
  State<ReaderPointsSheet> createState() => _ReaderPointsSheetState();
}

class _ReaderPointsSheetState extends State<ReaderPointsSheet> {
  final _name = TextEditingController();
  late final List<Map> _points = [...widget.points];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.paper;
    final i18n = MihrabI18n.of(context);
    final media = MediaQuery.of(context);
    final fallback = i18n.tParams('reader.pointDefault', {'n': toArabicDigits(_points.length + 1)}, 'مرجع {n}');
    final newName = _name.text.trim().isEmpty ? fallback : _name.text.trim();
    void saveNew() => Navigator.pop(context, ('save', newName, -1));
    final rows = <Widget>[];
    for (var i = 0; i < _points.length; i++) {
      final point = _points[i];
      rows.add(Container(
        decoration: BoxDecoration(border: Border(bottom: BorderSide(color: p.line.withValues(alpha: .55)))),
        child: Row(children: [
          Expanded(
            child: InkWell(
              onTap: () => Navigator.pop(context, widget.saving ? ('save', '${point['name']}', i) : ('go', '', i)),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('${point['name']}', style: TextStyle(color: p.ink, fontSize: 17, fontWeight: FontWeight.w700)),
                  const SizedBox(height: 3),
                  Text(
                    i18n.tParams('reader.verseReference', {'surah': widget.surahName((point['surah'] as num).toInt()), 'ayah': toArabicDigits((point['ayah'] as num).toInt())},
                        '{surah}، الآية {ayah}'),
                    style: TextStyle(color: p.muted, fontSize: 13),
                  ),
                ]),
              ),
            ),
          ),
          IconButton(
            tooltip: i18n.t('reader.removePoint', 'احذف المرجع'),
            onPressed: () {
              widget.onRemove(i);
              setState(() => _points.removeAt(i));
            },
            icon: MihrabSvgIcon(innerSvg: '<path d="M4 7h16M10 11v6m4-6v6M6 7l1 13h10l1-13M9 7V4h6v3"/>', color: p.muted, size: 19, strokeWidth: 1.8),
          ),
        ]),
      ));
    }
    if (_points.isEmpty && !widget.saving) {
      rows.add(Padding(
        padding: const EdgeInsets.all(12),
        child: Text(i18n.t('reader.noPoints', 'لا مراجع محفوظة بعد. اضغط مطولًا على آية ثم احفظها في مرجع.'), style: TextStyle(color: p.muted)),
      ));
    }
    return Padding(
      padding: EdgeInsets.only(bottom: media.viewInsets.bottom),
      child: Container(
        constraints: BoxConstraints(maxHeight: (media.size.height * .72).clamp(0, 624)),
        padding: EdgeInsets.fromLTRB(13.6, 10.4, 13.6, 11.2 + media.padding.bottom),
        decoration: BoxDecoration(
          color: p.paper,
          borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
          boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 28, offset: Offset(0, -8))],
        ),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(
              child: Text(widget.saving ? i18n.t('reader.saveToPoint', 'احفظ في مرجع') : i18n.t('reader.points', 'المراجع'),
                  style: TextStyle(color: p.ink, fontSize: 20, fontWeight: FontWeight.w700)),
            ),
            IconButton(onPressed: () => Navigator.pop(context), icon: MihrabSvgIcon(innerSvg: MihrabIcons.close, color: p.ink, size: 22, strokeWidth: 1.8)),
          ]),
          if (widget.saving) ...[
            const SizedBox(height: 8),
            TextField(
              controller: _name,
              autofocus: _points.isEmpty,
              textInputAction: TextInputAction.done,
              style: TextStyle(color: p.ink),
              cursorColor: p.accent,
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => saveNew(),
              decoration: InputDecoration(
                isDense: true,
                filled: true,
                fillColor: p.background,
                hintText: fallback,
                hintStyle: TextStyle(color: p.muted),
                enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9.6), borderSide: BorderSide(color: p.line)),
                focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(9.6), borderSide: BorderSide(color: p.accent, width: 1.5)),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: p.accent, foregroundColor: p.paper, padding: const EdgeInsets.symmetric(vertical: 13)),
              onPressed: saveNew,
              child: Text(i18n.tParams('reader.saveNewPoint', {'name': newName}, 'احفظ مرجعًا جديدًا باسم {name}'), style: const TextStyle(fontWeight: FontWeight.w700)),
            ),
            if (_points.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 12, 4, 2),
                child: Text(i18n.t('reader.replacePointHint', 'أو اختر مرجعًا لتنقله إلى هذه الآية:'), style: TextStyle(color: p.muted, fontSize: 13)),
              ),
          ],
          Flexible(child: ListView(shrinkWrap: true, padding: EdgeInsets.zero, children: rows)),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------------------------------------
// Tajweed legend (#quran-reader-legend)

class TajweedLegend extends StatelessWidget {
  const TajweedLegend({super.key, required this.tone, required this.paper});
  final TajweedTone tone;
  final MushafPaperPalette paper;

  @override
  Widget build(BuildContext context) {
    final labels = tajweedLegend[tone]!;
    final colors = tajweedColors[tone]!;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2.5, horizontal: 3.2),
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 12.8,
        runSpacing: 4.8,
        children: [
          for (var i = 0; i < labels.length; i++)
            if (labels[i].isNotEmpty)
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(width: 10.4, height: 10.4, decoration: BoxDecoration(color: colors[i], shape: BoxShape.circle)),
                  const SizedBox(width: 4.5),
                  Text(labels[i], style: TextStyle(color: paper.ink, fontSize: 12.2)),
                ],
              ),
        ],
      ),
    );
  }
}

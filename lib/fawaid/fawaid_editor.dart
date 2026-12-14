// One editor for every kind of note: a formatted header that shows what the note is attached to
// (a quote, a page range, a moment in a lesson, a lesson, or the whole book/series), then short
// points with "+ فائدة أخرى". Closing the sheet by dragging keeps what was written.
import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/action_feedback.dart';
import 'fawaid_service.dart';

Future<void> showFaidahEditor(
  BuildContext context,
  Faidah f, {
  int pageCount = 0,
  String Function(int index)? pageLabelOf,
  VoidCallback? onReplay,
  VoidCallback? onOpenAll,
}) async {
  final svc = FawaidService.instance;
  await svc.ensureLoaded();
  if (!context.mounted) return;
  // The same place already has notes: open them for editing instead of starting a second record.
  f = svc.findSame(f) ?? f;
  final existing = svc.all.any((x) => x.id == f.id);
  final state = _EditorResult();
  await showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    backgroundColor: MihrabPalette.of(context).bgSurfaceElevated,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _FaidahEditor(
      f: f,
      existing: existing,
      pageCount: pageCount,
      pageLabelOf: pageLabelOf,
      onReplay: onReplay,
      onOpenAll: onOpenAll,
      result: state,
    ),
  );
  if (state.deleted) {
    svc.delete(f.id);
    return;
  }
  final points = state.points?.where((p) => p.trim().isNotEmpty).toList();
  if (points == null) return;
  f.points = points;
  final hadContent = points.isNotEmpty || f.quote.isNotEmpty || f.scope == FaidahScope.time;
  svc.upsert(f);
  if (hadContent && context.mounted && !existing) {
    showMihrabFeedback(context, 'حُفظت الفائدة.', duration: const Duration(seconds: 2));
  }
}

class _EditorResult {
  List<String>? points;
  bool deleted = false;
}

class _FaidahEditor extends StatefulWidget {
  const _FaidahEditor({
    required this.f,
    required this.existing,
    required this.pageCount,
    required this.pageLabelOf,
    required this.onReplay,
    required this.onOpenAll,
    required this.result,
  });
  final Faidah f;
  final bool existing;
  final int pageCount;
  final String Function(int)? pageLabelOf;
  final VoidCallback? onReplay;
  final VoidCallback? onOpenAll;
  final _EditorResult result;

  @override
  State<_FaidahEditor> createState() => _FaidahEditorState();
}

class _FaidahEditorState extends State<_FaidahEditor> {
  final _ctrls = <TextEditingController>[];
  final _nodes = <FocusNode>[];
  bool _rangeOpen = false;

  Faidah get f => widget.f;

  @override
  void initState() {
    super.initState();
    for (final p in f.points.isEmpty ? [''] : f.points) {
      _addField(p, focus: false);
    }
    _sync();
  }

  void _addField(String text, {bool focus = true}) {
    final c = TextEditingController(text: text)..addListener(_sync);
    final n = FocusNode();
    _ctrls.add(c);
    _nodes.add(n);
    if (focus) WidgetsBinding.instance.addPostFrameCallback((_) => n.requestFocus());
  }

  void _sync() => widget.result.points = [for (final c in _ctrls) c.text];

  @override
  void dispose() {
    for (final c in _ctrls) {
      c.dispose();
    }
    for (final n in _nodes) {
      n.dispose();
    }
    super.dispose();
  }

  String _label(int i) => widget.pageLabelOf?.call(i) ?? '${i + 1}';

  String get _title => switch (f.scope) {
        FaidahScope.quote => 'فائدة على اقتباس',
        FaidahScope.range => f.pageTo > f.pageFrom ? 'فوائد صفحات' : 'فوائد الصفحة',
        FaidahScope.whole => f.isBook ? 'فوائد عامة للكتاب' : 'فوائد عامة للشرح',
        FaidahScope.lesson => 'فوائد الدرس',
        FaidahScope.time => 'فائدة عند ${formatFaidahClock(f.posMs)}',
      };

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final maxH = MediaQuery.sizeOf(context).height * 0.85;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxH),
        child: SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Center(
                  child: Container(
                    width: 38,
                    height: 4,
                    decoration: BoxDecoration(color: p.borderStrong, borderRadius: BorderRadius.circular(4)),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(Icons.edit_note_rounded, color: p.accentPrimary, size: 22),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(_title, style: mihrabDisplayStyle(context, fontSize: 18, color: p.textPrimary)),
                          Text(
                            f.targetTitle,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(color: p.textSecondary, fontSize: 12),
                          ),
                        ],
                      ),
                    ),
                    if (widget.onOpenAll != null)
                      TextButton(
                        onPressed: () {
                          Navigator.pop(context);
                          widget.onOpenAll!();
                        },
                        child: Text('كل الفوائد', style: TextStyle(color: p.accentPrimary, fontSize: 12.5)),
                      ),
                    if (widget.existing)
                      IconButton(
                        tooltip: 'حذف',
                        visualDensity: VisualDensity.compact,
                        onPressed: () {
                          widget.result.deleted = true;
                          Navigator.pop(context);
                        },
                        icon: Icon(Icons.delete_outline_rounded, color: p.textSecondary, size: 20),
                      ),
                  ],
                ),
                const SizedBox(height: 12),
                ..._header(p),
                const SizedBox(height: 12),
                for (var i = 0; i < _ctrls.length; i++) _pointField(p, i),
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    onPressed: () => setState(() => _addField('')),
                    icon: Icon(Icons.add_rounded, size: 18, color: p.accentPrimary),
                    label: Text('فائدة أخرى', style: TextStyle(color: p.accentPrimary, fontWeight: FontWeight.w600)),
                  ),
                ),
                const SizedBox(height: 6),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: p.accentPrimary,
                    foregroundColor: p.onAccent,
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                  ),
                  onPressed: () => Navigator.pop(context),
                  child: const Text('حفظ', style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _header(MihrabPalette p) {
    switch (f.scope) {
      case FaidahScope.quote:
        return [
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            decoration: BoxDecoration(
              color: p.accentPrimary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(14),
              border: BorderDirectional(start: BorderSide(color: p.accentPrimary, width: 3)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  '«${f.quote}»',
                  maxLines: 8,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontFamily: kFontDisplay, fontSize: 16.5, height: 1.7, color: p.textPrimary),
                ),
                const SizedBox(height: 6),
                Text(
                  f.locationLabel + (f.section.isNotEmpty ? ' · ${f.section}' : ''),
                  style: TextStyle(color: p.accentPrimary, fontSize: 11.5, fontWeight: FontWeight.w600),
                ),
              ],
            ),
          ),
        ];
      case FaidahScope.range:
        final last = widget.pageCount > 0 ? widget.pageCount - 1 : f.pageFrom;
        final maxTo = (f.pageFrom + 80).clamp(f.pageFrom, last);
        return [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _chip(p, 'ص ${_label(f.pageFrom)}', filled: true),
              if (maxTo > f.pageFrom)
                InkWell(
                  borderRadius: BorderRadius.circular(20),
                  onTap: () => setState(() => _rangeOpen = !_rangeOpen),
                  child: _chip(
                    p,
                    f.pageTo > f.pageFrom ? 'إلى ص ${_label(f.pageTo)}' : 'إلى صفحة…',
                    trailing: _rangeOpen ? Icons.expand_less_rounded : Icons.expand_more_rounded,
                  ),
                ),
              if (f.section.isNotEmpty)
                Text(f.section, style: TextStyle(color: p.textSecondary, fontSize: 12)),
            ],
          ),
          if (_rangeOpen && maxTo > f.pageFrom)
            Slider(
              value: f.pageTo.clamp(f.pageFrom, maxTo).toDouble(),
              min: f.pageFrom.toDouble(),
              max: maxTo.toDouble(),
              divisions: maxTo - f.pageFrom,
              activeColor: p.accentPrimary,
              label: 'ص ${_label(f.pageTo)}',
              onChanged: (v) => setState(() {
                f.pageTo = v.round();
                f.pageToLabel = _label(f.pageTo);
              }),
            ),
        ];
      case FaidahScope.time:
        return [
          InkWell(
            borderRadius: BorderRadius.circular(14),
            onTap: widget.onReplay,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: p.accentPrimary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Row(
                children: [
                  Icon(Icons.replay_rounded, color: p.accentPrimary, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${formatFaidahClock(f.posMs)} · ${f.chapterTitle}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: p.textPrimary, fontWeight: FontWeight.w600),
                    ),
                  ),
                  if (widget.onReplay != null)
                    Text('أعد سماع المقطع', style: TextStyle(color: p.accentPrimary, fontSize: 11.5)),
                ],
              ),
            ),
          ),
        ];
      case FaidahScope.lesson:
        return [_chip(p, '${f.locationLabel} · ${f.chapterTitle}', filled: true)];
      case FaidahScope.whole:
        return [
          Text(
            f.isBook ? 'خلاصات وفوائد عن الكتاب كله، لا ترتبط بصفحة.' : 'خلاصات وفوائد عن الشرح كله، لا ترتبط بدرس.',
            style: TextStyle(color: p.textSecondary, fontSize: 12.5),
          ),
        ];
    }
  }

  Widget _chip(MihrabPalette p, String text, {bool filled = false, IconData? trailing}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: filled ? p.accentPrimary.withValues(alpha: 0.14) : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: filled ? Colors.transparent : p.borderStrong),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Flexible(
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: filled ? p.accentPrimary : p.textPrimary, fontSize: 12.5, fontWeight: FontWeight.w600),
              ),
            ),
            if (trailing != null) Icon(trailing, size: 16, color: p.textSecondary),
          ],
        ),
      );

  Widget _pointField(MihrabPalette p, int i) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 17),
              child: Container(
                width: 7,
                height: 7,
                decoration: BoxDecoration(color: p.accentPrimary, shape: BoxShape.circle),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                controller: _ctrls[i],
                focusNode: _nodes[i],
                autofocus: i == 0 && _ctrls[i].text.isEmpty,
                minLines: 1,
                maxLines: 4,
                textInputAction: TextInputAction.newline,
                style: TextStyle(color: p.textPrimary, fontSize: 14.5, height: 1.5),
                decoration: InputDecoration(
                  hintText: i == 0 ? 'اكتب الفائدة باختصار…' : 'فائدة أخرى…',
                  hintStyle: TextStyle(color: p.textSecondary),
                  isDense: true,
                  filled: true,
                  fillColor: p.bgSecondary,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.borderSubtle)),
                  enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: BorderSide(color: p.borderSubtle)),
                ),
              ),
            ),
            if (_ctrls.length > 1)
              IconButton(
                visualDensity: VisualDensity.compact,
                onPressed: () => setState(() {
                  _ctrls.removeAt(i).dispose();
                  _nodes.removeAt(i).dispose();
                  _sync();
                }),
                icon: Icon(Icons.close_rounded, size: 18, color: p.textSecondary),
              ),
          ],
        ),
      );
}

// Command Reference / Guide modal matching Capacitor's `.recitation-help`
// (mihrab-phone/src/ui/recitation.js lines 4148-4532 & recitation.css lines 172-244).
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../i18n.dart';
import '../../nabra/contracts.dart';
import '../../theme.dart';
import '../../widgets/svg_canvas.dart';
import 'dsl_highlighter.dart';
import 'editor_guide_data.dart';

typedef GuideCompileFn = Future<DslCompileResult> Function(String source);

const _kCopySvg =
    '<rect x="8" y="8" width="12" height="12" rx="2"/><path d="M16 8V5a1 1 0 0 0-1-1H5a1 1 0 0 0-1 1v10a1 1 0 0 0 1 1h3"/>';
const _kInsertSvg =
    '<path d="M4 17V7a2 2 0 0 1 2-2h12a2 2 0 0 1 2 2v10a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2zm4-7 3 2-3 2m5 1h3"/>';
const _kPreviewSvg =
    '<path d="M2 12s3.5-7 10-7 10 7 10 7-3.5 7-10 7S2 12 2 12z"/><circle cx="12" cy="12" r="3"/>';
const _kHomeSvg = '<path d="M4 5h6v6H4zm10 0h6v6h-6zM4 15h6v4H4zm10 0h6v4h-6z"/>';
const _kCheckSvg = '<path d="m5 12 5 5 9-10"/>';

class RecitationGuideSheet extends StatefulWidget {
  const RecitationGuideSheet({
    super.key,
    required this.onInsertCode,
    this.compile,
    this.initialTopicIndex = -1,
  });

  final ValueChanged<String> onInsertCode;
  final GuideCompileFn? compile;
  final int initialTopicIndex;

  @override
  State<RecitationGuideSheet> createState() => _RecitationGuideSheetState();
}

class _RecitationGuideSheetState extends State<RecitationGuideSheet> {
  late int _topicIndex = widget.initialTopicIndex;
  int _exampleIndex = 0;
  bool _copied = false;
  DslCompileResult? _previewResult;
  bool _previewOpen = false;
  bool _previewBusy = false;

  void _selectTopic(int index) {
    setState(() {
      _topicIndex = index;
      _exampleIndex = 0;
      _previewOpen = false;
      _previewResult = null;
      _copied = false;
    });
  }

  void _selectExample(int index) {
    setState(() {
      _exampleIndex = index;
      _previewOpen = false;
      _previewResult = null;
      _copied = false;
    });
  }

  Future<void> _runPreview(String code) async {
    if (_previewOpen) {
      setState(() {
        _previewOpen = false;
        _previewResult = null;
      });
      return;
    }
    if (widget.compile == null) return;
    setState(() {
      _previewOpen = true;
      _previewBusy = true;
    });
    final res = await widget.compile!(code);
    if (!mounted) return;
    setState(() {
      _previewResult = res;
      _previewBusy = false;
    });
  }

  Future<void> _copyCode(String code) async {
    try {
      await Clipboard.setData(ClipboardData(text: code));
    } catch (_) {}
    if (!mounted) return;
    setState(() => _copied = true);
    Future<void>.delayed(const Duration(milliseconds: 1400), () {
      if (mounted) setState(() => _copied = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final isAr = i18n.language.code == 'ar' || i18n.language.code == 'ur';
    final dir = i18n.textDirection;

    return Directionality(
      textDirection: dir,
      child: Material(
        color: RecitationEditorColors.paper,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: const BorderSide(color: RecitationEditorColors.line),
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(isAr),
            if (_topicIndex >= 0) _buildTopicRail(isAr),
            Flexible(
              child: _topicIndex < 0 ? _buildHomeGrid(isAr) : _buildTopicBody(isAr),
            ),
            if (_topicIndex >= 0) _buildFooter(isAr),
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(bool isAr) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
      decoration: const BoxDecoration(
        border: Border(bottom: BorderSide(color: RecitationEditorColors.line)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              isAr ? 'الدليل' : 'Guide',
              style: const TextStyle(
                fontFamily: kFontUi,
                color: RecitationEditorColors.ink,
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          InkWell(
            borderRadius: BorderRadius.circular(18),
            onTap: () => Navigator.of(context).maybePop(),
            child: Container(
              width: 34,
              height: 34,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: RecitationEditorColors.line),
              ),
              child: const Text(
                '×',
                style: TextStyle(
                  color: RecitationEditorColors.ink,
                  fontSize: 18,
                  height: 1,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHomeGrid(bool isAr) {
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      shrinkWrap: true,
      itemCount: kRecitationGuideTopics.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final topic = kRecitationGuideTopics[index];
        final countLabel = isAr
            ? '${topic.examples.length} أمثلة'
            : '${topic.examples.length} examples';
        return Material(
          color: RecitationEditorColors.surfaceElevated,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(11),
            side: const BorderSide(color: RecitationEditorColors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () => _selectTopic(index),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Padding(
                    padding: const EdgeInsets.only(top: 2),
                    child: MihrabSvgIcon(
                      innerSvg: topic.iconSvg,
                      size: 20,
                      color: RecitationEditorColors.accent,
                      strokeWidth: 1.7,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          topic.title(isAr),
                          style: const TextStyle(
                            fontFamily: kFontUi,
                            color: RecitationEditorColors.ink,
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 3),
                        Text(
                          topic.intro(isAr),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontFamily: kFontUi,
                            color: RecitationEditorColors.muted,
                            fontSize: 12,
                            height: 1.45,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          countLabel,
                          style: const TextStyle(
                            fontFamily: kFontUi,
                            color: RecitationEditorColors.accent,
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildTopicRail(bool isAr) {
    return Container(
      height: 46,
      decoration: const BoxDecoration(
        color: RecitationEditorColors.background,
        border: Border(bottom: BorderSide(color: RecitationEditorColors.line)),
      ),
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        itemCount: kRecitationGuideTopics.length,
        separatorBuilder: (_, _) => const SizedBox(width: 6),
        itemBuilder: (context, i) {
          final t = kRecitationGuideTopics[i];
          final active = i == _topicIndex;
          return Material(
            color: active
                ? RecitationEditorColors.accent.withValues(alpha: 0.16)
                : Colors.transparent,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(999),
              side: BorderSide(
                color: active
                    ? RecitationEditorColors.accent.withValues(alpha: 0.55)
                    : Colors.transparent,
              ),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => _selectTopic(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    MihrabSvgIcon(
                      innerSvg: t.iconSvg,
                      size: 15,
                      color: RecitationEditorColors.accent,
                      strokeWidth: 1.7,
                    ),
                    const SizedBox(width: 5),
                    Text(
                      t.title(isAr),
                      style: TextStyle(
                        fontFamily: kFontUi,
                        color: active
                            ? RecitationEditorColors.ink
                            : RecitationEditorColors.muted,
                        fontSize: 12,
                        fontWeight: active ? FontWeight.w700 : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _buildTopicBody(bool isAr) {
    final topic = kRecitationGuideTopics[_topicIndex];
    final example = topic.examples[_exampleIndex.clamp(0, topic.examples.length - 1)];
    final progress = isAr
        ? 'القسم ${_topicIndex + 1} من ${kRecitationGuideTopics.length}'
        : 'Topic ${_topicIndex + 1} of ${kRecitationGuideTopics.length}';

    return SingleChildScrollView(
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              MihrabSvgIcon(
                innerSvg: topic.iconSvg,
                size: 20,
                color: RecitationEditorColors.accent,
                strokeWidth: 1.8,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  topic.title(isAr),
                  style: const TextStyle(
                    fontFamily: kFontUi,
                    color: RecitationEditorColors.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Text(
            progress,
            style: const TextStyle(
              fontFamily: kFontUi,
              color: RecitationEditorColors.muted,
              fontSize: 11.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            topic.intro(isAr),
            style: const TextStyle(
              fontFamily: kFontUi,
              color: RecitationEditorColors.ink,
              fontSize: 13,
              height: 1.55,
            ),
          ),
          if (_topicIndex == 0) ...[
            const SizedBox(height: 12),
            for (final pillar in kGuideOverviewPillars) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 8),
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: RecitationEditorColors.surfaceElevated,
                  borderRadius: BorderRadius.circular(11),
                  border: Border.all(color: RecitationEditorColors.line),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 30,
                      height: 30,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: RecitationEditorColors.accent.withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: MihrabSvgIcon(
                        innerSvg: pillar.iconSvg,
                        size: 16,
                        color: RecitationEditorColors.accent,
                        strokeWidth: 1.8,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            pillar.title(isAr),
                            style: const TextStyle(
                              fontFamily: kFontUi,
                              color: RecitationEditorColors.ink,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            pillar.body(isAr),
                            style: const TextStyle(
                              fontFamily: kFontUi,
                              color: RecitationEditorColors.muted,
                              fontSize: 12,
                              height: 1.45,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
          const SizedBox(height: 10),
          // Example variant tabs (recitation-guide-variants)
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: RecitationEditorColors.background,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: RecitationEditorColors.line),
            ),
            child: Wrap(
              spacing: 4,
              runSpacing: 4,
              children: [
                for (var i = 0; i < topic.examples.length; i++)
                  Material(
                    color: i == _exampleIndex
                        ? RecitationEditorColors.accent
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(7),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _selectExample(i),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                        child: Text(
                          topic.examples[i].name(isAr),
                          style: TextStyle(
                            fontFamily: kFontUi,
                            color: i == _exampleIndex
                                ? RecitationEditorColors.paper
                                : RecitationEditorColors.muted,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          // Example card
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: RecitationEditorColors.surfaceElevated,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(color: RecitationEditorColors.line),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  example.name(isAr),
                  style: const TextStyle(
                    fontFamily: kFontUi,
                    color: RecitationEditorColors.ink,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Directionality(
                  textDirection: TextDirection.ltr,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                    decoration: const BoxDecoration(
                      color: RecitationEditorColors.background,
                      borderRadius: BorderRadius.all(Radius.circular(8)),
                      border: Border(
                        left: BorderSide(color: RecitationEditorColors.accent, width: 3),
                      ),
                    ),
                    child: Text.rich(
                      buildDslHighlightedSpan(
                        example.code,
                        baseStyle: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                          height: 1.6,
                          color: RecitationEditorColors.ink,
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  example.note(isAr),
                  style: const TextStyle(
                    fontFamily: kFontUi,
                    color: RecitationEditorColors.muted,
                    fontSize: 12.5,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _guideActionButton(
                      label: isAr ? 'جرّب في المحرر' : 'Try in editor',
                      iconSvg: _kInsertSvg,
                      primary: true,
                      onTap: () {
                        widget.onInsertCode(example.code);
                        Navigator.of(context).maybePop();
                      },
                    ),
                    if (widget.compile != null)
                      _guideActionButton(
                        label: isAr ? 'ماذا يفعل في وردي؟' : 'What it does on my Wird',
                        iconSvg: _kPreviewSvg,
                        active: _previewOpen,
                        onTap: () => _runPreview(example.code),
                      ),
                    _guideActionButton(
                      label: _copied
                          ? (isAr ? 'نُسخ' : 'Copied')
                          : (isAr ? 'نسخ' : 'Copy'),
                      iconSvg: _copied ? _kCheckSvg : _kCopySvg,
                      active: _copied,
                      onTap: () => _copyCode(example.code),
                    ),
                  ],
                ),
                if (_previewOpen) ...[
                  const SizedBox(height: 10),
                  _buildPreviewStatus(isAr),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildPreviewStatus(bool isAr) {
    if (_previewBusy) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 6),
        child: LinearProgressIndicator(
          color: RecitationEditorColors.accent,
          backgroundColor: RecitationEditorColors.background,
        ),
      );
    }
    final res = _previewResult;
    if (res == null) return const SizedBox.shrink();
    final ok = res.valid && res.errors.isEmpty;
    final borderColor = ok ? RecitationEditorColors.accent : RecitationEditorColors.error;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: borderColor.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: borderColor.withValues(alpha: 0.65)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              if (ok) ...[
                const MihrabSvgIcon(
                  innerSvg: _kCheckSvg,
                  size: 15,
                  color: RecitationEditorColors.accent,
                  strokeWidth: 2,
                ),
                const SizedBox(width: 5),
              ],
              Expanded(
                child: Text(
                  ok
                      ? (isAr ? 'يناسب وردك الحالي:' : 'Fits your current Wird:')
                      : (isAr ? 'لا يناسب وردك الحالي:' : 'Does not fit your current Wird:'),
                  style: TextStyle(
                    fontFamily: kFontUi,
                    color: borderColor,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
          if (!ok) ...[
            const SizedBox(height: 4),
            for (final err in res.errors)
              Text(
                err.toString(),
                textDirection: TextDirection.ltr,
                style: const TextStyle(
                  fontFamily: 'monospace',
                  color: RecitationEditorColors.ink,
                  fontSize: 11.5,
                ),
              ),
          ],
        ],
      ),
    );
  }

  Widget _buildFooter(bool isAr) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: const BoxDecoration(
        border: Border(top: BorderSide(color: RecitationEditorColors.line)),
      ),
      child: Row(
        children: [
          _guideActionButton(
            label: isAr ? 'كل الأقسام' : 'All topics',
            iconSvg: _kHomeSvg,
            onTap: () => _selectTopic(-1),
          ),
          const Spacer(),
          if (_topicIndex > 0)
            _guideActionButton(
              label: isAr ? 'السابق' : 'Previous',
              onTap: () => _selectTopic(_topicIndex - 1),
            ),
          if (_topicIndex > 0 && _topicIndex + 1 < kRecitationGuideTopics.length)
            const SizedBox(width: 6),
          if (_topicIndex + 1 < kRecitationGuideTopics.length)
            _guideActionButton(
              label: isAr ? 'التالي' : 'Next',
              primary: true,
              onTap: () => _selectTopic(_topicIndex + 1),
            ),
        ],
      ),
    );
  }

  Widget _guideActionButton({
    required String label,
    String? iconSvg,
    bool primary = false,
    bool active = false,
    required VoidCallback onTap,
  }) {
    final bg = primary ? RecitationEditorColors.accent : Colors.transparent;
    final fg = primary
        ? RecitationEditorColors.paper
        : active
            ? RecitationEditorColors.accent
            : RecitationEditorColors.ink;
    final border = primary || active
        ? RecitationEditorColors.accent
        : RecitationEditorColors.line;
    return Material(
      color: bg,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(8),
        side: BorderSide(color: border),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (iconSvg != null) ...[
                MihrabSvgIcon(innerSvg: iconSvg, size: 14, color: fg, strokeWidth: 1.8),
                const SizedBox(width: 5),
              ],
              Text(
                label,
                style: TextStyle(
                  fontFamily: kFontUi,
                  color: fg,
                  fontSize: 12,
                  fontWeight: primary ? FontWeight.w700 : FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

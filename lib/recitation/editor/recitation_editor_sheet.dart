// Recitation Editor sheet with «المحرر | نبرة» tabs, line-numbered syntax-highlighted DSL editor,
// live dsl_compile diagnostics, Apply/Clear/Font/Presets toolbar, collapsible Examples drawer,
// and full Command Guide modal.
//
// Ported from mihrab-phone/src/ui/recitation.js (lines ~300-420, ~2070-2211, ~3815-4750)
// and mihrab-phone/src/ui/recitation.css.
import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/mihrab_core.dart';
import '../../i18n.dart';
import '../../nabra/contracts.dart';
import '../../theme.dart';
import '../../widgets/svg_canvas.dart';
import 'dsl_highlighter.dart';
import 'editor_guide_data.dart';
import 'editor_guide_sheet.dart';

/// Compiler callback signature matching `dsl_compile` in `contracts.dart`.
typedef DslCompiler = Future<DslCompileResult> Function(String source);

/// Default compiler backed by `MihrabCore.instance.call({'action': 'dsl_compile', ...})`.
DslCompiler defaultDslCompiler(Map<String, dynamic>? scope) {
  return (String source) async {
    try {
      final data = MihrabCore.instance.call({
        'action': 'dsl_compile',
        'request': <String, Object?>{
          'source': source,
          'scope': ?scope,
        },
      });
      if (data is Map) {
        return DslCompileResult.fromJson(Map<String, dynamic>.from(data));
      }
      return const DslCompileResult(valid: true);
    } on MihrabCoreException catch (e) {
      return DslCompileResult(
        valid: false,
        errors: [
          DslDiagnostic(line: 1, column: 1, code: 'core_error', message: e.message),
        ],
      );
    } catch (e) {
      return DslCompileResult(
        valid: false,
        errors: [
          DslDiagnostic(line: 1, column: 1, code: 'compile_error', message: '$e'),
        ],
      );
    }
  };
}

enum RecitationSheetTab { editor, nabra }

class RecitationPreset {
  const RecitationPreset({required this.name, required this.code});
  final String name;
  final String code;
}

// Exact SVGs from mihrab-phone/src/ui/recitation.js.
const _kPlaySvg = '<path d="m8 5 12 7-12 7z" fill="currentColor"/>';
const _kCodeTabSvg = '<path d="m8 8-4 4 4 4m8-8 4 4-4 4m-2.5-11-3 14"/>';
const _kNabraEmblemSvg =
    '<line x1="7" y1="20.5" x2="17" y2="20.5" stroke-width="1.6"/>'
    '<path d="M3.5 20.5H5.5V12.5C5.5 8 8.2 4.6 12 2.8C15.8 4.6 18.5 8 18.5 12.5V20.5H20.5" stroke-width="1.8"/>'
    '<path d="M8 20.5V13.8C8 10.8 9.6 8.5 12 7.2C14.4 8.5 16 10.8 16 13.8V20.5" stroke-width="1.7"/>'
    '<line x1="10.2" y1="14.5" x2="10.2" y2="18.2" stroke-width="1.5"/>'
    '<line x1="12" y1="12.6" x2="12" y2="18.2" stroke-width="1.5"/>'
    '<line x1="13.8" y1="14.5" x2="13.8" y2="18.2" stroke-width="1.5"/>';
const _kFontSmallerSvg = '<path d="m3 17 5-10 5 10m-8-3h6m4-2h6"/>';
const _kFontLargerSvg = '<path d="m3 17 5-10 5 10m-8-3h6m4-2h6m-3-3v6"/>';
const _kTrashSvg = '<path d="M4 7h16M9 7V4h6v3m3 0-1 13H7L6 7m4 3v7m4-7v7"/>';
const _kSaveSvg = '<path d="M5 4h12l3 3v13H4V4zm3 0v6h8V4M8 20v-6h8v6"/>';
const _kFolderSvg = '<path d="M3 7a2 2 0 0 1 2-2h4l2 2h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>';
const _kExamplesSvg = '<path d="M12 3l2.2 5.2L20 9l-4.4 3.8L17 19l-5-3-5 3 1.4-6.2L4 9l5.8-.8z"/>';

/// Recitation editor & Nabra tabbed sheet matching Capacitor's `.recitation-editor`.
///
/// Pass [nabraTab] to plug in G4/D4's Nabra chat widget. Pass [compile] to inject
/// a custom or mock DSL compiler (defaults to [defaultDslCompiler] via `MihrabCore`).
class RecitationEditorSheet extends StatefulWidget {
  const RecitationEditorSheet({
    super.key,
    this.initialSource = '',
    this.scope,
    this.compile,
    this.onApply,
    this.onClose,
    this.onSourceChanged,
    this.nabraTab,
    this.initialTab = RecitationSheetTab.editor,
    this.initialExamplesOpen = false,
    this.initialPresets = const [],
    this.onPresetsChanged,
    this.validationDebounce = const Duration(seconds: 2),
    this.hasNabraUpdate = false,
  });

  final String initialSource;
  final Map<String, dynamic>? scope;
  final DslCompiler? compile;
  final void Function(String source, DslCompileResult result)? onApply;
  final VoidCallback? onClose;
  final ValueChanged<String>? onSourceChanged;
  final Widget? nabraTab;
  final RecitationSheetTab initialTab;
  final bool initialExamplesOpen;
  final List<RecitationPreset> initialPresets;
  final ValueChanged<List<RecitationPreset>>? onPresetsChanged;
  final Duration validationDebounce;
  final bool hasNabraUpdate;

  @override
  State<RecitationEditorSheet> createState() => RecitationEditorSheetState();
}

class RecitationEditorSheetState extends State<RecitationEditorSheet> {
  late final DslCodeEditingController _controller;
  final ScrollController _codeScroll = ScrollController();
  final ScrollController _gutterScroll = ScrollController();
  final FocusNode _focusNode = FocusNode();

  late RecitationSheetTab _activeTab = widget.initialTab;
  late bool _examplesOpen = widget.initialExamplesOpen;
  late List<RecitationPreset> _presets = List<RecitationPreset>.of(widget.initialPresets);
  late bool _hasUpdateDot = widget.hasNabraUpdate;

  double _codeSize = 15.0;
  Timer? _debounce;
  int _compileEpoch = 0;
  bool _compiling = false;
  DslCompileResult? _compileResult;
  String? _statusNote;
  String _completionSuffix = '';

  DslCompiler get _effectiveCompiler => widget.compile ?? defaultDslCompiler(widget.scope);

  /// Current DSL text in the editor (for D3/D4 integration).
  String get source => _controller.text;

  /// Replaces editor text programmatically (e.g., from Nabra's "Use code in editor").
  void setSource(String code, {bool validateNow = true, bool switchToEditor = false}) {
    _debounce?.cancel();
    _controller.value = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
    if (switchToEditor) {
      setState(() {
        _activeTab = RecitationSheetTab.editor;
        _hasUpdateDot = false;
      });
    } else if (_activeTab == RecitationSheetTab.nabra) {
      setState(() => _hasUpdateDot = true);
    }
    widget.onSourceChanged?.call(code);
    if (validateNow) {
      _runCompile(code);
    }
  }

  @override
  void initState() {
    super.initState();
    _controller = DslCodeEditingController(text: widget.initialSource);
    _controller.addListener(_onControllerChanged);
    _codeScroll.addListener(_syncGutterScroll);
    _focusNode.addListener(() => setState(() {}));
    if (widget.initialSource.trim().isNotEmpty) {
      _runCompile(widget.initialSource);
    }
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.removeListener(_onControllerChanged);
    _controller.dispose();
    _codeScroll.removeListener(_syncGutterScroll);
    _codeScroll.dispose();
    _gutterScroll.dispose();
    _focusNode.dispose();
    super.dispose();
  }

  void _syncGutterScroll() {
    if (_gutterScroll.hasClients && _codeScroll.hasClients) {
      final target = _codeScroll.offset.clamp(
        0.0,
        _gutterScroll.position.maxScrollExtent,
      );
      if ((_gutterScroll.offset - target).abs() > 0.5) {
        _gutterScroll.jumpTo(target);
      }
    }
  }

  void _onControllerChanged() {
    final text = _controller.text;
    final sel = _controller.selection;
    final suffix = (sel.isValid && sel.isCollapsed && _focusNode.hasFocus)
        ? dslCompletionFor(text, sel.baseOffset)
        : '';
    if (suffix != _completionSuffix) {
      setState(() => _completionSuffix = suffix);
    }
  }

  void _onTextEdited(String value) {
    _statusNote = null;
    widget.onSourceChanged?.call(value);
    _debounce?.cancel();
    if (value.trim().isEmpty) {
      _compileEpoch++;
      _controller.errors = const [];
      setState(() {
        _compiling = false;
        _compileResult = null;
      });
      return;
    }
    if (widget.validationDebounce == Duration.zero) {
      _runCompile(value);
    } else {
      _debounce = Timer(widget.validationDebounce, () => _runCompile(value));
    }
  }

  Future<DslCompileResult?> _runCompile(String source) async {
    final trimmed = source.trim();
    if (trimmed.isEmpty) {
      _controller.errors = const [];
      if (mounted) {
        setState(() {
          _compiling = false;
          _compileResult = null;
        });
      }
      return null;
    }
    final epoch = ++_compileEpoch;
    if (mounted) {
      setState(() => _compiling = true);
    }
    final result = await _effectiveCompiler(source);
    if (!mounted || epoch != _compileEpoch) return null;
    _controller.errors = result.errors;
    setState(() {
      _compiling = false;
      _compileResult = result;
    });
    return result;
  }

  Future<void> _handleApply() async {
    _debounce?.cancel();
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    final res = await _runCompile(text);
    if (res == null || !res.valid || res.errors.isNotEmpty) return;
    widget.onApply?.call(text, res);
  }

  void _handleClear() {
    _debounce?.cancel();
    _compileEpoch++;
    _controller.clear();
    _controller.errors = const [];
    widget.onSourceChanged?.call('');
    setState(() {
      _compiling = false;
      _compileResult = null;
      _statusNote = null;
      _completionSuffix = '';
    });
  }

  void _resizeCode(double delta) {
    setState(() {
      _codeSize = (_codeSize + delta).clamp(12.0, 24.0);
    });
  }

  void _acceptCompletion() {
    if (_completionSuffix.isEmpty) return;
    final sel = _controller.selection;
    if (!sel.isValid || !sel.isCollapsed) return;
    final text = _controller.text;
    final offset = sel.baseOffset;
    final next = text.substring(0, offset) + _completionSuffix + text.substring(offset);
    final newOffset = offset + _completionSuffix.length;
    _controller.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: newOffset),
    );
    setState(() => _completionSuffix = '');
    _onTextEdited(next);
  }

  void _insertExample(String code, {bool isAr = true}) {
    _debounce?.cancel();
    _controller.value = TextEditingValue(
      text: code,
      selection: TextSelection.collapsed(offset: code.length),
    );
    widget.onSourceChanged?.call(code);
    setState(() {
      _statusNote = isAr
          ? 'أُدرج المثال في المحرر دون تشغيله.'
          : 'Example inserted without running it.';
    });
    _runCompile(code);
  }

  Future<void> _openGuide() async {
    final isAr = _isAr(context);
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => Dialog(
        backgroundColor: Colors.transparent,
        insetPadding: const EdgeInsets.all(12),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 680, maxHeight: 680),
          child: RecitationGuideSheet(
            compile: _effectiveCompiler,
            onInsertCode: (code) => _insertExample(code, isAr: isAr),
          ),
        ),
      ),
    );
  }

  Future<void> _openSavePresetDialog() async {
    final text = _controller.text;
    if (text.trim().isEmpty) return;
    final res = await _runCompile(text);
    if (!mounted || res == null || !res.valid || res.errors.isNotEmpty) return;

    final isAr = _isAr(context);
    final nameController = TextEditingController();
    final savedName = await showDialog<String>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) {
          final trimmed = nameController.text.trim();
          final exists = _presets.any((p) => p.name == trimmed);
          return Dialog(
            backgroundColor: RecitationEditorColors.paper,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(16),
              side: const BorderSide(color: RecitationEditorColors.line),
            ),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Directionality(
                textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      isAr ? 'حفظ القالب' : 'Save preset',
                      style: const TextStyle(
                        fontFamily: kFontUi,
                        color: RecitationEditorColors.ink,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 10),
                    Text(
                      isAr ? 'اسم القالب' : 'Preset name',
                      style: const TextStyle(
                        fontFamily: kFontUi,
                        color: RecitationEditorColors.muted,
                        fontSize: 12.5,
                      ),
                    ),
                    const SizedBox(height: 6),
                    TextField(
                      controller: nameController,
                      autofocus: true,
                      onChanged: (_) => setDialogState(() {}),
                      style: const TextStyle(
                        fontFamily: kFontUi,
                        color: RecitationEditorColors.ink,
                        fontSize: 14,
                      ),
                      decoration: InputDecoration(
                        filled: true,
                        fillColor: RecitationEditorColors.background,
                        contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: RecitationEditorColors.line),
                        ),
                        enabledBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: RecitationEditorColors.line),
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(10),
                          borderSide: const BorderSide(color: RecitationEditorColors.accent),
                        ),
                      ),
                    ),
                    if (exists) ...[
                      const SizedBox(height: 6),
                      Text(
                        isAr
                            ? 'يوجد قالب بهذا الاسم وسيُستبدل.'
                            : 'A preset with this name exists and will be replaced.',
                        style: const TextStyle(
                          fontFamily: kFontUi,
                          color: RecitationEditorColors.warning,
                          fontSize: 12,
                        ),
                      ),
                    ],
                    const SizedBox(height: 14),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.end,
                      children: [
                        TextButton(
                          onPressed: () => Navigator.of(ctx).pop(),
                          child: Text(
                            isAr ? 'إلغاء' : 'Cancel',
                            style: const TextStyle(
                              fontFamily: kFontUi,
                              color: RecitationEditorColors.muted,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          onPressed: trimmed.isEmpty ? null : () => Navigator.of(ctx).pop(trimmed),
                          style: FilledButton.styleFrom(
                            backgroundColor: RecitationEditorColors.accent,
                            foregroundColor: RecitationEditorColors.paper,
                          ),
                          child: Text(
                            isAr ? 'حفظ' : 'Save',
                            style: const TextStyle(
                              fontFamily: kFontUi,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
    nameController.dispose();
    if (savedName == null || !mounted) return;
    final next = [
      ..._presets.where((p) => p.name != savedName),
      RecitationPreset(name: savedName, code: text),
    ];
    setState(() => _presets = next);
    widget.onPresetsChanged?.call(next);
  }

  Future<void> _openPresetsSheet() async {
    final isAr = _isAr(context);
    await showDialog<void>(
      context: context,
      builder: (dialogCtx) => StatefulBuilder(
        builder: (ctx, setDialogState) => Dialog(
          backgroundColor: RecitationEditorColors.paper,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
            side: const BorderSide(color: RecitationEditorColors.line),
          ),
          child: Directionality(
            textDirection: isAr ? TextDirection.rtl : TextDirection.ltr,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 360, maxHeight: 420),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            isAr ? 'قوالبي' : 'My presets',
                            style: const TextStyle(
                              fontFamily: kFontUi,
                              color: RecitationEditorColors.muted,
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          visualDensity: VisualDensity.compact,
                          onPressed: () => Navigator.of(ctx).pop(),
                          icon: const Icon(Icons.close, size: 18, color: RecitationEditorColors.muted),
                        ),
                      ],
                    ),
                    if (_presets.isEmpty)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
                        child: Text(
                          isAr
                              ? 'لا توجد قوالب بعد. اكتب الأوامر ثم احفظها بزر الحفظ لتعود إليها بنقرة.'
                              : 'No presets yet. Write commands, then save them to reuse with one click.',
                          style: const TextStyle(
                            fontFamily: kFontUi,
                            color: RecitationEditorColors.muted,
                            fontSize: 12.5,
                            height: 1.5,
                          ),
                        ),
                      )
                    else
                      Flexible(
                        child: ListView.separated(
                          shrinkWrap: true,
                          itemCount: _presets.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 4),
                          itemBuilder: (_, i) {
                            final preset = _presets[i];
                            final firstLine = preset.code
                                .split('\n')
                                .map((l) => l.trim())
                                .firstWhere((l) => l.isNotEmpty, orElse: () => '');
                            return Container(
                              decoration: BoxDecoration(
                                color: RecitationEditorColors.background,
                                borderRadius: BorderRadius.circular(10),
                              ),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: InkWell(
                                      borderRadius: BorderRadius.circular(10),
                                      onTap: () {
                                        Navigator.of(ctx).pop();
                                        setSource(preset.code, validateNow: true);
                                      },
                                      child: Padding(
                                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                        child: Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              preset.name,
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(
                                                fontFamily: kFontUi,
                                                color: RecitationEditorColors.ink,
                                                fontSize: 13,
                                                fontWeight: FontWeight.w600,
                                              ),
                                            ),
                                            if (firstLine.isNotEmpty)
                                              Text(
                                                firstLine,
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                textDirection: TextDirection.ltr,
                                                style: const TextStyle(
                                                  fontFamily: 'monospace',
                                                  color: Color(0xFFA7EFDA),
                                                  fontSize: 11.5,
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                  IconButton(
                                    tooltip: isAr ? 'حذف القالب' : 'Delete preset',
                                    onPressed: () {
                                      final next = [..._presets]..removeAt(i);
                                      setState(() => _presets = next);
                                      setDialogState(() {});
                                      widget.onPresetsChanged?.call(next);
                                    },
                                    icon: const MihrabSvgIcon(
                                      innerSvg: _kTrashSvg,
                                      size: 16,
                                      color: RecitationEditorColors.muted,
                                    ),
                                  ),
                                ],
                              ),
                            );
                          },
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  bool _isAr(BuildContext context) {
    final code = MihrabI18n.of(context).language.code;
    return code == 'ar' || code == 'ur';
  }

  @override
  Widget build(BuildContext context) {
    final i18n = MihrabI18n.of(context);
    final isAr = _isAr(context);
    final dir = i18n.textDirection;

    return Directionality(
      textDirection: dir,
      child: Material(
        color: RecitationEditorColors.paper,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(isAr),
              const SizedBox(height: 10.4),
              _buildPageTabs(isAr),
              const SizedBox(height: 10.4),
              Expanded(
                child: _activeTab == RecitationSheetTab.editor
                    ? _buildEditorPage(isAr)
                    : _buildNabraPage(isAr),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(bool isAr) {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  isAr ? 'أوامر التكرار' : 'Repeat rules',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontFamily: kFontUi,
                    color: RecitationEditorColors.ink,
                    fontSize: 16,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _headerButton(isAr ? 'الدليل' : 'Guide', '?', _openGuide),
            ],
          ),
        ),
        _headerButton(isAr ? 'إغلاق' : 'Close', '×', widget.onClose ?? () => Navigator.of(context).maybePop()),
      ],
    );
  }

  /// `.recitation-editor header button`: 32×32, paper background, 1px line border, radius .42rem.
  Widget _headerButton(String tip, String glyph, VoidCallback onTap) => Tooltip(
        message: tip,
        child: Material(
          color: RecitationEditorColors.paper,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(6.72),
            side: const BorderSide(color: RecitationEditorColors.line),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: onTap,
            child: SizedBox(
              width: 32,
              height: 32,
              child: Center(
                child: Text(glyph, style: const TextStyle(fontFamily: kFontUi, color: RecitationEditorColors.ink, fontSize: 16, height: 1)),
              ),
            ),
          ),
        ),
      );

  /// Segmented 2-tab bar «المحرر | نبرة» matching `.recitation-editor-pages`.
  Widget _buildPageTabs(bool isAr) {
    Widget tab({
      required RecitationSheetTab id,
      required String label,
      required String iconSvg,
      bool showDot = false,
    }) {
      final selected = _activeTab == id;
      final fg = selected ? RecitationEditorColors.background : RecitationEditorColors.muted;
      return Expanded(
        child: Material(
          color: selected ? RecitationEditorColors.accent : Colors.transparent,
          borderRadius: BorderRadius.circular(9.6),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: () {
              setState(() {
                _activeTab = id;
                if (id == RecitationSheetTab.editor) _hasUpdateDot = false;
              });
            },
            child: Stack(
              alignment: Alignment.center,
              children: [
                SizedBox(
                  height: 38,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      MihrabSvgIcon(
                        innerSvg: iconSvg,
                        size: 20,
                        color: fg,
                        strokeWidth: 1.7,
                      ),
                      const SizedBox(width: 7.2),
                      Text(
                        label,
                        style: TextStyle(
                          fontFamily: kFontUi,
                          color: fg,
                          fontSize: 14.08,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (showDot && !selected)
                  PositionedDirectional(
                    top: 6,
                    end: 8,
                    child: Container(
                      width: 7,
                      height: 7,
                      decoration: const BoxDecoration(
                        shape: BoxShape.circle,
                        color: RecitationEditorColors.warning,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: RecitationEditorColors.background,
        borderRadius: BorderRadius.circular(13.6),
        border: Border.all(color: RecitationEditorColors.lineSubtle),
      ),
      child: Row(
        children: [
          tab(
            id: RecitationSheetTab.editor,
            label: isAr ? 'المحرر' : 'Editor',
            iconSvg: _kCodeTabSvg,
            showDot: _hasUpdateDot,
          ),
          const SizedBox(width: 4),
          tab(
            id: RecitationSheetTab.nabra,
            label: isAr ? 'نبرة' : 'Nabra',
            iconSvg: _kNabraEmblemSvg,
          ),
        ],
      ),
    );
  }

  Widget _buildNabraPage(bool isAr) {
    if (widget.nabraTab != null) return widget.nabraTab!;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const MihrabSvgIcon(
              innerSvg: _kNabraEmblemSvg,
              size: 48,
              color: RecitationEditorColors.accent,
              strokeWidth: 1.6,
            ),
            const SizedBox(height: 12),
            Text(
              isAr ? 'نبرة' : 'Nabra',
              style: const TextStyle(
                fontFamily: kFontUi,
                color: RecitationEditorColors.ink,
                fontSize: 16,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              isAr
                  ? 'مساعدك في الحفظ والمراجعة. صف المقطع والتكرارات بطريقتك.'
                  : 'Your memorization and revision assistant. Describe your passage and repeats in your own words.',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontFamily: kFontUi,
                color: RecitationEditorColors.muted,
                fontSize: 12.5,
                height: 1.55,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildEditorPage(bool isAr) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _buildCodeField(isAr)),
        _buildDiagnosticsSection(isAr),
        if (_examplesOpen) _buildExamplesDrawer(isAr),
        // .recitation-resize: an 11px strip with a 48×4 grip.
        const SizedBox(
          height: 21.4,
          child: Center(
            child: SizedBox(
              width: 48,
              height: 4,
              child: DecoratedBox(decoration: BoxDecoration(color: Color(0xFF4A5B72), borderRadius: BorderRadius.all(Radius.circular(16)))),
            ),
          ),
        ),
        _buildToolbar(isAr),
      ],
    );
  }

  Widget _buildCodeField(bool isAr) {
    final text = _controller.text;
    final lineCount = text.isEmpty ? 1 : text.split('\n').length;
    final errorLines = <int>{
      for (final e in _controller.errors)
        if (e.line > 0) e.line,
    };
    const lineHeight = 1.55; // 15px / 23.25px
    final codeStyle = TextStyle(
      fontFamily: 'monospace',
      fontSize: _codeSize,
      height: lineHeight,
      color: RecitationEditorColors.ink,
    );
    final focused = _focusNode.hasFocus;

    // .recitation-code (bg #0f1722, radius .7rem) > textarea (1px #40526d, radius .42rem, padding .6rem .6rem .6rem 3.2rem);
    // line numbers are pre > span::before: #6f7d92, right-aligned in 35px starting 4.8px from the left. The WebView's
    // focus ring on the textarea is the white border seen on the phone.
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Container(
        decoration: BoxDecoration(
          color: RecitationEditorColors.background,
          borderRadius: BorderRadius.circular(11.2),
        ),
        clipBehavior: Clip.antiAlias,
        foregroundDecoration: BoxDecoration(
          borderRadius: BorderRadius.circular(focused ? 11.2 : 6.72),
          border: Border.all(
            color: errorLines.isNotEmpty
                ? RecitationEditorColors.error.withValues(alpha: 0.7)
                : focused
                    ? RecitationEditorColors.ink
                    : RecitationEditorColors.line,
            width: focused ? 2 : 1,
          ),
        ),
        child: Stack(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 51.2,
                  child: SingleChildScrollView(
                    controller: _gutterScroll,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(4.8, 9.6, 11.2, 9.6),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (var i = 1; i <= lineCount; i++)
                          Text(
                            '$i',
                            style: TextStyle(
                              fontFamily: 'monospace',
                              fontSize: _codeSize,
                              height: lineHeight,
                              fontFeatures: const [FontFeature.tabularFigures()],
                              color: errorLines.contains(i) ? RecitationEditorColors.error : RecitationEditorColors.gutter,
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: TextField(
                    controller: _controller,
                    focusNode: _focusNode,
                    scrollController: _codeScroll,
                    maxLines: null,
                    expands: true,
                    textAlignVertical: TextAlignVertical.top,
                    keyboardType: TextInputType.multiline,
                    textDirection: TextDirection.ltr,
                    autocorrect: false,
                    enableSuggestions: false,
                    cursorColor: RecitationEditorColors.ink,
                    style: codeStyle,
                    onChanged: _onTextEdited,
                    decoration: const InputDecoration(
                      filled: false,
                      isCollapsed: true,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      contentPadding: EdgeInsets.fromLTRB(0, 9.6, 9.6, 9.6),
                    ),
                  ),
                ),
              ],
            ),
            if (_completionSuffix.isNotEmpty)
              Positioned(
                right: 8,
                bottom: 8,
                child: Material(
                  color: RecitationEditorColors.paper,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: RecitationEditorColors.line),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: _acceptCompletion,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                      child: Text(
                        '⇥ ${_completionSuffix.trim()}',
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 12,
                          color: RecitationEditorColors.muted,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// `.recitation-editor > output`: the error messages (or, without errors, the warnings), one per line, in the
  /// accent color at .82rem; nothing at all when there is nothing to say (checkEditor).
  Widget _buildDiagnosticsSection(bool isAr) {
    final res = _compileResult;
    if (res == null || _controller.text.trim().isEmpty) return const SizedBox.shrink();
    final warnings = [for (final w in (res.raw['warnings'] as List? ?? const [])) if (w is Map) '${w['message'] ?? ''}'];
    final lines = res.errors.isNotEmpty ? [for (final e in res.errors) e.message] : warnings;
    if (lines.isEmpty) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(top: 10.4),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .06),
        child: SingleChildScrollView(
          child: Directionality(
            textDirection: TextDirection.ltr,
            child: Text(lines.join(String.fromCharCode(10)),
                style: const TextStyle(fontFamily: kFontUi, color: RecitationEditorColors.accent, fontSize: 13.12, height: 1.45)),
          ),
        ),
      ),
    );
  }

  Widget _buildExamplesDrawer(bool isAr) {
    return Container(
      margin: const EdgeInsets.only(top: 8),
      padding: const EdgeInsets.all(10),
      constraints: const BoxConstraints(maxHeight: 190),
      decoration: BoxDecoration(
        color: RecitationEditorColors.surfaceElevated,
        borderRadius: BorderRadius.circular(11),
        border: Border.all(color: RecitationEditorColors.line),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const MihrabSvgIcon(
                innerSvg: _kExamplesSvg,
                size: 15,
                color: RecitationEditorColors.accent,
                strokeWidth: 1.8,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  isAr ? 'أمثلة جاهزة' : 'Ready examples',
                  style: const TextStyle(
                    fontFamily: kFontUi,
                    color: RecitationEditorColors.ink,
                    fontSize: 12.5,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              InkWell(
                borderRadius: BorderRadius.circular(6),
                onTap: _openGuide,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  child: Text(
                    isAr ? 'الدليل الكامل' : 'Full guide',
                    style: const TextStyle(
                      fontFamily: kFontUi,
                      color: RecitationEditorColors.accent,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Flexible(
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: kQuickDslExamples.length,
              separatorBuilder: (_, _) => const SizedBox(height: 6),
              itemBuilder: (context, index) {
                final ex = kQuickDslExamples[index];
                return Material(
                  color: RecitationEditorColors.background,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                    side: const BorderSide(color: RecitationEditorColors.lineSubtle),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    onTap: () => _insertExample(ex.code, isAr: isAr),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  ex.label(isAr),
                                  style: const TextStyle(
                                    fontFamily: kFontUi,
                                    color: RecitationEditorColors.ink,
                                    fontSize: 12,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              Text(
                                isAr ? 'جرّب' : 'Use',
                                style: const TextStyle(
                                  fontFamily: kFontUi,
                                  color: RecitationEditorColors.accent,
                                  fontSize: 11,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          Directionality(
                            textDirection: TextDirection.ltr,
                            child: Text.rich(
                              buildDslHighlightedSpan(
                                ex.code.split('\n').first,
                                baseStyle: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 11.5,
                                  color: RecitationEditorColors.ink,
                                ),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  /// Toolbar matching `.recitation-editor-actions` (run/apply, font A-/A+, clear/save, examples, presets).
  /// `.recitation-editor-actions`: run (44×44 accent), [A− A+], [clear save], spacer, «قوالبي» (folder · count · chevron).
  /// Border-top 1px line, padding-top .6rem, gap .35rem on phones (≤420px).
  Widget _buildToolbar(bool isAr) {
    Widget group(List<Widget> children) => Container(
          padding: const EdgeInsets.all(2.4),
          decoration: BoxDecoration(
            color: RecitationEditorColors.background,
            borderRadius: BorderRadius.circular(11.2),
            border: Border.all(color: RecitationEditorColors.line),
          ),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 1.6, children: children),
        );

    Widget iconBtn(String svg, String tooltip, VoidCallback onTap) => Tooltip(
          message: tooltip,
          child: InkWell(
            borderRadius: BorderRadius.circular(8.8),
            onTap: onTap,
            child: SizedBox(
              width: 36.8,
              height: 36.8,
              child: Center(child: MihrabSvgIcon(innerSvg: svg, size: 21, color: RecitationEditorColors.ink, strokeWidth: 1.7)),
            ),
          ),
        );

    final narrow = MediaQuery.sizeOf(context).width <= 420;
    return Container(
      padding: const EdgeInsets.only(top: 9.6),
      decoration: const BoxDecoration(border: Border(top: BorderSide(color: RecitationEditorColors.line))),
      child: Row(
        spacing: narrow ? 5.6 : 8,
        children: [
          Tooltip(
            message: isAr ? 'تطبيق وتشغيل' : 'Apply & Play',
            child: Material(
              color: RecitationEditorColors.accent,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _controller.text.trim().isEmpty ? null : _handleApply,
                child: const SizedBox(
                  width: 44,
                  height: 44,
                  child: Center(child: MihrabSvgIcon(innerSvg: _kPlaySvg, size: 21, color: RecitationEditorColors.paper, strokeWidth: 1.7)),
                ),
              ),
            ),
          ),
          group([
            iconBtn(_kFontSmallerSvg, isAr ? 'تصغير الخط' : 'Smaller text', () => _resizeCode(-1)),
            iconBtn(_kFontLargerSvg, isAr ? 'تكبير الخط' : 'Larger text', () => _resizeCode(1)),
          ]),
          group([
            iconBtn(_kTrashSvg, isAr ? 'مسح الأوامر' : 'Clear commands', _handleClear),
            iconBtn(_kSaveSvg, isAr ? 'حفظ القالب' : 'Save preset', _openSavePresetDialog),
          ]),
          const Spacer(),
          Tooltip(
            message: isAr ? 'قوالبي' : 'My presets',
            child: Material(
              color: RecitationEditorColors.background,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(11.2),
                side: const BorderSide(color: RecitationEditorColors.line),
              ),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: _openPresetsSheet,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 41.6),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4.8),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      spacing: 7.2,
                      children: [
                        const MihrabSvgIcon(innerSvg: _kFolderSvg, size: 21, color: RecitationEditorColors.accent, strokeWidth: 1.7),
                        if (!narrow)
                          Text(isAr ? 'قوالبي' : 'My presets',
                              style: const TextStyle(fontFamily: kFontUi, color: RecitationEditorColors.ink, fontSize: 16, fontWeight: FontWeight.w600)),
                        Container(
                          constraints: const BoxConstraints(minWidth: 22.4),
                          padding: const EdgeInsets.symmetric(horizontal: 6.4),
                          decoration: BoxDecoration(
                            color: RecitationEditorColors.accent.withValues(alpha: 0.2),
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Text('${_presets.length}',
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontFamily: kFontUi,
                                color: RecitationEditorColors.accent,
                                fontSize: 12.48,
                                fontWeight: FontWeight.w600,
                                fontFeatures: [FontFeature.tabularFigures()],
                              )),
                        ),
                        const MihrabSvgIcon(innerSvg: '<path d="m7 14 5-5 5 5"/>', size: 16, color: RecitationEditorColors.muted, strokeWidth: 1.7),
                      ],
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
}

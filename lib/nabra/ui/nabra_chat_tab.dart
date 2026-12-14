// Nabra Chat Tab UI widget (G4).
// Ported from mihrab-phone/src/ui/recitation.js & recitation.css (.recitation-assistant).
// Uses MihrabPalette (lib/theme.dart), MihrabI18n (lib/i18n.dart), and contracts.dart only.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/net_guard.dart';
import '../../i18n.dart';
import '../../theme.dart';
import '../../widgets/svg_canvas.dart';
import 'nabra_chat_controller.dart';
import 'nabra_emblem.dart';
import 'nabra_prayer.dart';

/// The «نبرة» chat tab hosted inside the Recitation Editor sheet (G3/D4).
class NabraChatTab extends StatefulWidget {
  const NabraChatTab({
    super.key,
    required this.controller,
    this.onTryInEditor,
    this.onApplyCode,
    this.onOpenSettings,
    this.getEditorSource,
  });

  final NabraChatController controller;

  /// Optional widget-level overrides/hooks for G3/D4 integration.
  final FutureOr<bool> Function(String code)? onTryInEditor;
  final FutureOr<bool> Function(String code)? onApplyCode;
  final VoidCallback? onOpenSettings;
  final String Function()? getEditorSource;

  @override
  State<NabraChatTab> createState() => _NabraChatTabState();
}

class _NabraChatTabState extends State<NabraChatTab> with SingleTickerProviderStateMixin {
  final TextEditingController _inputController = TextEditingController();
  final ScrollController _scrollController = ScrollController();
  final FocusNode _inputFocus = FocusNode();

  bool _commandMenuOpen = false;
  int _lastEntryCount = 0;

  // ---- writing phase (recitation.js revealAssistantReply) ----
  final Map<String, _Reveal> _reveals = {};
  final Set<String> _seen = {};
  late final Ticker _revealTicker = createTicker((_) {
    if (!mounted) return;
    final now = DateTime.now();
    _reveals.removeWhere((_, r) => r.doneAt(now).add(const Duration(milliseconds: 1200)).isBefore(now));
    if (_reveals.isEmpty) _revealTicker.stop();
    setState(() {});
    if (_scrollController.hasClients) {
      final p = _scrollController.position;
      if (p.maxScrollExtent - p.pixels < 160) _scrollController.jumpTo(p.maxScrollExtent);
    }
  });
  bool _entering = true;

  NabraChatController get _ctrl => widget.controller;

  @override
  void initState() {
    super.initState();
    _ctrl.addListener(_onControllerChanged);
    _inputController.addListener(_onInputChanged);
    _lastEntryCount = _ctrl.entries.length;
    _markSeen();
    // startAssistantEntrance: the welcome emblem draws itself in after 200 ms
    Future.delayed(const Duration(milliseconds: 200), () {
      if (mounted) setState(() => _entering = true);
    });
  }

  void _markSeen() {
    for (final e in _ctrl.entries) {
      if (e.text.isNotEmpty) _seen.add(e.id);
    }
  }

  void _startReveals() {
    final reduced = MediaQuery.maybeDisableAnimationsOf(context) ?? false;
    for (final e in _ctrl.entries) {
      if (e.role != NabraEntryRole.assistant || e.text.isEmpty || !_seen.add(e.id)) continue;
      if (reduced) continue;
      final prose = e.code != null ? _stripFencedCode(e.text, e.code!) : e.text;
      _reveals[e.id] = _Reveal(prose, e.code ?? '', '${e.text.length}');
    }
    if (_reveals.isNotEmpty && !_revealTicker.isActive) _revealTicker.start();
  }

  @override
  void didUpdateWidget(covariant NabraChatTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.controller != widget.controller) {
      oldWidget.controller.removeListener(_onControllerChanged);
      widget.controller.addListener(_onControllerChanged);
      _lastEntryCount = widget.controller.entries.length;
    }
  }

  @override
  void dispose() {
    NetGuard.instance.useStyle(NetFeature.nabra, null);
    _ctrl.removeListener(_onControllerChanged);
    _revealTicker.dispose();
    _inputController.removeListener(_onInputChanged);
    _inputController.dispose();
    _scrollController.dispose();
    _inputFocus.dispose();
    super.dispose();
  }

  void _onControllerChanged() {
    if (!mounted) return;
    final count = _ctrl.entries.length;
    if (_ctrl.entries.isEmpty) {
      _reveals.clear();
      _seen.clear();
    }
    _startReveals();
    setState(() {});
    if (count > _lastEntryCount) {
      _lastEntryCount = count;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (_scrollController.hasClients) {
          _scrollController.jumpTo(_scrollController.position.maxScrollExtent);
        }
      });
    } else {
      _lastEntryCount = count;
    }
  }

  void _onInputChanged() {
    final val = _inputController.text;
    if (val == '/' && !_commandMenuOpen) {
      setState(() => _commandMenuOpen = true);
    } else if (!val.startsWith('/') && _commandMenuOpen) {
      setState(() => _commandMenuOpen = false);
    } else {
      setState(() {});
    }
  }

  Future<void> _submit([String? overrideText]) async {
    final text = (overrideText ?? _inputController.text).trim();
    if (text.isEmpty || _ctrl.busy) return;
    setState(() => _commandMenuOpen = false);
    _inputController.clear();
    await _ctrl.sendMessage(text);
  }

  void _selectSlashCommand(NabraSlashCommand cmd) {
    setState(() => _commandMenuOpen = false);
    if (cmd.arg.isEmpty) {
      _submit(cmd.name);
      return;
    }
    final next = '${cmd.name}${cmd.arg}';
    _inputController.value = TextEditingValue(
      text: next,
      selection: TextSelection.collapsed(offset: next.length),
    );
    _inputFocus.requestFocus();
  }

  Future<void> _handleApplyCode(NabraChatEntry entry) async {
    final code = entry.code;
    if (code == null || code.isEmpty) return;
    if (widget.onApplyCode != null) {
      final ok = await widget.onApplyCode!(code);
      if (ok) {
        await _ctrl.applyEntryCode(entry.id);
      }
    } else {
      await _ctrl.applyEntryCode(entry.id);
    }
  }

  VoidCallback? get _settingsCallback =>
      widget.onOpenSettings ?? _ctrl.onOpenSettings;

  @override
  Widget build(BuildContext context) {
    final palette = _navy(MihrabPalette.of(context));
    final i18n = MihrabI18n.of(context);
    // Nabra's data plan question takes the editor's navy, not the page behind it.
    NetGuard.instance.useStyle(NetFeature.nabra, NetDialogStyle.of(palette));
    final lang = i18n.language.code;
    if (_ctrl.uiLanguage != lang) {
      _ctrl.uiLanguage = lang;
    }
    final isAr = lang == 'ar';
    final textDir = i18n.textDirection;

    return Directionality(
      textDirection: textDir,
      child: Container(
        color: palette.bgPrimary,
        padding: EdgeInsets.zero,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildHeader(palette, isAr),
            const SizedBox(height: 9.6),
            Expanded(
              child: _ctrl.entries.isEmpty
                  ? _buildEmptyState(palette, isAr)
                  : _buildMessageList(palette, isAr, textDir),
            ),
            if (_commandMenuOpen) ...[
              const SizedBox(height: 6),
              _buildCommandMenu(palette, lang),
            ],
            const SizedBox(height: 9.6),
            _buildComposer(palette, isAr),
            if (_ctrl.notice != null && _ctrl.notice!.isNotEmpty) ...[
              const SizedBox(height: 6),
              _buildNotice(palette, _ctrl.notice!),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildHeader(MihrabPalette palette, bool isAr) {
    final (stateLabel, dotColor, textColor) = _statusPresentation(palette, isAr);
    return SizedBox(
      height: 36,
      child: Row(
        children: [
          const NabraEmblem(size: 36),
          const SizedBox(width: 7.2),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 7.2,
              children: [
                Text(isAr ? 'نبرة' : 'Nabra',
                    style: const TextStyle(fontFamily: kFontUi, fontSize: 14.88, height: 1.2, fontWeight: FontWeight.w700, color: Color(0xFFE9F0FA))),
                Text(isAr ? 'مساعدك في الحفظ والمراجعة' : 'Your memorization and revision assistant',
                    style: const TextStyle(fontFamily: kFontUi, fontSize: 10.88, height: 1.2, color: Color(0xFFA9BBD2))),
              ],
            ),
          ),
          const SizedBox(width: 7.2),
          Container(
            width: 12,
            height: 12,
            alignment: Alignment.center,
            decoration: BoxDecoration(shape: BoxShape.circle, color: dotColor.withValues(alpha: 0.22)),
            child: Container(width: 6, height: 6, decoration: BoxDecoration(color: dotColor, shape: BoxShape.circle)),
          ),
          const SizedBox(width: 5.6),
          Text(stateLabel, style: TextStyle(fontFamily: kFontUi, fontSize: 11.2, color: textColor)),
          if (_settingsCallback != null) ...[
            const SizedBox(width: 7.2),
            _HeaderIconButton(
              key: const Key('nabra_settings_btn'),
              svg: _kGearSvg,
              size: 32,
              iconSize: 21,
              radius: 6.72,
              fill: const Color(0xFF182230),
              iconColor: const Color(0xFFE9F0FA),
              tooltip: isAr ? 'إعدادات المساعد' : 'Assistant settings',
              onPressed: _settingsCallback!,
            ),
          ],
          const SizedBox(width: 7.2),
          _HeaderIconButton(
            key: const Key('nabra_new_btn'),
            svg: _kNewChatSvg,
            size: 30,
            iconSize: 17,
            radius: 9.6,
            fill: Colors.transparent,
            iconColor: const Color(0xFFA9BBD2),
            tooltip: isAr ? 'محادثة جديدة' : 'New conversation',
            onPressed: () => _ctrl.newConversation(),
          ),
        ],
      ),
    );
  }

  static const _kGearSvg = '<path d="m10 3-.6 2.5-2 .9-2.3-.8-2 3.5 1.8 1.7v2.4L3.1 15l2 3.5 2.3-.8 2 .9.6 2.4h4l.6-2.4 2-.9 2.3.8 2-3.5-1.8-1.8v-2.4l1.8-1.7-2-3.5-2.3.8-2-.9L14 3z"/><circle cx="12" cy="12" r="3"/>';
  static const _kNewChatSvg = '<path d="M20 11.5a8 8 0 0 1-11.6 7.1L4 20l1.4-4.3A8 8 0 1 1 20 11.5z"/><path d="M12 8v7M8.5 11.5h7"/>';

  /// Capacitor's assistant panel is fixed navy whatever the app theme.
  static MihrabPalette _navy(MihrabPalette p) => p.copyWith(
        isDark: true,
        bgPrimary: const Color(0xFF182230),
        bgSecondary: const Color(0xFF0F1722),
        bgSurface: const Color(0xFF1D2A3B),
        bgSurfaceElevated: const Color(0xFF22324A),
        textPrimary: const Color(0xFFE9F0FA),
        textSecondary: const Color(0xFFA9BBD2),
        accentPrimary: const Color(0xFF4FB38A),
        accentSecondary: const Color(0xFF7FD8AB),
        accentDeep: const Color(0xFF285D50),
        accentGlow: const Color(0x334FB38A),
        onAccent: const Color(0xFF10231D),
        borderSubtle: const Color(0xFF40526D),
        borderStrong: const Color(0xFF40526D),
      );

  (String, Color, Color) _statusPresentation(MihrabPalette palette, bool isAr) {
    if (_ctrl.busy) {
      return (
        isAr ? 'جارٍ تجهيز الرد…' : 'Preparing a reply…',
        palette.accentPrimary,
        palette.accentPrimary,
      );
    }
    if (_ctrl.modelConnected) {
      final name = _ctrl.displayProviderLabel;
      final label = _ctrl.isExternalProvider
          ? (isAr ? 'خارجي · $name · متصل' : 'External · $name · connected')
          : (isAr ? 'محلي · جاهز' : 'Local · ready');
      return (label, const Color(0xFF3FB27F), const Color(0xFF86D4AD));
    }
    return (
      isAr ? 'قيد التطوير' : 'In development',
      const Color(0xFFE0A23A),
      const Color(0xFFE9C475),
    );
  }

  Widget _buildEmptyState(MihrabPalette palette, bool isAr) {
    const icons = {'memorize': _kBookSvg, 'review': _kReviewSvg, 'prayer': _kSunSvg, 'capabilities': _kHelpSvg};
    final actions = [for (final (k, label) in _ctrl.quickActions) (k, label, icons[k]!)];
    return SingleChildScrollView(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9.6),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          NabraEmblem(
            size: 110,
            mode: _entering ? NabraEmblemMode.entering : NabraEmblemMode.still,
            onDone: () => mounted ? setState(() => _entering = false) : null,
          ),
          const SizedBox(height: 5.6),
          Text(isAr ? 'كيف تريد أن تستمع؟' : 'How would you like to listen?',
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: kFontUi, fontSize: 15.2, fontWeight: FontWeight.w700, color: Color(0xFFE9F0FA))),
          const SizedBox(height: 5.6),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 205),
            child: Text(
              isAr
                  ? 'المساعد الذكي «نبرة» قيد التطوير وسيُوفَّر لاحقاً بإذن الله. لا تزال المحادثة متاحة عبر الأوامر المباشرة، أو بربط نموذج ذكاء اصطناعي خاص بك من إعدادات المساعد.'
                  : 'The smart assistant «Nabra» is in development and will be available later, God willing. Chat still works through direct commands, or by linking your own AI model from the assistant settings.',
              textAlign: TextAlign.center,
              style: const TextStyle(fontFamily: kFontUi, fontSize: 12.96, height: 1.7, color: Color(0xFFA9BBD2)),
            ),
          ),
          const SizedBox(height: 5.6),
          for (final (i, (action, label, svg)) in actions.indexed) ...[
            if (i > 0) const SizedBox(height: 8),
            Material(
              color: const Color(0x124FB38A),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: Color(0x474FB38A))),
              child: InkWell(
                borderRadius: BorderRadius.circular(12),
                onTap: () => _ctrl.runQuickAction(action),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(minHeight: 44),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    child: Row(children: [
                      MihrabSvgIcon(innerSvg: svg, size: 18, color: const Color(0xFF4FB38A), strokeWidth: 1.7),
                      const SizedBox(width: 9),
                      Expanded(child: Text(label, textAlign: TextAlign.start, style: const TextStyle(fontFamily: kFontUi, fontSize: 13.76, color: Color(0xFFE9F0FA)))),
                    ]),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  static const _kBookSvg = '<path d="M5 4.5A1.5 1.5 0 0 1 6.5 3H18v15H6.5A1.5 1.5 0 0 0 5 19.5z"/><path d="M5 19.5A1.5 1.5 0 0 0 6.5 21H18v-3"/><path d="M9 7.5h5M9 11h3"/>';
  static const _kReviewSvg = '<path d="M20 11a8 8 0 1 0-2.3 5.7"/><path d="M20 5v6h-6"/><path d="M12 8v4l2.5 1.5"/>';
  static const _kSunSvg = '<path d="M12 3v2M5.6 5.6 7 7M3 12h2M19 12h2M17 7l1.4-1.4"/><path d="M7 16a5 5 0 0 1 10 0"/><path d="M3 20h18"/>';
  static const _kHelpSvg = '<circle cx="12" cy="12" r="9"/><path d="M9.6 9.3a2.5 2.5 0 1 1 3.4 2.3c-.7.3-1 .8-1 1.5v.4"/><path d="M12 17h.01"/>';

  Widget _buildMessageList(
    MihrabPalette palette,
    bool isAr,
    TextDirection uiDir,
  ) {
    return ListView.separated(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(1.6, 4, 1.6, 9.6),
      itemCount: _ctrl.entries.length + (_ctrl.busy || _ctrl.previewing ? 1 : 0),
      separatorBuilder: (_, _) => const SizedBox(height: 11.2),
      itemBuilder: (context, index) {
        if (index >= _ctrl.entries.length) {
          return _buildGeneratingIndicator(palette, isAr);
        }
        final entry = _ctrl.entries[index];
        switch (entry.role) {
          case NabraEntryRole.user:
            return _buildUserBubble(entry, palette, isAr, uiDir);
          case NabraEntryRole.assistant:
            return _buildAssistantBubble(entry, palette, isAr, uiDir);
          case NabraEntryRole.error:
            return _buildErrorRow(entry, palette, isAr);
        }
      },
    );
  }

  Widget _buildUserBubble(NabraChatEntry entry, MihrabPalette palette, bool isAr, TextDirection uiDir) {
    // .recitation-assistant-message-user: blue bubble on the physical right (margin-left:auto), 90% max.
    return _EnterUp(
      key: ValueKey('u${entry.id}'),
      duration: const Duration(milliseconds: 180),
      dy: 6,
      child: Align(
        alignment: Alignment.centerRight,
        child: FractionallySizedBox(
          widthFactor: .9,
          alignment: Alignment.centerRight,
          child: Align(
            alignment: Alignment.centerRight,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.end,
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 13.6, vertical: 10.4),
                  decoration: const BoxDecoration(
                    color: Color(0xFF234B7D),
                    borderRadius: BorderRadius.only(topLeft: Radius.circular(16), topRight: Radius.circular(16), bottomRight: Radius.circular(4.8), bottomLeft: Radius.circular(16)),
                    boxShadow: [BoxShadow(color: Color(0x10000000), blurRadius: 8, offset: Offset(0, 2))],
                  ),
                  child: Text(entry.text,
                      textDirection: bidiDirectionFor(entry.text, uiDir),
                      style: const TextStyle(fontFamily: kFontUi, fontSize: 14.08, height: 1.75, color: Color(0xFFEDF4FF))),
                ),
                if (entry.stopped)
                  Padding(
                    padding: const EdgeInsets.only(top: 3),
                    child: Text(isAr ? 'أُوقف الرد' : 'Reply stopped', style: const TextStyle(fontFamily: kFontUi, fontSize: 11, color: Color(0xFF8FA6BF))),
                  ),
                _IconAction(svg: _kCopySvg, tooltip: isAr ? 'نسخ' : 'Copy', onTap: () => Clipboard.setData(ClipboardData(text: entry.text))),
              ],
            ),
          ),
        ),
      ),
    );
  }

  static const _kCopySvg = '<rect x="8" y="8" width="12" height="12" rx="2.5"/><path d="M16 8V6a2 2 0 0 0-2-2H6a2 2 0 0 0-2 2v8a2 2 0 0 0 2 2h2"/>';
  static const _kApplySvg = '<path d="M8 8 4 12l4 4m8-8 4 4-4 4"/><path d="M12 5v9m-3-3 3 3 3-3" stroke-width="1.9"/>';
  static const _kDoneSvg = '<path d="m5 12.5 4.5 4.5L19 7.5"/>';

  Widget _buildAssistantBubble(NabraChatEntry entry, MihrabPalette palette, bool isAr, TextDirection uiDir) {
    // .recitation-assistant-message-model: no card; emblem heading, body, then actions.
    final prose = entry.code != null ? _stripFencedCode(entry.text, entry.code!) : entry.text;
    final reveal = _reveals[entry.id];
    final now = DateTime.now();
    final revealing = reveal != null && !reveal.finished(now);
    final settling = reveal != null && !revealing;
    var shownProse = prose;
    String? shownCode = entry.code;
    if (revealing) {
      final v = reveal.visible(now);
      shownProse = prose.substring(0, math.min(v, prose.length));
      final c = v - prose.length;
      shownCode = entry.code == null || c <= 0 ? null : entry.code!.substring(0, math.min(c, entry.code!.length));
    }
    final dir = bidiDirectionFor(entry.text, uiDir);
    return Padding(
      padding: const EdgeInsets.fromLTRB(7.2, 5.6, 7.2, 3.2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 4.8),
            child: Row(children: [
              NabraEmblem(
                key: ValueKey('e${entry.id}'),
                size: 34,
                mode: revealing ? NabraEmblemMode.streaming : (settling ? NabraEmblemMode.settling : NabraEmblemMode.still),
              ),
              if (entry.seconds != null) ...[
                const SizedBox(width: 8.8),
                Text(isAr ? 'مدة الاستجابة: ${_fmt1(entry.seconds!)} ث' : 'Response time: ${_fmt1(entry.seconds!)}s',
                    style: const TextStyle(fontFamily: kFontUi, fontSize: 10.9, color: Color(0xFF9FB7C9))),
              ],
            ]),
          ),
          if (shownProse.isNotEmpty) _MarkdownProse(text: shownProse, palette: palette, uiDir: dir),
          if (shownCode != null && shownCode.isNotEmpty) _buildCodeApplyCard(entry, palette, isAr, shownCode: shownCode, actions: !revealing),
          if (entry.prayer != null && !revealing)
            _EnterUp(key: ValueKey('p${entry.id}'), dy: 3, child: NabraPrayerCard(data: entry.prayer!, lang: isAr ? 'ar' : _ctrl.uiLanguage, refresh: _ctrl.getPrayerDay)),
          if (!revealing && entry.suggestions.isNotEmpty)
            _EnterUp(
              key: ValueKey('s${entry.id}'),
              dy: 3,
              duration: const Duration(milliseconds: 300),
              child: Padding(
                padding: const EdgeInsets.only(top: 6.4),
                child: Wrap(spacing: 6.4, runSpacing: 6.4, children: [
                  for (final sg in entry.suggestions) _SuggestionChip(label: sg.label, palette: palette, onTap: () => _ctrl.selectSuggestion(sg)),
                ]),
              ),
            ),
          if (!revealing)
            _EnterUp(
              key: ValueKey('a${entry.id}'),
              dy: 3,
              duration: const Duration(milliseconds: 300),
              child: Align(
                alignment: AlignmentDirectional.centerStart,
                child: _IconAction(svg: _kCopySvg, tooltip: isAr ? 'نسخ الرد' : 'Copy reply', onTap: () => Clipboard.setData(ClipboardData(text: entry.text))),
              ),
            ),
        ],
      ),
    );
  }

  static String _fmt1(double v) {
    final r = (v * 10).round() / 10;
    return r == r.roundToDouble() ? '${r.toInt()}' : r.toStringAsFixed(1);
  }

  Widget _buildCodeApplyCard(NabraChatEntry entry, MihrabPalette palette, bool isAr, {String? shownCode, bool actions = true}) {
    // .recitation-assistant-code (+ .has-apply): caption bar with icon actions, LTR code.
    final code = shownCode ?? entry.code!;
    return Container(
      key: Key('nabra_code_card_${entry.id}'),
      margin: const EdgeInsets.symmetric(vertical: 8.8),
      decoration: BoxDecoration(
        color: const Color(0xFF0E1825),
        borderRadius: BorderRadius.circular(11.2),
        border: Border.all(color: const Color(0xFF2F6A57)),
        boxShadow: const [BoxShadow(color: Color(0x223B9377), spreadRadius: -1, blurRadius: 0)],
      ),
      clipBehavior: Clip.antiAlias,
      child: Directionality(
        textDirection: TextDirection.ltr,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.fromLTRB(11.2, 3.2, 4.8, 3.2),
            decoration: const BoxDecoration(color: Color(0xFF132133), border: Border(bottom: BorderSide(color: Color(0xFF22324A)))),
            child: Row(children: [
              const Text('DSL', style: TextStyle(fontFamily: 'monospace', fontSize: 10.6, fontWeight: FontWeight.w600, letterSpacing: .64, color: Color(0xFF7F95AE))),
              const Spacer(),
              Visibility(
                visible: actions,
                maintainSize: true,
                maintainAnimation: true,
                maintainState: true,
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  _IconAction(svg: _kCopySvg, tooltip: isAr ? 'نسخ الكود' : 'Copy code', onTap: () => Clipboard.setData(ClipboardData(text: entry.code!))),
                  const SizedBox(width: 3.2),
                  _IconAction(
                    key: Key('nabra_apply_${entry.id}'),
                    svg: entry.applied ? _kDoneSvg : _kApplySvg,
                    tooltip: entry.applied ? (isAr ? 'نُقل الكود إلى المحرر' : 'Moved to the editor') : (isAr ? 'انقل الكود إلى المحرر' : 'Move code to the editor'),
                    apply: !entry.applied,
                    done: entry.applied,
                    onTap: entry.applied ? null : () => _handleApplyCode(entry),
                  ),
                ]),
              ),
            ]),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 12.8, vertical: 10.4),
            child: Text(code, style: const TextStyle(fontFamily: 'monospace', fontSize: 13.1, height: 1.65, color: Color(0xFFD9F2E6))),
          ),
        ]),
      ),
    );
  }

  Widget _buildErrorRow(NabraChatEntry entry, MihrabPalette palette, bool isAr) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: const Color(0x733A1F26),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF6B3A44)),
      ),
      child: Row(children: [
        const MihrabSvgIcon(innerSvg: '<circle cx="12" cy="12" r="9"/><path d="M12 7.5v5.5m0 3.2v.1"/>', size: 18, color: Color(0xFFFF9FAE), strokeWidth: 1.7),
        const SizedBox(width: 8),
        Expanded(child: Text(entry.text, style: const TextStyle(fontFamily: kFontUi, fontSize: 13, color: Color(0xFFF3D9DE)))),
        if (entry.retryText != null) ...[
          const SizedBox(width: 8),
          InkWell(
            borderRadius: BorderRadius.circular(999),
            onTap: () => _ctrl.retryErrorEntry(entry.id),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(borderRadius: BorderRadius.circular(999), border: Border.all(color: const Color(0xFF8A4A56))),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const MihrabSvgIcon(innerSvg: '<path d="M20 11a8 8 0 1 0-2.3 5.7M20 5v6h-6"/>', size: 14, color: Color(0xFFFFD5DC), strokeWidth: 1.7),
                const SizedBox(width: 4),
                Text(isAr ? 'إعادة المحاولة' : 'Try again', style: const TextStyle(fontFamily: kFontUi, fontSize: 12, color: Color(0xFFFFD5DC))),
              ]),
            ),
          ),
        ],
      ]),
    );
  }

  Widget _buildGeneratingIndicator(MihrabPalette palette, bool isAr) {
    // .recitation-assistant-response-preview: the 7-second preparation choreography.
    final text = _ctrl.busy
        ? (isAr ? 'جارٍ تجهيز الرد…' : 'Preparing a reply…')
        : (isAr ? 'معاينة الحركة — النموذج غير متصل بعد' : 'Animation preview — model not connected yet');
    return Row(children: [
      const NabraEmblem(size: 34, mode: NabraEmblemMode.generating),
      const SizedBox(width: 10.4),
      Flexible(child: Text(text, style: const TextStyle(fontFamily: kFontUi, fontSize: 12, color: Color(0xFFA9BBD2)))),
    ]);
  }

  /// Capacitor's «+» menu: the 8 nabraCommands (/help and /clear still work when typed).
  static final _menuCommands = [for (final c in kNabraSlashCommands) if (c.name != '/help' && c.name != '/clear') c];

  Widget _buildCommandMenu(MihrabPalette palette, String lang) {
    return Container(
      key: const Key('nabra_command_menu'),
      constraints: const BoxConstraints(maxHeight: 288),
      decoration: BoxDecoration(
        color: const Color(0xFF141E2B),
        borderRadius: BorderRadius.circular(12.8),
        border: Border.all(color: const Color(0xFF40526D)),
        boxShadow: const [BoxShadow(color: Color(0x77000000), blurRadius: 28, offset: Offset(0, 10))],
      ),
      child: ListView.separated(
        shrinkWrap: true,
        padding: const EdgeInsets.all(5.6),
        itemCount: _menuCommands.length,
        separatorBuilder: (_, _) => const SizedBox(height: 1.6),
        itemBuilder: (context, index) {
          final cmd = _menuCommands[index];
          return Material(
            color: Colors.transparent,
            child: InkWell(
              borderRadius: BorderRadius.circular(8),
              hoverColor: const Color(0xFF22324A),
              highlightColor: const Color(0xFF22324A),
              splashColor: Colors.transparent,
              onTap: () => _selectSlashCommand(cmd),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8.8, vertical: 7.2),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(cmd.name,
                        textDirection: TextDirection.ltr,
                        style: const TextStyle(fontFamily: 'monospace', fontSize: 13.1, color: Color(0xFF8CDCC2))),
                    const SizedBox(width: 9.6),
                    Expanded(
                      child: Text(cmd.descriptionFor(lang),
                          style: const TextStyle(fontFamily: kFontUi, fontSize: 13.1, color: Color(0xFFB7C3D3))),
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

  Widget _buildComposer(MihrabPalette palette, bool isAr) {
    final hasText = _inputController.text.trim().isNotEmpty;
    final enabled = _ctrl.busy || hasText;
    return Container(
      padding: const EdgeInsets.all(6.4),
      decoration: BoxDecoration(
        color: const Color(0xFF0F1722),
        borderRadius: BorderRadius.circular(13.6),
        border: Border.all(color: const Color(0xFF40526D)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          _HeaderIconButton(
            key: const Key('nabra_commands_btn'),
            svg: _commandMenuOpen ? '<path d="M6 6l12 12M18 6 6 18"/>' : '<path d="M12 5v14M5 12h14"/>',
            size: 32,
            iconSize: 16,
            radius: 6.72,
            fill: const Color(0xFF182230),
            iconColor: const Color(0xFFE9F0FA),
            tooltip: isAr ? 'الأوامر' : 'Commands',
            onPressed: () => setState(() => _commandMenuOpen = !_commandMenuOpen),
          ),
          const SizedBox(width: 6.4),
          Expanded(
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 48, maxHeight: 104),
              child: Align(
                alignment: AlignmentDirectional.topStart,
                heightFactor: 1,
                child: TextField(
                  key: const Key('nabra_input'),
                  controller: _inputController,
                  focusNode: _inputFocus,
                  minLines: 1,
                  maxLines: 4,
                  textInputAction: TextInputAction.send,
                  onSubmitted: (_) => _submit(),
                  cursorColor: const Color(0xFF8CDCC2),
                  style: const TextStyle(fontFamily: kFontUi, fontSize: 14.08, height: 22.5 / 14.08, color: Color(0xFFE9F0FA)),
                  decoration: InputDecoration(
                    isDense: true,
                    filled: false,
                    border: InputBorder.none,
                    enabledBorder: InputBorder.none,
                    focusedBorder: InputBorder.none,
                    contentPadding: const EdgeInsets.symmetric(horizontal: 6.4, vertical: 4.8),
                    hintText: isAr ? 'اكتب ما تريد سماعه…' : 'Describe what you want to hear…',
                    hintStyle: const TextStyle(fontFamily: kFontUi, fontSize: 14.08, color: Color(0xFF7F8FA6)),
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 6.4),
          Opacity(
            opacity: enabled ? 1 : 0.3,
            child: SizedBox(
              width: 34,
              height: 34,
              child: Material(
                color: const Color(0xFF8CDCC2),
                borderRadius: BorderRadius.circular(10.4),
                child: InkWell(
                  key: const Key('nabra_send_btn'),
                  borderRadius: BorderRadius.circular(10.4),
                  onTap: _ctrl.busy ? () => _ctrl.stopReply() : (hasText ? () => _submit() : null),
                  child: Center(
                    child: _ctrl.busy
                        ? Container(width: 11, height: 11, decoration: BoxDecoration(color: const Color(0xFF10231D), borderRadius: BorderRadius.circular(2)))
                        : const MihrabSvgIcon(innerSvg: '<path d="m12 19 0-14m-6 6 6-6 6 6"/>', size: 18, color: Color(0xFF10231D), strokeWidth: 2),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildNotice(MihrabPalette palette, String text) {
    return Text(
      text,
      style: TextStyle(
        fontFamily: kFontUi,
        fontSize: 12,
        height: 1.5,
        color: palette.textSecondary,
      ),
    );
  }

  static String _stripFencedCode(String markdown, String code) {
    final trimmedCode = code.trim();
    final replaced = markdown.replaceAllMapped(
      RegExp(r'```[^\n]*\n([\s\S]*?)```'),
      (m) => m.group(1)!.trim() == trimmedCode ? '' : m.group(0)!,
    );
    return replaced.replaceAll(RegExp(r'\n{3,}'), '\n\n').trim();
  }
}

class _HeaderIconButton extends StatelessWidget {
  const _HeaderIconButton({
    super.key,
    required this.svg,
    required this.size,
    required this.iconSize,
    required this.radius,
    required this.fill,
    required this.iconColor,
    required this.tooltip,
    required this.onPressed,
  });

  final String svg;
  final double size, iconSize, radius;
  final Color fill, iconColor;
  final String tooltip;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Material(
        color: fill,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(radius), side: const BorderSide(color: Color(0xFF40526D))),
        child: InkWell(
          borderRadius: BorderRadius.circular(radius),
          onTap: onPressed,
          child: SizedBox(
            width: size,
            height: size,
            child: Center(child: MihrabSvgIcon(innerSvg: svg, size: iconSize, color: iconColor, strokeWidth: 1.7)),
          ),
        ),
      ),
    );
  }
}

class _SuggestionChip extends StatelessWidget {
  const _SuggestionChip({required this.label, required this.palette, required this.onTap});

  final String label;
  final MihrabPalette palette;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    // .recitation-assistant-suggestions button
    return Material(
      color: Colors.transparent,
      shape: const StadiumBorder(side: BorderSide(color: Color(0xFF456576))),
      child: InkWell(
        customBorder: const StadiumBorder(),
        highlightColor: const Color(0xFF294840),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10.4, vertical: 4.8),
          child: Text(label, style: const TextStyle(fontFamily: kFontUi, fontSize: 12.8, color: Color(0xFFC6E6DC))),
        ),
      ),
    );
  }
}

/// .recitation-assistant-icon-button (28px, 16px glyph); [apply] = the green gradient transfer button.
class _IconAction extends StatelessWidget {
  const _IconAction({super.key, required this.svg, required this.tooltip, this.onTap, this.apply = false, this.done = false});
  final String svg, tooltip;
  final VoidCallback? onTap;
  final bool apply, done;

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip,
      child: Container(
        width: 28,
        height: 28,
        decoration: apply
            ? BoxDecoration(
                gradient: const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0xFF2A5C4C), Color(0xFF214A3E)]),
                borderRadius: BorderRadius.circular(8.8),
                border: Border.all(color: const Color(0x663B9377)),
                boxShadow: const [BoxShadow(color: Color(0x33000000), blurRadius: 6, offset: Offset(0, 2))],
              )
            : null,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(8.8),
            onTap: onTap,
            child: Center(
              child: MihrabSvgIcon(
                innerSvg: svg,
                size: 16,
                color: done ? const Color(0xFF7FD8AB) : (apply ? const Color(0xFFDCF5E9) : const Color(0xFF8FA6BF)),
                strokeWidth: 1.7,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// nabraBlockIn / assistant-message-enter: fade + rise once when first built.
class _EnterUp extends StatelessWidget {
  const _EnterUp({super.key, required this.child, this.dy = 3, this.duration = const Duration(milliseconds: 280)});
  final Widget child;
  final double dy;
  final Duration duration;
  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(begin: 0, end: 1),
        duration: duration,
        curve: Curves.easeOut,
        builder: (_, v, c) => Opacity(opacity: v, child: Transform.translate(offset: Offset(0, dy * (1 - v)), child: c)),
        child: child,
      );
}

/// revealAssistantReply: the finished reply uncovered in irregular word packets (seeded, ~38 ms each,
/// at most ~3.2 s), then a 260 ms tail before the emblem settles.
class _Reveal {
  _Reveal(String prose, String code, String seedText) : started = DateTime.now() {
    var seed = (prose.length + code.length + seedText.length) % 97 + 11;
    double random() => (seed = (seed * 16807) % 2147483647) / 2147483647;
    final words = RegExp(r'\s*\S+\s*|\s+');
    var at = 0;
    for (final (text, inCode) in [(prose, false), (code, true)]) {
      final w = words.allMatches(text).map((m) => m[0]!).toList();
      for (var i = 0; i < w.length;) {
        final size = inCode ? 2 + (random() * 5).floor() : 1 + (random() * 3).floor();
        for (final x in w.skip(i).take(size)) {
          at += x.length;
        }
        ends.add(at);
        i += size;
      }
      at = prose.length; // code offsets continue after the prose
    }
    if (ends.isEmpty) return;
    final budget = math.min(3200.0, math.max(450.0, ends.length * 38.0)), unit = budget / ends.length;
    var clock = 0.0;
    for (var i = 0; i < ends.length; i++) {
      clock += unit * (.45 + random() * 1.1) + (random() < .06 ? unit * 3 : 0);
      schedule.add(clock);
    }
  }

  final DateTime started;
  final List<int> ends = [];
  final List<double> schedule = [];

  double _elapsed(DateTime now) => now.difference(started).inMicroseconds / 1000;
  int visible(DateTime now) {
    final e = _elapsed(now);
    var v = 0;
    for (var i = 0; i < schedule.length && schedule[i] <= e; i++) {
      v = ends[i];
    }
    return v;
  }

  DateTime doneAt(DateTime _) => started.add(Duration(milliseconds: (schedule.isEmpty ? 0 : schedule.last).round() + 260));
  bool finished(DateTime now) => !now.isBefore(doneAt(now));
}

/// Lightweight safe markdown renderer matching Capacitor's `renderMarkdown`
/// (headings, bullet lists, blockquotes, inline code, bold). Never evaluates HTML.
class _MarkdownProse extends StatelessWidget {
  const _MarkdownProse({
    required this.text,
    required this.palette,
    required this.uiDir,
  });

  final String text;
  final MihrabPalette palette;
  final TextDirection uiDir;

  @override
  Widget build(BuildContext context) {
    final lines = text.split('\n');
    final widgets = <Widget>[];
    final dir = bidiDirectionFor(text, uiDir);

    for (final raw in lines) {
      final line = raw.trimRight();
      if (line.trim().isEmpty) {
        widgets.add(const SizedBox(height: 4));
        continue;
      }
      final heading = RegExp(r'^(#{1,4})\s+(.+)$').firstMatch(line);
      if (heading != null) {
        final level = heading.group(1)!.length;
        widgets.add(Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 2),
          child: Text(
            heading.group(2)!,
            textDirection: dir,
            style: TextStyle(
              fontFamily: kFontUi,
              fontSize: level <= 2 ? 14.5 : 13.5,
              fontWeight: FontWeight.w700,
              color: palette.textPrimary,
            ),
          ),
        ));
        continue;
      }
      if (line.startsWith('> ')) {
        widgets.add(Container(
          margin: const EdgeInsets.symmetric(vertical: 3),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
          decoration: BoxDecoration(
            border: BorderDirectional(
              start: BorderSide(color: palette.accentPrimary, width: 3),
            ),
            color: palette.accentGlow.withValues(alpha: 0.1),
          ),
          child: _InlineMarkdownText(
            text: line.substring(2),
            palette: palette,
            dir: dir,
          ),
        ));
        continue;
      }
      final bullet = RegExp(r'^[-*+]\s+(.+)$').firstMatch(line.trimLeft());
      if (bullet != null) {
        widgets.add(Padding(
          padding: const EdgeInsets.symmetric(vertical: 2),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Container(
                  width: 5,
                  height: 5,
                  decoration: BoxDecoration(
                    color: palette.accentPrimary,
                    shape: BoxShape.circle,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _InlineMarkdownText(
                  text: bullet.group(1)!,
                  palette: palette,
                  dir: dir,
                ),
              ),
            ],
          ),
        ));
        continue;
      }
      widgets.add(Padding(
        padding: const EdgeInsets.symmetric(vertical: 2),
        child: _InlineMarkdownText(text: line, palette: palette, dir: dir),
      ));
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: widgets,
    );
  }
}

class _InlineMarkdownText extends StatelessWidget {
  const _InlineMarkdownText({
    required this.text,
    required this.palette,
    required this.dir,
  });

  final String text;
  final MihrabPalette palette;
  final TextDirection dir;

  static final RegExp _tokenRe = RegExp(r'`([^`\n]+)`|\*\*(.+?)\*\*');

  @override
  Widget build(BuildContext context) {
    // .recitation-assistant-message-model: .9rem / 1.8, #e0eaf6
    const baseStyle = TextStyle(fontFamily: kFontUi, fontSize: 14.4, height: 1.8, color: Color(0xFFE0EAF6));
    final spans = <InlineSpan>[];
    var cursor = 0;
    for (final m in _tokenRe.allMatches(text)) {
      if (m.start > cursor) {
        spans.add(TextSpan(text: text.substring(cursor, m.start)));
      }
      if (m.group(1) != null) {
        spans.add(WidgetSpan(
          alignment: PlaceholderAlignment.middle,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
            decoration: BoxDecoration(
              color: const Color(0xFF101B29),
              borderRadius: BorderRadius.circular(5),
              border: Border.all(color: const Color(0xFF2A3A50)),
            ),
            child: Text(
              m.group(1)!,
              textDirection: TextDirection.ltr,
              style: TextStyle(
                fontFamily: 'monospace',
                fontSize: 11.8,
                color: const Color(0xFFCFE9DF),
              ),
            ),
          ),
        ));
      } else if (m.group(2) != null) {
        spans.add(TextSpan(
          text: m.group(2)!,
          style: const TextStyle(fontWeight: FontWeight.w600, color: Color(0xFFF4F9FF)),
        ));
      }
      cursor = m.end;
    }
    if (cursor < text.length) {
      spans.add(TextSpan(text: text.substring(cursor)));
    }

    return RichText(
      textDirection: dir,
      text: TextSpan(style: baseStyle, children: spans),
    );
  }
}

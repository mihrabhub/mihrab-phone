// Unified custom dropdown matching Capacitor `.custom-select` & `.custom-select-menu`
// (`style.css` lines 3238-3323) AND the separate paper-palette variant for the Quran Reader
// (`quran-reader.css` lines 587-604).
// Renders an anchored floating popover directly below (or above) the trigger field — never a default Material menu.
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../perf/performance_mode.dart';
import '../screens/mushaf_reader_ui.dart';
import '../theme.dart';
import 'mihrab_icons.dart';
import 'svg_canvas.dart';

class MihrabSelectOption<T> {
  const MihrabSelectOption({
    required this.value,
    required this.label,
    this.subtitle,
  });

  final T value;
  final String label;
  final String? subtitle;
}

class _SelectPalette {
  const _SelectPalette({
    required this.triggerBg,
    required this.menuBg,
    required this.border,
    required this.openBorder,
    required this.text,
    required this.muted,
    required this.selectedBg,
    required this.selectedText,
  });

  final Color triggerBg;
  final Color menuBg;
  final Color border;
  final Color openBorder;
  final Color text;
  final Color muted;
  final Color selectedBg;
  final Color selectedText;

  factory _SelectPalette.app(MihrabPalette p) => _SelectPalette(
        triggerBg: p.bgPrimary.withValues(alpha: 0.72),
        menuBg: p.bgSecondary,
        border: p.borderSubtle,
        openBorder: p.accentPrimary,
        text: p.textPrimary,
        muted: p.textSecondary,
        selectedBg: p.accentPrimary.withValues(alpha: 0.16),
        selectedText: p.accentPrimary,
      );

  factory _SelectPalette.paper(MushafPaperPalette paper) => _SelectPalette(
        triggerBg: paper.paper,
        menuBg: paper.paper,
        border: paper.line,
        openBorder: paper.accent,
        text: paper.ink,
        muted: paper.muted,
        selectedBg: paper.selection,
        selectedText: paper.ink,
      );
}

/// Unified Mihrab app dropdown (`.custom-select` + `.custom-select-menu`).
class MihrabSelect<T> extends StatelessWidget {
  const MihrabSelect({
    super.key,
    required this.value,
    required this.options,
    required this.onChanged,
    this.placeholder = '',
    this.searchable = false,
    this.searchHint = '',
    this.enabled = true,
    this.compact = false,
  }) : paper = null;

  /// Paper-themed variant strictly for controls inside the Quran Mushaf Reader (`#quran-reader-dialog`).
  const MihrabSelect.paper({
    super.key,
    required MushafPaperPalette this.paper,
    required this.value,
    required this.options,
    required this.onChanged,
    this.placeholder = '',
    this.searchable = false,
    this.searchHint = '',
    this.enabled = true,
    this.compact = true,
  });

  final T? value;
  final List<MihrabSelectOption<T>> options;
  final ValueChanged<T>? onChanged;
  final String placeholder;
  final bool searchable;
  final String searchHint;
  final bool enabled;
  final bool compact;
  final MushafPaperPalette? paper;

  @override
  Widget build(BuildContext context) {
    final palette = paper != null
        ? _SelectPalette.paper(paper!)
        : _SelectPalette.app(MihrabPalette.of(context));
    return _MihrabSelectCore<T>(
      palette: palette,
      value: value,
      options: options,
      onChanged: onChanged,
      placeholder: placeholder,
      searchable: searchable,
      searchHint: searchHint,
      enabled: enabled,
      compact: compact,
    );
  }
}

class _MihrabSelectCore<T> extends StatefulWidget {
  const _MihrabSelectCore({
    required this.palette,
    required this.value,
    required this.options,
    required this.onChanged,
    required this.placeholder,
    required this.searchable,
    required this.searchHint,
    required this.enabled,
    required this.compact,
  });

  final _SelectPalette palette;
  final T? value;
  final List<MihrabSelectOption<T>> options;
  final ValueChanged<T>? onChanged;
  final String placeholder;
  final bool searchable;
  final String searchHint;
  final bool enabled;
  final bool compact;

  @override
  State<_MihrabSelectCore<T>> createState() => _MihrabSelectCoreState<T>();
}

class _MihrabSelectCoreState<T> extends State<_MihrabSelectCore<T>> {
  final LayerLink _link = LayerLink();
  final GlobalKey _triggerKey = GlobalKey();
  OverlayEntry? _overlay;
  bool _open = false;
  String _query = '';

  @override
  void dispose() {
    _close(notify: false);
    super.dispose();
  }

  void _close({bool notify = true}) {
    _overlay?.remove();
    _overlay = null;
    if (_open && notify && mounted) {
      setState(() {
        _open = false;
        _query = '';
      });
    } else {
      _open = false;
      _query = '';
    }
  }

  void _toggle() {
    if (!widget.enabled || widget.onChanged == null) return;
    if (_open) {
      _close();
      return;
    }
    final box = _triggerKey.currentContext?.findRenderObject() as RenderBox?;
    final overlayState = Overlay.maybeOf(context, rootOverlay: true);
    if (box == null || overlayState == null) return;

    final triggerSize = box.size;
    final triggerPos = box.localToGlobal(Offset.zero);
    final screen = MediaQuery.sizeOf(context);
    final spaceBelow = screen.height - (triggerPos.dy + triggerSize.height) - 16;
    final spaceAbove = triggerPos.dy - 16;
    final openUpward = spaceBelow < 200 && spaceAbove > spaceBelow;
    final maxMenuHeight = math.min(280.0, math.max(120.0, openUpward ? spaceAbove : spaceBelow));
    final dir = Directionality.of(context);
    final perf = MihrabPerfConfig.of(context);
    final pal = widget.palette;

    setState(() {
      _open = true;
      _query = '';
    });

    _overlay = OverlayEntry(
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setMenuState) {
          final q = _query.trim().toLowerCase();
          final filtered = q.isEmpty
              ? widget.options
              : widget.options
                  .where(
                    (o) =>
                        o.label.toLowerCase().contains(q) ||
                        (o.subtitle?.toLowerCase().contains(q) ?? false),
                  )
                  .toList();

          return Stack(
            children: [
              Positioned.fill(
                child: GestureDetector(
                  behavior: HitTestBehavior.translucent,
                  onTap: _close,
                ),
              ),
              CompositedTransformFollower(
                link: _link,
                showWhenUnlinked: false,
                targetAnchor: openUpward ? Alignment.topLeft : Alignment.bottomLeft,
                followerAnchor: openUpward ? Alignment.bottomLeft : Alignment.topLeft,
                offset: Offset(0, openUpward ? -6 : 6),
                child: Directionality(
                  textDirection: dir,
                  child: Material(
                    type: MaterialType.transparency,
                    child: Container(
                      width: math.max(triggerSize.width, 160),
                      constraints: BoxConstraints(maxHeight: maxMenuHeight),
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: pal.menuBg,
                        borderRadius: BorderRadius.circular(13),
                        border: Border.all(color: pal.border),
                        boxShadow: perf.enableShadows
                            ? const [
                                BoxShadow(
                                  color: Color(0x66000000),
                                  blurRadius: 28,
                                  offset: Offset(0, 12),
                                ),
                              ]
                            : null,
                      ),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (widget.searchable) ...[
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: TextField(
                                autofocus: false,
                                style: TextStyle(color: pal.text, fontSize: 13),
                                decoration: InputDecoration(
                                  isDense: true,
                                  hintText: widget.searchHint.isNotEmpty ? widget.searchHint : 'بحث…',
                                  hintStyle: TextStyle(color: pal.muted, fontSize: 12.5),
                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                  filled: true,
                                  fillColor: pal.triggerBg,
                                  enabledBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: pal.border),
                                  ),
                                  focusedBorder: OutlineInputBorder(
                                    borderRadius: BorderRadius.circular(8),
                                    borderSide: BorderSide(color: pal.openBorder),
                                  ),
                                ),
                                onChanged: (v) {
                                  _query = v;
                                  setMenuState(() {});
                                },
                              ),
                            ),
                          ],
                          Flexible(
                            child: filtered.isEmpty
                                ? Padding(
                                    padding: const EdgeInsets.all(12),
                                    child: Text(
                                      '—',
                                      textAlign: TextAlign.center,
                                      style: TextStyle(color: pal.muted, fontSize: 12.5),
                                    ),
                                  )
                                : ListView.builder(
                                    padding: EdgeInsets.zero,
                                    shrinkWrap: true,
                                    itemCount: filtered.length,
                                    itemBuilder: (_, i) {
                                      final opt = filtered[i];
                                      final selected = opt.value == widget.value;
                                      return Material(
                                        color: selected ? pal.selectedBg : Colors.transparent,
                                        borderRadius: BorderRadius.circular(8),
                                        clipBehavior: Clip.antiAlias,
                                        child: InkWell(
                                          onTap: () {
                                            _close();
                                            widget.onChanged?.call(opt.value);
                                          },
                                          child: Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                            child: Row(
                                              children: [
                                                Expanded(
                                                  child: Column(
                                                    crossAxisAlignment: CrossAxisAlignment.start,
                                                    children: [
                                                      Text(
                                                        opt.label,
                                                        style: TextStyle(
                                                          fontFamily: kFontUi,
                                                          color: selected ? pal.selectedText : pal.text,
                                                          fontSize: 13,
                                                          fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                                                        ),
                                                      ),
                                                      if (opt.subtitle != null && opt.subtitle!.isNotEmpty)
                                                        Text(
                                                          opt.subtitle!,
                                                          style: TextStyle(
                                                            color: pal.muted,
                                                            fontSize: 11,
                                                          ),
                                                        ),
                                                    ],
                                                  ),
                                                ),
                                                if (selected)
                                                  Padding(
                                                    padding: const EdgeInsetsDirectional.only(start: 6),
                                                    child: MihrabSvgIcon(
                                                      innerSvg: MihrabIcons.check,
                                                      size: 15,
                                                      color: pal.selectedText,
                                                      strokeWidth: 2.2,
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
                    ),
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );

    overlayState.insert(_overlay!);
  }

  @override
  Widget build(BuildContext context) {
    final pal = widget.palette;
    final selectedOpt = widget.options.cast<MihrabSelectOption<T>?>().firstWhere(
          (o) => o?.value == widget.value,
          orElse: () => null,
        );
    final label = selectedOpt?.label ?? widget.placeholder;

    return CompositedTransformTarget(
      link: _link,
      child: Opacity(
        opacity: widget.enabled ? 1.0 : 0.5,
        child: Material(
          key: _triggerKey,
          color: pal.triggerBg,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(widget.compact ? 11 : 12),
            side: BorderSide(
              color: _open ? pal.openBorder : pal.border,
              width: _open ? 1.4 : 1.0,
            ),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap: widget.enabled ? _toggle : null,
            child: ConstrainedBox(
              constraints: BoxConstraints(minHeight: widget.compact ? 38 : 44),
              child: Padding(
                padding: EdgeInsetsDirectional.fromSTEB(
                  widget.compact ? 11 : 13,
                  widget.compact ? 6 : 8,
                  6,
                  widget.compact ? 6 : 8,
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontFamily: kFontUi,
                          color: selectedOpt != null ? pal.text : pal.muted,
                          fontSize: widget.compact ? 13 : 13.5,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    Container(
                      width: 30,
                      height: 28,
                      decoration: BoxDecoration(
                        color: _open ? pal.selectedBg : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      alignment: Alignment.center,
                      child: Transform.rotate(
                        angle: _open ? math.pi : 0,
                        child: MihrabSvgIcon(
                          innerSvg: MihrabIcons.readerChevronDown,
                          size: 16,
                          color: _open ? pal.openBorder : pal.muted,
                          strokeWidth: 2.0,
                        ),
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
}

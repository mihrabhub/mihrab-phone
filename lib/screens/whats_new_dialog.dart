// What's New / Update Highlights dialog.
// Ready visual template fed with release highlights on version upgrades.
import 'package:material_ui/material_ui.dart';

import '../i18n.dart';
import '../perf/mihrab_motion.dart';
import '../theme.dart';
import '../widgets/mihrab_chrome.dart';

class UpdateHighlightItem {
  const UpdateHighlightItem({
    required this.title,
    this.details = '',
  });

  final String title;
  final String details;
}

/// Opens the What's New modal (`90-dialog-update-highlights.jpg`).
Future<void> showWhatsNewDialog(
  BuildContext context, {
  String? heading,
  required List<UpdateHighlightItem> items,
  VoidCallback? onContinue,
}) {
  return showDialog<void>(
    context: context,
    barrierColor: Colors.black.withValues(alpha: 0.7),
    builder: (_) => Dialog(
      backgroundColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: MihrabModalPop(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: WhatsNewDialog(
            heading: heading,
            items: items,
            onContinue: () {
              Navigator.pop(context);
              onContinue?.call();
            },
          ),
        ),
      ),
    ),
  );
}

class WhatsNewDialog extends StatefulWidget {
  const WhatsNewDialog({
    super.key,
    this.heading,
    required this.items,
    this.onContinue,
  });

  final String? heading;
  final List<UpdateHighlightItem> items;
  final VoidCallback? onContinue;

  @override
  State<WhatsNewDialog> createState() => _WhatsNewDialogState();
}

class _WhatsNewDialogState extends State<WhatsNewDialog> {
  final Set<int> _expanded = {};

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    final i18n = MihrabI18n.of(context);
    return Container(
      decoration: BoxDecoration(
        color: p.bgSecondary,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: p.borderSubtle),
        boxShadow: const [
          BoxShadow(color: Color(0x66000000), blurRadius: 28, offset: Offset(0, 12)),
        ],
      ),
      clipBehavior: Clip.antiAlias,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.heading ?? i18n.tr('ما الجديد في هذا التحديث؟', 'What’s new in this update?'),
              style: TextStyle(
                color: p.accentPrimary,
                fontSize: 18.5,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 10),
            Divider(height: 1, color: p.borderSubtle),
            const SizedBox(height: 12),
            for (var i = 0; i < widget.items.length; i++) ...[
              _HighlightRow(
                item: widget.items[i],
                expanded: _expanded.contains(i),
                onToggle: widget.items[i].details.isEmpty
                    ? null
                    : () => setState(() {
                          if (!_expanded.add(i)) _expanded.remove(i);
                        }),
              ),
              const SizedBox(height: 9),
            ],
            const SizedBox(height: 6),
            Align(
              alignment: AlignmentDirectional.centerEnd,
              child: SizedBox(
                width: 126,
                child: MihrabPrimaryButton(
                  label: i18n.tr('متابعة', 'Continue'),
                  height: 42,
                  radius: 14,
                  onPressed: widget.onContinue ?? () => Navigator.pop(context),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HighlightRow extends StatelessWidget {
  const _HighlightRow({
    required this.item,
    required this.expanded,
    this.onToggle,
  });

  final UpdateHighlightItem item;
  final bool expanded;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final p = MihrabPalette.of(context);
    return Material(
      color: p.bgPrimary.withValues(alpha: 0.45),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: p.borderSubtle),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    margin: const EdgeInsets.only(top: 7),
                    decoration: BoxDecoration(
                      color: p.accentPrimary,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      item.title,
                      style: TextStyle(
                        color: p.textPrimary,
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        height: 1.5,
                      ),
                    ),
                  ),
                  if (onToggle != null) ...[
                    const SizedBox(width: 6),
                    Icon(
                      expanded ? Icons.arrow_drop_up_rounded : Icons.arrow_drop_down_rounded,
                      size: 20,
                      color: p.textSecondary,
                    ),
                  ],
                ],
              ),
              if (expanded && item.details.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(
                  item.details,
                  style: TextStyle(color: p.textSecondary, fontSize: 12.5, height: 1.55),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

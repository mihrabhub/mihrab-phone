// Performance-tier-aware motion primitives porting Capacitor's CSS @keyframes:
// - gentle-scroll-entry / phone-settings-in (MihrabAnimatedEntry)
// - mihrab-modal-pop (MihrabModalPop)
// - hadith-reveal (MihrabReveal)
// - feed-refresh-spin (MihrabSpinIcon)
// Automatically disabled in Eco mode and softened in Balanced mode.
import 'package:material_ui/material_ui.dart';

import 'performance_mode.dart';

/// Ports `gentle-scroll-entry` / `phone-settings-in`: subtle fade + vertical slide on mount.
class MihrabAnimatedEntry extends StatefulWidget {
  const MihrabAnimatedEntry({
    super.key,
    required this.child,
    this.offsetY = 8,
    this.duration = const Duration(milliseconds: 220),
    this.delay = Duration.zero,
  });

  final Widget child;
  final double offsetY;
  final Duration duration;
  final Duration delay;

  @override
  State<MihrabAnimatedEntry> createState() => _MihrabAnimatedEntryState();
}

class _MihrabAnimatedEntryState extends State<MihrabAnimatedEntry>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final perf = MihrabPerfConfig.of(context);
    if (!perf.enableAnimations) {
      _ctrl.value = 1;
      return;
    }
    _ctrl.duration = perf.duration(widget.duration);
    if (widget.delay == Duration.zero) {
      _ctrl.forward();
    } else {
      Future<void>.delayed(perf.duration(widget.delay), () {
        if (mounted) _ctrl.forward();
      });
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final perf = MihrabPerfConfig.of(context);
    if (!perf.enableAnimations) return widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeOutCubic.transform(_ctrl.value);
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, widget.offsetY * (1 - t)),
            child: child,
          ),
        );
      },
    );
  }
}

/// Ports `mihrab-modal-pop`: crisp scale (0.96 -> 1.0) + fade for dialogs and sheets.
class MihrabModalPop extends StatefulWidget {
  const MihrabModalPop({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 200),
  });

  final Widget child;
  final Duration duration;

  @override
  State<MihrabModalPop> createState() => _MihrabModalPopState();
}

class _MihrabModalPopState extends State<MihrabModalPop>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(vsync: this, duration: widget.duration);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final perf = MihrabPerfConfig.of(context);
    if (!perf.enableAnimations) {
      _ctrl.value = 1;
    } else {
      _ctrl.duration = perf.duration(widget.duration);
      _ctrl.forward();
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final perf = MihrabPerfConfig.of(context);
    if (!perf.enableAnimations) return widget.child;
    return AnimatedBuilder(
      animation: _ctrl,
      child: widget.child,
      builder: (context, child) {
        final t = Curves.easeOutBack.transform(_ctrl.value).clamp(0.0, 1.02);
        return Opacity(
          opacity: _ctrl.value.clamp(0.0, 1.0),
          child: Transform.scale(
            scale: 0.96 + 0.04 * t,
            child: child,
          ),
        );
      },
    );
  }
}

/// Ports `hadith-reveal`: smooth height + opacity expansion (instant in Eco mode).
class MihrabReveal extends StatelessWidget {
  const MihrabReveal({
    super.key,
    required this.expanded,
    required this.child,
  });

  final bool expanded;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final perf = MihrabPerfConfig.of(context);
    if (!perf.enableAnimations) {
      return expanded ? child : const SizedBox.shrink();
    }
    return AnimatedCrossFade(
      firstChild: const SizedBox.shrink(),
      secondChild: child,
      crossFadeState: expanded ? CrossFadeState.showSecond : CrossFadeState.showFirst,
      duration: perf.duration(const Duration(milliseconds: 220)),
      sizeCurve: Curves.easeOutCubic,
      firstCurve: Curves.easeOut,
      secondCurve: Curves.easeOut,
    );
  }
}

/// Ports `feed-refresh-spin`: continuous rotation when busy (static in Eco mode).
class MihrabSpinIcon extends StatefulWidget {
  const MihrabSpinIcon({
    super.key,
    required this.spinning,
    required this.child,
  });

  final bool spinning;
  final Widget child;

  @override
  State<MihrabSpinIcon> createState() => _MihrabSpinIconState();
}

class _MihrabSpinIconState extends State<MihrabSpinIcon>
    with SingleTickerProviderStateMixin {
  late final AnimationController _ctrl;

  @override
  void initState() {
    super.initState();
    _ctrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 800),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant MihrabSpinIcon oldWidget) {
    super.didUpdateWidget(oldWidget);
    _sync();
  }

  void _sync() {
    final perf = MihrabPerfConfig.of(context);
    if (widget.spinning && perf.enableAnimations) {
      if (!_ctrl.isAnimating) _ctrl.repeat();
    } else {
      _ctrl.stop();
      _ctrl.value = 0;
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return RotationTransition(turns: _ctrl, child: widget.child);
  }
}

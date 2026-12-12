import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/scheduler.dart';

/// Pen: collapse 160ms then hide 180ms; show 200ms then detach 260ms.
class SocoScrollDock extends StatefulWidget {
  const SocoScrollDock({
    super.key,
    required this.hidden,
    required this.travel,
    required this.builder,
  });

  final bool hidden;
  final double travel;
  final Widget Function(BuildContext, double) builder;

  @override
  State<SocoScrollDock> createState() => _SocoScrollDockState();
}

class _SocoScrollDockState extends State<SocoScrollDock>
    with SingleTickerProviderStateMixin {
  late final _clock = AnimationController(
    vsync: this,
    value: widget.hidden ? 0 : 1,
  );
  bool _reduced = false;
  int _revision = 0;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced = MediaQuery.disableAnimationsOf(context);
    if (reduced != _reduced) {
      _reduced = reduced;
      unawaited(_move());
    }
  }

  @override
  void didUpdateWidget(SocoScrollDock oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.hidden != widget.hidden) unawaited(_move());
  }

  Future<void> _move() async {
    final revision = ++_revision;
    _clock.stop();
    if (_reduced) {
      _clock.value = widget.hidden ? 0 : 1;
      return;
    }
    Future<void> stage(double target, int milliseconds, Curve curve) async {
      final distance = (_clock.value - target).abs();
      if (distance == 0) return;
      await _clock
          .animateTo(
            target,
            duration: Duration(
              milliseconds: (milliseconds * distance * 2).round(),
            ),
            curve: curve,
          )
          .orCancel;
    }

    try {
      if (widget.hidden) {
        if (_clock.value > .5) await stage(.5, 160, Curves.easeInOutCubic);
        if (mounted && revision == _revision)
          await stage(0, 180, Curves.easeInCubic);
      } else {
        if (_clock.value < .5) await stage(.5, 200, Curves.easeOutCubic);
        if (mounted && revision == _revision)
          await stage(1, 260, Curves.easeInOutCubic);
      }
    } on TickerCanceled {
      // The next gesture resumes from the current geometry, without a jump.
    }
  }

  @override
  void dispose() {
    _revision++;
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _clock,
    builder: (context, _) {
      final reveal = (_clock.value * 2).clamp(0.0, 1.0).toDouble();
      final detach = ((_clock.value - .5) * 2).clamp(0.0, 1.0).toDouble();
      return IgnorePointer(
        ignoring: widget.hidden || reveal < 1,
        child: ExcludeSemantics(
          excluding: widget.hidden || reveal < 1,
          child: Transform.translate(
            key: const ValueKey('scroll-dock-position'),
            offset: Offset(0, (1 - reveal) * widget.travel),
            child: Opacity(
              opacity: reveal,
              child: widget.builder(context, detach),
            ),
          ),
        ),
      );
    },
  );
}

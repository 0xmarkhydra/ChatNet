import 'dart:math' as math;

import 'package:flutter/material.dart';

/// A reaction that pops and throws a ring of sparks when the user has just
/// added it. Like the pin badge it takes a start time, so a reaction that
/// scrolls back into view (or an old one) stays still.
class ReactionBurst extends StatefulWidget {
  const ReactionBurst({
    super.key,
    required this.child,
    required this.color,
    this.startedAt,
  });

  final Widget child;
  final Color color;
  final DateTime? startedAt;
  static const duration = Duration(milliseconds: 560);
  static const sparks = 8;

  @override
  State<ReactionBurst> createState() => _ReactionBurstState();
}

class _ReactionBurstState extends State<ReactionBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: ReactionBurst.duration,
    value: 1,
    // Reduce motion is read from MediaQuery below.
    animationBehavior: AnimationBehavior.preserve,
  );

  void _sync() {
    final start = widget.startedAt;
    if (start == null || MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    final progress =
        (DateTime.now().difference(start).inMilliseconds /
                ReactionBurst.duration.inMilliseconds)
            .clamp(0.0, 1.0)
            .toDouble();
    if (progress >= 1) {
      _controller.value = 1;
    } else {
      _controller.forward(from: progress);
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _sync();
  }

  @override
  void didUpdateWidget(covariant ReactionBurst oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.startedAt != widget.startedAt) _sync();
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
    animation: _controller,
    child: widget.child,
    builder: (context, child) {
      final t = _controller.value;
      if (t >= 1) return child!;
      // Overshoot to 1.4, then settle back to rest.
      final scale = 1 + .4 * math.sin(math.pi * Curves.easeOut.transform(t));
      return CustomPaint(
        key: const ValueKey('reaction-burst-sparks'),
        foregroundPainter: _SparkPainter(t, widget.color),
        child: Transform.scale(scale: scale, child: child),
      );
    },
  );
}

class _SparkPainter extends CustomPainter {
  const _SparkPainter(this.t, this.color);

  final double t;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final travel = Curves.easeOutCubic.transform(t);
    final reach = size.shortestSide * .35 + 16 * travel;
    final fade = (1 - t).clamp(0.0, 1.0);
    final paint = Paint()..color = color.withValues(alpha: fade);
    for (var i = 0; i < ReactionBurst.sparks; i++) {
      final angle = 2 * math.pi * i / ReactionBurst.sparks - math.pi / 2;
      final direction = Offset(math.cos(angle), math.sin(angle));
      canvas.drawCircle(
        center + direction * reach,
        (i.isEven ? 2.6 : 1.8) * (1 - .5 * travel),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _SparkPainter old) =>
      old.t != t || old.color != color;
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

/// Something the user just switched on (a heart, a reaction) pops and
/// throws a ring of sparks. It takes a start time rather than a trigger,
/// so an item that scrolls back into view, or an old one, stays still.
/// Reduce motion shows it at rest.
class SovoBurst extends StatefulWidget {
  const SovoBurst({
    super.key,
    required this.child,
    required this.color,
    this.startedAt,
    this.sparksKey = const ValueKey('sovo-burst-sparks'),
  });

  final Widget child;
  final Color color;
  final DateTime? startedAt;

  /// Key of the sparks layer while it shows, for tests.
  final Key sparksKey;

  static const duration = Duration(milliseconds: 560);
  static const sparks = 8;

  @override
  State<SovoBurst> createState() => _SovoBurstState();
}

class _SovoBurstState extends State<SovoBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: SovoBurst.duration,
      value: 1,
      // Reduce motion is read from MediaQuery below.
      animationBehavior: AnimationBehavior.preserve,
    );
  }

  void _sync() {
    final start = widget.startedAt;
    if (start == null || MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
      return;
    }
    final progress =
        (DateTime.now().difference(start).inMilliseconds /
                SovoBurst.duration.inMilliseconds)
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
  void didUpdateWidget(covariant SovoBurst oldWidget) {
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
        key: widget.sparksKey,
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
    for (var i = 0; i < SovoBurst.sparks; i++) {
      final angle = 2 * math.pi * i / SovoBurst.sparks - math.pi / 2;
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

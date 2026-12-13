import 'dart:math' as math;
import 'package:flutter/material.dart';

/// Canvas implementation of .tmp/soco-story-ring.glsl (Pen's Web shader).
/// The same angular colour cycle and three moving shimmer peaks, without a
/// renderer-specific GLSL dependency. Reduced motion freezes the ring.
class SocoStoryRing extends StatefulWidget {
  const SocoStoryRing({
    super.key,
    required this.size,
    required this.thickness,
    required this.child,
  });
  final double size;
  final double thickness;
  final Widget child;
  @override
  State<SocoStoryRing> createState() => _SocoStoryRingState();
}

class _SocoStoryRingState extends State<SocoStoryRing>
    with SingleTickerProviderStateMixin {
  // Fifty seconds contains exactly eleven rainbow revolutions.
  late final AnimationController _clock = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 50),
  );
  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _clock.stop();
      _clock.value = 0;
    } else if (!_clock.isAnimating) {
      _clock.repeat();
    }
  }

  @override
  void dispose() {
    _clock.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RepaintBoundary(
    child: SizedBox.square(
      dimension: widget.size,
      child: CustomPaint(
        key: const ValueKey('soco-story-ring-paint'),
        painter: SocoStoryRingPainter(
          clock: _clock,
          thickness: widget.thickness,
        ),
        child: Center(child: widget.child),
      ),
    ),
  );
}

/// Colours sampled from the six stops and shimmer equations in Pen's shader.
class SocoStoryRingPainter extends CustomPainter {
  SocoStoryRingPainter({required this.clock, required this.thickness})
    : super(repaint: clock);
  final Animation<double> clock;
  final double thickness;
  static const _palette = [
    Color(0xff126df7),
    Color(0xff06b6d4),
    Color(0xff22c55e),
    Color(0xffff9f0e),
    Color(0xffef4dbb),
    Color(0xff8b5cf6),
  ];
  static Color colorAt(double angle, double seconds) {
    final normalized = angle / (2 * math.pi) + .5 - seconds * .22;
    final x = (normalized - normalized.floor()) * 6;
    final index = x.floor().clamp(0, 5);
    final color = Color.lerp(
      _palette[index],
      _palette[(index + 1) % 6],
      x - index,
    )!;
    double peak(double phase, int power) =>
        math.pow(.5 + .5 * math.cos(phase), power).toDouble();
    final shimmer =
        peak(angle - seconds * 2.4, 10) * .38 +
        (peak(angle * 3 + seconds * 3.6, 24) +
                peak(angle * 5 - seconds * 4.4 + 1.4, 32)) *
            .55;
    return Color.from(
      alpha: 1,
      red: (color.r + shimmer).clamp(0.0, 1.0),
      green: (color.g + shimmer).clamp(0.0, 1.0),
      blue: (color.b + shimmer).clamp(0.0, 1.0),
    );
  }

  @override
  void paint(Canvas canvas, Size size) {
    final diameter = size.shortestSide;
    if (diameter <= 0) return;
    final center = size.center(Offset.zero);
    final radius = diameter * (.475 - thickness / 2);
    final width = diameter * thickness;
    final bounds = Rect.fromCircle(center: center, radius: radius);
    const samples = 96;
    final seconds = clock.value * 50;
    final colors = List<Color>.generate(
      samples + 1,
      (i) => colorAt(i / samples * 2 * math.pi, seconds),
    );
    // Match the soft halo and fine moving highlights of the original ring.
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width + diameter * .035
        ..shader = SweepGradient(
          colors: colors.map((c) => c.withValues(alpha: .18)).toList(),
        ).createShader(bounds),
    );
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..shader = SweepGradient(colors: colors).createShader(bounds),
    );
  }

  @override
  bool shouldRepaint(SocoStoryRingPainter oldDelegate) =>
      oldDelegate.clock != clock || oldDelegate.thickness != thickness;
}

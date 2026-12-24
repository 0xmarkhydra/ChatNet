import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/sovo_hues.dart';
import '../../data/travel_passport_themes.dart';

/// The cutting mat under the passport.
class PassportMat extends StatelessWidget {
  const PassportMat({super.key});

  @override
  Widget build(BuildContext context) => const RepaintBoundary(
    child: DecoratedBox(
      decoration: BoxDecoration(
        gradient: RadialGradient(
          center: Alignment(-.1, -.3),
          radius: 1.1,
          colors: [SovoHues.emerald700, SovoHues.emerald900],
        ),
      ),
      child: CustomPaint(painter: _MatPainter(), size: Size.infinite),
    ),
  );
}

class _MatPainter extends CustomPainter {
  const _MatPainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 26.0;
    final columns = ((size.width - 24) / cell).floor();
    final rows = ((size.height - 24) / cell).floor();
    if (columns < 1 || rows < 1) return;
    final area = Rect.fromCenter(
      center: size.center(Offset.zero),
      width: columns * cell,
      height: rows * cell,
    );
    final thin = Paint()..color = SovoHues.whiteA1A;
    final strong = Paint()..color = SovoHues.whiteA40;
    for (var i = 0; i <= columns; i++) {
      final x = area.left + i * cell;
      canvas.drawLine(
        Offset(x, area.top),
        Offset(x, area.bottom),
        i % 5 == 0 ? strong : thin,
      );
    }
    for (var i = 0; i <= rows; i++) {
      final y = area.top + i * cell;
      canvas.drawLine(
        Offset(area.left, y),
        Offset(area.right, y),
        i % 5 == 0 ? strong : thin,
      );
    }
  }

  @override
  bool shouldRepaint(_MatPainter oldDelegate) => false;
}

/// Soft leaf shadows over the mat and the book. They sway unless the user
/// asked for less motion.
class PassportFoliage extends StatefulWidget {
  const PassportFoliage({super.key});

  @override
  State<PassportFoliage> createState() => _PassportFoliageState();
}

class _PassportFoliageState extends State<PassportFoliage>
    with SingleTickerProviderStateMixin {
  late final _sway = AnimationController(
    vsync: this,
    duration: const Duration(seconds: 7),
  );
  late final _wind = CurvedAnimation(parent: _sway, curve: Curves.easeInOut);

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _sway.stop();
    } else if (!_sway.isAnimating) {
      _sway.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _wind.dispose();
    _sway.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: ExcludeSemantics(
      child: AnimatedBuilder(
        animation: _wind,
        builder: (_, child) => Transform.translate(
          offset: Offset(-8 + 16 * _wind.value, -6 + 14 * _wind.value),
          child: Transform.rotate(
            angle: -.02 + .045 * _wind.value,
            child: child,
          ),
        ),
        child: const RepaintBoundary(
          child: CustomPaint(painter: _LeafPainter(), size: Size.infinite),
        ),
      ),
    ),
  );
}

class _LeafPainter extends CustomPainter {
  const _LeafPainter();

  // Share of the width, share of the height, turn.
  static const _leaves = [
    (.02, .06, .3),
    (.16, .01, -.6),
    (.94, .10, 1.1),
    (.80, .03, .4),
    (1.0, .26, -.4),
    (.72, .20, .9),
    (.0, .40, .7),
    (.93, .50, .2),
    (.62, .58, -.8),
    (.08, .72, -.3),
    (.30, .84, .5),
    (.88, .78, 1.3),
    (1.0, .92, -.2),
    (.55, .97, .8),
  ];

  @override
  void paint(Canvas canvas, Size size) {
    final unit = math.min(size.shortestSide * .13, 64.0);
    final paint = Paint()
      ..color = SovoHues.nightInk.withValues(alpha: .24)
      ..maskFilter = MaskFilter.blur(BlurStyle.normal, unit * .2);
    for (final (x, y, turn) in _leaves) {
      canvas.save();
      canvas.translate(size.width * x, size.height * y);
      canvas.rotate(turn);
      final cluster = Path();
      for (final (angle, reach) in const [(0.0, 1.0), (1.0, .85), (-.95, .8)]) {
        final leaf = Path()
          ..moveTo(0, 0)
          ..quadraticBezierTo(unit * .7, -unit * .75, unit * 1.7 * reach, 0)
          ..quadraticBezierTo(unit * .7, unit * .75, 0, 0);
        cluster.addPath(
          leaf.transform(Matrix4.rotationZ(angle).storage),
          Offset.zero,
        );
      }
      canvas.drawPath(cluster, paint);
      canvas.restore();
    }
  }

  @override
  bool shouldRepaint(_LeafPainter oldDelegate) => false;
}

Path _markPath() => Path()
  ..moveTo(71, 24)
  ..cubicTo(62, 17, 48, 15, 34, 19)
  ..cubicTo(19, 23, 15, 40, 27, 47)
  ..cubicTo(39, 54, 61, 50, 66, 63)
  ..cubicTo(71, 75, 51, 83, 34, 77)
  ..cubicTo(26, 74, 21, 71, 17, 67);

/// The Sovo mark, solid or stamped as foil dots.
class PassportMark extends StatelessWidget {
  const PassportMark({super.key, required this.color, this.foil = false});

  final Color color;
  final bool foil;

  @override
  Widget build(BuildContext context) => ExcludeSemantics(
    child: AspectRatio(
      aspectRatio: 1,
      child: CustomPaint(painter: _MarkPainter(color, foil)),
    ),
  );
}

class _MarkPainter extends CustomPainter {
  const _MarkPainter(this.color, this.foil);

  final Color color;
  final bool foil;

  static final _dots = () {
    final metric = _markPath().computeMetrics().single;
    final line = [
      for (var d = 0.0; d <= metric.length; d += 2)
        metric.getTangentForOffset(d)!.position,
    ];
    return [
      for (var x = 1.3; x < 96; x += 2.7)
        for (var y = 1.3; y < 96; y += 2.7)
          if (line.any((p) => (p - Offset(x, y)).distanceSquared < 81))
            Offset(x, y),
    ];
  }();

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 96);
    final paint = Paint()..strokeCap = StrokeCap.round;
    if (!foil) {
      canvas.drawPath(
        _markPath(),
        paint
          ..color = color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 17,
      );
      return;
    }
    for (final dot in _dots) {
      final light = .55 + .45 * math.sin((dot.dx + dot.dy) / 24 + 1);
      canvas.drawCircle(dot, 1, paint..color = color.withValues(alpha: light));
    }
  }

  @override
  bool shouldRepaint(_MarkPainter oldDelegate) =>
      color != oldDelegate.color || foil != oldDelegate.foil;
}

/// The surface of a cover: leather grain, woven fabric or smooth plastic.
class CoverSurface extends StatelessWidget {
  const CoverSurface({super.key, required this.material});

  final PassportMaterial material;

  @override
  Widget build(BuildContext context) => switch (material) {
    PassportMaterial.leather => const CustomPaint(
      painter: _GrainPainter(),
      size: Size.infinite,
    ),
    PassportMaterial.fabric => const CustomPaint(
      painter: _WeavePainter(),
      size: Size.infinite,
    ),
    PassportMaterial.plastic => const SizedBox.shrink(),
  };
}

class _WeavePainter extends CustomPainter {
  const _WeavePainter();

  @override
  void paint(Canvas canvas, Size size) {
    const cell = 3.0;
    final light = Path(), dark = Path();
    for (var y = 0; y * cell < size.height; y++) {
      for (var x = 0; x * cell < size.width; x++) {
        // Threads go over and under each other in turn.
        final across = (x + y).isEven;
        (across ? light : dark).addRect(
          Rect.fromLTWH(
            x * cell + (across ? 0 : .5),
            y * cell + (across ? .5 : 0),
            across ? cell : cell - 1,
            across ? cell - 1 : cell,
          ),
        );
      }
    }
    canvas.drawPath(
      dark,
      Paint()..color = SovoHues.nightInk.withValues(alpha: .28),
    );
    canvas.drawPath(light, Paint()..color = SovoHues.whiteA1A);
  }

  @override
  bool shouldRepaint(_WeavePainter oldDelegate) => false;
}

class _GrainPainter extends CustomPainter {
  const _GrainPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final random = math.Random(7);
    final light = Path(), dark = Path();
    for (var i = 0; i < 1100; i++) {
      final at = Offset(
        random.nextDouble() * size.width,
        random.nextDouble() * size.height,
      );
      final bend = Offset(
        random.nextDouble() * 7 - 3.5,
        2 + random.nextDouble() * 4,
      );
      for (final (path, shift) in [
        (light, Offset.zero),
        (dark, const Offset(.8, .8)),
      ]) {
        path
          ..moveTo(at.dx + shift.dx, at.dy + shift.dy)
          ..relativeQuadraticBezierTo(bend.dx, 0, bend.dx, bend.dy);
      }
    }
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = .7;
    canvas.drawPath(
      dark,
      paint..color = SovoHues.nightInk.withValues(alpha: .3),
    );
    canvas.drawPath(light, paint..color = SovoHues.whiteA1A);
  }

  @override
  bool shouldRepaint(_GrainPainter oldDelegate) => false;
}

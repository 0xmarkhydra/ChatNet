import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/soco_tokens.dart';
import '../theme/sovo_colors.dart';
import '../theme/sovo_hues.dart';

/// Pull to refresh, Sovo style: pulling pops up a small globe. While the list
/// reloads a plane grows out of the globe and circles it; when the reload ends
/// the plane shrinks back and everything fades. Reduce motion shows the globe
/// with a still plane until the reload ends.
class SovoRefresh extends StatefulWidget {
  const SovoRefresh({super.key, required this.onRefresh, required this.child});

  final RefreshCallback onRefresh;
  final Widget child;

  /// One orbit of the plane while the list reloads.
  static const flight = Duration(milliseconds: 1800);

  @override
  State<SovoRefresh> createState() => _SovoRefreshState();
}

class _SovoRefreshState extends State<SovoRefresh>
    with TickerProviderStateMixin {
  /// The globe: pops up forwards, fades backwards.
  late final _globe = _controller(320, 280);

  /// The plane: grows out of the globe forwards, shrinks back in backwards.
  late final _launch = _controller(620, 300);
  late final _orbit = AnimationController(
    vsync: this,
    duration: SovoRefresh.flight,
    animationBehavior: AnimationBehavior.preserve,
  );
  RefreshIndicatorStatus? _status;

  // Reduce motion is read from MediaQuery in _onStatus.
  AnimationController _controller(int forward, int backward) =>
      AnimationController(
        vsync: this,
        duration: Duration(milliseconds: forward),
        reverseDuration: Duration(milliseconds: backward),
        animationBehavior: AnimationBehavior.preserve,
      );

  void _onStatus(RefreshIndicatorStatus? status) {
    if (!mounted) return;
    setState(() => _status = status);
    final still = MediaQuery.disableAnimationsOf(context);
    switch (status) {
      case RefreshIndicatorStatus.drag:
        _launch.value = 0;
        still ? _globe.value = 1 : unawaited(_globe.forward());
      case RefreshIndicatorStatus.armed:
        break;
      case RefreshIndicatorStatus.snap || RefreshIndicatorStatus.refresh:
        if (still) {
          _globe.value = _launch.value = 1;
        } else {
          unawaited(_globe.forward());
          unawaited(_launch.forward());
          if (!_orbit.isAnimating) unawaited(_orbit.repeat());
        }
      case RefreshIndicatorStatus.done ||
          RefreshIndicatorStatus.canceled ||
          null:
        still ? _globe.value = _launch.value = 0 : unawaited(_leave());
    }
  }

  bool get _leaving =>
      _status == null ||
      _status == RefreshIndicatorStatus.done ||
      _status == RefreshIndicatorStatus.canceled;

  Future<void> _leave() async {
    await _launch.reverse().orCancel.catchError((_) {});
    // A new pull may have started while the plane was landing.
    if (!mounted || !_leaving) return;
    await _globe.reverse().orCancel.catchError((_) {});
    if (!mounted || !_leaving) return;
    _orbit
      ..stop()
      ..value = 0;
  }

  @override
  void dispose() {
    _globe.dispose();
    _launch.dispose();
    _orbit.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: widget.onRefresh,
          onStatusChange: _onStatus,
          child: widget.child,
        ),
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          child: IgnorePointer(
            child: Center(
              child: AnimatedBuilder(
                animation: Listenable.merge([_globe, _launch, _orbit]),
                builder: (context, _) => _globe.value == 0
                    ? const SizedBox.shrink()
                    : Semantics(
                        liveRegion: true,
                        label: _status == RefreshIndicatorStatus.refresh
                            ? MaterialLocalizations.of(
                                context,
                              ).refreshIndicatorSemanticLabel
                            : null,
                        child: _GlobeFlight(
                          pop: _leaving
                              ? 1
                              : Curves.easeOutBack.transform(_globe.value),
                          opacity: _leaving ? _globe.value : 1,
                          launch: Curves.easeInOutCubic.transform(
                            _launch.value,
                          ),
                          orbit: _orbit.value,
                        ),
                      ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

/// One frame: the globe and the plane on its tilted orbit.
class _GlobeFlight extends StatelessWidget {
  const _GlobeFlight({
    required this.pop,
    required this.opacity,
    required this.launch,
    required this.orbit,
  });

  final double pop;
  final double opacity;

  /// 0 keeps the plane inside the globe, 1 puts it on the full orbit.
  final double launch;
  final double orbit;

  static const _size = Size(116, 84);
  static const _radius = 17.0;

  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    // Starts in front of the globe, so the launch is visible.
    final angle = 2 * math.pi * orbit + math.pi * .3;
    final position = _orbitPoint(angle) * launch;
    final ahead = _orbitPoint(angle + .01) * launch - position;
    final inFront = math.sin(angle) >= 0;
    final plane = Transform.translate(
      offset: position,
      child: Transform.rotate(
        // The icon points up and to the right; turn it along the orbit.
        angle: launch == 0 ? 0 : ahead.direction + math.pi / 4,
        child: Transform.scale(
          // Nearer is larger, which reads as depth.
          scale: launch * (1 + .25 * math.sin(angle)),
          child: CustomPaint(
            key: const ValueKey('sovo-refresh-aircraft'),
            size: const Size.square(SocoTokens.iconMd),
            painter: _PlanePainter(fill: s.accent, edge: s.surface),
          ),
        ),
      ),
    );
    CustomPaint trail({required bool front}) => CustomPaint(
      size: _size,
      painter: _TrailPainter(
        color: s.accent,
        head: angle,
        launch: launch,
        front: front,
      ),
    );
    return Opacity(
      opacity: opacity.clamp(0.0, 1.0),
      child: Transform.scale(
        key: const ValueKey('sovo-refresh-plane'),
        scale: math.max(0, pop),
        child: SizedBox.fromSize(
          size: _size,
          child: DecoratedBox(
            // Keeps the drawing readable on top of the first row.
            decoration: BoxDecoration(
              gradient: RadialGradient(
                radius: .5,
                colors: [s.surface, s.surface, s.surface.withValues(alpha: 0)],
                stops: const [0, .6, 1],
              ),
            ),
            child: Stack(
              alignment: Alignment.center,
              children: [
                trail(front: false),
                if (!inFront) plane,
                CustomPaint(
                  size: const Size.square(_radius * 2),
                  painter: _GlobePainter(primary: s.primary, turn: orbit),
                ),
                trail(front: true),
                if (inFront) plane,
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The orbit is a flat ellipse, tilted up to the right.
Offset _orbitPoint(double angle) {
  const tilt = -.32;
  final x = 38 * math.cos(angle);
  final y = 13 * math.sin(angle);
  return Offset(
    x * math.cos(tilt) - y * math.sin(tilt),
    x * math.sin(tilt) + y * math.cos(tilt),
  );
}

class _GlobePainter extends CustomPainter {
  const _GlobePainter({required this.primary, required this.turn});

  final Color primary;
  final double turn;

  @override
  void paint(Canvas canvas, Size size) {
    final center = size.center(Offset.zero);
    final radius = size.width / 2;
    final ball = Rect.fromCircle(center: center, radius: radius);
    canvas.drawCircle(
      center,
      radius,
      Paint()
        ..shader = RadialGradient(
          center: const Alignment(-.4, -.5),
          radius: 1.1,
          colors: [SovoHues.indigo300, primary, SovoHues.violet700],
          stops: const [0, .5, 1],
        ).createShader(ball),
    );
    final line = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1
      ..color = SovoHues.whiteA66;
    canvas
      ..save()
      ..clipPath(Path()..addOval(ball));
    // Meridians drift sideways, so the globe looks like it turns. Four steps
    // of the pattern fit in one orbit, which keeps the loop seamless.
    for (var i = 0; i < 4; i++) {
      final longitude = math.pi * ((i / 4 + turn) % 1);
      final x = math.cos(longitude) * radius;
      canvas.drawArc(
        Rect.fromCenter(center: center, width: x.abs() * 2, height: radius * 2),
        x >= 0 ? -math.pi / 2 : math.pi / 2,
        math.pi,
        false,
        line,
      );
    }
    for (final y in const [-.45, 0.0, .45]) {
      final half = radius * math.sqrt(1 - y * y);
      canvas.drawLine(
        center + Offset(-half, y * radius),
        center + Offset(half, y * radius),
        line,
      );
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(covariant _GlobePainter old) =>
      old.primary != primary || old.turn != turn;
}

/// The Lucide plane outline, filled and edged so it stays clear in front of
/// the globe. It points up and to the right.
class _PlanePainter extends CustomPainter {
  const _PlanePainter({required this.fill, required this.edge});

  final Color fill;
  final Color edge;

  static final _shape = Path()
    ..moveTo(17.8, 19.2)
    ..lineTo(16, 11)
    ..lineTo(19.5, 7.5)
    ..cubicTo(21, 6, 21.5, 4, 21, 3)
    ..cubicTo(20, 2.5, 18, 3, 16.5, 4.5)
    ..lineTo(13, 8)
    ..lineTo(4.8, 6.2)
    ..cubicTo(4.3, 6.1, 3.9, 6.3, 3.7, 6.7)
    ..lineTo(3.4, 7.2)
    ..cubicTo(3.2, 7.7, 3.3, 8.2, 3.7, 8.5)
    ..lineTo(9, 12)
    ..lineTo(7, 15)
    ..lineTo(4, 15)
    ..lineTo(3, 16)
    ..lineTo(6, 18)
    ..lineTo(8, 21)
    ..lineTo(9, 20)
    ..lineTo(9, 17)
    ..lineTo(12, 15)
    ..lineTo(15.5, 20.3)
    ..cubicTo(15.8, 20.7, 16.3, 20.8, 16.8, 20.6)
    ..lineTo(17.3, 20.4)
    ..cubicTo(17.7, 20.1, 17.9, 19.7, 17.8, 19.2)
    ..close();

  @override
  void paint(Canvas canvas, Size size) {
    canvas
      ..scale(size.width / 24)
      ..drawPath(
        _shape,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.4
          ..strokeJoin = StrokeJoin.round
          ..color = edge,
      )
      ..drawPath(_shape, Paint()..color = fill);
  }

  @override
  bool shouldRepaint(covariant _PlanePainter old) =>
      old.fill != fill || old.edge != edge;
}

/// The fading line behind the plane, drawn in two halves around the globe.
class _TrailPainter extends CustomPainter {
  const _TrailPainter({
    required this.color,
    required this.head,
    required this.launch,
    required this.front,
  });

  final Color color;
  final double head;
  final double launch;
  final bool front;

  @override
  void paint(Canvas canvas, Size size) {
    if (launch == 0) return;
    const steps = 22;
    const step = .08;
    final center = size.center(Offset.zero);
    final paint = Paint()
      ..strokeWidth = 1.6
      ..strokeCap = StrokeCap.round;
    // The first steps are skipped: the plane itself covers them.
    for (var i = 3; i < steps; i++) {
      final from = head - i * step;
      if ((math.sin(from) >= 0) != front) continue;
      paint.color = color.withValues(alpha: .5 * launch * (1 - i / steps));
      canvas.drawLine(
        center + _orbitPoint(from) * launch,
        center + _orbitPoint(from - step) * launch,
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _TrailPainter old) =>
      old.head != head ||
      old.launch != launch ||
      old.color != color ||
      old.front != front;
}

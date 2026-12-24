import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/soco_tokens.dart';
import '../theme/sovo_colors.dart';
import 'app_icon.dart';

/// Pull to refresh, Sovo style: pulling rolls a little plane onto a
/// runway, letting go past the mark lifts its nose, and while the list
/// reloads it takes off and loops over the top. Reduce motion keeps the
/// plane still on the runway until the reload ends.
class SovoRefresh extends StatefulWidget {
  const SovoRefresh({super.key, required this.onRefresh, required this.child});

  final RefreshCallback onRefresh;
  final Widget child;

  /// One loop of the plane while the list reloads.
  static const flight = Duration(milliseconds: 1100);

  @override
  State<SovoRefresh> createState() => _SovoRefreshState();
}

class _SovoRefreshState extends State<SovoRefresh>
    with SingleTickerProviderStateMixin {
  late final AnimationController _flight;
  RefreshIndicatorStatus? _status;

  @override
  void initState() {
    super.initState();
    _flight = AnimationController(
      vsync: this,
      duration: SovoRefresh.flight,
      // Reduce motion is read from MediaQuery below.
      animationBehavior: AnimationBehavior.preserve,
    );
  }

  void _onStatus(RefreshIndicatorStatus? status) {
    if (!mounted) return;
    setState(() => _status = status);
    final flying =
        status == RefreshIndicatorStatus.snap ||
        status == RefreshIndicatorStatus.refresh;
    if (flying && !MediaQuery.disableAnimationsOf(context)) {
      if (!_flight.isAnimating) unawaited(_flight.repeat());
    } else {
      _flight
        ..stop()
        ..value = 0;
    }
  }

  @override
  void dispose() {
    _flight.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final status = _status;
    final showing =
        status != null &&
        status != RefreshIndicatorStatus.done &&
        status != RefreshIndicatorStatus.canceled;
    return Stack(
      children: [
        RefreshIndicator.noSpinner(
          onRefresh: widget.onRefresh,
          onStatusChange: _onStatus,
          child: widget.child,
        ),
        if (showing)
          Positioned(
            top: SocoTokens.space2,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Center(
                child: Semantics(
                  liveRegion: true,
                  label: status == RefreshIndicatorStatus.refresh
                      ? MaterialLocalizations.of(
                          context,
                        ).refreshIndicatorSemanticLabel
                      : null,
                  child: AnimatedBuilder(
                    animation: _flight,
                    builder: (context, _) =>
                        _Runway(status: status, t: _flight.value),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}

class _Runway extends StatelessWidget {
  const _Runway({required this.status, required this.t});

  final RefreshIndicatorStatus status;
  final double t;

  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    final armed = status != RefreshIndicatorStatus.drag;
    final flying =
        status == RefreshIndicatorStatus.snap ||
        status == RefreshIndicatorStatus.refresh;
    // A loop: out to the right and up, round and back in from the left.
    final angle = 2 * math.pi * t;
    final offset = flying
        ? Offset(math.sin(angle) * 34, -math.sin(angle / 2) * 10)
        : Offset.zero;
    final nose = flying
        ? -.35 * math.cos(angle)
        : armed
        ? -.3
        : 0.0;
    return Container(
      key: const ValueKey('sovo-refresh-plane'),
      width: 112,
      height: 40,
      decoration: BoxDecoration(
        color: s.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
        boxShadow: [
          BoxShadow(
            color: context.sovo.elevatedShadow.withValues(
              alpha: context.sovo.elevatedShadow.a * .5,
            ),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Stack(
        alignment: Alignment.center,
        children: [
          // The runway's centre line.
          Positioned(
            left: SocoTokens.space3,
            right: SocoTokens.space3,
            bottom: SocoTokens.space2,
            child: CustomPaint(
              size: const Size.fromHeight(2),
              painter: _Dashes(s.line),
            ),
          ),
          Transform.translate(
            offset: offset,
            child: Transform.rotate(
              key: const ValueKey('sovo-refresh-nose'),
              // The icon points up and to the right; level it, then tilt.
              angle: math.pi / 4 + nose,
              child: Opacity(
                opacity: armed ? 1 : .55,
                child: AppIcon(
                  LucideIcons.plane,
                  size: SocoTokens.iconMd,
                  color: s.primary,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Dashes extends CustomPainter {
  const _Dashes(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = size.height
      ..strokeCap = StrokeCap.round;
    for (var x = 0.0; x < size.width; x += 10) {
      canvas.drawLine(
        Offset(x, size.height / 2),
        Offset(math.min(x + 5, size.width), size.height / 2),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant _Dashes old) => old.color != color;
}

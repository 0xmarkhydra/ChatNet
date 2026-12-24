import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';

/// Today's stops as a little illustrated map: a dashed route draws itself
/// from stop to stop with a plane flying ahead of it, and stops already
/// passed light up. The map is drawn, not a real one, since stops carry no
/// coordinates. Reduce motion shows the finished route.
class TripRouteMap extends StatefulWidget {
  const TripRouteMap({
    super.key,
    required this.stops,
    required this.reached,
    this.label,
  });

  /// Stop names in the order of the day.
  final List<String> stops;

  /// How many stops are behind the traveller; the plane waits at the next.
  final int reached;

  /// Spoken summary of the route.
  final String? label;

  static const height = 168.0;
  static const drawing = Duration(milliseconds: 1400);

  @override
  State<TripRouteMap> createState() => _TripRouteMapState();
}

class _TripRouteMapState extends State<TripRouteMap>
    with SingleTickerProviderStateMixin {
  late final AnimationController _draw;

  @override
  void initState() {
    super.initState();
    _draw = AnimationController(
      vsync: this,
      duration: TripRouteMap.drawing,
      // Reduce motion is read from MediaQuery below.
      animationBehavior: AnimationBehavior.preserve,
    );
  }

  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _draw.value = 1;
    } else if (!_started) {
      unawaited(_draw.forward(from: 0));
    }
    _started = true;
  }

  @override
  void didUpdateWidget(covariant TripRouteMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    // A new day or another stop reached: fly the new part of the route.
    if (oldWidget.reached != widget.reached ||
        oldWidget.stops.length != widget.stops.length) {
      if (MediaQuery.disableAnimationsOf(context)) {
        _draw.value = 1;
      } else {
        unawaited(_draw.forward(from: 0));
      }
    }
  }

  @override
  void dispose() {
    _draw.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    return Semantics(
      container: true,
      label: widget.label,
      child: ExcludeSemantics(
        child: ClipRRect(
          key: const ValueKey('trip-route-map'),
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          child: SizedBox(
            height: TripRouteMap.height,
            child: LayoutBuilder(
              builder: (context, box) {
                final points = routePoints(
                  widget.stops.length,
                  Size(box.maxWidth, TripRouteMap.height),
                );
                final route = routePath(points);
                final metric = route.computeMetrics().firstOrNull;
                final length = metric?.length ?? 0;
                final target = routeFraction(points, widget.reached) * length;
                final along = [for (final p in points) _offsetOf(route, p)];
                return AnimatedBuilder(
                  animation: _draw,
                  builder: (context, _) {
                    final t = Curves.easeInOutCubic.transform(_draw.value);
                    final front = target * t;
                    // The plane flies just behind the line's tip, so it
                    // stops short of the next stop instead of hiding it.
                    final tangent = metric?.getTangentForOffset(
                      math.max(0, front - 24),
                    );
                    final lift = target == 0 ? 20.0 : 0.0;
                    // A stop lights up once the route reaches it.
                    final passed = [for (final d in along) d <= front + 2];
                    return Stack(
                      clipBehavior: Clip.none,
                      children: [
                        Positioned.fill(
                          child: CustomPaint(
                            painter: _MapPainter(
                              colors: s,
                              route: route,
                              front: front,
                            ),
                          ),
                        ),
                        for (final (i, p) in points.indexed)
                          _Stop(
                            key: ValueKey('trip-route-stop-$i'),
                            at: p,
                            name: widget.stops[i],
                            passed: passed[i] && i < widget.reached,
                            next: i == widget.reached,
                            width: _labelWidth(points.length, box.maxWidth),
                          ),
                        if (tangent != null && widget.stops.length > 1)
                          Positioned(
                            left: tangent.position.dx - 12,
                            top: tangent.position.dy - 12 - lift,
                            child: Transform.rotate(
                              key: const ValueKey('trip-route-plane'),
                              // The icon points up and to the right.
                              angle: -tangent.angle + math.pi / 4,
                              child: Container(
                                width: 24,
                                height: 24,
                                decoration: BoxDecoration(
                                  color: s.surface,
                                  shape: BoxShape.circle,
                                  boxShadow: [
                                    BoxShadow(
                                      color: context.sovo.elevatedShadow
                                          .withValues(
                                            alpha:
                                                context.sovo.elevatedShadow.a *
                                                .5,
                                          ),
                                      blurRadius: 12,
                                      offset: const Offset(0, 4),
                                    ),
                                  ],
                                ),
                                child: Center(
                                  child: AppIcon(
                                    LucideIcons.plane,
                                    size: 14,
                                    color: s.primary,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}

/// Where each of [count] stops sits on a map of [size]: left to right,
/// rising and falling so the route reads as a journey.
@visibleForTesting
List<Offset> routePoints(int count, Size size) {
  if (count == 0) return const [];
  if (count == 1) return [Offset(size.width / 2, size.height * .4)];
  // Inset from the sides so the first and last names fit.
  final margin = size.width * routeMargin;
  final step = (size.width - 2 * margin) / (count - 1);
  return [
    for (var i = 0; i < count; i++)
      Offset(margin + step * i, size.height * (i.isEven ? .32 : .56)),
  ];
}

/// Share of the width kept free on each side of the route.
@visibleForTesting
const routeMargin = .14;

/// How wide a stop's name may be: wider than the gap between stops, since
/// neighbours sit at different heights.
double _labelWidth(int count, double width) => count < 2
    ? width * .6
    : math.min(140, (width * (1 - 2 * routeMargin) / (count - 1)) * 1.4);

/// A smooth route through [points].
@visibleForTesting
Path routePath(List<Offset> points) {
  final path = Path();
  if (points.isEmpty) return path;
  path.moveTo(points.first.dx, points.first.dy);
  for (var i = 1; i < points.length; i++) {
    final a = points[i - 1], b = points[i];
    final mid = (a.dx + b.dx) / 2;
    path.cubicTo(mid, a.dy, mid, b.dy, b.dx, b.dy);
  }
  return path;
}

/// The share of the route up to the stop after [reached] stops, where the
/// plane waits: the whole route once every stop is behind.
@visibleForTesting
double routeFraction(List<Offset> points, int reached) {
  if (points.length < 2) return 0;
  final full = routePath(points).computeMetrics().firstOrNull?.length ?? 0;
  if (full == 0) return 0;
  final upTo = reached.clamp(0, points.length - 1);
  final part = routePath(
    points.sublist(0, upTo + 1),
  ).computeMetrics().firstOrNull?.length;
  return ((part ?? 0) / full).clamp(0.0, 1.0);
}

/// How far along [route] the point [p] lies.
double _offsetOf(Path route, Offset p) {
  final metric = route.computeMetrics().firstOrNull;
  if (metric == null) return 0;
  var best = 0.0, gap = double.infinity;
  for (var d = 0.0; d <= metric.length; d += 2) {
    final at = metric.getTangentForOffset(d)!.position;
    final distance = (at - p).distanceSquared;
    if (distance < gap) {
      gap = distance;
      best = d;
    }
  }
  return best;
}

class _MapPainter extends CustomPainter {
  _MapPainter({required this.colors, required this.route, required this.front});

  final SovoColors colors;
  final Path route;
  final double front;

  @override
  void paint(Canvas canvas, Size size) {
    // Water, then two soft islands and a faint grid: a drawn map, not data.
    canvas.drawRect(
      Offset.zero & size,
      Paint()..color = colors.info.withValues(alpha: colors.isDark ? .18 : .12),
    );
    final land = Paint()..color = colors.surface;
    canvas
      ..drawOval(
        Rect.fromLTWH(
          -size.width * .1,
          size.height * .15,
          size.width * .55,
          size.height * .9,
        ),
        land,
      )
      ..drawOval(
        Rect.fromLTWH(
          size.width * .42,
          -size.height * .2,
          size.width * .7,
          size.height * .95,
        ),
        land,
      );
    final grid = Paint()
      ..color = colors.line.withValues(alpha: .5)
      ..strokeWidth = 1;
    for (var x = 24.0; x < size.width; x += 48) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), grid);
    }
    for (var y = 24.0; y < size.height; y += 48) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), grid);
    }

    final metric = route.computeMetrics().firstOrNull;
    if (metric == null) return;
    // The road ahead, faint; the part flown, in the primary colour.
    final ahead = Paint()
      ..color = colors.text3.withValues(alpha: .45)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 2
      ..strokeCap = StrokeCap.round;
    final flown = Paint()
      ..color = colors.primary
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    for (var d = 0.0; d < metric.length; d += 12) {
      final end = math.min(d + 7, metric.length);
      canvas.drawPath(metric.extractPath(d, end), d < front ? flown : ahead);
    }
  }

  @override
  bool shouldRepaint(covariant _MapPainter old) =>
      old.front != front || old.colors != colors || old.route != route;
}

class _Stop extends StatelessWidget {
  const _Stop({
    super.key,
    required this.at,
    required this.name,
    required this.passed,
    required this.next,
    required this.width,
  });

  final Offset at;
  final String name;
  final bool passed, next;
  final double width;

  @override
  Widget build(BuildContext context) {
    final s = context.sovo;
    final dot = passed || next ? 18.0 : 14.0;
    return Positioned(
      left: at.dx - width / 2,
      top: at.dy - dot / 2,
      width: width,
      child: Column(
        children: [
          AnimatedContainer(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : SocoTokens.motionNormal,
            width: dot,
            height: dot,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: passed ? s.primary : s.surface,
              border: Border.all(
                color: passed || next ? s.primary : s.text3,
                width: next ? 3 : 2,
              ),
            ),
            child: passed
                ? Center(
                    child: AppIcon(
                      LucideIcons.check,
                      size: 10,
                      color: s.onPrimary,
                    ),
                  )
                : null,
          ),
          const SizedBox(height: SocoTokens.space1),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
            decoration: BoxDecoration(
              color: s.surface.withValues(alpha: .92),
              borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
            ),
            child: Text(
              name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style:
                  TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                    color: context.sovo.text2,
                  ).copyWith(
                    color: passed || next ? s.text : s.text2,
                    fontWeight: next ? FontWeight.w700 : FontWeight.w500,
                  ),
            ),
          ),
        ],
      ),
    );
  }
}

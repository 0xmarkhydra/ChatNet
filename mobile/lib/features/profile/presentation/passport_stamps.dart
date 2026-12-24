import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../api.dart';
import '../../../core/theme/soco_dark_theme.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/theme/sovo_hues.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

/// One place of the current trip, stamped on the day it was first planned.
class PassportStamp {
  const PassportStamp(this.place, this.day);

  final String place;

  /// `yyyy-mm-dd`.
  final String day;

  String get key => '${place.toLowerCase()}|$day';

  /// `24·12`.
  String get shortDate =>
      day.length < 10 ? '' : '${day.substring(8, 10)}·${day.substring(5, 7)}';
}

// Darker than the fill roles, so small text reads on a light page.
Color _roseText(SovoColors s) => s.isDark ? s.like : s.badge;
Color _greenText(SovoColors s) =>
    s.isDark ? SocoDarkColors.emeraldText : SovoHues.green700;
Color _tealText(SovoColors s) =>
    s.isDark ? SocoDarkColors.greenText : SovoHues.teal700;

String _place(Json stage) => (stage['placeName'] ?? '').toString().trim();

/// Each named place of [stages] reached by [today], once, in trip order.
List<PassportStamp> passportStamps(List<Json> stages, String today) =>
    _stamps(stages, (day) => day.compareTo(today) <= 0);

/// The next places on the plan that have no stamp yet, nearest first.
List<PassportStamp> nextPassportStamps(
  List<Json> stages,
  String today, {
  int limit = 2,
}) {
  final stamped = passportStamps(
    stages,
    today,
  ).map((stamp) => stamp.place.toLowerCase()).toSet();
  return _stamps(stages, (day) => day.compareTo(today) > 0)
      .where((stamp) => !stamped.contains(stamp.place.toLowerCase()))
      .take(limit)
      .toList();
}

List<PassportStamp> _stamps(List<Json> stages, bool Function(String) keep) {
  final rows = [
    for (final stage in stages)
      if (stage['day'] is String &&
          (stage['day'] as String).length >= 10 &&
          keep(stage['day'] as String) &&
          _place(stage).isNotEmpty)
        stage,
  ]..sort((a, b) => (a['day'] as String).compareTo(b['day'] as String));
  final seen = <String>{};
  return [
    for (final row in rows)
      if (seen.add(_place(row).toLowerCase()))
        PassportStamp(_place(row), (row['day'] as String).substring(0, 10)),
  ];
}

/// The passport page of the current trip. A place reached today lands as a
/// fresh stamp, once per app session, with a firm tap of the motor; a
/// sideways drag tilts the book. Reduce motion shows the stamp in place.
class PassportStampBook extends StatefulWidget {
  const PassportStampBook({
    super.key,
    required this.stamps,
    required this.next,
    required this.today,
  });

  final List<PassportStamp> stamps;
  final List<PassportStamp> next;

  /// `yyyy-mm-dd`, so a stamp made today counts as fresh.
  final String today;

  static const landing = Duration(milliseconds: 650);

  /// The most stamps one page shows; older ones sit on earlier pages.
  static const perPage = 6;

  /// Fresh stamps that already landed in this app session.
  @visibleForTesting
  static final landed = <String>{};

  @override
  State<PassportStampBook> createState() => _PassportStampBookState();
}

class _PassportStampBookState extends State<PassportStampBook>
    with SingleTickerProviderStateMixin {
  late final AnimationController _stamp;

  @override
  void initState() {
    super.initState();
    _stamp = AnimationController(
      vsync: this,
      duration: PassportStampBook.landing,
      value: 1,
      // Reduce motion is read from MediaQuery below.
      animationBehavior: AnimationBehavior.preserve,
    )..addListener(_maybeTap);
  }

  bool _tapped = true;
  double _tilt = 0;
  bool _dragging = false;

  PassportStamp? get _fresh {
    final last = widget.stamps.lastOrNull;
    return last != null && last.day == widget.today ? last : null;
  }

  void _maybeTap() {
    // The motor taps as the stamp meets the paper.
    if (!_tapped && _stamp.value >= .55) {
      _tapped = true;
      unawaited(HapticFeedback.mediumImpact());
    }
  }

  void _land() {
    final fresh = _fresh;
    if (fresh == null || !PassportStampBook.landed.add(fresh.key)) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _stamp.value = 1;
      unawaited(HapticFeedback.mediumImpact());
      return;
    }
    _tapped = false;
    unawaited(_stamp.forward(from: 0));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _land();
  }

  @override
  void didUpdateWidget(covariant PassportStampBook oldWidget) {
    super.didUpdateWidget(oldWidget);
    _land();
  }

  @override
  void dispose() {
    _stamp.dispose();
    super.dispose();
  }

  Widget _book(BuildContext context) {
    final s = context.sovo;
    final page = widget.stamps.length <= PassportStampBook.perPage
        ? widget.stamps
        : widget.stamps.sublist(
            widget.stamps.length - PassportStampBook.perPage,
          );
    final pageNumber = math.max(
      1,
      (widget.stamps.length / PassportStampBook.perPage).ceil(),
    );
    final fresh = _fresh;
    // The same navy as the passport booklet above it.
    const cover = SovoHues.passportNavy, onCover = SovoHues.whiteAE6;
    return Container(
      key: const ValueKey('passport-book'),
      padding: const EdgeInsets.all(SocoTokens.space4),
      decoration: BoxDecoration(
        color: cover,
        borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
        boxShadow: [
          BoxShadow(
            color: context.sovo.elevatedShadow,
            blurRadius: 24,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(
                    context,
                    'travel.stampPage',
                  ).replaceAll('{n}', '$pageNumber'),
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                    color: context.sovo.text2,
                  ).copyWith(color: onCover, letterSpacing: 1.4),
                ),
              ),
              Text(
                tr(
                  context,
                  'travel.stampCount',
                ).replaceAll('{n}', '${widget.stamps.length}'),
                key: const ValueKey('passport-stamp-count'),
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  fontWeight: FontWeight.w500,
                  height: 1.35,
                  color: context.sovo.text2,
                ).copyWith(color: onCover, fontWeight: FontWeight.w700),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space3),
          Container(
            constraints: const BoxConstraints(minHeight: 236),
            padding: const EdgeInsets.all(SocoTokens.space3),
            decoration: BoxDecoration(
              color: s.surface,
              borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
            ),
            child: page.isEmpty
                ? Center(
                    child: _Slot(
                      label: widget.next.isEmpty
                          ? tr(context, 'travel.stampEmpty')
                          : tr(
                              context,
                              'travel.stampSlot',
                            ).replaceAll('{place}', widget.next.first.place),
                    ),
                  )
                : Wrap(
                    alignment: WrapAlignment.spaceEvenly,
                    runSpacing: SocoTokens.space2,
                    children: [
                      for (final (i, stamp) in page.indexed)
                        FractionallySizedBox(
                          widthFactor: .5,
                          child: Center(
                            child: identical(stamp, fresh)
                                ? AnimatedBuilder(
                                    animation: _stamp,
                                    builder: (context, child) => _Landing(
                                      t: _stamp.value,
                                      color: _roseText(s),
                                      child: child!,
                                    ),
                                    child: _StampMark(
                                      stamp: stamp,
                                      color: _roseText(s),
                                      shape: 0,
                                      angle: -.14,
                                      fresh: true,
                                    ),
                                  )
                                : _StampMark(
                                    stamp: stamp,
                                    // Text roles, so names read on the
                                    // page in dark mode too.
                                    color: [
                                      s.accent,
                                      s.secondary,
                                      _greenText(s),
                                      _tealText(s),
                                    ][i % 4],
                                    shape: i % 3,
                                    angle: _angleFor(stamp, i),
                                  ),
                          ),
                        ),
                    ],
                  ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fresh = _fresh;
    final still = MediaQuery.disableAnimationsOf(context);
    final title = fresh == null
        ? tr(context, 'travel.stamps')
        : tr(context, 'travel.stampWelcome').replaceAll('{place}', fresh.place);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Semantics(
          header: true,
          child: Text(
            title,
            key: const ValueKey('passport-stamp-title'),
            style: TextStyle(
              fontSize: SocoTokens.section,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: context.sovo.text,
            ),
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        Semantics(
          container: true,
          label: [
            tr(
              context,
              'travel.stampCount',
            ).replaceAll('{n}', '${widget.stamps.length}'),
            for (final stamp in widget.stamps)
              '${stamp.place} ${stamp.shortDate}',
          ].join(', '),
          child: ExcludeSemantics(
            child: GestureDetector(
              // Sideways only, so the screen still scrolls up and down.
              onHorizontalDragStart: still
                  ? null
                  : (_) => setState(() => _dragging = true),
              onHorizontalDragUpdate: still
                  ? null
                  : (details) => setState(
                      () => _tilt = (_tilt + details.delta.dx / 120).clamp(
                        -1.0,
                        1.0,
                      ),
                    ),
              onHorizontalDragEnd: still
                  ? null
                  : (_) => setState(() {
                      _dragging = false;
                      _tilt = 0;
                    }),
              onHorizontalDragCancel: still
                  ? null
                  : () => setState(() {
                      _dragging = false;
                      _tilt = 0;
                    }),
              child: TweenAnimationBuilder<double>(
                tween: Tween(end: still ? 0 : _tilt),
                duration: _dragging || still
                    ? Duration.zero
                    : SocoTokens.motionSlow,
                curve: Curves.easeOutBack,
                builder: (context, tilt, child) => Transform(
                  key: const ValueKey('passport-tilt'),
                  alignment: Alignment.center,
                  transform: Matrix4.identity()
                    ..setEntry(3, 2, .0012)
                    ..rotateX(still ? 0 : .1)
                    ..rotateY(-.16 * tilt),
                  child: child,
                ),
                child: _book(context),
              ),
            ),
          ),
        ),
        if (widget.next.isNotEmpty) ...[
          const SizedBox(height: SocoTokens.space5),
          Text(
            tr(context, 'travel.nextStamps'),
            style: TextStyle(
              fontSize: SocoTokens.label,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: context.sovo.text,
            ).copyWith(color: context.sovo.text2),
          ),
          const SizedBox(height: SocoTokens.space2),
          Row(
            children: [
              for (final (i, stamp) in widget.next.indexed) ...[
                if (i > 0) const SizedBox(width: SocoTokens.space2),
                Expanded(
                  child: _NextStamp(
                    key: ValueKey('passport-next-$i'),
                    stamp: stamp,
                    color: i.isEven
                        ? context.sovo.secondary
                        : _greenText(context.sovo),
                  ),
                ),
              ],
            ],
          ),
        ],
      ],
    );
  }
}

/// A steady tilt per place, so stamps do not jump between visits: 6 to 14
/// degrees, leaning left and right in turn.
double _angleFor(PassportStamp stamp, int index) {
  final hash = stamp.key.codeUnits.fold<int>(
    7,
    (h, c) => (h * 31 + c) & 0xffff,
  );
  final degrees = 6 + hash % 9;
  return (index.isEven ? -degrees : degrees) * math.pi / 180;
}

/// The fresh stamp falling onto the page: large and turned, then pressed
/// flat with a ring of ink spreading out.
class _Landing extends StatelessWidget {
  const _Landing({required this.t, required this.color, required this.child});

  final double t;
  final Color color;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (t >= 1) return child;
    final fall = Curves.easeIn.transform((t / .55).clamp(0.0, 1.0));
    final settle = ((t - .55) / .45).clamp(0.0, 1.0);
    final scale = t < .55
        ? 2.6 - 1.68 * fall
        : .92 + .08 * Curves.elasticOut.transform(settle);
    return Stack(
      key: const ValueKey('passport-stamp-landing'),
      alignment: Alignment.center,
      clipBehavior: Clip.none,
      children: [
        if (t >= .5)
          Opacity(
            opacity: (.5 * (1 - settle)).clamp(0.0, 1.0),
            child: Transform.scale(
              scale: .6 + 1.1 * settle,
              child: Container(
                width: 120,
                height: 120,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: RadialGradient(
                    colors: [
                      color.withValues(alpha: .4),
                      color.withValues(alpha: 0),
                    ],
                  ),
                ),
              ),
            ),
          ),
        Opacity(
          opacity: (t / .3).clamp(0.0, 1.0),
          child: Transform.rotate(
            angle: -.3 * (1 - fall),
            child: Transform.scale(scale: scale, child: child),
          ),
        ),
      ],
    );
  }
}

class _StampMark extends StatelessWidget {
  const _StampMark({
    required this.stamp,
    required this.color,
    required this.shape,
    required this.angle,
    this.fresh = false,
  });

  final PassportStamp stamp;
  final Color color;

  /// 0 round, 1 rectangle, 2 dashed oval.
  final int shape;
  final double angle;
  final bool fresh;

  @override
  Widget build(BuildContext context) {
    final size = fresh ? 112.0 : 96.0;
    final label =
        TextStyle(
          fontSize: SocoTokens.caption,
          fontWeight: FontWeight.w500,
          height: 1.35,
          color: context.sovo.text2,
        ).copyWith(
          color: color,
          fontWeight: FontWeight.w700,
          letterSpacing: 1.2,
          height: 1.1,
        );
    final body = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (fresh)
          AppIcon(LucideIcons.plane, size: SocoTokens.iconSm, color: color),
        Text(
          stamp.place.toUpperCase(),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: label,
        ),
        Text(
          stamp.shortDate,
          style:
              TextStyle(
                fontSize: SocoTokens.label,
                fontWeight: FontWeight.w700,
                height: 1.35,
                color: context.sovo.text,
              ).copyWith(
                color: color,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
        ),
      ],
    );
    return Opacity(
      opacity: fresh ? 1 : .85,
      child: Transform.rotate(
        angle: angle,
        child: Container(
          key: ValueKey('passport-stamp-${stamp.key}'),
          width: shape == 1 ? size * 1.15 : size,
          height: shape == 0 ? size : size * .7,
          padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space2),
          alignment: Alignment.center,
          decoration: shape == 2
              ? null
              : BoxDecoration(
                  border: Border.all(color: color, width: fresh ? 4 : 3),
                  borderRadius: BorderRadius.circular(
                    shape == 0 ? SocoTokens.radiusFull : SocoTokens.radiusMd,
                  ),
                ),
          child: shape == 2
              ? CustomPaint(
                  painter: _DashedOval(color),
                  child: Center(child: body),
                )
              : body,
        ),
      ),
    );
  }
}

class _DashedOval extends CustomPainter {
  const _DashedOval(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3;
    final oval = Path()
      ..addRRect(
        RRect.fromRectAndRadius(
          Offset.zero & size,
          Radius.circular(size.shortestSide / 2),
        ),
      );
    for (final metric in oval.computeMetrics()) {
      for (var d = 0.0; d < metric.length; d += 10) {
        canvas.drawPath(metric.extractPath(d, d + 6), paint);
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedOval old) => old.color != color;
}

class _Slot extends StatelessWidget {
  const _Slot({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 132,
    height: 132,
    child: CustomPaint(
      painter: _DashedOval(context.sovo.line),
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(SocoTokens.space3),
          child: Text(
            label,
            key: const ValueKey('passport-stamp-slot'),
            textAlign: TextAlign.center,
            style: TextStyle(
              fontSize: SocoTokens.label,
              fontWeight: FontWeight.w700,
              height: 1.35,
              color: context.sovo.text,
            ).copyWith(color: context.sovo.text2),
          ),
        ),
      ),
    ),
  );
}

class _NextStamp extends StatelessWidget {
  const _NextStamp({super.key, required this.stamp, required this.color});

  final PassportStamp stamp;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final initials = stamp.place.characters.take(2).toString().toUpperCase();
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space3,
        vertical: SocoTokens.space2,
      ),
      decoration: BoxDecoration(
        color: context.sovo.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        border: Border.all(color: context.sovo.line),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 34,
            height: 34,
            child: CustomPaint(
              painter: _DashedOval(color),
              child: Center(
                child: Text(
                  initials,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                    color: context.sovo.text2,
                  ).copyWith(color: color, fontWeight: FontWeight.w700),
                ),
              ),
            ),
          ),
          const SizedBox(width: SocoTokens.space2),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  stamp.place,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: SocoTokens.label,
                    fontWeight: FontWeight.w700,
                    height: 1.35,
                    color: context.sovo.text,
                  ),
                ),
                Text(
                  stamp.shortDate,
                  style: TextStyle(
                    fontSize: SocoTokens.caption,
                    fontWeight: FontWeight.w500,
                    height: 1.35,
                    color: context.sovo.text2,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

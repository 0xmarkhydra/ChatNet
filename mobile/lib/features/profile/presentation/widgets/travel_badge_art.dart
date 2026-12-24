import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/dark_mode.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../models/travel_badge_models.dart';
import '../../../../core/theme/sovo_hues.dart';

/// The design's 5-layer badge (page 07b, BD-00): L1 base, L2 aura, L3 emblem,
/// L4 sparkles, L5 glint. A badge that is not unlocked hides L2/L4/L5 and is
/// desaturated. With reduced motion every layer stays still.
class TravelBadgeArt extends StatefulWidget {
  const TravelBadgeArt({
    super.key,
    required this.badge,
    required this.size,
    this.animate = false,
  });

  final TravelBadge badge;
  final double size;

  /// Aura pulse and emblem float, for the hero and detail stages only.
  final bool animate;

  @override
  State<TravelBadgeArt> createState() => _TravelBadgeArtState();
}

class _TravelBadgeArtState extends State<TravelBadgeArt>
    with SingleTickerProviderStateMixin {
  // One 5.6s loop holds two aura pulses (2.8s each) and the emblem float.
  late final AnimationController _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 5600),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _syncMotion();
  }

  @override
  void didUpdateWidget(TravelBadgeArt oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  void _syncMotion() {
    final run =
        widget.animate &&
        widget.badge.unlocked &&
        !MediaQuery.disableAnimationsOf(context);
    if (run && !_motion.isAnimating) {
      _motion.repeat();
    } else if (!run && _motion.isAnimating) {
      _motion.stop();
      _motion.value = 0;
    }
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  static const _greyscale = ColorFilter.matrix([
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0.2126, 0.7152, 0.0722, 0, 0, //
    0, 0, 0, 0.55, 0,
  ]);

  @override
  Widget build(BuildContext context) {
    final s = widget.size;
    final badge = widget.badge;
    final lit = badge.unlocked;
    Widget image(String asset, double side) => Image.asset(
      asset,
      width: side,
      height: side,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      // A missing asset must not break the grid.
      errorBuilder: (_, _, _) => SizedBox.square(dimension: side),
    );
    final art = AnimatedBuilder(
      animation: _motion,
      builder: (context, _) {
        final t = _motion.value * 2 * math.pi;
        final pulse = 1 + 0.06 * math.sin(t * 2);
        final float = s * 0.03 * math.sin(t);
        return Stack(
          alignment: Alignment.center,
          children: [
            image(badge.baseAsset, s * 0.92),
            if (lit)
              Transform.scale(
                scale: pulse,
                child: Container(
                  width: s * 0.66,
                  height: s * 0.66,
                  decoration: const BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(
                      colors: [SovoHues.violet300A88, SovoHues.violet600A00],
                    ),
                  ),
                ),
              ),
            Transform.translate(
              offset: Offset(0, float),
              child: image(badge.emblemAsset, s * 0.66),
            ),
            if (lit) ..._sparkles(s),
            if (lit)
              Positioned(
                left: s * 0.42,
                top: s * 0.14,
                child: IgnorePointer(
                  child: Container(
                    width: s * 0.18,
                    height: s * 0.45,
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(s * 0.2),
                      gradient: const LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [SovoHues.whiteA4E, SovoHues.whiteA00],
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
    // Badge art keeps its own colours under the legacy dark filter.
    return ExcludeSemantics(
      child: DarkImageGuard(
        child: SizedBox.square(
          dimension: s,
          child: lit ? art : ColorFiltered(colorFilter: _greyscale, child: art),
        ),
      ),
    );
  }

  List<Widget> _sparkles(double s) => [
    Positioned(
      right: s * 0.08,
      top: s * 0.08,
      child: AppIcon(
        LucideIcons.sparkle,
        size: s * 0.12,
        color: SovoHues.badgeCream,
      ),
    ),
    Positioned(
      left: s * 0.1,
      bottom: s * 0.12,
      child: AppIcon(
        LucideIcons.sparkle,
        size: s * 0.09,
        color: SovoHues.badgeRose,
      ),
    ),
  ];
}

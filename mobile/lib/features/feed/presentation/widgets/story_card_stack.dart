import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../../../core/theme/soco_tokens.dart';

/// Paint-only transition layer; the caller owns playback and gesture state.
class StoryCardStack extends StatelessWidget {
  const StoryCardStack({
    super.key,
    required this.motion,
    required this.horizontalOffset,
    required this.verticalOffset,
    required this.previous,
    required this.next,
    required this.target,
    required this.previews,
    required this.child,
  });

  final Listenable motion;
  final double Function() horizontalOffset;
  final double Function() verticalOffset;
  final int? previous, next, target;
  final Map<int, Widget> previews;
  final Widget child;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final width = math.max(1.0, constraints.maxWidth);
      final height = math.max(1.0, constraints.maxHeight);
      final reduceMotion = MediaQuery.disableAnimationsOf(context);
      return AnimatedBuilder(
        animation: motion,
        child: child,
        builder: (context, child) {
          final groupOffset = horizontalOffset();
          final dismissOffset = verticalOffset();
          final fraction = (groupOffset / width).clamp(-1.0, 1.0);
          final shrink = reduceMotion
              ? 1.0
              : 1 - (dismissOffset / height).clamp(0.0, 1.0) * .35;
          final neighbor =
              target ??
              (fraction == 0
                  ? null
                  : fraction < 0
                  ? next
                  : previous);
          final direction = fraction < 0 ? 1.0 : -1.0;
          final progress = fraction.abs();
          final stacking = fraction != 0 && neighbor != null && !reduceMotion;
          return Stack(
            fit: StackFit.expand,
            children: [
              Transform.translate(
                offset: Offset(
                  stacking ? -direction * width * .06 * progress : groupOffset,
                  dismissOffset,
                ),
                child: Transform.scale(
                  scale: shrink * (stacking ? 1 - .12 * progress : 1),
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      child!,
                      if (stacking)
                        IgnorePointer(
                          child: ClipRRect(
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusMd,
                            ),
                            child: ColoredBox(
                              color: Colors.black.withValues(
                                alpha: .35 * progress,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
              if (fraction != 0 && neighbor != null)
                IgnorePointer(
                  child: Transform.translate(
                    offset: Offset((fraction + direction) * width, 0),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                      child: ColoredBox(
                        color: Colors.black,
                        child: previews[neighbor],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      );
    },
  );
}

import 'package:flutter/material.dart';

import '../../../../core/theme/sovo_tokens.dart';

/// Reveals a message's text in reading order with a light sweep whenever the
/// text it shows changes, such as when a translation arrives or the reader
/// switches between the translation and the original.
///
/// The first build never animates, so scrolling a translated history stays
/// calm; only a change of [revealToken] plays the reveal. With the system's
/// reduce-motion setting on, the text simply changes.
class TranslateReveal extends StatefulWidget {
  const TranslateReveal({
    super.key,
    required this.revealToken,
    required this.child,
    this.sweepColor,
  });

  /// Identifies what [child] shows. A new value plays the reveal.
  final Object revealToken;
  final Widget child;

  /// Colour of the band that crosses the text; the theme's primary by default.
  final Color? sweepColor;

  /// How long one reveal takes: within SovoMotion, two slow steps.
  static const duration = Duration(milliseconds: 640);

  @override
  State<TranslateReveal> createState() => _TranslateRevealState();
}

class _TranslateRevealState extends State<TranslateReveal>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: TranslateReveal.duration,
    // Reduce motion is read from MediaQuery in didUpdateWidget.
    animationBehavior: AnimationBehavior.preserve,
  );

  @override
  void didUpdateWidget(covariant TranslateReveal oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.revealToken == widget.revealToken) return;
    if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
      _controller.value = 1;
      return;
    }
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final sweep = widget.sweepColor ?? context.sovo.primary;
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (context, child) {
        if (!_controller.isAnimating) return child!;
        final t = Curves.easeOutCubic.transform(_controller.value);
        // The edge of the revealed area runs from the top-left corner to the
        // bottom-right one, so lines appear in reading order.
        final edge = -0.2 + t * 1.4;
        return ShaderMask(
          key: const ValueKey('translate-reveal-mask'),
          blendMode: BlendMode.dstIn,
          shaderCallback: (rect) => LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            // Only alpha counts for this mask.
            colors: [sweep, sweep, sweep.withValues(alpha: 0)],
            stops: [0, edge.clamp(0, 1), (edge + 0.2).clamp(0, 1)],
          ).createShader(rect),
          child: ShaderMask(
            blendMode: BlendMode.srcATop,
            shaderCallback: (rect) => LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                sweep.withValues(alpha: 0),
                sweep.withValues(alpha: .85 * (1 - t)),
                sweep.withValues(alpha: 0),
              ],
              stops: [
                (edge - 0.18).clamp(0, 1),
                edge.clamp(0, 1),
                (edge + 0.02).clamp(0, 1),
              ],
            ).createShader(rect),
            child: child,
          ),
        );
      },
    );
  }
}

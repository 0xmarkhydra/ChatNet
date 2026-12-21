import 'package:flutter/material.dart';

import '../../localization.dart';
import '../theme/soco_tokens.dart';

/// DS-15 (DS-010): one shared loading placeholder. Bars shimmer between the
/// base and highlight tokens over 1200ms; with reduced motion they stay
/// still. Screen readers hear one "loading content" label.
class SocoSkeletonColors {
  const SocoSkeletonColors._();

  static const lightBase = Color(0xFFE2E8F5);
  static const lightHighlight = Color(0xFFEEF3FF);
  static const darkBase = Color(0xFF192644);
  static const darkHighlight = Color(0xFF23314E);
}

class SocoSkeleton extends StatefulWidget {
  const SocoSkeleton({super.key, required this.child});

  /// Layout of [SocoSkeletonBar]s and [SocoSkeletonBox]es to animate.
  final Widget child;

  /// A list placeholder: [rows] rows of an avatar circle and two lines.
  static Widget list({Key? key, int rows = 4}) => SocoSkeleton(
    key: key,
    child: Column(
      children: [
        for (var i = 0; i < rows; i++)
          const Padding(
            padding: EdgeInsets.symmetric(
              horizontal: SocoTokens.space4,
              vertical: SocoTokens.space2,
            ),
            child: Row(
              children: [
                SocoSkeletonBox(size: Size.square(40), circle: true),
                SizedBox(width: SocoTokens.space3),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SocoSkeletonBar(widthFactor: .7),
                      SizedBox(height: SocoTokens.space2),
                      SocoSkeletonBar(widthFactor: .45),
                    ],
                  ),
                ),
              ],
            ),
          ),
      ],
    ),
  );

  @override
  State<SocoSkeleton> createState() => _SocoSkeletonState();
}

class _SocoSkeletonState extends State<SocoSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.stop();
      _controller.value = 0;
    } else if (!_controller.isAnimating) {
      _controller.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final base = dark
        ? SocoSkeletonColors.darkBase
        : SocoSkeletonColors.lightBase;
    final highlight = dark
        ? SocoSkeletonColors.darkHighlight
        : SocoSkeletonColors.lightHighlight;
    return Semantics(
      label: tr(context, 'common.loadingContent'),
      excludeSemantics: true,
      child: AnimatedBuilder(
        animation: _controller,
        builder: (context, child) => _SkeletonTone(
          color: Color.lerp(base, highlight, _controller.value)!,
          child: child!,
        ),
        child: widget.child,
      ),
    );
  }
}

class _SkeletonTone extends InheritedWidget {
  const _SkeletonTone({required this.color, required super.child});

  final Color color;

  static Color of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_SkeletonTone>()?.color ??
      SocoSkeletonColors.lightBase;

  @override
  bool updateShouldNotify(_SkeletonTone oldWidget) => oldWidget.color != color;
}

/// One text-line placeholder, as wide as [widthFactor] of its parent.
class SocoSkeletonBar extends StatelessWidget {
  const SocoSkeletonBar({super.key, this.widthFactor = 1, this.height = 10});

  final double widthFactor;
  final double height;

  @override
  Widget build(BuildContext context) => FractionallySizedBox(
    alignment: AlignmentDirectional.centerStart,
    widthFactor: widthFactor,
    child: Container(
      height: height,
      decoration: BoxDecoration(
        color: _SkeletonTone.of(context),
        borderRadius: BorderRadius.circular(height / 2),
      ),
    ),
  );
}

/// A block placeholder for an avatar, a thumbnail or a card.
class SocoSkeletonBox extends StatelessWidget {
  const SocoSkeletonBox({super.key, required this.size, this.circle = false});

  final Size size;
  final bool circle;

  @override
  Widget build(BuildContext context) => Container(
    width: size.width,
    height: size.height,
    decoration: BoxDecoration(
      color: _SkeletonTone.of(context),
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle ? null : BorderRadius.circular(SocoTokens.radiusMd),
    ),
  );
}

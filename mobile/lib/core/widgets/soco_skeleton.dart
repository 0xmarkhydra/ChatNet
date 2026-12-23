import 'package:flutter/material.dart';

import '../../localization.dart';
import '../theme/soco_dark_theme.dart';
import '../theme/soco_motion_preference.dart';
import '../theme/soco_tokens.dart';

/// DS-010 / FigCraft DS-15: reusable skeleton loading primitives.
/// Light: #E2E8F5 <-> #EEF3FF, Dark: #192644 <-> #23314E, 1200ms linear pulse.
/// Honors Reduce Motion by holding the static base color.
class SocoSkeletonScope extends StatefulWidget {
  const SocoSkeletonScope({super.key, required this.child});

  final Widget child;

  @override
  State<SocoSkeletonScope> createState() => _SocoSkeletonScopeState();
}

class _SocoSkeletonScopeState extends State<SocoSkeletonScope>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1200),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        (SocoMotionScope.maybeOf(context)?.value ?? false);
    if (reduced) {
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
    final base = dark ? SocoDarkColors.skeletonBase : SocoTokens.skeletonBase;
    final highlight = dark
        ? SocoDarkColors.skeletonHighlight
        : SocoTokens.skeletonHighlight;
    return Semantics(
      label: tr(context, 'common.loadingContent'),
      child: ExcludeSemantics(
        child: AnimatedBuilder(
          animation: _controller,
          builder: (context, _) => _SkeletonColorScope(
            color: Color.lerp(base, highlight, _controller.value) ?? base,
            child: widget.child,
          ),
        ),
      ),
    );
  }
}

class _SkeletonColorScope extends InheritedWidget {
  const _SkeletonColorScope({required this.color, required super.child});

  final Color color;

  static Color of(BuildContext context) {
    final scope = context
        .dependOnInheritedWidgetOfExactType<_SkeletonColorScope>();
    if (scope != null) return scope.color;
    return Theme.of(context).brightness == Brightness.dark
        ? SocoDarkColors.skeletonBase
        : SocoTokens.skeletonBase;
  }

  @override
  bool updateShouldNotify(_SkeletonColorScope oldWidget) =>
      oldWidget.color != color;
}

class SocoSkeletonBox extends StatelessWidget {
  const SocoSkeletonBox({
    super.key,
    this.width,
    required this.height,
    this.radius = SocoTokens.radiusSm,
    this.circle = false,
  });

  final double? width;
  final double height;
  final double radius;
  final bool circle;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: _SkeletonColorScope.of(context),
      shape: circle ? BoxShape.circle : BoxShape.rectangle,
      borderRadius: circle ? null : BorderRadius.circular(radius),
    ),
    child: SizedBox(width: width ?? double.infinity, height: height),
  );
}

/// 1 · Inbox conversation row skeleton (replaces full-screen spinner).
class SocoInboxRowSkeleton extends StatelessWidget {
  const SocoInboxRowSkeleton({super.key, this.avatarSize = 44});

  final double avatarSize;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(
      horizontal: SocoTokens.space3,
      vertical: SocoTokens.space2,
    ),
    child: Row(
      children: [
        SocoSkeletonBox(width: avatarSize, height: avatarSize, circle: true),
        const SizedBox(width: SocoTokens.space3),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: const [
              FractionallySizedBox(
                widthFactor: 0.52,
                child: SocoSkeletonBox(height: 12, radius: 6),
              ),
              SizedBox(height: SocoTokens.space2),
              FractionallySizedBox(
                widthFactor: 0.84,
                child: SocoSkeletonBox(height: 10, radius: 5),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

/// List wrapper for inbox loading states.
class SocoInboxSkeletonList extends StatelessWidget {
  const SocoInboxSkeletonList({super.key, this.count = 6});

  final int count;

  @override
  Widget build(BuildContext context) => SocoSkeletonScope(
    child: ListView.builder(
      key: const ValueKey('inbox-skeleton-list'),
      physics: const NeverScrollableScrollPhysics(),
      padding: const EdgeInsets.symmetric(vertical: SocoTokens.space2),
      itemCount: count,
      itemBuilder: (_, _) => const SocoInboxRowSkeleton(),
    ),
  );
}

/// 2a · Chat bubble loading placeholders.
class SocoChatBubbleSkeleton extends StatelessWidget {
  const SocoChatBubbleSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SocoSkeletonScope(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FractionallySizedBox(
            widthFactor: 0.58,
            child: SocoSkeletonBox(height: 38, radius: SocoTokens.radiusLg),
          ),
        ),
        const SizedBox(height: SocoTokens.space3),
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: FractionallySizedBox(
            widthFactor: 0.52,
            child: SocoSkeletonBox(height: 38, radius: SocoTokens.radiusLg),
          ),
        ),
      ],
    ),
  );
}

/// 2b · Two-line comment translation skeleton (UP-03 / SOC-008).
class SocoCommentTranslationSkeleton extends StatelessWidget {
  const SocoCommentTranslationSkeleton({super.key});

  @override
  Widget build(BuildContext context) => SocoSkeletonScope(
    child: Padding(
      padding: const EdgeInsets.only(top: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          FractionallySizedBox(
            widthFactor: 0.9,
            child: SocoSkeletonBox(height: 12, radius: SocoTokens.radiusSm),
          ),
          SizedBox(height: 6),
          FractionallySizedBox(
            widthFactor: 0.6,
            child: SocoSkeletonBox(height: 12, radius: SocoTokens.radiusSm),
          ),
        ],
      ),
    ),
  );
}

/// 3 · Feed post card skeleton.
class SocoFeedCardSkeleton extends StatelessWidget {
  const SocoFeedCardSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return SocoSkeletonScope(
      child: Container(
        margin: const EdgeInsets.symmetric(
          horizontal: SocoTokens.space4,
          vertical: SocoTokens.space2,
        ),
        padding: const EdgeInsets.all(SocoTokens.space4),
        decoration: BoxDecoration(
          color: scheme.surface,
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          border: Border.all(color: scheme.outlineVariant),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: const [
            Row(
              children: [
                SocoSkeletonBox(width: 32, height: 32, circle: true),
                SizedBox(width: SocoTokens.space2),
                SocoSkeletonBox(width: 128, height: 10, radius: 5),
              ],
            ),
            SizedBox(height: SocoTokens.space3),
            FractionallySizedBox(
              widthFactor: 0.96,
              child: SocoSkeletonBox(height: 10, radius: 5),
            ),
            SizedBox(height: SocoTokens.space2),
            FractionallySizedBox(
              widthFactor: 0.72,
              child: SocoSkeletonBox(height: 10, radius: 5),
            ),
            SizedBox(height: SocoTokens.space3),
            SocoSkeletonBox(height: 96, radius: SocoTokens.radiusMd),
          ],
        ),
      ),
    );
  }
}

/// 4 · Three-column shared media grid skeleton.
class SocoMediaGridSkeleton extends StatelessWidget {
  const SocoMediaGridSkeleton({super.key, this.rows = 2});

  final int rows;

  @override
  Widget build(BuildContext context) => SocoSkeletonScope(
    child: Column(
      children: [
        for (var r = 0; r < rows; r++) ...[
          if (r > 0) const SizedBox(height: SocoTokens.space2),
          const Row(
            children: [
              Expanded(child: SocoSkeletonBox(height: 84, radius: 10)),
              SizedBox(width: SocoTokens.space2),
              Expanded(child: SocoSkeletonBox(height: 84, radius: 10)),
              SizedBox(width: SocoTokens.space2),
              Expanded(child: SocoSkeletonBox(height: 84, radius: 10)),
            ],
          ),
        ],
      ],
    ),
  );
}

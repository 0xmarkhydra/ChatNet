import 'package:flutter/material.dart';

import '../../theme/sovo_tokens.dart';
import '../app_icon.dart';
import 'sovo_button.dart';

/// What a screen shows when it has nothing to list yet: an icon, a short
/// title, an explanation and, ideally, the action that fills it.
///
/// [compact] lays it out as a row inside a section (for example the
/// highlights strip on a profile) instead of centred in a whole page.
class SovoEmptyState extends StatelessWidget {
  const SovoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
    this.action,
    this.compact = false,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  /// A ready-made action, for screens that need more than one button.
  /// Used instead of [actionLabel] / [onAction] when given.
  final Widget? action;
  final bool compact;

  Widget? _action() {
    if (action != null) return action;
    if (actionLabel == null || onAction == null) return null;
    return SovoButton(
      label: actionLabel!,
      onPressed: onAction,
      variant: SovoButtonVariant.secondary,
      size: compact ? SovoButtonSize.small : SovoButtonSize.medium,
    );
  }

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    final button = _action();
    final badge = ExcludeSemantics(
      child: Container(
        width: compact ? 44 : 64,
        height: compact ? 44 : 64,
        decoration: BoxDecoration(color: c.primarySoft, shape: BoxShape.circle),
        child: Center(
          child: AppIcon(icon, size: compact ? 20 : 28, color: c.onPrimarySoft),
        ),
      ),
    );
    if (compact) {
      return Padding(
        padding: const EdgeInsets.symmetric(vertical: SovoSpace.s3),
        child: Row(
          children: [
            badge,
            const SizedBox(width: SovoSpace.s3),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(title, style: SovoText.labelStyle(context)),
                  if (message != null) ...[
                    const SizedBox(height: 2),
                    Text(message!, style: SovoText.secondary(context)),
                  ],
                ],
              ),
            ),
            if (button != null) ...[
              const SizedBox(width: SovoSpace.s3),
              button,
            ],
          ],
        ),
      );
    }
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SovoSpace.s8,
          vertical: SovoSpace.s6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            _Floating(color: c.primarySoft, child: badge),
            const SizedBox(height: SovoSpace.s4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: SovoText.title(context),
            ),
            if (message != null) ...[
              const SizedBox(height: SovoSpace.s1 + 2),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: SovoText.secondary(context),
              ),
            ],
            if (button != null) ...[
              const SizedBox(height: SovoSpace.s5),
              button,
            ],
          ],
        ),
      ),
    );
  }
}

/// The empty-state badge breathing gently: it floats up and down a few
/// pixels while a soft ring swells and fades behind it. Reduce motion
/// keeps it still.
class _Floating extends StatefulWidget {
  const _Floating({required this.color, required this.child});

  final Color color;
  final Widget child;

  static const period = Duration(milliseconds: 2800);

  @override
  State<_Floating> createState() => _FloatingState();
}

class _FloatingState extends State<_Floating>
    with SingleTickerProviderStateMixin {
  late final AnimationController _breath;

  @override
  void initState() {
    super.initState();
    _breath = AnimationController(
      vsync: this,
      duration: _Floating.period,
      // Reduce motion is read from MediaQuery below.
      animationBehavior: AnimationBehavior.preserve,
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (MediaQuery.disableAnimationsOf(context)) {
      _breath
        ..stop()
        ..value = 0;
    } else if (!_breath.isAnimating) {
      _breath.repeat(reverse: true);
    }
  }

  @override
  void dispose() {
    _breath.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Still, the badge looks exactly as it did before it learned to move.
    if (MediaQuery.disableAnimationsOf(context)) {
      return KeyedSubtree(
        key: const ValueKey('sovo-empty-floating'),
        child: widget.child,
      );
    }
    return _breathing();
  }

  Widget _breathing() => AnimatedBuilder(
    animation: _breath,
    child: widget.child,
    builder: (context, child) {
      final t = Curves.easeInOut.transform(_breath.value);
      return Stack(
        key: const ValueKey('sovo-empty-floating'),
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          Transform.scale(
            scale: 1 + .22 * t,
            child: Opacity(
              opacity: .6 * (1 - t),
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: widget.color,
                ),
              ),
            ),
          ),
          Transform.translate(offset: Offset(0, -4 * t), child: child),
        ],
      );
    },
  );
}

/// What a screen shows when loading failed: what went wrong and a way to
/// try again. Use instead of a bare error string.
class SovoErrorState extends StatelessWidget {
  const SovoErrorState({
    super.key,
    required this.title,
    required this.retryLabel,
    required this.onRetry,
    this.message,
    this.icon = LucideIcons.cloudOff,
    this.compact = false,
  });

  final String title;
  final String? message;
  final String retryLabel;
  final VoidCallback? onRetry;
  final IconData icon;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    final retry = SovoButton(
      label: retryLabel,
      icon: LucideIcons.rotateCw,
      onPressed: onRetry,
      variant: SovoButtonVariant.secondary,
      size: compact ? SovoButtonSize.small : SovoButtonSize.medium,
    );
    final badge = ExcludeSemantics(
      child: Container(
        width: compact ? 44 : 64,
        height: compact ? 44 : 64,
        decoration: BoxDecoration(
          color: c.tint(c.danger),
          shape: BoxShape.circle,
        ),
        child: Center(
          child: AppIcon(
            icon,
            size: compact ? 20 : 28,
            color: c.onTint(c.danger),
          ),
        ),
      ),
    );
    if (compact) {
      return Semantics(
        liveRegion: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: SovoSpace.s3),
          child: Row(
            children: [
              badge,
              const SizedBox(width: SovoSpace.s3),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(title, style: SovoText.labelStyle(context)),
                    if (message != null) ...[
                      const SizedBox(height: 2),
                      Text(message!, style: SovoText.secondary(context)),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: SovoSpace.s3),
              retry,
            ],
          ),
        ),
      );
    }
    return Semantics(
      liveRegion: true,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SovoSpace.s8,
            vertical: SovoSpace.s6,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              badge,
              const SizedBox(height: SovoSpace.s4),
              Text(
                title,
                textAlign: TextAlign.center,
                style: SovoText.title(context),
              ),
              if (message != null) ...[
                const SizedBox(height: SovoSpace.s1 + 2),
                Text(
                  message!,
                  textAlign: TextAlign.center,
                  style: SovoText.secondary(context),
                ),
              ],
              const SizedBox(height: SovoSpace.s5),
              retry,
            ],
          ),
        ),
      ),
    );
  }
}

/// A calm loading placeholder with an optional caption, announced to
/// screen readers. Use instead of a bare spinner in the middle of a page.
class SovoLoadingState extends StatelessWidget {
  const SovoLoadingState({super.key, this.label});

  final String? label;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    return Semantics(
      liveRegion: true,
      label: label,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(SovoSpace.s6),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 28,
                child: CircularProgressIndicator(
                  strokeWidth: 2.5,
                  color: c.accent,
                ),
              ),
              if (label != null) ...[
                const SizedBox(height: SovoSpace.s3),
                ExcludeSemantics(
                  child: Text(
                    label!,
                    textAlign: TextAlign.center,
                    style: SovoText.secondary(context),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

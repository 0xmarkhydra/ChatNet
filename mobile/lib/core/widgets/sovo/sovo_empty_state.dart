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

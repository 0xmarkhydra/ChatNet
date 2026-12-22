import 'package:flutter/material.dart';

import '../../../../theme.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';

/// Metadata for a message that is still in the local outbox.
class PendingMessageDelivery extends StatelessWidget {
  const PendingMessageDelivery({
    super.key,
    required this.label,
    required this.labelKey,
    required this.failed,
    required this.retryLabel,
    this.onRetry,
  });

  final String label;
  final Key? labelKey;
  final bool failed;
  final String retryLabel;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final style = Theme.of(context).textTheme.bodySmall;
    final danger = context.sovo.isDark
        ? Theme.of(context).colorScheme.error
        : SocoTokens.danger;
    final color = failed
        ? danger
        : context.sovo.isDark
        ? context.sovo.text2
        : socoMuted;
    return Wrap(
      alignment: WrapAlignment.end,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 4,
      children: [
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              failed ? LucideIcons.circleAlert : LucideIcons.clock,
              size: 14,
              color: color,
            ),
            const SizedBox(width: 4),
            Flexible(
              child: Text(
                label,
                key: labelKey,
                style: style?.copyWith(color: color),
              ),
            ),
          ],
        ),
        if (onRetry != null)
          TextButton.icon(
            key: const ValueKey('chat-delivery-retry'),
            onPressed: onRetry,
            icon: const AppIcon(LucideIcons.refreshCw, size: 14),
            label: Text(retryLabel),
            style: TextButton.styleFrom(
              foregroundColor: danger,
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
          ),
      ],
    );
  }
}

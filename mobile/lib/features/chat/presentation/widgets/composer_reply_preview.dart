import 'package:flutter/material.dart';

import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

class ComposerReplyPreview extends StatelessWidget {
  const ComposerReplyPreview({
    super.key,
    required this.sender,
    required this.quote,
    required this.onClear,
  });

  final String sender;
  final String quote;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final title = sender.isEmpty
        ? tr(context, 'feed.reply')
        : tr(context, 'chat.replyPreviewTitle').replaceFirst('{name}', sender);
    return Container(
      constraints: const BoxConstraints(minHeight: 48),
      padding: const EdgeInsets.fromLTRB(9, 2, 2, 2),
      margin: const EdgeInsets.only(bottom: 6),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 28,
            decoration: BoxDecoration(
              color: scheme.primary,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  key: const ValueKey('composer-reply-title'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: scheme.onSurface,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (quote.isNotEmpty)
                  Text(
                    quote,
                    key: const ValueKey('composer-reply-quote'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            key: const ValueKey('composer-reply-clear'),
            onPressed: onClear,
            tooltip: tr(context, 'chat.replyPreviewClear'),
            style: IconButton.styleFrom(
              minimumSize: const Size.square(44),
              tapTargetSize: MaterialTapTargetSize.padded,
              foregroundColor: scheme.onSurfaceVariant,
              backgroundColor: Colors.transparent,
              padding: EdgeInsets.zero,
            ),
            icon: const AppIcon(LucideIcons.x, size: 17),
          ),
        ],
      ),
    );
  }
}

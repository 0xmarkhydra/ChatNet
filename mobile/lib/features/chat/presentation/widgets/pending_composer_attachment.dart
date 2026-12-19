import 'package:flutter/material.dart';

import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

class PendingComposerAttachment extends StatelessWidget {
  const PendingComposerAttachment({
    super.key,
    required this.name,
    required this.onRemove,
  });

  final String name;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final displayName = name.isEmpty
        ? tr(context, 'chat.pendingAttachment')
        : name;
    final removeLabel = tr(
      context,
      'chat.removePendingAttachment',
    ).replaceFirst('{name}', displayName);
    return Material(
      color: colors.surfaceContainerLow,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsetsDirectional.only(start: 10, end: 2),
        child: Row(
          children: [
            AppIcon(LucideIcons.fileText, color: colors.primary, size: 18),
            const SizedBox(width: 6),
            Expanded(
              child: Text(
                displayName,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurface,
                ),
              ),
            ),
            IconButton(
              tooltip: removeLabel,
              onPressed: onRemove,
              style: IconButton.styleFrom(
                minimumSize: const Size.square(44),
                tapTargetSize: MaterialTapTargetSize.padded,
                foregroundColor: colors.onSurfaceVariant,
                backgroundColor: Colors.transparent,
                padding: EdgeInsets.zero,
              ),
              icon: const AppIcon(LucideIcons.x, size: 17),
            ),
          ],
        ),
      ),
    );
  }
}

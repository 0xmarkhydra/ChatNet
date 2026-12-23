import 'package:flutter/material.dart';

import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

class GroupPollChoice extends StatelessWidget {
  const GroupPollChoice({
    super.key,
    required this.label,
    required this.count,
    required this.total,
    required this.selected,
    this.onVote,
  });

  final String label;
  final int count;
  final int total;
  final bool selected;
  final VoidCallback? onVote;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final sovo = context.sovo;
    final share = total == 0 ? 0.0 : (count / total).clamp(0.0, 1.0).toDouble();
    final countLabel = tr(
      context,
      'chat.pollVoteCount',
    ).replaceFirst('{count}', '$count');
    final primary = selected ? sovo.accent : sovo.text2;
    return Semantics(
      selected: selected,
      child: OutlinedButton(
        onPressed: onVote,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
          side: BorderSide(
            color: selected ? sovo.accent : colors.outlineVariant,
          ),
          backgroundColor: selected ? sovo.primarySoft : null,
          disabledBackgroundColor: selected ? sovo.primarySoft : null,
          foregroundColor: selected ? sovo.text : colors.onSurface,
          disabledForegroundColor: selected
              ? sovo.text
              : colors.onSurfaceVariant,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: Column(
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                AppIcon(
                  selected ? LucideIcons.circleCheck : LucideIcons.circle,
                  size: 16,
                  color: primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 8),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(countLabel, textAlign: TextAlign.end),
                    Text('${(share * 100).round()}%', textAlign: TextAlign.end),
                  ],
                ),
              ],
            ),
            const SizedBox(height: 4),
            ExcludeSemantics(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: share,
                  minHeight: 5,
                  backgroundColor: colors.surfaceContainerHighest,
                  color: primary,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../chat_mentions.dart';
import '../../../../localization.dart';
import '../../../../widgets.dart';

class ComposerMentionSuggestions extends StatelessWidget {
  const ComposerMentionSuggestions({
    super.key,
    required this.matches,
    required this.availableHeight,
    required this.fetchProfileImages,
    required this.onSelect,
  });

  final List<MentionCandidate> matches;
  final double availableHeight;
  final bool fetchProfileImages;
  final ValueChanged<MentionCandidate> onSelect;

  @override
  Widget build(BuildContext context) {
    if (matches.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final maxHeight = (availableHeight * .34).clamp(0.0, 236.0).toDouble();
    final radius = BorderRadius.circular(15);
    return Container(
      margin: const EdgeInsets.only(bottom: 7),
      constraints: BoxConstraints(maxHeight: maxHeight),
      child: Material(
        color: colors.surface,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: colors.outlineVariant),
          borderRadius: radius,
        ),
        clipBehavior: Clip.antiAlias,
        child: ListView.builder(
          key: const ValueKey('composer-mention-list'),
          primary: false,
          shrinkWrap: true,
          padding: const EdgeInsets.symmetric(vertical: 4),
          itemCount: matches.length + 1,
          itemBuilder: (context, index) {
            if (index == 0) {
              return Padding(
                padding: const EdgeInsets.fromLTRB(12, 4, 10, 2),
                child: Text(
                  tr(context, 'chat.mentionSuggestions'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: colors.onSurfaceVariant,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              );
            }
            final member = matches[index - 1];
            return ListTile(
              key: ValueKey('composer-mention-${member.username}'),
              minTileHeight: 44,
              minVerticalPadding: 4,
              visualDensity: VisualDensity.standard,
              contentPadding: const EdgeInsets.symmetric(horizontal: 12),
              leading: member.all
                  ? CircleAvatar(
                      radius: 15,
                      backgroundColor: colors.secondaryContainer,
                      child: Text(
                        '@',
                        style: TextStyle(
                          color: colors.onSecondaryContainer,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    )
                  : UserAvatar(
                      name: member.displayName,
                      username: member.username,
                      size: 30,
                      online: member.online,
                      fetchProfileImage: fetchProfileImages,
                    ),
              title: Text(
                '@${member.username}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: colors.onSurface,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                member.displayName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              onTap: () => onSelect(member),
            );
          },
        ),
      ),
    );
  }
}

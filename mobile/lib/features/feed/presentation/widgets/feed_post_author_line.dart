import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

class FeedPostAuthorLine extends StatelessWidget {
  const FeedPostAuthorLine({
    super.key,
    required this.name,
    required this.time,
    required this.visibility,
    this.onAuthorTap,
    this.onTimeTap,
    this.authorKey,
    this.headline,
    this.location,
  });

  final String name;
  final String time;
  final String? visibility;
  final VoidCallback? onAuthorTap;
  final VoidCallback? onTimeTap;
  final Key? authorKey;

  /// Replaces the plain name when the post says more about its author.
  final Widget? headline;
  final Widget? location;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final author = InkWell(
      key: authorKey,
      onTap: onAuthorTap,
      child: Text(
        name,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          fontSize: SocoTokens.body,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
    final timestamp = time.isEmpty
        ? null
        : InkWell(
            onTap: onTimeTap,
            child: Text(
              time,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(color: muted, fontSize: SocoTokens.caption),
            ),
          );
    final (audienceIcon, audienceKey) = switch (visibility) {
      'public' => (LucideIcons.globe, 'feed.visibilityPublic'),
      'friends' => (LucideIcons.users, 'feed.visibilityFriends'),
      'private' => (LucideIcons.lock, 'feed.visibilityPrivate'),
      _ => (null, ''),
    };
    final dot = Text(' · ', style: TextStyle(color: muted));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        headline ?? author,
        const SizedBox(height: 2),
        Row(
          children: [
            if (timestamp != null)
              ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 96),
                child: timestamp,
              ),
            if (audienceIcon != null) ...[
              if (timestamp != null) dot,
              Semantics(
                label: tr(context, audienceKey),
                child: AppIcon(audienceIcon, size: 12, color: muted),
              ),
            ],
            if (location != null) ...[dot, Flexible(child: location!)],
          ],
        ),
      ],
    );
  }
}

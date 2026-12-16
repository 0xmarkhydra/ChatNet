import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

bool _hasSnapBadge(Map<String, dynamic> post) {
  final communityId = post['communityId'];
  final attachments = post['attachments'];
  if (post['visibility'] != 'public' ||
      (communityId != null && communityId != 0) ||
      post['photoSource'] != 'camera' ||
      attachments is! List ||
      attachments.length != 1 ||
      attachments.single is! Map ||
      attachments.single['kind'] != 'image') {
    return false;
  }
  final captured = post['cameraCapturedAt'];
  final published = post['createdAt'];
  if (captured is! String || published is! String) return false;
  final capturedAt = DateTime.tryParse(captured);
  final publishedAt = DateTime.tryParse(published);
  return capturedAt != null &&
      publishedAt != null &&
      capturedAt.millisecondsSinceEpoch <=
          publishedAt.millisecondsSinceEpoch + 15000;
}

class FeedPostAuthorLine extends StatelessWidget {
  const FeedPostAuthorLine({
    super.key,
    required this.name,
    required this.time,
    required this.post,
    this.onAuthorTap,
    this.onTimeTap,
    this.authorKey,
  });

  final String name;
  final String time;
  final Map<String, dynamic> post;
  final VoidCallback? onAuthorTap;
  final VoidCallback? onTimeTap;
  final Key? authorKey;

  @override
  Widget build(BuildContext context) {
    final muted = Theme.of(context).colorScheme.onSurfaceVariant;
    final showSnap = _hasSnapBadge(post);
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
    final timestamp = InkWell(
      onTap: onTimeTap,
      child: Text(
        time,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: TextStyle(color: muted, fontSize: SocoTokens.caption),
      ),
    );
    if (!showSnap) {
      return Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 6,
        runSpacing: 4,
        children: [author, if (time.isNotEmpty) timestamp],
      );
    }
    final primary = Theme.of(context).colorScheme.primary;
    final snapLabel = tr(context, 'feed.snapBadge');
    final snapHint = tr(context, 'feed.snapBadgeHint');
    return Wrap(
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: 6,
      runSpacing: 4,
      children: [
        author,
        if (time.isNotEmpty) timestamp,
        Tooltip(
          message: snapHint,
          excludeFromSemantics: true,
          child: Semantics(
            label: '$snapLabel · $snapHint',
            child: ExcludeSemantics(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: primary.withValues(alpha: .1),
                  borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    AppIcon(
                      LucideIcons.camera,
                      size: SocoTokens.iconSm,
                      color: primary,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      snapLabel,
                      maxLines: 1,
                      style: TextStyle(
                        color: primary,
                        fontSize: SocoTokens.caption,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

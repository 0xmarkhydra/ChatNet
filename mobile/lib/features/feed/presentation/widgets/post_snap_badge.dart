import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

/// Marks a public photo taken with the in-app camera. SNAP identifies the
/// capture source, not the age of the post. Same rules as the web badge.
class PostSnapBadge extends StatelessWidget {
  const PostSnapBadge({super.key, required this.post});

  final Map<String, dynamic> post;

  static bool isEligible(Map<String, dynamic> post) {
    final attachments = post['attachments'];
    if (post['visibility'] != 'public' ||
        post['communityId'] != null ||
        post['photoSource'] != 'camera' ||
        attachments is! List ||
        attachments.length != 1 ||
        attachments.first is! Map ||
        (attachments.first as Map)['kind'] != 'image') {
      return false;
    }
    final captured = DateTime.tryParse('${post['cameraCapturedAt']}');
    final published = DateTime.tryParse('${post['createdAt']}');
    return captured != null &&
        published != null &&
        !captured.isAfter(published.add(const Duration(seconds: 15)));
  }

  @override
  Widget build(BuildContext context) {
    if (!isEligible(post)) return const SizedBox.shrink();
    final color = Theme.of(context).colorScheme.primary;
    return Tooltip(
      message: tr(context, 'feed.snapBadgeHint'),
      child: Padding(
        key: const ValueKey('post-snap-badge'),
        padding: const EdgeInsets.only(top: SocoTokens.space1),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          spacing: SocoTokens.space1,
          children: [
            AppIcon(LucideIcons.camera, size: SocoTokens.iconSm, color: color),
            Text(
              tr(context, 'feed.snapBadge'),
              style: TextStyle(
                fontSize: SocoTokens.caption,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

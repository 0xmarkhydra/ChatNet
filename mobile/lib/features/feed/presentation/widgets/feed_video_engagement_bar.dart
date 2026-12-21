import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../models/post_reaction.dart';

class FeedVideoEngagementBar extends StatelessWidget {
  const FeedVideoEngagementBar({
    super.key,
    required this.post,
    required this.onLike,
    required this.onAction,
  });

  final Json post;
  final VoidCallback? onLike;
  final ValueChanged<String> onAction;

  @override
  Widget build(BuildContext context) {
    final liked = currentPostReaction(post).isNotEmpty;
    final style = TextButton.styleFrom(
      foregroundColor: Colors.white,
      backgroundColor: Colors.transparent,
      minimumSize: const Size.square(44),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
    );
    Widget action(
      String key,
      String label,
      IconData icon,
      int count,
      VoidCallback? onPressed, {
      bool selected = false,
    }) {
      return Tooltip(
        message: tr(context, label),
        child: TextButton(
          key: ValueKey('video-action-$key'),
          style: style,
          onPressed: onPressed,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              SizedBox.square(
                dimension: 44,
                child: Center(
                  child: AppIcon(
                    icon,
                    selected: selected,
                    color: selected ? SocoTokens.reactionLike : Colors.white,
                  ),
                ),
              ),
              if (count > 0)
                Text(
                  '$count',
                  style: const TextStyle(fontSize: SocoTokens.caption),
                ),
            ],
          ),
        ),
      );
    }

    final quick = post['repostKind'] == 'quick';
    return Wrap(
      alignment: WrapAlignment.center,
      crossAxisAlignment: WrapCrossAlignment.center,
      spacing: SocoTokens.space1,
      children: [
        if (!quick) ...[
          action(
            'like',
            liked ? 'media.unlike' : 'media.like',
            LucideIcons.heart,
            (post['likes'] as num?)?.toInt() ?? 0,
            onLike,
            selected: liked,
          ),
          action(
            'comment',
            'media.comment',
            LucideIcons.messageCircle,
            (post['commentCount'] as num?)?.toInt() ??
                objects(post['comments']).length,
            () => onAction('comment'),
          ),
        ],
        action(
          'repost',
          'media.repost',
          LucideIcons.repeat2,
          (post['repostCount'] as num?)?.toInt() ?? 0,
          () => onAction('repost'),
        ),
        IconButton(
          key: const ValueKey('video-action-share'),
          tooltip: tr(context, 'media.share'),
          onPressed: () => onAction('share'),
          icon: const AppIcon(LucideIcons.share2, color: Colors.white),
          style: IconButton.styleFrom(
            minimumSize: const Size.square(44),
            foregroundColor: Colors.white,
            backgroundColor: Colors.transparent,
          ),
        ),
      ],
    );
  }
}

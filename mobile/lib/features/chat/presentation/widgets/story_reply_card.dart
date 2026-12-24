import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../core/theme/dark_mode.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../models/story_reply_reference.dart';
import 'expired_story_page.dart';
import 'story_reply_preview_scope.dart';

/// Messenger-style 9:16 reference above the independent message bubble.
class StoryReplyCard extends StatelessWidget {
  const StoryReplyCard({
    super.key,
    required this.storyId,
    required this.mine,
    required this.author,
    required this.backgrounds,
    required this.baseUrl,
  });

  final int storyId;
  final bool mine;
  final String? author;
  final Map<String, List<Color>> backgrounds;
  final Uri baseUrl;

  @override
  Widget build(BuildContext context) {
    final preview = StoryReplyPreviewScope.of(context);
    final story = findStoryReplyReference(
      preview?.stories ?? {},
      storyId,
      author,
    );
    final busy = preview?.busy == true;
    final largeText =
        MediaQuery.textScalerOf(context).scale(SocoTokens.caption) >
        SocoTokens.caption * 1.6;
    final colors = Theme.of(context).colorScheme;
    final style = Theme.of(context).textTheme.bodySmall?.copyWith(
      color: colors.onSurfaceVariant,
      fontSize: SocoTokens.caption,
    );
    final url = story == null ? null : storyReplyImageUrl(story, baseUrl);
    final attachment = story?['attachment'];
    final video = attachment is Map && attachment['kind'] == 'video';
    final text = story?['text'];
    final canOpen = story != null && preview != null;
    final reservePreview = canOpen || busy;
    const previewWidth = 96.0;
    const previewHeight = previewWidth * 16 / 9;
    final label = tr(
      context,
      canOpen
          ? 'chat.storyReplyOpen'
          : busy
          ? 'chat.storyReplyLoading'
          : 'chat.storyReplyUnavailable',
    );

    Widget fallback() => Padding(
      padding: const EdgeInsets.all(SocoTokens.space2),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          if (busy)
            const SizedBox.square(
              dimension: SocoTokens.iconMd,
              child: CircularProgressIndicator(strokeWidth: 2),
            )
          else
            AppIcon(
              video ? LucideIcons.play : LucideIcons.imageOff,
              color: colors.onSurfaceVariant,
              size: SocoTokens.iconLg,
            ),
          const SizedBox(height: SocoTokens.space1),
          Flexible(
            child: Text(
              video ? tr(context, 'chat.storyReplyVideo') : label,
              style: style,
              textAlign: TextAlign.center,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );

    final palette = story == null
        ? null
        : (backgrounds[story['background']?.toString()] ??
              backgrounds['berry']);
    final thumbnail = reservePreview
        ? SizedBox(
            width: previewWidth,
            height: previewHeight,
            child: Material(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
              clipBehavior: Clip.antiAlias,
              child: Semantics(
                button: canOpen,
                label: label,
                excludeSemantics: !canOpen,
                child: InkWell(
                  key: ValueKey('story-reply-thumbnail-$storyId'),
                  onTap: canOpen
                      ? () => unawaited(preview.open(storyId, author))
                      : null,
                  child: url != null
                      ? Image.network(
                          url,
                          fit: BoxFit.cover,
                          cacheWidth:
                              (previewWidth *
                                      MediaQuery.devicePixelRatioOf(context))
                                  .round(),
                          frameBuilder: DarkImageGuard.frame,
                          errorBuilder: (_, _, _) => fallback(),
                        )
                      : text is String && text.isNotEmpty && palette != null
                      ? DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              colors: palette,
                              begin: Alignment.topLeft,
                              end: Alignment.bottomRight,
                            ),
                          ),
                          child: Center(
                            child: Padding(
                              padding: const EdgeInsets.all(SocoTokens.space2),
                              child: Text(
                                text,
                                maxLines: 7,
                                overflow: TextOverflow.ellipsis,
                                textAlign: TextAlign.center,
                                style: style?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        )
                      : fallback(),
                ),
              ),
            ),
          )
        : SizedBox(
            width: largeText ? 240 : 154,
            child: Material(
              color: colors.surfaceContainerHighest,
              borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
              child: Semantics(
                label: label,
                excludeSemantics: true,
                child: InkWell(
                  key: ValueKey('story-reply-thumbnail-$storyId'),
                  // UP-08: an expired story opens the expired card, never
                  // its media or a reply box.
                  onTap: busy
                      ? null
                      : () => unawaited(
                          showExpiredStory(context, authorName: author),
                        ),
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 44),
                    child: Padding(
                      padding: const EdgeInsets.all(SocoTokens.space2),
                      child: Row(
                        children: [
                          if (!largeText)
                            AppIcon(
                              LucideIcons.imageOff,
                              size: SocoTokens.iconMd,
                              color: colors.onSurfaceVariant,
                            ),
                          if (!largeText)
                            const SizedBox(width: SocoTokens.space1),
                          Expanded(child: Text(label, style: style)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          );
    final line = Container(
      width: 2,
      height: reservePreview ? previewHeight : 32,
      decoration: BoxDecoration(
        color: colors.outlineVariant,
        borderRadius: BorderRadius.circular(2),
      ),
    );
    return Padding(
      key: ValueKey('story-reply-card-$storyId'),
      padding: const EdgeInsets.only(bottom: SocoTokens.space1),
      child: Column(
        crossAxisAlignment: mine
            ? CrossAxisAlignment.end
            : CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(
                LucideIcons.cornerUpLeft,
                size: SocoTokens.iconSm,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: SocoTokens.space1),
              Flexible(
                child: Text(
                  tr(
                    context,
                    mine
                        ? 'chat.storyReplyOutgoing'
                        : 'chat.storyReplyIncoming',
                  ),
                  style: style,
                ),
              ),
            ],
          ),
          const SizedBox(height: SocoTokens.space1),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!mine) line,
              if (!mine) const SizedBox(width: SocoTokens.space1),
              thumbnail,
              if (mine) const SizedBox(width: SocoTokens.space1),
              if (mine) line,
            ],
          ),
        ],
      ),
    );
  }
}

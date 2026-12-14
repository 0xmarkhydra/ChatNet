import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';

String? _nonEmpty(Object? value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}

/// Names are labels only: use IDs or stable usernames to resolve ownership.
String messageAuthorLabel({
  required Map<String, dynamic> message,
  required Map<String, dynamic> viewer,
  required Map<String, dynamic> room,
  required String fallback,
}) {
  final id = message['senderId'];
  final username = _nonEmpty(message['sender']);
  if (id == viewer['id'] && id != null) {
    return _nonEmpty(viewer['displayName']) ?? username ?? fallback;
  }
  if (room['type'] == 'direct' &&
      ((id != null && id == room['otherUserId']) ||
          (username != null && username == _nonEmpty(room['otherUsername'])))) {
    return _nonEmpty(room['name']) ??
        _nonEmpty(message['senderDisplayName']) ??
        username ??
        fallback;
  }
  return _nonEmpty(message['senderDisplayName']) ?? username ?? fallback;
}

String replyAttribution({
  required String locale,
  required bool mine,
  required bool targetIsMe,
  required bool targetIsSender,
  required String author,
  required String target,
}) {
  final language = locale.split(RegExp('[-_]')).first;
  if (language == 'vi') {
    if (mine && targetIsMe) return 'Bạn đã trả lời chính mình';
    if (mine) return 'Bạn đã trả lời $target';
    if (targetIsMe) return '$author đã trả lời bạn';
    if (targetIsSender) return '$author đã trả lời chính mình';
    return '$author đã trả lời $target';
  }
  if (language == 'zh') {
    final from = mine ? '你' : author;
    return '$from 回复了${targetIsMe
        ? (mine ? '自己' : '你')
        : targetIsSender
        ? '自己'
        : target}';
  }
  if (language == 'ja') {
    final from = mine ? 'あなた' : author;
    return '$from が ${targetIsMe
        ? (mine ? '自分' : 'あなた')
        : targetIsSender
        ? '自分'
        : target} に返信';
  }
  if (language == 'ko') {
    final from = mine ? '나' : author;
    return '$from 님이 ${targetIsMe
        ? (mine ? '자신' : '나')
        : targetIsSender
        ? '자신'
        : target}에게 답장';
  }
  if (mine && targetIsMe) return 'You replied to yourself';
  if (mine) return 'You replied to $target';
  if (targetIsMe) return '$author replied to you';
  if (targetIsSender) return '$author replied to their own message';
  return '$author replied to $target';
}

class MessageReplyPreview extends StatelessWidget {
  const MessageReplyPreview({
    super.key,
    required this.attribution,
    required this.text,
    required this.mine,
  });

  final String attribution;
  final String text;
  final bool mine;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final quoteColor = Color.alphaBlend(
      colors.primary.withValues(alpha: .10),
      colors.surface,
    );
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 5),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              AppIcon(
                LucideIcons.reply,
                size: 13,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 4),
              Flexible(
                child: Text(
                  attribution,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: SocoTokens.caption,
                    height: 1.3,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 5),
        // Let the quote extend behind the following bubble, as in Messenger.
        Transform.translate(
          offset: const Offset(0, 6),
          child: ConstrainedBox(
            constraints: const BoxConstraints(minWidth: 76, maxWidth: 280),
            child: DecoratedBox(
              decoration: BoxDecoration(
                color: quoteColor,
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              ),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 9, 12, 15),
                child: Text(
                  text,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: colors.onSurfaceVariant,
                    fontSize: SocoTokens.body,
                    height: 1.35,
                  ),
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}

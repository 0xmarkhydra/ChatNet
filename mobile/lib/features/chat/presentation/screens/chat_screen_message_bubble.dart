part of '../../../../chat_screen.dart';

/// One message bubble: sender line, reply preview, text or sticker,
/// attachments, reactions, pin mark and delivery state.
extension _ChatMessageBubble on _ChatScreenState {
  Widget _messageBubble(
    Json message, {
    bool joinsPrevious = false,
    bool joinsNext = false,
  }) {
    final mine = message['senderId'] == widget.api.user['id'];
    final deleted = message['deleted'] == true;
    final pending = message['_outboxRow'] as Json?;
    final failed = pending?['status'] == 'failed';
    final translated = message['translatedText']?.toString() ?? '';
    final showsTranslation = pending == null && _showsTranslation(message);
    final seen = ((message['readByUserIds'] as List?) ?? const []).any(
      (id) => id != widget.api.user['id'],
    );
    final delivery = _deliveryLabel(
      pending != null
          ? (failed ? 'failed' : 'sending')
          : (seen ? 'seen' : 'sent'),
    );
    final reactions = _visibleReactions(message);
    final isPinned = _isMessagePinned(message);
    final rawText = message['text']?.toString().trim() ?? '';
    final gif = !deleted && isGiphyMedia(rawText);
    final storyReplyId = active?['type'] == 'direct'
        ? messageStoryReplyId(message)
        : null;
    final direct = active?['type'] == 'direct';
    final senderName =
        message['senderDisplayName']?.toString() ??
        (direct ? (active?['name']?.toString()) : null) ??
        message['sender']?.toString() ??
        '';
    final senderUsername = direct
        ? ((active?['otherUsername'])?.toString() ??
              message['sender']?.toString())
        : message['sender']?.toString();
    final metadata = [
      if (mine && !deleted && (pending != null || !joinsNext)) delivery,
      if (message['editedAt'] != null) tr(context, 'chat.bubble.edited'),
      if (showsTranslation) tr(context, 'chat.bubble.aiTranslated'),
    ].join(' · ');
    final showMetadata = metadata.isNotEmpty;
    final deliveryKey = mine && !deleted
        ? ValueKey('chat-delivery-${message['clientId'] ?? message['id']}')
        : null;
    final content = Column(
      crossAxisAlignment: mine
          ? CrossAxisAlignment.end
          : CrossAxisAlignment.start,
      children: [
        if (message['forwarded'] == true)
          Padding(
            padding: const EdgeInsets.only(bottom: 5, left: 5),
            child: Text(
              tr(context, 'chat.bubble.forwarded'),
              style: const TextStyle(color: socoMuted, fontSize: 11),
            ),
          ),
        if (!mine &&
            active?['type'] == 'group' &&
            !joinsPrevious &&
            (deleted || message['replyToMessageId'] == null))
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 5),
            child: Text(
              senderName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
        if (storyReplyId != null)
          StoryReplyCard(
            storyId: storyReplyId,
            mine: mine,
            author: conversationBlocked
                ? null
                : (mine
                          ? (active?['otherUsername'])
                          : widget.api.user['username'])
                      ?.toString(),
            backgrounds: storyBackgrounds,
            baseUrl: Uri.parse(Api.siteUrl),
          ),
        if (!deleted && message['replyToMessageId'] != null)
          _replyPreview(message, mine: mine),
        Stack(
          clipBehavior: Clip.none,
          children: [
            Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: mine
                  ? CrossAxisAlignment.start
                  : CrossAxisAlignment.end,
              children: [
                Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: mine
                      ? CrossAxisAlignment.end
                      : CrossAxisAlignment.start,
                  children: [
                    if (gif)
                      ClipRRect(
                        borderRadius: BorderRadius.circular(12),
                        child: Image.network(
                          rawText,
                          width: 160,
                          height: 150,
                          fit: BoxFit.contain,
                          semanticLabel: tr(
                            context,
                            'chat.bubble.giphySticker',
                          ),
                          errorBuilder: (_, _, _) => const SizedBox(
                            width: 160,
                            height: 150,
                            child: Center(child: AppIcon(LucideIcons.imageOff)),
                          ),
                        ),
                      )
                    else if (deleted || rawText.isNotEmpty)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 13,
                          vertical: 10,
                        ),
                        decoration: BoxDecoration(
                          color: mine && !deleted
                              ? const Color(0xFF2563EB)
                              : Colors.white,
                          border: mine
                              ? null
                              : Border.all(color: const Color(0xFFE3E9F5)),
                          borderRadius: BorderRadius.only(
                            topLeft: Radius.circular(
                              !mine && joinsPrevious ? 6 : 18,
                            ),
                            topRight: Radius.circular(
                              mine && joinsPrevious ? 6 : 18,
                            ),
                            bottomLeft: Radius.circular(
                              !mine && joinsNext ? 6 : 18,
                            ),
                            bottomRight: Radius.circular(
                              mine && joinsNext ? 6 : 18,
                            ),
                          ),
                        ),
                        child: ChatMentionText(
                          text: deleted
                              ? tr(context, 'chat.bubble.recalled')
                              : showsTranslation
                              ? translated
                              : message['text']?.toString() ?? '',
                          members: mentionMembers,
                          onMemberTap: _showMentionProfile,
                          style: TextStyle(
                            color: mine && !deleted ? Colors.white : socoText,
                            fontStyle: deleted
                                ? FontStyle.italic
                                : FontStyle.normal,
                            fontSize: 14,
                            height: 1.46,
                          ),
                        ),
                      ),
                    if (objects(message['attachments']).isNotEmpty)
                      _attachments(objects(message['attachments'])),
                  ],
                ),
                if (reactions.isNotEmpty)
                  Wrap(
                    key: ValueKey('chat-reaction-badge-${message['id']}'),
                    spacing: 4,
                    runSpacing: 4,
                    children: [
                      for (final reaction in reactions)
                        MessageReactionBadge(
                          label: '${reaction['emoji']} ${reaction['count']}',
                          onPressed: () => showReactionParticipants(
                            context,
                            api: widget.api,
                            id: (message['id'] as num).toInt(),
                            isPost: false,
                            initialEmoji: reaction['emoji'].toString(),
                            reactions: reactions,
                          ),
                        ),
                    ],
                  ),
              ],
            ),
            if (isPinned)
              Positioned(
                top: -13,
                left: -8,
                child: MessagePinBadge(
                  key: ValueKey('chat-pin-icon-${message['id']}'),
                  animationStartedAt: _pinAnimationStarts[message['id']],
                ),
              ),
          ],
        ),
        if (showMetadata)
          Padding(
            padding: const EdgeInsets.only(top: 3, left: 5, right: 5),
            child: pending != null
                ? PendingMessageDelivery(
                    label: metadata,
                    labelKey: deliveryKey,
                    failed: failed,
                    retryLabel: tr(context, 'common.retry'),
                    onRetry: failed ? () => _retryOutgoing(pending) : null,
                  )
                : Text(
                    metadata,
                    key: deliveryKey,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
          ),
      ],
    );
    return Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        key: ValueKey('chat-message-${message['id']}'),
        onLongPress: deleted || pending != null
            ? null
            : () => unawaited(_openMessageActions(message)),
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          margin: EdgeInsets.only(
            bottom: joinsNext ? 3 : 12,
            left: mine ? 48 : 0,
            right: mine ? 0 : 48,
          ),
          child: mine
              ? content
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    SizedBox(
                      width: 34,
                      child: joinsNext
                          ? const SizedBox.shrink()
                          : Padding(
                              padding: EdgeInsets.only(
                                right: 6,
                                bottom: showMetadata ? 18 : 0,
                              ),
                              child: UserAvatar(
                                name: senderName,
                                username: senderUsername,
                                size: 28,
                                circular: true,
                                fetchProfileImage: !widget.api.isDemo,
                              ),
                            ),
                    ),
                    Flexible(child: content),
                  ],
                ),
        ),
      ),
    );
  }
}

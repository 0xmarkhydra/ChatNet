part of '../../../../chat_screen.dart';

/// Message bubble and its attachments.
extension _ChatBubble on _ChatScreenState {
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
    final readerIds = ((message['readByUserIds'] as List?) ?? const []).where(
      (id) => id != widget.api.user['id'],
    );
    final seen = readerIds.isNotEmpty;
    final shownAsAvatars =
        !searchingMessages &&
        pending == null &&
        seen &&
        readerIds.every((id) => _readerProfile(id as Object) != null);
    final delivery = _deliveryLabel(
      pending != null
          ? (failed ? 'failed' : 'sending')
          : (seen ? 'seen' : 'sent'),
    );
    final reactions = _visibleReactions(message);
    final canInteract = !deleted && pending == null && !conversationBlocked;
    final maxBubbleWidth = MediaQuery.sizeOf(context).width * .48;
    final bubbleRadius = BorderRadius.only(
      topLeft: Radius.circular(!mine && joinsPrevious ? 6 : 18),
      topRight: Radius.circular(mine && joinsPrevious ? 6 : 18),
      bottomLeft: Radius.circular(!mine && joinsNext ? 6 : 18),
      bottomRight: Radius.circular(mine && joinsNext ? 6 : 18),
    );
    final isPinned = _isMessagePinned(message);
    final rawText = message['text']?.toString().trim() ?? '';
    final gif = !deleted && isGiphyMedia(rawText);
    final emojiOnly =
        !deleted && _ChatScreenState._emojiOnlyText.hasMatch(rawText);
    final contactUser = deleted ? null : contactCardUsername(rawText);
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
      if (mine &&
          !deleted &&
          !shownAsAvatars &&
          (pending != null || !joinsNext))
        delivery,
      if (message['editedAt'] != null) 'Đã sửa',
      if (showsTranslation) 'Đã dịch bằng AI',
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
            padding: EdgeInsets.only(bottom: 5, left: 5),
            child: Text(
              'Đã chuyển tiếp 1 tin nhắn',
              style: TextStyle(color: _mutedText, fontSize: 11),
            ),
          ),
        if (!mine && active?['type'] == 'group' && !joinsPrevious)
          Padding(
            padding: const EdgeInsets.only(left: 4, bottom: 5),
            child: Text(
              senderName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: Theme.of(
                context,
              ).textTheme.bodySmall?.copyWith(color: _mutedText),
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
        if (message['replyToMessageId'] != null)
          Semantics(
            button: true,
            child: GestureDetector(
              key: ValueKey('chat-reply-quote-${message['id']}'),
              onTap: _pinJumpLoading
                  ? null
                  : () => _jumpToMessage({'id': message['replyToMessageId']}),
              child: ConstrainedBox(
                key: ValueKey('chat-bubble-width-${message['id']}'),
                constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                child: Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: mine
                        ? context.sovo.primarySoft
                        : context.sovo.surface2,
                    borderRadius: const BorderRadius.vertical(
                      top: Radius.circular(12),
                    ),
                  ),
                  child: Text(
                    switch (message['replyToText']?.toString()) {
                      null => 'Tin nhắn đã thu hồi',
                      '' => tr(context, 'chat.pins.attachment'),
                      final text => text,
                    },
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textWidthBasis: TextWidthBasis.longestLine,
                    style: TextStyle(fontSize: 12, color: _mutedText),
                  ),
                ),
              ),
            ),
          ),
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
                          semanticLabel: 'Sticker GIPHY',
                          errorBuilder: (_, _, _) => const SizedBox(
                            width: 160,
                            height: 150,
                            child: Center(
                              child: Icon(Icons.broken_image_outlined),
                            ),
                          ),
                        ),
                      )
                    else if (!deleted && contactUser != null)
                      ContactCard(
                        api: widget.api,
                        username: contactUser,
                        friend: _contactFriends.contains(contactUser),
                        onOpen: (name) => _showMentionProfile(
                          MentionCandidate(
                            username: contactUser,
                            displayName: name,
                          ),
                        ),
                      )
                    else if (deleted || rawText.isNotEmpty)
                      GestureDetector(
                        onTap: () => _setState(() {
                          final key = _timelineKey(message);
                          _timeShownKey = _timeShownKey == key ? null : key;
                        }),
                        onDoubleTap: !canInteract
                            ? null
                            : () {
                                if (!reactions.any(
                                  (r) =>
                                      r['mine'] == true && r['emoji'] == '❤️',
                                )) {
                                  unawaited(_react(message, '❤️'));
                                }
                              },
                        child: ConstrainedBox(
                          key: ValueKey('chat-bubble-width-${message['id']}'),
                          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                          child: _bubbleFill(
                            gradient: mine && !deleted && !emojiOnly,
                            radius: bubbleRadius,
                            child: Container(
                              padding: emojiOnly
                                  ? const EdgeInsets.symmetric(vertical: 2)
                                  : const EdgeInsets.symmetric(
                                      horizontal: 13,
                                      vertical: 10,
                                    ),
                              decoration: emojiOnly || (mine && !deleted)
                                  ? null
                                  : BoxDecoration(
                                      color: context.sovo.bubbleIn,
                                      border: mine
                                          ? null
                                          : Border.all(
                                              color: context.sovo.line,
                                            ),
                                      borderRadius: bubbleRadius,
                                    ),
                              child: TranslateReveal(
                                // Plays when the translation appears or the
                                // reader switches it on or off.
                                revealToken: showsTranslation
                                    ? 't:$translated'
                                    : 'original',
                                sweepColor: mine
                                    ? context.sovo.onPrimary
                                    : context.sovo.primary,
                                child: ChatMentionText(
                                  text: deleted
                                      ? 'Tin nhắn đã được thu hồi'
                                      : showsTranslation
                                      ? translated
                                      : message['text']?.toString() ?? '',
                                  members: mentionMembers,
                                  onMemberTap: _showMentionProfile,
                                  style: TextStyle(
                                    color: mine && !deleted
                                        ? context.sovo.onPrimary
                                        : context.sovo.text,
                                    fontStyle: deleted
                                        ? FontStyle.italic
                                        : FontStyle.normal,
                                    fontSize: emojiOnly ? 34 : 14,
                                    height: emojiOnly ? 1.2 : 1.46,
                                  ),
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    if (objects(message['attachments']).isNotEmpty)
                      _attachments(objects(message['attachments'])),
                  ],
                ),
                if (reactions.isNotEmpty)
                  Transform.translate(
                    offset: const Offset(0, -12),
                    child: Material(
                      key: ValueKey('chat-reaction-badge-${message['id']}'),
                      type: MaterialType.transparency,
                      child: Wrap(
                        children: [
                          for (final reaction in reactions)
                            MergeSemantics(
                              child: Semantics(
                                button: !conversationBlocked,
                                child: InkWell(
                                  customBorder: const StadiumBorder(),
                                  onTap: conversationBlocked
                                      ? null
                                      : () => showReactionParticipants(
                                          context,
                                          api: widget.api,
                                          id: (message['id'] as num).toInt(),
                                          isPost: false,
                                          initialEmoji: reaction['emoji']
                                              .toString(),
                                          reactions: reactions,
                                        ),
                                  child: ConstrainedBox(
                                    constraints: const BoxConstraints(
                                      minWidth: 44,
                                      minHeight: 44,
                                    ),
                                    child: Center(
                                      widthFactor: 1,
                                      heightFactor: 1,
                                      child: ReactionBurst(
                                        startedAt:
                                            _reactionBursts['${message['id']}:${reaction['emoji']}'],
                                        color: context.sovo.like,
                                        child: Text(
                                          '${reaction['emoji']}${(reaction['count'] as num? ?? 0) > 1 ? " ${reaction['count']}" : ""}',
                                          semanticsLabel:
                                              '${reaction['emoji']} ${reaction['count'] ?? 1}',
                                          style: Theme.of(context)
                                              .textTheme
                                              .bodySmall
                                              ?.copyWith(fontSize: 13),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
            if (isPinned)
              Positioned(
                top: -13,
                left: -8,
                child: Semantics(
                  container: true,
                  label: tr(context, 'chat.pins.pinnedLabel'),
                  child: MessagePinBadge(
                    key: ValueKey('chat-pin-icon-${message['id']}'),
                    animationStartedAt: _pinAnimationStarts[message['id']],
                  ),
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
                    style: Theme.of(
                      context,
                    ).textTheme.bodySmall?.copyWith(color: _mutedText),
                  ),
          ),
        // MSG-005: switch between the translation and the original in place.
        if (pending == null &&
            !deleted &&
            _hasDistinctTranslation(message) &&
            (showsTranslation ||
                _originalMessageIds.contains((message['id'] as num).toInt())))
          TextButton(
            key: ValueKey('chat-translation-toggle-${message['id']}'),
            style: TextButton.styleFrom(
              minimumSize: const Size(44, 44),
              padding: const EdgeInsets.symmetric(horizontal: 5),
              visualDensity: VisualDensity.standard,
              textStyle: Theme.of(context).textTheme.bodySmall,
            ),
            onPressed: () {
              final id = (message['id'] as num).toInt();
              unawaited(HapticFeedback.selectionClick());
              _setState(() {
                if (showsTranslation) {
                  _originalMessageIds.add(id);
                } else {
                  _manualTranslationIds.add(id);
                  _originalMessageIds.remove(id);
                }
              });
            },
            child: Container(
              constraints: const BoxConstraints(minHeight: 28),
              padding: const EdgeInsets.symmetric(horizontal: 8),
              decoration: BoxDecoration(
                color: Theme.of(
                  context,
                ).colorScheme.primary.withValues(alpha: .08),
                borderRadius: BorderRadius.circular(SocoTokens.radiusSm),
              ),
              child: Center(
                widthFactor: 1,
                heightFactor: 1,
                child: Text(
                  tr(
                    context,
                    showsTranslation
                        ? 'chat.actions.original'
                        : 'chat.actions.translation',
                  ),
                ),
              ),
            ),
          ),
      ],
    );
    return SwipeToReply(
      label: tr(context, 'chat.actions.reply'),
      onReply: !canInteract
          ? null
          : () {
              _setState(() => replyingTo = message);
              _saveDraftSoon();
              messageFocus.requestFocus();
            },
      child: Align(
        alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
        child: GestureDetector(
          key: ValueKey('chat-message-${message['id']}'),
          onLongPressStart: deleted || pending != null
              ? null
              : (details) {
                  unawaited(
                    _openMessageActions(
                      message,
                      content,
                      details.globalPosition,
                    ),
                  );
                },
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
      ),
    );
  }

  /// An outgoing bubble takes its slice of the screen-wide gradient; every
  /// other bubble keeps its own decoration.
  Widget _bubbleFill({
    required bool gradient,
    required BorderRadius radius,
    required Widget child,
  }) => gradient
      ? ViewportGradientBubble(
          key: const ValueKey('chat-bubble-gradient'),
          base: context.sovo.primary,
          borderRadius: radius,
          child: child,
        )
      : child;

  Widget _attachments(List<Json> items) {
    return Padding(
      padding: const EdgeInsets.only(top: 5),
      child: Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final item in items)
            if (item['kind'] == 'audio' && item['url'] is String)
              ChatAudioAttachment(
                key: ValueKey(item['storageRef'] ?? item['url']),
                url: item['url'],
                name: item['name']?.toString(),
              )
            else if (item['kind'] == 'image' && item['url'] is String)
              InkWell(
                onTap: () => openAttachment(context, item),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: Image.network(
                    item['url'],
                    width: 210,
                    height: 150,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const SizedBox(
                      width: 210,
                      height: 150,
                      child: Center(child: Icon(Icons.broken_image_outlined)),
                    ),
                  ),
                ),
              )
            else
              ActionChip(
                onPressed: () => openAttachment(context, item),
                avatar: Icon(
                  item['kind'] == 'video'
                      ? Icons.videocam_outlined
                      : item['kind'] == 'audio'
                      ? Icons.graphic_eq_rounded
                      : Icons.description_outlined,
                  size: 18,
                ),
                label: Text(item['name']?.toString() ?? 'Tệp'),
              ),
        ],
      ),
    );
  }

  void _insertEmoji(String emoji) {
    final selection = messageController.selection;
    final text = messageController.text;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : start;
    final updated = text.replaceRange(start, end, emoji);
    if (updated.length > 4000) return;
    messageController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
    _setState(() {});
    _saveDraftSoon();
  }
}

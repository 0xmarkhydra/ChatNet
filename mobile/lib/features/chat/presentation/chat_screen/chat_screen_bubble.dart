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
    final maxBubbleWidth = math.min(
      280.0,
      MediaQuery.sizeOf(context).width * .72,
    );
    final isPinned = _isMessagePinned(message);
    final rawText = message['text']?.toString().trim() ?? '';
    final gif = !deleted && isGiphyMedia(rawText);
    final stickerMessage =
        message['kind'] == 'sticker' || message['kind'] == 'sticker_vi';
    final sticker = !deleted && stickerMessage ? bundledSticker(rawText) : null;
    final emojiOnly = !deleted && _emojiOnlyText.hasMatch(rawText);
    final contactUser = deleted ? null : contactCardUsername(rawText);
    final structured =
        !deleted && pending == null && isStructuredMessage(message);
    final hasTextBubble =
        !gif &&
        (!stickerMessage || deleted) &&
        !structured &&
        contactUser == null &&
        (deleted || rawText.isNotEmpty);
    final canTranslate =
        pending == null &&
        !deleted &&
        _hasDistinctTranslation(message) &&
        (showsTranslation ||
            _originalMessageIds.contains((message['id'] as num).toInt()));
    final storyReplyId = active?['type'] == 'direct'
        ? messageStoryReplyId(message)
        : null;
    final direct = active?['type'] == 'direct';
    final senderName =
        (direct ? null : _groupNicknames[message['senderId']]) ??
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
      if (message['editedAt'] != null) _t('ui.edited'),
      if (showsTranslation) _t('ui.translatedByAi'),
    ].join(' · ');
    final sentAt = pending == null && !joinsNext
        ? DateTime.tryParse(message['createdAt']?.toString() ?? '')?.toLocal()
        : null;
    final showMetadata = metadata.isNotEmpty || sentAt != null;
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
              _t('ui.forwarded1Message'),
              style: TextStyle(color: _mutedText, fontSize: 12),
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
        if (message['replyToMessageId'] != null && !hasTextBubble)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: _replyQuote(message, maxBubbleWidth, onBubble: false),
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
                    if (sticker != null)
                      Image.asset(
                        stickerAssetPath(
                          sticker.imageFor(
                            memeCaptionVi: message['kind'] == 'sticker_vi',
                          ),
                        )!,
                        width: 144,
                        height: 144,
                        fit: BoxFit.contain,
                        semanticLabel: sticker.labelFor(_composerLocale()),
                      )
                    else if (stickerMessage && !deleted)
                      Text(tr(context, 'chat.composerMenu.sticker'))
                    else if (gif)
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
                            child: Center(child: AppIcon(LucideIcons.imageOff)),
                          ),
                        ),
                      )
                    else if (structured)
                      StructuredMessageCard(
                        key: ValueKey('chat-card-${message['id']}'),
                        api: widget.api,
                        message: message,
                        isFriend: _contactFriends.contains,
                        onOpenProfile: (username, name) => _showMentionProfile(
                          MentionCandidate(
                            username: username,
                            displayName: name,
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
                        onTap: _selectedMessageIds.isNotEmpty
                            ? null
                            : () => _rebuild(() {
                                final key = _timelineKey(message);
                                _timeShownKey = _timeShownKey == key
                                    ? null
                                    : key;
                              }),
                        child: ConstrainedBox(
                          key: ValueKey('chat-bubble-width-${message['id']}'),
                          constraints: BoxConstraints(maxWidth: maxBubbleWidth),
                          child: Container(
                            padding: emojiOnly
                                ? const EdgeInsets.symmetric(vertical: 2)
                                : EdgeInsets.fromLTRB(
                                    14,
                                    10,
                                    14,
                                    canTranslate ? 0 : 10,
                                  ),
                            decoration: emojiOnly
                                ? null
                                : BoxDecoration(
                                    color: mine && !deleted
                                        ? null
                                        : context.sovo.bubbleIn,
                                    gradient: mine && !deleted
                                        ? context.sovo.bubbleOut
                                        : null,
                                    border: mine && !deleted
                                        ? null
                                        : Border.all(color: context.sovo.line),
                                    borderRadius: clusterBubbleRadius(
                                      mine: mine,
                                      joinsPrevious: joinsPrevious,
                                      joinsNext: joinsNext,
                                    ),
                                  ),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                if (message['replyToMessageId'] != null)
                                  Padding(
                                    padding: const EdgeInsets.only(bottom: 6),
                                    child: _replyQuote(
                                      message,
                                      maxBubbleWidth,
                                      onBubble: mine && !deleted,
                                    ),
                                  ),
                                TranslateReveal(
                                  // Plays when the translation appears or is switched.
                                  revealToken: showsTranslation
                                      ? 't:$translated'
                                      : 'original',
                                  sweepColor: mine
                                      ? Colors.white
                                      : context.sovo.primary,
                                  child: ChatMentionText(
                                    text: deleted
                                        ? _t('ui.thisMessageWasRecalled')
                                        : showsTranslation
                                        ? translated
                                        : message['text']?.toString() ?? '',
                                    members: mentionMembers,
                                    onMemberTap: _showMentionProfile,
                                    style: TextStyle(
                                      color: mine && !deleted
                                          ? Colors.white
                                          : context.sovo.text,
                                      fontStyle: deleted
                                          ? FontStyle.italic
                                          : FontStyle.normal,
                                      fontSize: emojiOnly ? 34 : 14,
                                      height: emojiOnly ? 1.2 : 1.46,
                                    ),
                                  ),
                                ),
                                if (canTranslate)
                                  _translationToggle(
                                    message,
                                    translated: showsTranslation,
                                    mine: mine,
                                  ),
                              ],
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
                                selected: reaction['mine'] == true,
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
                                      child: Container(
                                        key: ValueKey(
                                          'chat-reaction-${message['id']}-${reaction['emoji']}',
                                        ),
                                        padding: const EdgeInsets.symmetric(
                                          horizontal: 10,
                                          vertical: 3,
                                        ),
                                        // The viewer's own reaction stands
                                        // out from everyone else's.
                                        decoration: BoxDecoration(
                                          color: reaction['mine'] == true
                                              ? context.sovo.primarySoft
                                              : context.sovo.surface,
                                          borderRadius: BorderRadius.circular(
                                            SocoTokens.radiusLg,
                                          ),
                                          border: Border.all(
                                            color: reaction['mine'] == true
                                                ? context.sovo.primary
                                                : context.sovo.line,
                                          ),
                                        ),
                                        child: ReactionBurst(
                                          startedAt:
                                              _reactionBursts['${message['id']}:${reaction['emoji']}'],
                                          color: context.sovo.like,
                                          child: Text(
                                            '${reaction['emoji']}${(reaction['count'] as num? ?? 0) > 1 ? " ${reaction['count']}" : ""}',
                                            semanticsLabel:
                                                '${reaction['emoji']} ${reaction['count'] ?? 1}',
                                            style: TextStyle(
                                              fontSize: SocoTokens.label,
                                              color: reaction['mine'] == true
                                                  ? context.sovo.onPrimarySoft
                                                  : context.sovo.text,
                                              fontWeight:
                                                  reaction['mine'] == true
                                                  ? FontWeight.w700
                                                  : FontWeight.w400,
                                            ),
                                          ),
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
                : Wrap(
                    children: [
                      if (sentAt != null)
                        Text(
                          '${_clock(sentAt)}${metadata.isEmpty ? '' : ' · '}',
                          key: ValueKey('chat-sent-at-${message['id']}'),
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: _mutedText),
                        ),
                      if (metadata.isNotEmpty)
                        Text(
                          metadata,
                          key: deliveryKey,
                          style: Theme.of(
                            context,
                          ).textTheme.bodySmall?.copyWith(color: _mutedText),
                        ),
                    ],
                  ),
          ),
      ],
    );
    final rawMessageId = message['id'];
    final messageId = rawMessageId is num
        ? rawMessageId.toInt()
        : int.tryParse(rawMessageId?.toString() ?? '');
    final isSelected =
        messageId != null && _selectedMessageIds.contains(messageId);
    final bubbleNode = Align(
      alignment: mine ? Alignment.centerRight : Alignment.centerLeft,
      child: GestureDetector(
        key: ValueKey('chat-message-${message['id']}'),
        onTap: _selectedMessageIds.isNotEmpty && messageId != null
            ? () => _rebuild(() {
                if (isSelected) {
                  _selectedMessageIds.remove(messageId);
                } else {
                  _selectedMessageIds.add(messageId);
                }
              })
            : null,
        onLongPressStart: deleted || pending != null
            ? null
            : (details) {
                unawaited(
                  _openMessageActions(message, content, details.globalPosition),
                );
              },
        child: Container(
          constraints: const BoxConstraints(maxWidth: 520),
          margin: EdgeInsets.only(
            bottom: joinsNext ? 3 : 12,
            left: mine ? 48 : 0,
            right: mine ? 0 : 48,
          ),
          decoration: isSelected
              ? BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                )
              : null,
          child: mine
              ? content
              : Row(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    if (!direct)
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
    final canReact = canInteract && _selectedMessageIds.isEmpty;
    return SwipeToReply(
      label: tr(context, 'chat.actions.reply'),
      onReply: !canReact
          ? null
          : () {
              _rebuild(() => replyingTo = message);
              _saveDraftSoon();
              messageFocus.requestFocus();
            },
      child: DoubleTapHeartBurst(
        enabled: canReact,
        onDoubleTap: () {
          if (!reactions.any((r) => r['mine'] == true && r['emoji'] == '❤️')) {
            unawaited(_react(message, '❤️'));
          }
        },
        child: bubbleNode,
      ),
    );
  }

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
                      child: Center(child: AppIcon(LucideIcons.imageOff)),
                    ),
                  ),
                ),
              )
            else
              ActionChip(
                onPressed: () => openAttachment(context, item),
                avatar: Icon(
                  item['kind'] == 'video'
                      ? LucideIcons.video
                      : item['kind'] == 'audio'
                      ? LucideIcons.audioLines
                      : LucideIcons.fileText,
                  size: 18,
                ),
                label: Text(
                  item['name']?.toString() ?? _t('chat.composerMenu.file'),
                ),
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
    _rebuild(() {});
    _saveDraftSoon();
  }
}

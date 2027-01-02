part of '../../../../chat_screen.dart';

/// Conversation pane.
extension _ChatConversation on _ChatScreenState {
  Widget _conversationPane() {
    final room = active!;
    final visibleMessages = _timelineRows(_filteredMessages());
    final groupSnapshot = room['type'] == 'group'
        ? ref
              .watch(groupActivitySnapshotProvider((room['id'] as num).toInt()))
              .value
        : null;
    final activities = objects(groupSnapshot?['activities']);
    final activityEvents = objects(groupSnapshot?['events']);
    final pinnedActivities = activities
        .where(
          (item) =>
              item['pinnedAt'] != null &&
              item['pinnedAt'].toString().isNotEmpty,
        )
        .toList();
    final selectedChannel = selectedChannelId == 0
        ? null
        : channels.where((item) => item['id'] == selectedChannelId).firstOrNull;
    final activeChannel = selectedChannelId == 0
        ? (room['hasTopics'] == true
              ? tr(context, 'inbox.general')
              : room['name']?.toString() ?? '')
        : selectedChannel?['name']?.toString() ?? _t('ui.channel');
    final channelTopic =
        selectedChannel?['description']?.toString().trim() ?? '';
    final groupSubtitle = selectedChannelId == 0
        ? _t('feedx.members').replaceFirst('{n}', '${room['memberCount'] ?? 0}')
        : channelTopic.isNotEmpty
        ? channelTopic
        : _t('ui.inGroup').replaceFirst('{name}', '${room['name'] ?? ''}');
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth <= 760;
        final veryNarrow = constraints.maxWidth <= 360;
        final actionGap = compact ? 0.0 : 6.0;
        return ChatPhotoWallpaperBackground(
          api: widget.api,
          conversationId: (room['id'] as num?)?.toInt(),
          fallbackColor: _wallpaperColor(room['wallpaper']),
          child: Column(
            children: [
              _conversationHeaderFrame(
                compact: compact,
                group: room['type'] == 'group',
                child: Padding(
                  padding: EdgeInsets.only(
                    left: compact ? SocoTokens.space1 : 14,
                    right: compact ? SocoTokens.space1 : 14,
                  ),
                  child: searchingMessages
                      ? Row(
                          children: [
                            MobileSearchAction(
                              back: true,
                              color: compact ? SkyColors.ink : null,
                              onPressed: () {
                                _rebuild(() {
                                  searchingMessages = false;
                                  messageSearchController.clear();
                                  searchSenderId = null;
                                  searchDates = null;
                                });
                                _scheduleMessageSearch();
                              },
                            ),
                            Expanded(
                              child: MobileHeaderSearchField(
                                inputKey: const ValueKey(
                                  'conversation-message-search',
                                ),
                                controller: messageSearchController,
                                inConversation: compact,
                                focusNode: _messageSearchFocus,
                                onChanged: (_) {
                                  _rebuild(() {});
                                  _scheduleMessageSearch();
                                },
                              ),
                            ),
                          ],
                        )
                      : Row(
                          children: [
                            if (compact) ...[
                              IconButton(
                                tooltip: _t('ui.back'),
                                onPressed: _closeConversation,
                                icon: const AppIcon(LucideIcons.chevronLeft),
                              ),
                            ],
                            Expanded(
                              child: Tooltip(
                                message: room['type'] == 'group'
                                    ? selectedChannelId == 0
                                          ? _t('ui.groupInfo')
                                          : _t('ui.channelInfo')
                                    : _t('chat.options.info'),
                                child: InkWell(
                                  key: const ValueKey('chat-more-actions'),
                                  borderRadius: BorderRadius.circular(
                                    SocoTokens.radiusMd,
                                  ),
                                  onTap: () =>
                                      _showConversationInformation(room),
                                  child: Row(
                                    children: [
                                      room['type'] == 'group' &&
                                              selectedChannelId != 0
                                          ? UserAvatar(
                                              name: activeChannel,
                                              imageUrl:
                                                  selectedChannel?['avatarUrl']
                                                      ?.toString(),
                                              size: compact ? 40 : 42,
                                              group: true,
                                              fetchProfileImage: false,
                                            )
                                          : ConversationAvatarView(
                                              room: room,
                                              api: widget.api,
                                              size: compact ? 40 : 42,
                                              fetchProfileImage:
                                                  !widget.api.isDemo,
                                            ),
                                      SizedBox(width: compact ? 10 : 11),
                                      Expanded(
                                        child: Column(
                                          mainAxisSize: MainAxisSize.min,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Flexible(
                                                  child: Text(
                                                    room['type'] == 'group'
                                                        ? activeChannel
                                                        : room['name']
                                                                  ?.toString() ??
                                                              '',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: compact
                                                          ? SkyColors.ink
                                                          : context.sovo.text,
                                                      fontSize:
                                                          compact && !veryNarrow
                                                          ? 18
                                                          : 16,
                                                      height: compact
                                                          ? 1.3
                                                          : null,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                if (compact &&
                                                    room['type'] == 'group')
                                                  const AppIcon(
                                                    LucideIcons.chevronRight,
                                                    size: SocoTokens.iconSm,
                                                    color: SkyColors.inkSoft,
                                                  ),
                                              ],
                                            ),
                                            Text(
                                              room['type'] == 'group'
                                                  ? groupSubtitle
                                                  : room['online'] == true
                                                  ? (compact
                                                        ? _t('newChat.online')
                                                        : _t('ui.activeNow'))
                                                  : _t('ui.privateChat'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: Theme.of(context)
                                                  .textTheme
                                                  .bodySmall
                                                  ?.copyWith(
                                                    fontSize: compact
                                                        ? 12
                                                        : null,
                                                    height: compact
                                                        ? 1.4
                                                        : null,
                                                    fontWeight: compact
                                                        ? FontWeight.w500
                                                        : null,
                                                    color: compact
                                                        ? SkyColors.inkSoft
                                                        : null,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),
                            _chatAction(
                              tooltip: _t('friend.call'),
                              compact: compact,
                              veryNarrow: veryNarrow,
                              onPressed: () => showCallSurface(
                                context,
                                api: widget.api,
                                conversation: room,
                                video: false,
                              ),
                              icon: LucideIcons.phone,
                            ),
                            SizedBox(width: actionGap),
                            _chatAction(
                              tooltip: _t('callHistory.video'),
                              compact: compact,
                              veryNarrow: veryNarrow,
                              onPressed: () => showCallSurface(
                                context,
                                api: widget.api,
                                conversation: room,
                                video: true,
                              ),
                              icon: LucideIcons.video,
                            ),
                            SizedBox(width: actionGap),
                            // Groups open their settings from the title.
                            if (!compact || room['type'] != 'group') ...[
                              _chatAction(
                                key: const ValueKey('chat-options-action'),
                                tooltip: room['type'] == 'group'
                                    ? _t('ui.groupSettings')
                                    : tr(context, 'chat.options.title'),
                                compact: compact,
                                veryNarrow: veryNarrow,
                                onPressed: () => compact
                                    ? _showConversationOptions(room)
                                    : _showConversationInformation(room),
                                icon: LucideIcons.ellipsis,
                              ),
                              SizedBox(width: actionGap),
                            ],
                            if (!compact) ...[
                              _chatAction(
                                tooltip: searchingMessages
                                    ? _t('ui.closeSearch')
                                    : _t('ui.searchMessages'),
                                compact: compact,
                                veryNarrow: veryNarrow,
                                onPressed: () {
                                  _rebuild(() {
                                    searchingMessages = !searchingMessages;
                                    if (!searchingMessages) {
                                      messageSearchController.clear();
                                      searchSenderId = null;
                                      searchDates = null;
                                    }
                                  });
                                  _scheduleMessageSearch();
                                  WidgetsBinding.instance.addPostFrameCallback((
                                    _,
                                  ) {
                                    if (mounted && searchingMessages) {
                                      _messageSearchFocus.requestFocus();
                                    }
                                  });
                                },
                                icon: searchingMessages
                                    ? LucideIcons.x
                                    : LucideIcons.search,
                              ),
                              SizedBox(width: actionGap),
                              _chatAction(
                                key: const ValueKey('chat-translation-action'),
                                tooltip: tr(
                                  context,
                                  'chat.translationSettingsTitle',
                                ),
                                compact: compact,
                                veryNarrow: veryNarrow,
                                onPressed: _showTranslationSettings,
                                icon: LucideIcons.languages,
                              ),
                              SizedBox(width: actionGap),
                            ],
                          ],
                        ),
                ),
              ),
              if (room['type'] == 'direct' &&
                  (_friendRelationship != 'accepted' || friendError.isNotEmpty))
                _friendBar(),
              if (searchingMessages) _messageSearchPanel(),
              _pinnedPanel(),
              if (pinnedActivities.isNotEmpty)
                Material(
                  color: _tone(Colors.white, (c) => c.surface),
                  child: ListTile(
                    dense: true,
                    leading: AppIcon(
                      LucideIcons.pin,
                      color: context.sovo.accent,
                    ),
                    title: Text(
                      pinnedActivities.first['body']?.toString().isNotEmpty ==
                              true
                          ? pinnedActivities.first['body'].toString()
                          : activityLabel(
                              pinnedActivities.first['kind'].toString(),
                            ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      _t(
                        'ui.pinnedActivities',
                      ).replaceFirst('{n}', '${pinnedActivities.length}'),
                    ),
                    trailing: const AppIcon(LucideIcons.chevronRight),
                    onTap: () => showGroupActivities(
                      context,
                      api: widget.api,
                      roomId: (room['id'] as num).toInt(),
                      focusId: (pinnedActivities.first['id'] as num).toInt(),
                    ),
                  ),
                ),
              Expanded(
                child: ColoredBox(
                  color: Colors.transparent,
                  child: loading && visibleMessages.isEmpty
                      ? const Center(child: CircularProgressIndicator())
                      : visibleMessages.isEmpty && activityEvents.isEmpty
                      ? LayoutBuilder(
                          builder: (context, constraints) =>
                              SingleChildScrollView(
                                primary: false,
                                child: ConstrainedBox(
                                  constraints: BoxConstraints(
                                    minHeight: constraints.maxHeight,
                                  ),
                                  child: EmptyState(
                                    icon: searchingMessages
                                        ? LucideIcons.searchX
                                        : LucideIcons.hand,
                                    title: searchingMessages
                                        ? _t('ui.noMessagesFound')
                                        : _t('contacts.startChat'),
                                    description: searchingMessages
                                        ? _t('ui.tryAnotherKeywordOrFilter')
                                        : _t('ui.sendTheFirstMessageNow'),
                                  ),
                                ),
                              ),
                        )
                      : StoryReplyPreviewScope(
                          ids:
                              visibleMessages
                                  .map(messageStoryReplyId)
                                  .whereType<int>()
                                  .toSet()
                                  .toList()
                                ..sort(),
                          enabled:
                              chatVisible &&
                              room['type'] == 'direct' &&
                              !conversationBlocked,
                          scopeKey:
                              '${widget.api.generation}:${room['id']}:$selectedChannelId:$historyCacheRevision',
                          load: (ids) =>
                              readStoryReplyReferences(widget.api, ids),
                          onOpen: (story) =>
                              _openStoryReference(story, room['id']),
                          child: _messageTimeline(
                            visibleMessages,
                            activities: activities,
                            events: searchingMessages
                                ? const []
                                : activityEvents,
                          ),
                        ),
                ),
              ),
              SocoTypingIndicator(names: _typingNames),
              if (_selectedMessageIds.isNotEmpty)
                MultiSelectActionBar(
                  count: _selectedMessageIds.length,
                  onCancel: () => _rebuild(() => _selectedMessageIds.clear()),
                  onCopy: _copySelectedMessages,
                  onForward: () {
                    final picked = _selectedMessages();
                    _rebuild(() => _selectedMessageIds.clear());
                    if (picked.isEmpty) return;
                    unawaited(
                      _forwardMessage(
                        picked.first,
                        rest: picked.skip(1).toList(),
                      ),
                    );
                  },
                  onRecall:
                      _selectedMessages().every(
                        (m) => m['senderId'] == widget.api.user['id'],
                      )
                      ? _recallSelectedMessages
                      : null,
                )
              else
                ValueListenableBuilder<TextEditingValue>(
                  valueListenable: messageController,
                  builder: (context, value, child) =>
                      _composer(availableHeight: constraints.maxHeight),
                ),
            ],
          ),
        );
      },
    );
  }

  Widget _olderControl() => hasOlderMessages && !searchingMessages
      ? TextButton(
          onPressed: olderLoading ? null : _loadOlderMessages,
          child: Text(
            olderLoading ? _t('ui.loading') : _t('ui.loadOlderMessages'),
          ),
        )
      : const SizedBox.shrink();
}

part of '../../../../chat_screen.dart';

/// Open conversation: header, pinned bar, banners, timeline and composer slot.
extension _ChatConversationPane on _ChatScreenState {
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
        : selectedChannel?['name']?.toString() ?? 'Kênh';
    final channelTopic =
        selectedChannel?['description']?.toString().trim() ?? '';
    final groupSubtitle = selectedChannelId == 0
        ? '${room['memberCount'] ?? 0} thành viên'
        : channelTopic.isNotEmpty
        ? channelTopic
        : 'Thuộc nhóm ${room['name'] ?? ''}';
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth <= 760;
        final veryNarrow = constraints.maxWidth <= 360;
        final actionGap = compact ? (veryNarrow ? 2.0 : 3.0) : 6.0;
        return ColoredBox(
          color:
              _ChatConversationSettings._wallpapers[room['wallpaper']] ??
              _ChatConversationSettings._defaultWallpaper,
          child: Column(
            children: [
              Container(
                key: const ValueKey('conversation-header'),
                constraints: BoxConstraints(minHeight: compact ? 58 : 74),
                padding: EdgeInsets.only(
                  left: compact ? SocoTokens.space1 : 14,
                  right: compact ? SocoTokens.space2 : 14,
                ),
                child: searchingMessages
                    ? Row(
                        children: [
                          MobileSearchAction(
                            back: true,
                            onPressed: () {
                              _update(() {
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
                                _update(() {});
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
                              tooltip: tr(context, 'common.back'),
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: socoBlue,
                                fixedSize: const Size.square(SocoTokens.touch),
                                minimumSize: const Size.square(
                                  SocoTokens.touch,
                                ),
                                padding: EdgeInsets.zero,
                                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                                shape: const CircleBorder(),
                              ),
                              onPressed: _closeConversation,
                              // Enlarge the touch target without painting a larger circle.
                              icon: SizedBox.square(
                                dimension: 38,
                                child: DecoratedBox(
                                  decoration: const BoxDecoration(
                                    color: socoSoftBlue,
                                    shape: BoxShape.circle,
                                  ),
                                  child: Center(
                                    child: Transform.translate(
                                      offset: const Offset(1, 0),
                                      child: const AppIcon(
                                        LucideIcons.chevronLeft,
                                        size: 24,
                                      ),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 2),
                          ],
                          Expanded(
                            child: Tooltip(
                              message: room['type'] == 'group'
                                  ? selectedChannelId == 0
                                        ? 'Thông tin nhóm'
                                        : 'Thông tin kênh'
                                  : 'Thông tin hội thoại',
                              child: InkWell(
                                key: const ValueKey('chat-more-actions'),
                                borderRadius: BorderRadius.circular(
                                  SocoTokens.radiusMd,
                                ),
                                onTap: () => _showConversationInformation(room),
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
                                          Text(
                                            room['type'] == 'group'
                                                ? activeChannel
                                                : room['name']?.toString() ??
                                                      '',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: TextStyle(
                                              color: socoNavy,
                                              fontSize: compact ? 17 : 16,
                                              height: compact ? 1.2 : null,
                                              fontWeight: FontWeight.w800,
                                            ),
                                          ),
                                          Text(
                                            room['type'] == 'group'
                                                ? groupSubtitle
                                                : room['online'] == true
                                                ? (compact
                                                      ? 'Đang hoạt động'
                                                      : '● Đang hoạt động')
                                                : 'Chat riêng',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: Theme.of(context)
                                                .textTheme
                                                .bodySmall
                                                ?.copyWith(
                                                  fontSize: compact ? 12 : null,
                                                  height: compact ? 1.4 : null,
                                                  fontWeight: compact
                                                      ? FontWeight.w600
                                                      : null,
                                                  color:
                                                      compact &&
                                                          room['type'] !=
                                                              'group' &&
                                                          room['online'] == true
                                                      ? const Color(0xFF16A34A)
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
                            tooltip: tr(context, 'calls.detail.audio'),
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
                            tooltip: tr(context, 'calls.detail.video'),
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
                          _chatAction(
                            tooltip: room['type'] == 'group'
                                ? 'Cài đặt nhóm'
                                : 'Thông tin hội thoại',
                            compact: compact,
                            veryNarrow: veryNarrow,
                            onPressed: () => _showConversationInformation(room),
                            icon: LucideIcons.ellipsis,
                          ),
                          SizedBox(width: actionGap),
                          if (!compact) ...[
                            _chatAction(
                              tooltip: searchingMessages
                                  ? 'Đóng tìm kiếm'
                                  : 'Tìm tin nhắn',
                              compact: compact,
                              veryNarrow: veryNarrow,
                              onPressed: () {
                                _update(() {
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
              if (room['type'] == 'direct' &&
                  (_friendRelationship != 'accepted' || friendError.isNotEmpty))
                _friendBar(),
              if (searchingMessages) _messageSearchPanel(),
              _pinnedPanel(constraints.maxHeight),
              if (pinnedActivities.isNotEmpty)
                Material(
                  color: Colors.white,
                  child: ListTile(
                    dense: true,
                    leading: const AppIcon(LucideIcons.pin, color: socoBlue),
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
                      '${pinnedActivities.length} hoạt động đã ghim',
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
                  child:
                      !searchingMessages &&
                          visibleMessages.isEmpty &&
                          activityEvents.isEmpty &&
                          _historyStatus != _HistoryStatus.ready
                      ? _historyFeedback()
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
                                        ? 'Không tìm thấy tin nhắn'
                                        : 'Bắt đầu trò chuyện',
                                    description: searchingMessages
                                        ? 'Thử thay đổi từ khóa hoặc bộ lọc.'
                                        : 'Gửi tin nhắn đầu tiên ngay bây giờ.',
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
              _composer(availableHeight: constraints.maxHeight),
            ],
          ),
        );
      },
    );
  }

  /// Spinner while history loads; a retry when it failed, so a failed load
  /// never reads as an empty conversation.
  Widget _historyFeedback() {
    if (_historyStatus == _HistoryStatus.loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return Center(
      child: SingleChildScrollView(
        child: EmptyState(
          icon: LucideIcons.cloudOff,
          title: tr(context, 'chat.historyFailed'),
          description: tr(context, 'chat.historyHint'),
          action: FilledButton(
            key: const ValueKey('chat-history-retry'),
            onPressed: () {
              final room = active;
              if (room == null || _historyStatus != _HistoryStatus.failed) {
                return;
              }
              unawaited(_loadMessages(room, channelId: selectedChannelId));
            },
            child: Text(tr(context, 'ui.retry')),
          ),
        ),
      ),
    );
  }
}

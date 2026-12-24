part of '../../../../chat_screen.dart';

/// Inbox rail, conversation list and message search panel.
extension _ChatInboxList on _ChatScreenState {
  Widget _mobileInboxHeaderSlot() {
    // Header row (60) plus the Travel banner (58) on taller phones. Search
    // lives in the header row as an icon, so no extra search row is reserved.
    final height = MediaQuery.sizeOf(context).height >= 680 ? 118.0 : 60.0;
    final hidden = widget.mobileChromeHidden;
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 540);
    return AnimatedContainer(
      key: const ValueKey('mobile-header-slot'),
      duration: duration,
      curve: Curves.easeInOutCubic,
      height: hidden ? 0 : height,
      child: ClipRect(
        child: OverflowBox(
          alignment: Alignment.bottomCenter,
          minHeight: height,
          maxHeight: height,
          child: IgnorePointer(
            ignoring: hidden,
            child: ExcludeSemantics(
              excluding: hidden,
              child: AnimatedOpacity(
                duration: duration,
                curve: Curves.easeInOutCubic,
                opacity: hidden ? 0 : 1,
                child: widget.mobileInboxHeaderBuilder!(
                  pickerGroup != null && railExpandedTarget && active == null
                      ? _toggleAvatarSplit
                      : null,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  /// One-column mobile inbox: the same entry view shown by the PWA.
  /// Groups open the existing channel picker; direct contacts open their chat.
  Widget _mobileConversationRail(List<Json> filtered) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final secondaryLabel = theme.colorScheme.onSurfaceVariant;
    final titleColor = dark ? theme.colorScheme.onSurface : context.sovo.text;
    final mutedColor = dark ? secondaryLabel : context.sovo.text2;
    final compactRail = pickerGroup != null && !railExpandedTarget;
    final folderFiltered = !compactRail && _railCategoryId != null;
    final visible =
        filterConversations(
              filtered,
              filter: compactRail ? ChatListFilter.all : roomFilter,
            )
            .where(
              (room) =>
                  compactRail ||
                  _railCategoryId == null ||
                  (((room['categoryId'] as num?)?.toInt() ?? 0) ==
                          _railCategoryId &&
                      (_folderIds == null || _folderIds!.contains(room['id']))),
            )
            .toList();

    final hiddenFilters =
        compactRail; // Vertical scroll only hides the main chrome.
    final visibleIndices = {
      for (var i = 0; i < visible.length; i++)
        'rail-room-${visible[i]['id']}': i,
    };
    return NotificationListener<ScrollNotification>(
      onNotification: (notification) {
        if (notification.depth == 0) {
          widget.onMobileScroll?.call(notification, 'chat-inbox');
        }
        return false;
      },
      child: MobileReverseScrollRegion(
        onReverseScroll: widget.onMobileReverseScroll,
        child: Material(
          color: dark
              ? theme.scaffoldBackgroundColor
              : compactRail
              ? context.sovo.surface2
              : context.sovo.bg,
          child: Column(
            children: [
              AnimatedContainer(
                key: const ValueKey('mobile-filter-slot'),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 540),
                curve: Curves.easeInOutCubic,
                height: hiddenFilters ? 0 : MobileSubtabBar.height,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.bottomCenter,
                    minHeight: MobileSubtabBar.height,
                    maxHeight: MobileSubtabBar.height,
                    child: IgnorePointer(
                      ignoring: hiddenFilters,
                      child: ExcludeSemantics(
                        excluding: hiddenFilters,
                        child: AnimatedOpacity(
                          duration: MediaQuery.disableAnimationsOf(context)
                              ? Duration.zero
                              : const Duration(milliseconds: 540),
                          curve: Curves.easeInOutCubic,
                          opacity: hiddenFilters ? 0 : 1,
                          child: _mobileFolderTabs(),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              if (!compactRail &&
                  !hiddenFilters &&
                  !folderFiltered &&
                  roomFilter == ChatListFilter.all &&
                  widget.query.trim().isEmpty &&
                  MediaQuery.sizeOf(context).height >= 680 &&
                  MediaQuery.viewInsetsOf(context).bottom == 0)
                _savedRow(),
              if (!compactRail &&
                  _folderError.isNotEmpty &&
                  _railCategoryId != null)
                TextButton(
                  onPressed: () => _loadFolderPage(),
                  child: Text(_folderError),
                ),
              Expanded(
                child:
                    (loading && conversations.isEmpty) ||
                        (folderFiltered && _folderLoading && visible.isEmpty)
                    ? const Center(child: CircularProgressIndicator())
                    : error.isNotEmpty && conversations.isEmpty
                    ? EmptyState(
                        icon: Icons.cloud_off_outlined,
                        title: 'Không tải được hội thoại',
                        description: error,
                        action: FilledButton(
                          onPressed: _refresh,
                          child: const Text('Thử lại'),
                        ),
                      )
                    : GestureDetector(
                        onHorizontalDragEnd: !_showTopicPickerHeader
                            ? (details) =>
                                  _swipeFolder(details.primaryVelocity ?? 0)
                            : null,
                        child: RefreshIndicator(
                          onRefresh: _refreshFolderInbox,
                          child: ListView.builder(
                            key: const ValueKey('mobile-avatar-rail'),
                            controller: avatarScrollController,
                            // Clamp overscroll on both platforms: only the inbox
                            // viewport moves, never its search header or bottom tabs.
                            physics: const ClampingScrollPhysics(
                              parent: AlwaysScrollableScrollPhysics(),
                            ),
                            // The floating footer overlays the list by 72px.
                            // Reserve its clearance INSIDE the scroller, not as an
                            // additional blank app-shell/footer strip.
                            padding: const EdgeInsets.fromLTRB(0, 4, 0, 104),
                            itemCount:
                                (visible.isEmpty ? 1 : visible.length) +
                                ((folderFiltered
                                        ? _folderHasMore
                                        : hasMoreConversations)
                                    ? 1
                                    : 0),
                            findChildIndexCallback: (key) =>
                                key is ValueKey<String>
                                ? visibleIndices[key.value]
                                : null,
                            itemBuilder: (context, index) {
                              if (visible.isEmpty && index == 0) {
                                return Padding(
                                  padding: const EdgeInsets.only(top: 100),
                                  child: EmptyState(
                                    icon: Icons.forum_outlined,
                                    title: 'Không có hội thoại',
                                    description: 'Thử tìm kiếm theo tên.',
                                    action: SovoButton(
                                      key: const ValueKey('inbox-empty-new'),
                                      label: tr(context, 'chat.newMessage'),
                                      icon: LucideIcons.squarePen,
                                      variant: SovoButtonVariant.secondary,
                                      onPressed: _newDirect,
                                    ),
                                  ),
                                );
                              }
                              if (index >= visible.length) {
                                if (compactRail) {
                                  return Align(
                                    alignment: Alignment.centerLeft,
                                    child: SizedBox(
                                      width: 72,
                                      height: 48,
                                      child: IconButton(
                                        tooltip: 'Tải thêm hội thoại',
                                        onPressed: conversationLoadingMore
                                            ? null
                                            : _loadMoreConversations,
                                        icon: const Icon(
                                          Icons.more_horiz_rounded,
                                        ),
                                      ),
                                    ),
                                  );
                                }
                                return Center(
                                  child: TextButton(
                                    onPressed:
                                        (folderFiltered
                                            ? _folderLoading
                                            : conversationLoadingMore)
                                        ? null
                                        : folderFiltered
                                        ? () => _loadFolderPage(more: true)
                                        : _loadMoreConversations,
                                    child: Text(
                                      (folderFiltered
                                              ? _folderLoading
                                              : conversationLoadingMore)
                                          ? 'Đang tải thêm…'
                                          : 'Tải thêm hội thoại',
                                    ),
                                  ),
                                );
                              }
                              final room = visible[index];
                              final unread =
                                  (room['unreadCount'] as num?)?.toInt() ?? 0;
                              final pinned =
                                  room['pinnedAt']?.toString().isNotEmpty ==
                                  true;
                              final muted = room['muted'] == true;
                              final selected =
                                  pickerGroup?['id'] == room['id'] ||
                                  active?['id'] == room['id'];
                              final group = room['type'] == 'group';
                              final hasTopics =
                                  group && room['hasTopics'] == true;
                              final general = tr(context, 'inbox.general');
                              final legacyTopic =
                                  room['lastMessageTopic']?.toString() ?? '';
                              final names = room['topicNames'];
                              final topics = [
                                general,
                                if (names is List)
                                  ...names.whereType<String>().where(
                                    (name) => name.trim().isNotEmpty,
                                  )
                                else if (legacyTopic.isNotEmpty &&
                                    legacyTopic != general &&
                                    legacyTopic != 'Thảo luận chung')
                                  legacyTopic,
                              ].join(', ');
                              final sender =
                                  room['lastMessageSenderId'] ==
                                          widget.api.user['id'] &&
                                      room['lastMessageSenderId'] != null
                                  ? tr(context, 'inbox.you')
                                  : room['lastMessageSender']?.toString() ?? '';
                              final raw = room['lastMessage']?.toString() ?? '';
                              final preview = raw.isNotEmpty
                                  ? conversationMessagePreview(raw)
                                  : tr(
                                      context,
                                      group ? 'inbox.group' : 'inbox.start',
                                    );
                              final showBadge =
                                  unread > 0 || room['manualUnread'] == true;
                              // One full-width row in both split states. The shared
                              // viewport clips it without changing its height or avatar.
                              return InkWell(
                                key: ValueKey('rail-room-${room['id']}'),
                                onTap: () => _openRoom(room),
                                onLongPress: () => _roomActions(room),
                                child: Container(
                                  constraints: BoxConstraints(
                                    minHeight: hasTopics ? 73 : 66,
                                  ),
                                  decoration: BoxDecoration(
                                    color: selected
                                        ? (dark
                                              ? theme
                                                    .colorScheme
                                                    .surfaceContainer
                                              : context.sovo.primarySoft)
                                        : Colors.transparent,
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 10,
                                    vertical: 7,
                                  ),
                                  child: Row(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.center,
                                    children: [
                                      SizedBox(
                                        width: 48,
                                        height: 48,
                                        child: Stack(
                                          clipBehavior: Clip.none,
                                          alignment: Alignment.center,
                                          children: [
                                            ConversationAvatarView(
                                              room: room,
                                              size: 48,
                                              fetchProfileImage:
                                                  !widget.api.isDemo,
                                            ),
                                            if (showBadge)
                                              Positioned(
                                                right: -6,
                                                bottom: -3,
                                                child: IgnorePointer(
                                                  child: AnimatedOpacity(
                                                    duration:
                                                        MediaQuery.disableAnimationsOf(
                                                          context,
                                                        )
                                                        ? Duration.zero
                                                        : const Duration(
                                                            milliseconds: 120,
                                                          ),
                                                    opacity: compactRail
                                                        ? 1
                                                        : 0,
                                                    child: _inboxBadge(
                                                      unread,
                                                      muted,
                                                      railBadge: true,
                                                      key: compactRail
                                                          ? ValueKey(
                                                              'rail-unread-${room['id']}',
                                                            )
                                                          : null,
                                                    ),
                                                  ),
                                                ),
                                              ),
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        // The compact rail is clipped just
                                        // past where this text starts. Hide
                                        // it so no cut-off letters peek out
                                        // beside the channel picker.
                                        child: AnimatedOpacity(
                                          key: ValueKey(
                                            'rail-text-${room['id']}',
                                          ),
                                          duration:
                                              MediaQuery.disableAnimationsOf(
                                                context,
                                              )
                                              ? Duration.zero
                                              : const Duration(
                                                  milliseconds: 160,
                                                ),
                                          opacity: compactRail ? 0 : 1,
                                          child: ExcludeSemantics(
                                            excluding: compactRail,
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Row(
                                                        children: [
                                                          Flexible(
                                                            child: Text(
                                                              room['name']
                                                                      ?.toString() ??
                                                                  '',
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                fontSize: 15,
                                                                height: 1.2,
                                                                fontWeight:
                                                                    unread > 0
                                                                    ? FontWeight
                                                                          .w700
                                                                    : FontWeight
                                                                          .w600,
                                                                color:
                                                                    titleColor,
                                                              ),
                                                            ),
                                                          ),
                                                          if (muted) ...[
                                                            const SizedBox(
                                                              width: 4,
                                                            ),
                                                            Icon(
                                                              Icons
                                                                  .notifications_off_outlined,
                                                              size: 14,
                                                              color: mutedColor,
                                                            ),
                                                          ],
                                                          if (pinned) ...[
                                                            const SizedBox(
                                                              width: 3,
                                                            ),
                                                            Icon(
                                                              Icons
                                                                  .push_pin_rounded,
                                                              size: 13,
                                                              color: mutedColor,
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    Text(
                                                      conversationPreviewTime(
                                                        room['lastMessageAt'],
                                                        locale:
                                                            UiTranslations.localeOf(
                                                              context,
                                                            ),
                                                      ),
                                                      maxLines: 1,
                                                      style: TextStyle(
                                                        color: secondaryLabel,
                                                        fontSize: 12,
                                                        height: 1.2,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                                const SizedBox(height: 2),
                                                if (hasTopics) ...[
                                                  Row(
                                                    children: [
                                                      Icon(
                                                        Icons.tag_rounded,
                                                        size: 15,
                                                        color: mutedColor,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Expanded(
                                                        child: Text(
                                                          topics,
                                                          key: ValueKey(
                                                            'rail-topic-${room['id']}',
                                                          ),
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            fontSize: 12,
                                                            height: 1.2,
                                                            color:
                                                                secondaryLabel,
                                                          ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                  const SizedBox(height: 2),
                                                ],
                                                Row(
                                                  children: [
                                                    Expanded(
                                                      child: Text.rich(
                                                        TextSpan(
                                                          style: TextStyle(
                                                            fontSize: 14,
                                                            height: 1.2,
                                                            color:
                                                                secondaryLabel,
                                                          ),
                                                          children: [
                                                            if (sender
                                                                    .isNotEmpty &&
                                                                raw.isNotEmpty)
                                                              TextSpan(
                                                                text:
                                                                    '$sender: ',
                                                                style: TextStyle(
                                                                  color:
                                                                      titleColor,
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w600,
                                                                ),
                                                              ),
                                                            TextSpan(
                                                              text: preview,
                                                            ),
                                                          ],
                                                        ),
                                                        key: ValueKey(
                                                          'rail-preview-${room['id']}',
                                                        ),
                                                        maxLines: 1,
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                      if (showBadge) ...[
                                        const SizedBox(width: 6),
                                        _inboxBadge(
                                          unread,
                                          muted,
                                          key: compactRail
                                              ? null
                                              : ValueKey(
                                                  'rail-unread-${room['id']}',
                                                ),
                                        ),
                                      ],
                                    ],
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _mobileChannelList() => NotificationListener<ScrollNotification>(
    onNotification: (notification) {
      if (notification.depth == 0) {
        widget.onMobileScroll?.call(notification, 'chat-channels');
      }
      return false;
    },
    child: MobileReverseScrollRegion(
      onReverseScroll: widget.onMobileReverseScroll,
      child: MobileChannelPicker(
        key: ValueKey(pickerGroup!['id']),
        group: pickerGroup!,
        currentUserId: (widget.api.user['id'] as num?)?.toInt(),
        channels: channels,
        generalChannel: generalChannel,
        searchController: channelSearchController,
        loading: channelsLoading,
        selectedId: selectedChannelId,
        onSearchChanged: () => _setState(() {}),
        onSelect: _openChannel,
        canCreate:
            _topicPermissionRoom == pickerGroup?['id'] &&
            _topicPermissionEpoch == widget.api.generation &&
            _canCreateTopic,
        onCreate: () {
          final group = pickerGroup;
          if (group != null) unawaited(_createGroupChannel(group));
        },
      ),
    ),
  );

  Widget _conversationList(List<Json> filtered) {
    return ColoredBox(
      color: context.sovo.surface,
      child: Column(
        children: [
          SectionHeading(
            eyebrow: 'TIN NHẮN',
            title: 'Trò chuyện',
            description:
                '${conversations.length} cuộc trò chuyện · Kết nối không biên giới',
            action: TextButton.icon(
              key: const ValueKey('connect-action'),
              onPressed: _newChat,
              style: TextButton.styleFrom(
                foregroundColor: context.sovo.accent,
                backgroundColor: context.sovo.primarySoft,
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 11),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(
                    color: context.sovo.primary.withValues(alpha: .2),
                  ),
                ),
              ),
              iconAlignment: IconAlignment.end,
              icon: const Icon(Icons.arrow_outward_rounded, size: 15),
              label: const Text(
                'Kết nối',
                style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
              ),
            ),
          ),
          if (loading && conversations.isEmpty)
            const Expanded(child: Center(child: CircularProgressIndicator()))
          else if (error.isNotEmpty && conversations.isEmpty)
            Expanded(
              child: EmptyState(
                icon: Icons.cloud_off_outlined,
                title: 'Chưa kết nối được',
                description: error,
                action: FilledButton(
                  onPressed: _refresh,
                  child: const Text('Thử lại'),
                ),
              ),
            )
          else if (filtered.isEmpty)
            const Expanded(
              child: EmptyState(
                icon: Icons.search_off_rounded,
                title: 'Không tìm thấy cuộc trò chuyện',
                description: 'Thử tìm bằng tên hoặc nội dung khác.',
              ),
            )
          else
            Expanded(
              child: RefreshIndicator(
                onRefresh: _refresh,
                child: ListView.builder(
                  controller: conversationListScrollController,
                  padding: const EdgeInsets.fromLTRB(9, 0, 9, 12),
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final room = filtered[index];
                    final sender =
                        room['lastMessageSenderId'] != null &&
                            room['lastMessageSenderId'] == widget.api.user['id']
                        ? tr(context, 'inbox.you')
                        : room['lastMessageSender']?.toString() ?? '';
                    final selected = active?['id'] == room['id'];
                    final unread = (room['unreadCount'] as num?)?.toInt() ?? 0;
                    return Padding(
                      padding: const EdgeInsets.symmetric(vertical: 3),
                      child: Material(
                        color: Colors.transparent,
                        borderRadius: BorderRadius.circular(16),
                        child: Ink(
                          decoration: BoxDecoration(
                            gradient: selected
                                ? LinearGradient(
                                    colors: [
                                      context.sovo.primarySoft,
                                      context.sovo.surface2,
                                    ],
                                  )
                                : null,
                            border: selected
                                ? Border(
                                    left: BorderSide(
                                      color: context.sovo.primary,
                                      width: 3,
                                    ),
                                  )
                                : null,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: InkWell(
                            onTap: () => _loadMessages(room),
                            borderRadius: BorderRadius.circular(16),
                            child: ConstrainedBox(
                              constraints: const BoxConstraints(minHeight: 72),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
                                child: Row(
                                  children: [
                                    ConversationAvatarView(
                                      room: room,
                                      api: widget.api,
                                      size: 52,
                                      fetchProfileImage: !widget.api.isDemo,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Container(
                                        decoration: BoxDecoration(
                                          border: Border(
                                            bottom: BorderSide(
                                              color: context.sovo.line,
                                            ),
                                          ),
                                        ),
                                        child: Column(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    room['name']?.toString() ??
                                                        '',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: TextStyle(
                                                      color: context.sovo.text,
                                                      fontWeight:
                                                          FontWeight.w700,
                                                    ),
                                                  ),
                                                ),
                                                Text(
                                                  conversationPreviewTime(
                                                    room['lastMessageAt'],
                                                    locale:
                                                        UiTranslations.localeOf(
                                                          context,
                                                        ),
                                                  ),
                                                  style: Theme.of(
                                                    context,
                                                  ).textTheme.bodySmall,
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 5),
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    room['lastMessage']
                                                                ?.toString()
                                                                .isNotEmpty ==
                                                            true
                                                        ? '${sender.isNotEmpty ? '$sender: ' : ''}${conversationMessagePreview(room['lastMessage'].toString())}'
                                                        : room['type'] ==
                                                              'group'
                                                        ? '${room['memberCount']} thành viên'
                                                        : 'Bắt đầu trò chuyện',
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: Theme.of(
                                                      context,
                                                    ).textTheme.bodySmall,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                    if (unread > 0 ||
                                        room['manualUnread'] == true) ...[
                                      const SizedBox(width: 6),
                                      _inboxBadge(
                                        unread,
                                        room['muted'] == true,
                                      ),
                                    ],
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool get _hasMessageSearchFilters =>
      messageSearchController.text.trim().isNotEmpty ||
      searchSenderId != null ||
      searchDates != null;

  String? _searchSenderUsername() {
    final senderId = searchSenderId;
    if (senderId == null) return null;
    if (widget.api.user['id']?.toString() == senderId) {
      return widget.api.user['username']?.toString();
    }
    for (final member in mentionMembers) {
      if (member.userId?.toString() == senderId) {
        return member.username;
      }
    }
    if (active?['otherUserId']?.toString() == senderId) {
      return active?['otherUsername']?.toString();
    }
    for (final message in messages) {
      if (message['senderId']?.toString() == senderId) {
        return message['sender']?.toString();
      }
    }
    return null;
  }

  String _messageSearchQuery({int? before}) {
    String day(DateTime value) =>
        '${value.year.toString().padLeft(4, '0')}-'
        '${value.month.toString().padLeft(2, '0')}-'
        '${value.day.toString().padLeft(2, '0')}';
    final params = <String, String>{
      'limit': '40',
      'channelId': '$selectedChannelId',
      'tzOffset': '${-DateTime.now().timeZoneOffset.inMinutes}',
      if (messageSearchController.text.trim().isNotEmpty)
        'search': messageSearchController.text.trim(),
      if (_searchSenderUsername() case final sender? when sender.isNotEmpty)
        'sender': sender.replaceFirst(RegExp(r'^@'), ''),
      if (searchDates != null) 'from': day(searchDates!.start),
      if (searchDates != null) 'to': day(searchDates!.end),
      if (before != null) 'before': '$before',
    };
    return Uri(queryParameters: params).query;
  }

  void _scheduleMessageSearch() {
    searchDebounce?.cancel();
    final generation = ++searchGeneration;
    if (!searchingMessages || !_hasMessageSearchFilters) {
      _setState(() {
        searchLoading = false;
        serverSearchResults = null;
        searchHasMore = false;
        searchError = '';
      });
      return;
    }
    _setState(() {
      searchLoading = true;
      searchError = '';
      serverSearchResults = null;
      searchHasMore = false;
    });
    searchDebounce = Timer(const Duration(milliseconds: 300), () async {
      final conversationId = active?['id'];
      if (conversationId == null) return;
      try {
        final data = objects(
          await widget.api.request(
            'GET',
            '/api/conversations/$conversationId/messages?'
                '${_messageSearchQuery()}',
          ),
        );
        if (!mounted ||
            generation != searchGeneration ||
            active?['id'] != conversationId ||
            !searchingMessages) {
          return;
        }
        _setState(() {
          serverSearchResults = data;
          searchHasMore = data.length >= 40;
          searchLoading = false;
        });
      } catch (error) {
        if (!mounted || generation != searchGeneration) return;
        _setState(() {
          searchLoading = false;
          searchError = 'Không thể tìm tin nhắn: $error';
        });
      }
    });
  }

  Future<void> _loadMoreMessageSearch() async {
    final current = serverSearchResults;
    if (searchLoading ||
        !searchHasMore ||
        current == null ||
        current.isEmpty ||
        active == null) {
      return;
    }
    final before = (current.last['id'] as num?)?.toInt();
    if (before == null) return;
    final conversationId = active!['id'];
    final generation = searchGeneration;
    _setState(() => searchLoading = true);
    try {
      final older = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/$conversationId/messages?'
              '${_messageSearchQuery(before: before)}',
        ),
      );
      if (!mounted ||
          generation != searchGeneration ||
          active?['id'] != conversationId) {
        return;
      }
      final ids = current.map((message) => message['id']).toSet();
      _setState(() {
        serverSearchResults = [
          ...current,
          for (final message in older)
            if (!ids.contains(message['id'])) message,
        ];
        searchHasMore = older.length >= 40;
      });
    } catch (error) {
      if (mounted && generation == searchGeneration) {
        _setState(() => searchError = 'Không tải được kết quả tiếp: $error');
      }
    } finally {
      if (mounted && generation == searchGeneration) {
        _setState(() => searchLoading = false);
      }
    }
  }

  List<Json> _filteredMessages() {
    if (!searchingMessages) return messages;
    if (serverSearchResults != null && _hasMessageSearchFilters) {
      return serverSearchResults!;
    }
    final query = messageSearchController.text.trim().toLowerCase();
    return messages.where((message) {
      if (query.isNotEmpty &&
          !(message['text']?.toString() ?? '').toLowerCase().contains(query)) {
        return false;
      }
      if (searchSenderId != null &&
          message['senderId']?.toString() != searchSenderId) {
        return false;
      }
      final dates = searchDates;
      if (dates != null) {
        final created = DateTime.tryParse(
          message['createdAt']?.toString() ?? '',
        );
        if (created == null) return false;
        final date = DateTime(created.year, created.month, created.day);
        if (date.isBefore(dates.start) || date.isAfter(dates.end)) {
          return false;
        }
      }
      return true;
    }).toList();
  }

  Widget _messageSearchPanel() {
    final participants = <String, String>{};
    for (final message in messages) {
      final id = message['senderId']?.toString() ?? '';
      if (id.isNotEmpty) {
        participants.putIfAbsent(
          id,
          () =>
              message['sender']?.toString() ??
              tr(context, 'chat.find.unknownSender').replaceFirst('{id}', id),
        );
      }
    }
    final scheme = Theme.of(context).colorScheme;
    final filterShape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(12),
      side: BorderSide(color: scheme.outlineVariant),
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 8),
      decoration: BoxDecoration(
        color: scheme.surface,
        border: Border(bottom: BorderSide(color: scheme.outlineVariant)),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Expanded(
                child: Material(
                  color: scheme.surfaceContainerLow,
                  shape: filterShape,
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: DropdownButtonHideUnderline(
                      child: DropdownButton<String?>(
                        key: const ValueKey('conversation-search-sender'),
                        isExpanded: true,
                        value: searchSenderId,
                        style: TextStyle(color: scheme.onSurface, fontSize: 13),
                        items: [
                          DropdownMenuItem<String?>(
                            value: null,
                            child: Text(tr(context, 'chat.find.allSenders')),
                          ),
                          for (final entry in participants.entries)
                            DropdownMenuItem<String?>(
                              value: entry.key,
                              child: Text(
                                entry.value,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: (value) {
                          _setState(() => searchSenderId = value);
                          _scheduleMessageSearch();
                        },
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Flexible(
                child: OutlinedButton.icon(
                  key: const ValueKey('conversation-search-date'),
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    foregroundColor: scheme.onSurface,
                    backgroundColor: scheme.surfaceContainerLow,
                    side: BorderSide(color: scheme.outlineVariant),
                    shape: filterShape,
                  ),
                  onPressed: () async {
                    final selection = await showDateRangePicker(
                      context: context,
                      firstDate: DateTime(2020),
                      lastDate: DateTime.now(),
                      initialDateRange: searchDates,
                      helpText: tr(context, 'chat.find.calendarTitle'),
                    );
                    if (selection != null && mounted) {
                      _setState(() => searchDates = selection);
                      _scheduleMessageSearch();
                    }
                  },
                  icon: const Icon(Icons.calendar_month_outlined, size: 17),
                  label: Text(
                    searchDates == null
                        ? tr(context, 'chat.find.period')
                        : '${searchDates!.start.day}/${searchDates!.start.month}'
                              ' – ${searchDates!.end.day}/${searchDates!.end.month}',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 12),
                  ),
                ),
              ),
              if (searchDates != null)
                IconButton(
                  tooltip: tr(context, 'chat.find.clearDates'),
                  onPressed: () {
                    _setState(() => searchDates = null);
                    _scheduleMessageSearch();
                  },
                  icon: const Icon(Icons.close_rounded, size: 16),
                  visualDensity: VisualDensity.compact,
                ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: Text(
              tr(
                context,
                'chat.find.count',
              ).replaceFirst('{count}', _filteredMessages().length.toString()),
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 11),
            ),
          ),
          if (searchLoading) const LinearProgressIndicator(minHeight: 2),
          if (searchError.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: Text(
                searchError,
                style: const TextStyle(color: Colors.redAccent, fontSize: 11),
              ),
            ),
          if (searchHasMore)
            TextButton.icon(
              onPressed: searchLoading ? null : _loadMoreMessageSearch,
              icon: const Icon(Icons.expand_more_rounded, size: 17),
              label: Text(tr(context, 'chat.find.loadMore')),
            ),
        ],
      ),
    );
  }
}

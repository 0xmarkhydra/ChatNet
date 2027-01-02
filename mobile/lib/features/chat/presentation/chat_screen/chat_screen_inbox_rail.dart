part of '../../../../chat_screen.dart';

/// Mobile inbox header and conversation rail.
extension _ChatInboxRail on _ChatScreenState {
  Widget _mobileInboxHeaderSlot() {
    final height = widget.mobileInboxHeaderHeight;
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
        clipper: SkySlotClipper(skyTopInset(context)),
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
    final titleColor = context.sovo.text;
    final mutedColor = context.sovo.text2;
    final compactRail = pickerGroup != null && !railExpandedTarget;
    final folderFiltered = !compactRail && _railCategoryId != null;
    final visible =
        filterConversations(
          filtered,
          filter: compactRail ? ChatListFilter.all : roomFilter,
        ).where((room) {
          final id = (room['id'] as num?)?.toInt();
          if (id != null && _chatLockStore.state.value.isRoomHidden(id)) {
            return false;
          }
          return compactRail ||
              _railCategoryId == null ||
              (((room['categoryId'] as num?)?.toInt() ?? 0) ==
                      _railCategoryId &&
                  (_folderIds == null || _folderIds!.contains(room['id'])));
        }).toList();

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
          color: compactRail && !dark ? SovoHues.badgeRing : context.sovo.bg,
          child: Column(
            children: [
              // Under the channel picker the filters fade but keep their
              // height, so the rail and list never bob as the picker slides
              // in and out.
              SizedBox(
                key: const ValueKey('mobile-filter-slot'),
                height: MobileSubtabBar.height,
                child: IgnorePointer(
                  ignoring: hiddenFilters,
                  child: ExcludeSemantics(
                    excluding: hiddenFilters,
                    child: AnimatedOpacity(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 240),
                      curve: Curves.easeOutCubic,
                      opacity: hiddenFilters ? 0 : 1,
                      child: _mobileFolderTabs(),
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
                  !hiddenFilters &&
                  !folderFiltered &&
                  roomFilter == ChatListFilter.all &&
                  widget.query.trim().isEmpty &&
                  _chatLockStore.state.value.hasPin)
                ListTile(
                  key: const ValueKey('locked-chats-entry'),
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: const AppIcon(LucideIcons.lock, size: 20),
                  title: Text(
                    tr(context, 'chatLock.vaultTitle'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  // The server names the locked chats only while unlocked.
                  trailing: _chatLockStore.state.value.lockedRoomIds.isEmpty
                      ? null
                      : Text(
                          '${_chatLockStore.state.value.lockedRoomIds.length}',
                        ),
                  onTap: _openLockedChats,
                ),
              if (!compactRail &&
                  !hiddenFilters &&
                  !folderFiltered &&
                  roomFilter == ChatListFilter.all &&
                  widget.query.trim().isEmpty &&
                  _hasArchived)
                ListTile(
                  key: const ValueKey('archived-chats-entry'),
                  dense: true,
                  contentPadding: const EdgeInsets.symmetric(horizontal: 24),
                  leading: const AppIcon(LucideIcons.archive, size: 20),
                  title: Text(
                    tr(context, 'chatx.archived'),
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                  onTap: _openArchived,
                ),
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
                    ? const SocoInboxSkeletonList()
                    : error.isNotEmpty && conversations.isEmpty
                    ? EmptyState(
                        icon: LucideIcons.cloudOff,
                        title: _t('ui.couldNotLoadChats'),
                        description: error,
                        action: FilledButton(
                          onPressed: _refresh,
                          child: Text(_t('ui.retry')),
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
                                  padding: EdgeInsets.only(top: 100),
                                  child: EmptyState(
                                    icon: LucideIcons.messagesSquare,
                                    title: _t('ui.noChats'),
                                    description: _t('ui.trySearchingByName'),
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
                                        tooltip: _t('ui.loadMoreChats'),
                                        onPressed: conversationLoadingMore
                                            ? null
                                            : _loadMoreConversations,
                                        icon: const AppIcon(
                                          LucideIcons.ellipsis,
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
                                          ? _t('ui.loadingMore')
                                          : _t('ui.loadMoreChats'),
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
                                  ? _messagePreview(raw)
                                  : tr(
                                      context,
                                      group ? 'inbox.group' : 'inbox.start',
                                    );
                              final showBadge =
                                  unread > 0 || room['manualUnread'] == true;
                              // One full-width row in both split states. The shared
                              // viewport clips it without changing its height or avatar.
                              return InboxSwipeRow(
                                rowKey: ValueKey('rail-swipe-${room['id']}'),
                                rightLabel: tr(context, 'chat.swipePin'),
                                leftLabel: tr(context, 'chat.swipeMute'),
                                onSwipeRight: () =>
                                    unawaited(_toggleConversationPin(room)),
                                onSwipeLeft: () {
                                  if (room['muted'] == true) {
                                    unawaited(
                                      _toggleConversationNotifications(room),
                                    );
                                  } else {
                                    unawaited(_chooseMuteDuration(room));
                                  }
                                },
                                child: InkWell(
                                  key: ValueKey('rail-room-${room['id']}'),
                                  onTap: () => _openRoom(room),
                                  onLongPress: () => _roomActions(room),
                                  child: Container(
                                    constraints: BoxConstraints(
                                      minHeight:
                                          densityNotifier.value.rowHeight + 4,
                                    ),
                                    decoration: BoxDecoration(
                                      color: selected
                                          ? (dark
                                                ? theme
                                                      .colorScheme
                                                      .surfaceContainer
                                                : context.sovo.primarySoft)
                                          : pinned && !compactRail
                                          ? context.sovo.surfaceMuted
                                          : Colors.transparent,
                                    ),
                                    padding: EdgeInsets.symmetric(
                                      horizontal: compactRail ? 10 : 16,
                                      vertical:
                                          densityNotifier.value.rowPadding,
                                    ),
                                    child: Row(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.center,
                                      children: [
                                        SizedBox(
                                          width: compactRail ? 48 : 52,
                                          height: compactRail ? 48 : 52,
                                          child: Stack(
                                            clipBehavior: Clip.none,
                                            alignment: Alignment.center,
                                            children: [
                                              ConversationAvatarView(
                                                room: room,
                                                size: compactRail ? 48 : 52,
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
                                          child: AnimatedOpacity(
                                            key: ValueKey(
                                              'rail-text-${room['id']}',
                                            ),
                                            duration:
                                                MediaQuery.disableAnimationsOf(
                                                  context,
                                                )
                                                ? Duration.zero
                                                : SocoTokens.motionFast,
                                            opacity: compactRail ? 0 : 1,
                                            child: ExcludeSemantics(
                                              excluding: compactRail,
                                              child: LayoutBuilder(
                                                builder: (context, constraints) {
                                                  // The compact rail has no room for text.
                                                  if (constraints.maxWidth <
                                                      96) {
                                                    return const SizedBox.shrink();
                                                  }
                                                  return Column(
                                                    crossAxisAlignment:
                                                        CrossAxisAlignment
                                                            .start,
                                                    mainAxisSize:
                                                        MainAxisSize.min,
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
                                                                      fontSize:
                                                                          SocoTokens
                                                                              .subtitle,
                                                                      height:
                                                                          1.25,
                                                                      fontWeight:
                                                                          FontWeight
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
                                                                  AppIcon(
                                                                    LucideIcons
                                                                        .bellOff,
                                                                    size: 14,
                                                                    color:
                                                                        mutedColor,
                                                                  ),
                                                                ],
                                                                if (pinned) ...[
                                                                  const SizedBox(
                                                                    width: 3,
                                                                  ),
                                                                  AppIcon(
                                                                    LucideIcons
                                                                        .pin,
                                                                    size: 14,
                                                                    color:
                                                                        mutedColor,
                                                                  ),
                                                                ],
                                                              ],
                                                            ),
                                                          ),
                                                          const SizedBox(
                                                            width: 8,
                                                          ),
                                                          ConstrainedBox(
                                                            constraints:
                                                                BoxConstraints(
                                                                  maxWidth:
                                                                      constraints
                                                                          .maxWidth *
                                                                      .42,
                                                                ),
                                                            child: Text(
                                                              conversationPreviewTime(
                                                                room['lastMessageAt'],
                                                                locale:
                                                                    UiTranslations.localeOf(
                                                                      context,
                                                                    ),
                                                              ),
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                              style: TextStyle(
                                                                color: showBadge
                                                                    ? context
                                                                          .sovo
                                                                          .accent
                                                                    : secondaryLabel,
                                                                fontSize: 12,
                                                                height: 1.2,
                                                              ),
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(height: 2),
                                                      if (hasTopics) ...[
                                                        Row(
                                                          children: [
                                                            AppIcon(
                                                              LucideIcons.hash,
                                                              size: 15,
                                                              color: mutedColor,
                                                            ),
                                                            const SizedBox(
                                                              width: 4,
                                                            ),
                                                            Expanded(
                                                              child: Text(
                                                                topics,
                                                                key: ValueKey(
                                                                  'rail-topic-${room['id']}',
                                                                ),
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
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
                                                        const SizedBox(
                                                          height: 2,
                                                        ),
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
                                                                            FontWeight.w600,
                                                                      ),
                                                                    ),
                                                                  TextSpan(
                                                                    text:
                                                                        preview,
                                                                  ),
                                                                ],
                                                              ),
                                                              key: ValueKey(
                                                                'rail-preview-${room['id']}',
                                                              ),
                                                              maxLines: 1,
                                                              overflow:
                                                                  TextOverflow
                                                                      .ellipsis,
                                                            ),
                                                          ),
                                                        ],
                                                      ),
                                                      const SizedBox(height: 2),
                                                    ],
                                                  );
                                                },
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
}

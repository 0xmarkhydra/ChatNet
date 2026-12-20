part of '../../../../chat_screen.dart';

/// Phone inbox rail: avatars, previews, swipe actions and the folder strip.
extension _ChatConversationRail on _ChatScreenState {
  Widget _mobileConversationRail(List<Json> filtered) {
    final secondaryLabel = Theme.of(context).colorScheme.onSurfaceVariant;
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
          color: compactRail ? const Color(0xFFF6F6F6) : Colors.white,
          child: Column(
            children: [
              AnimatedContainer(
                key: const ValueKey('mobile-filter-slot'),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 540),
                curve: Curves.easeInOutCubic,
                height: hiddenFilters ? 0 : 46,
                child: ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.bottomCenter,
                    minHeight: 46,
                    maxHeight: 46,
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
                        icon: LucideIcons.cloudOff,
                        title: tr(context, 'inbox.loadFailed'),
                        description: error,
                        action: FilledButton(
                          onPressed: _refresh,
                          child: Text(tr(context, 'common.retry')),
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
                                    icon: LucideIcons.messagesSquare,
                                    title: tr(context, 'inbox.emptyTitle'),
                                    description: tr(context, 'inbox.emptyHint'),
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
                                        tooltip: tr(context, 'inbox.loadMore'),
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
                                          ? tr(context, 'inbox.loadingMore')
                                          : tr(context, 'inbox.loadMore'),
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
                                        ? socoSoftBlue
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
                                        child: ExcludeSemantics(
                                          excluding: compactRail,
                                          child: Column(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              LayoutBuilder(
                                                builder: (context, bounds) => Row(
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
                                                                color: socoText,
                                                              ),
                                                            ),
                                                          ),
                                                          if (muted) ...[
                                                            const SizedBox(
                                                              width: 4,
                                                            ),
                                                            const AppIcon(
                                                              LucideIcons
                                                                  .bellOff,
                                                              size: 14,
                                                              color: socoMuted,
                                                            ),
                                                          ],
                                                          if (pinned) ...[
                                                            const SizedBox(
                                                              width: 3,
                                                            ),
                                                            const AppIcon(
                                                              LucideIcons.pin,
                                                              size: 13,
                                                              color: socoMuted,
                                                            ),
                                                          ],
                                                        ],
                                                      ),
                                                    ),
                                                    const SizedBox(width: 8),
                                                    ConstrainedBox(
                                                      // Large text keeps the timestamp to half the row.
                                                      constraints:
                                                          BoxConstraints(
                                                            maxWidth:
                                                                bounds
                                                                    .maxWidth *
                                                                .5,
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
                                                        overflow: TextOverflow
                                                            .ellipsis,
                                                        style: TextStyle(
                                                          color: secondaryLabel,
                                                          fontSize: 12,
                                                          height: 1.2,
                                                        ),
                                                      ),
                                                    ),
                                                  ],
                                                ),
                                              ),
                                              const SizedBox(height: 2),
                                              if (hasTopics) ...[
                                                Row(
                                                  children: [
                                                    const AppIcon(
                                                      LucideIcons.hash,
                                                      size: 15,
                                                      color: socoMuted,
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
                                                          color: secondaryLabel,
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
                                                          color: secondaryLabel,
                                                        ),
                                                        children: [
                                                          if (sender
                                                                  .isNotEmpty &&
                                                              raw.isNotEmpty)
                                                            TextSpan(
                                                              text: '$sender: ',
                                                              style: const TextStyle(
                                                                color: socoText,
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
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ],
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
}

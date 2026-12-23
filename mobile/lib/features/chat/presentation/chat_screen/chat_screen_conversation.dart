part of '../../../../chat_screen.dart';

/// Conversation pane, timeline, day dividers and friend bar.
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
          color: _wallpaperColor(room['wallpaper']),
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
                              _setState(() {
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
                                _setState(() {});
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
                              tooltip: 'Quay lại',
                              style: IconButton.styleFrom(
                                backgroundColor: Colors.transparent,
                                foregroundColor: context.sovo.accent,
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
                                  decoration: BoxDecoration(
                                    color: context.sovo.primarySoft,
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
                                              color: context.sovo.text,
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
                                                      ? context.sovo.online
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
                            tooltip: 'Gọi thoại',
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
                            tooltip: 'Gọi video',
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
                                _setState(() {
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
              _pinnedPanel(),
              if (pinnedActivities.isNotEmpty)
                Material(
                  color: context.sovo.surface,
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
                      '${pinnedActivities.length} hoạt động đã ghim',
                    ),
                    trailing: const Icon(Icons.chevron_right),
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
                                        ? Icons.search_off_rounded
                                        : Icons.waving_hand_outlined,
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

  Widget _olderControl() => hasOlderMessages && !searchingMessages
      ? TextButton(
          onPressed: olderLoading ? null : _loadOlderMessages,
          child: Text(olderLoading ? 'Đang tải…' : 'Tải thêm tin nhắn cũ'),
        )
      : const SizedBox.shrink();

  Widget _messageTimeline(
    List<Json> rows, {
    List<Json> activities = const [],
    List<Json> events = const [],
  }) {
    final byId = {for (final activity in activities) activity['id']: activity};
    final oldestLoaded = hasOlderMessages
        ? DateTime.tryParse(rows.firstOrNull?['createdAt']?.toString() ?? '')
        : null;
    bool inLoadedWindow(Object? value) {
      final stamp = DateTime.tryParse(value?.toString() ?? '');
      return stamp != null &&
          (oldestLoaded == null || !stamp.isBefore(oldestLoaded));
    }

    final ordered =
        [
          ...events.where((event) => byId.containsKey(event['activityId'])),
          if (!searchingMessages)
            for (final pin in _channelPins)
              if (inLoadedWindow(pin['pinnedAt']))
                {
                  'kind': 'message.pinned',
                  'createdAt': pin['pinnedAt'],
                  'message': object(pin['message']),
                  'actorId': pin['pinnedById'],
                  'actorUsername': pin['pinnedByUsername'],
                  'actorDisplayName': pin['pinnedByDisplayName'],
                },
        ]..sort(
          (a, b) => (a['createdAt']?.toString() ?? '').compareTo(
            b['createdAt']?.toString() ?? '',
          ),
        );
    final beforeEvents = <dynamic, List<Json>>{};
    var cursor = 0;
    for (final row in rows) {
      final time = DateTime.tryParse(row['createdAt']?.toString() ?? '');
      if (time == null) continue;
      while (cursor < ordered.length) {
        final event = ordered[cursor];
        final stamp = DateTime.tryParse(event['createdAt']?.toString() ?? '');
        if (stamp == null) {
          cursor++;
          continue;
        }
        if (stamp.isAfter(time)) break;
        beforeEvents.putIfAbsent(row['id'], () => []).add(event);
        cursor++;
      }
    }
    final tail = ordered.skip(cursor).toList();
    Widget activityMarker(Json event) {
      if (event['kind'] == 'message.pinned') {
        final message = object(event['message']);
        final actorId = event['actorId'];
        final hasActor =
            actorId != null ||
            (event['actorUsername']?.toString().isNotEmpty ?? false) ||
            (event['actorDisplayName']?.toString().isNotEmpty ?? false);
        final actor = hasActor
            ? _replyAuthor({
                'senderId': actorId,
                'sender': event['actorUsername'],
                'senderDisplayName': event['actorDisplayName'],
              })
            : null;
        final label = actor == null
            ? tr(context, 'chat.pins.event')
            : tr(context, 'chat.pins.eventBy').replaceFirst('{name}', actor);
        return Center(
          child: TextButton.icon(
            key: ValueKey('pin-event-${message['id']}'),
            onPressed: _pinJumpLoading ? null : () => _jumpToMessage(message),
            style: TextButton.styleFrom(
              foregroundColor: context.sovo.text2,
              textStyle: const TextStyle(
                fontFamily: kSovoFontFamily,
                fontSize: 12,
              ),
            ),
            icon: const AppIcon(LucideIcons.pin, size: 13),
            label: Text(label, textAlign: TextAlign.center),
          ),
        );
      }
      final activity = byId[event['activityId']]!;
      final label = activityLabel(activity['kind']?.toString() ?? '');
      final verb = event['kind'] == 'created'
          ? 'đã tạo'
          : event['kind'] == 'voted'
          ? 'đã bình chọn trong'
          : 'đã thay đổi bình chọn trong';
      return Center(
        child: TextButton.icon(
          key: ValueKey('group-event-${event['id']}'),
          icon: const Icon(Icons.assignment_outlined, size: 17),
          label: Text(
            '${event['actorName'] ?? ''} $verb $label · ${activity['body'] ?? ''}',
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
          ),
          onPressed: () => showGroupActivities(
            context,
            api: widget.api,
            roomId: (active!['id'] as num).toInt(),
            focusId: (activity['id'] as num).toInt(),
          ),
        ),
      );
    }

    Widget tailEvents() =>
        Column(children: [for (final event in tail) activityMarker(event)]);
    final anchor = centeredTimeline
        ? rows.indexWhere((m) => m['id'] == _timelineAnchor)
        : -1;
    final centered = anchor >= 0;
    final indices = {
      for (var i = 0; i < rows.length; i++) _timelineKey(rows[i]): i,
    };
    bool joins(Json? earlier, Json? later) {
      if (earlier == null ||
          later == null ||
          earlier['senderId'] != later['senderId'] ||
          later['id'] == messageGapBefore ||
          later['id'] == unreadMessageId ||
          (beforeEvents[later['id']]?.isNotEmpty ?? false)) {
        return false;
      }
      final a = DateTime.tryParse(
        earlier['createdAt']?.toString() ?? '',
      )?.toLocal();
      final b = DateTime.tryParse(
        later['createdAt']?.toString() ?? '',
      )?.toLocal();
      if (a == null || b == null || !DateUtils.isSameDay(a, b)) return false;
      final d = b.difference(a);
      return !d.isNegative && d <= const Duration(minutes: 5);
    }

    String? dateLabel(Json message, Json? previous) {
      final date = DateTime.tryParse(
        message['createdAt']?.toString() ?? '',
      )?.toLocal();
      final prior = DateTime.tryParse(
        previous?['createdAt']?.toString() ?? '',
      )?.toLocal();
      if (date == null || DateUtils.isSameDay(date, prior)) return null;
      final now = DateTime.now();
      if (DateUtils.isSameDay(now, date)) return 'Hôm nay';
      if (DateUtils.isSameDay(
        DateTime(now.year, now.month, now.day - 1),
        date,
      )) {
        return 'Hôm qua';
      }
      return '${date.day.toString().padLeft(2, '0')}/${date.month.toString().padLeft(2, '0')}/${date.year}';
    }

    final lastRead = <Object, Object>{};
    for (final m in searchingMessages ? const <Json>[] : rows) {
      if (m['senderId'] != widget.api.user['id'] ||
          m['deleted'] == true ||
          m['_outboxRow'] != null) {
        continue;
      }
      for (final id in (m['readByUserIds'] as List?) ?? const []) {
        if (id != widget.api.user['id']) {
          lastRead[id as Object] = _timelineKey(m);
        }
      }
    }
    final seenBy = <Object, List<({String name, String? username})>>{};
    for (final entry in lastRead.entries) {
      final reader = _readerProfile(entry.key);
      if (reader != null) {
        (seenBy[entry.value] ??= []).add(reader);
      } else if (mentionMembers.isNotEmpty &&
          _reloadedReaders.add((active?['id'], entry.key))) {
        // A reader unknown to the loaded list may have joined since.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (mounted && active?['type'] == 'group') {
            unawaited(_loadMentionMembers(active!));
          }
        });
      }
    }
    Widget timeLabel(Key key, DateTime time) => Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 8),
      child: Center(
        child: Text(
          '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}',
          style: Theme.of(
            context,
          ).textTheme.bodySmall?.copyWith(color: _mutedText),
        ),
      ),
    );

    Widget row(Json message, {bool marker = false}) {
      final index = indices[_timelineKey(message)]!;
      final previous = index > 0 ? rows[index - 1] : null;
      final next = index + 1 < rows.length ? rows[index + 1] : null;
      final day = dateLabel(message, previous);
      final key = _timelineKey(message);
      final time = DateTime.tryParse(
        message['createdAt']?.toString() ?? '',
      )?.toLocal();
      final before = DateTime.tryParse(
        previous?['createdAt']?.toString() ?? '',
      )?.toLocal();
      final longGap =
          day == null &&
          time != null &&
          before != null &&
          time.difference(before) > const Duration(minutes: 15);
      final readers = seenBy[key];
      return Column(
        key: ValueKey(key),
        children: [
          if (message['id'] == messageGapBefore && !searchingMessages)
            TextButton(
              onPressed: gapLoading ? null : _loadMessageGap,
              child: Text(gapLoading ? 'Đang tải…' : 'Tải tin nhắn ở giữa'),
            ),
          if (day != null) _dayDivider(day),
          if (longGap)
            timeLabel(ValueKey('chat-time-separator-${message['id']}'), time),
          for (final event in beforeEvents[message['id']] ?? <Json>[])
            activityMarker(event),
          if (marker)
            Padding(
              padding: EdgeInsets.only(bottom: 4),
              child: Row(
                children: [
                  Expanded(child: Divider()),
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      'Tin nhắn chưa đọc',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: context.sovo.text2,
                      ),
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
            ),
          if (_timeShownKey == key && time != null)
            timeLabel(ValueKey('chat-time-${message['id']}'), time),
          _messageBubble(
            message,
            joinsPrevious: joins(previous, message),
            joinsNext: joins(message, next),
          ),
          if (readers != null)
            SeenAvatars(
              key: ValueKey('chat-seen-${message['id']}'),
              readers: readers,
              label: _deliveryLabel('seen'),
              fetchImages: !widget.api.isDemo,
            ),
        ],
      );
    }

    return Stack(
      children: [
        Positioned.fill(
          child: centered
              ? CustomScrollView(
                  key: ValueKey(
                    'timeline-${active?['id']}-$selectedChannelId-$_timelineAnchor',
                  ),
                  controller: scrollController,
                  center: _ChatScreenState.unreadCenterKey,
                  physics: const ClampingScrollPhysics(),
                  slivers: [
                    SliverPadding(
                      padding: const EdgeInsets.symmetric(horizontal: 14),
                      sliver: SliverList.builder(
                        itemCount: anchor + 1,
                        findChildIndexCallback: (key) {
                          final index = key is ValueKey
                              ? indices[key.value]
                              : null;
                          return index != null && index < anchor
                              ? anchor - 1 - index
                              : null;
                        },
                        itemBuilder: (_, i) => i == anchor
                            ? _olderControl()
                            : row(
                                rows[anchor - 1 - i],
                                marker:
                                    rows[anchor - 1 - i]['id'] ==
                                    unreadMessageId,
                              ),
                      ),
                    ),
                    SliverPadding(
                      key: _ChatScreenState.unreadCenterKey,
                      padding: const EdgeInsets.fromLTRB(14, 0, 14, 16),
                      sliver: SliverList.builder(
                        itemCount:
                            rows.length - anchor + (tail.isNotEmpty ? 1 : 0),
                        findChildIndexCallback: (key) {
                          final index = key is ValueKey
                              ? indices[key.value]
                              : null;
                          return index != null && index >= anchor
                              ? index - anchor
                              : null;
                        },
                        itemBuilder: (_, i) => i == rows.length - anchor
                            ? tailEvents()
                            : row(
                                rows[anchor + i],
                                marker:
                                    rows[anchor + i]['id'] == unreadMessageId,
                              ),
                      ),
                    ),
                  ],
                )
              : ListView.builder(
                  key: ValueKey(
                    'timeline-${active?['id']}-$selectedChannelId-latest',
                  ),
                  controller: scrollController,
                  reverse: true,
                  physics: const ClampingScrollPhysics(),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 16,
                  ),
                  itemCount: rows.length + 1 + (tail.isNotEmpty ? 1 : 0),
                  itemBuilder: (_, i) {
                    if (tail.isNotEmpty && i == 0) return tailEvents();
                    final index = i - (tail.isNotEmpty ? 1 : 0);
                    return index == rows.length
                        ? _olderControl()
                        : row(rows[rows.length - 1 - index]);
                  },
                  findChildIndexCallback: (key) {
                    if (key is! ValueKey) return null;
                    final index = indices[key.value] ?? -1;
                    return index < 0
                        ? null
                        : rows.length - 1 - index + (tail.isNotEmpty ? 1 : 0);
                  },
                ),
        ),
        Positioned(
          bottom: 12,
          left: 0,
          right: 0,
          child: ValueListenableBuilder<bool>(
            valueListenable: showLatest,
            builder: (_, visible, _) => visible
                ? Center(
                    child: Material(
                      color: context.sovo.isDark
                          ? context.sovo.surface2
                          : context.sovo.surface,
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: IconButton(
                        tooltip: 'Đến tin nhắn mới nhất',
                        color: context.sovo.accent,
                        onPressed: () => unawaited(_scrollToBottom()),
                        icon: const Icon(Icons.arrow_downward_rounded),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }

  void _openConversationSearch() {
    _setState(() => searchingMessages = true);
    _scheduleMessageSearch();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && searchingMessages) _messageSearchFocus.requestFocus();
    });
  }

  Widget _chatAction({
    required String tooltip,
    required bool compact,
    required bool veryNarrow,
    required VoidCallback onPressed,
    required IconData icon,
    Key? key,
  }) {
    final size = Size.square(compact ? SocoTokens.touch : SocoTokens.controlMd);
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: context.sovo.accent,
        backgroundColor: Colors.transparent,
        minimumSize: size,
        maximumSize: size,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const CircleBorder(),
      ),
      icon: AppIcon(
        icon,
        size: compact ? SocoTokens.iconMd : SocoTokens.iconLg,
      ),
    );
  }

  Widget _dayDivider([String label = 'Cuộc trò chuyện']) {
    return Center(
      child: Container(
        key: ValueKey('conversation-day-divider-$label'),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: context.sovo.isDark
              ? context.sovo.surface2
              : context.sovo.surface.withValues(alpha: .9),
          border: Border.all(color: context.sovo.line),
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A3C5064),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          label,
          style: TextStyle(color: context.sovo.text2, fontSize: 11),
        ),
      ),
    );
  }

  Widget _friendBar() {
    final relationship = _friendRelationship;
    final status = friendError.isNotEmpty
        ? friendError
        : friendLoading
        ? 'Đang tải trạng thái kết bạn...'
        : switch (relationship) {
            'accepted' => 'Hai bạn đã là bạn bè',
            'incoming' => 'Bạn nhận được lời mời kết bạn',
            'outgoing' => 'Đã gửi lời mời kết bạn',
            _ => 'Hai bạn chưa kết bạn',
          };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: context.sovo.surface,
        border: Border(bottom: BorderSide(color: context.sovo.line)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Icon(
            relationship == 'accepted'
                ? Icons.how_to_reg_rounded
                : Icons.person_add_alt_1_rounded,
            size: 17,
            color: context.sovo.accent,
          ),
          Text(
            status,
            style: TextStyle(
              color: context.sovo.text2,
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (friendError.isNotEmpty)
            TextButton(
              onPressed: friendActionBusy || active == null
                  ? null
                  : () => _refreshFriendConnection(active!),
              child: const Text('Thử lại'),
            )
          else if (!friendLoading && relationship != 'accepted')
            FilledButton.icon(
              onPressed: friendActionBusy ? null : _friendAction,
              icon: Icon(
                relationship == 'outgoing'
                    ? Icons.close_rounded
                    : relationship == 'incoming'
                    ? Icons.check_rounded
                    : Icons.person_add_alt_1_rounded,
                size: 17,
              ),
              label: Text(
                relationship == 'outgoing'
                    ? 'Hủy lời mời'
                    : relationship == 'incoming'
                    ? 'Chấp nhận'
                    : 'Kết bạn',
              ),
            ),
          if (!friendLoading && relationship == 'incoming')
            TextButton(
              onPressed: friendActionBusy
                  ? null
                  : () => _friendAction(decline: true),
              child: const Text('Từ chối'),
            ),
        ],
      ),
    );
  }

  Future<void> _openStoryReference(Json story, Object? roomId) async {
    if (!mounted ||
        !chatVisible ||
        active?['id'] != roomId ||
        conversationBlocked) {
      return;
    }
    final storyId = story['id'] as int;
    final generation = widget.api.generation;
    final author = story['author'] as String;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => FeedStoryViewer(
        api: widget.api,
        stories: [story],
        initialIndex: 0,
        referenceMode: true,
        onSeen: (_) {},
        onDelete: (_) {},
        onProfile: (_) {},
        validateReference: () async {
          if (!mounted ||
              widget.api.generation != generation ||
              active?['id'] != roomId ||
              conversationBlocked) {
            return false;
          }
          final fresh = await readStoryReplyReferences(widget.api, [storyId]);
          return mounted &&
              widget.api.generation == generation &&
              active?['id'] == roomId &&
              !conversationBlocked &&
              findStoryReplyReference(fresh, storyId, author) != null;
        },
      ),
    );
  }
}

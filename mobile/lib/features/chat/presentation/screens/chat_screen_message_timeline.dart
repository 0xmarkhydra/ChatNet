part of '../../../../chat_screen.dart';

/// Message list with day separators, unread marker and load-older controls.
extension _ChatMessageTimeline on _ChatScreenState {
  Widget _messageTimeline(
    List<Json> rows, {
    List<Json> activities = const [],
    List<Json> events = const [],
  }) {
    final byId = {for (final activity in activities) activity['id']: activity};
    final ordered =
        [
          ...events.where((event) => byId.containsKey(event['activityId'])),
          if (!searchingMessages)
            for (final pin in _channelPins)
              if (DateTime.tryParse(pin['pinnedAt']?.toString() ?? '') != null)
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
        final vi = _composerLocale() == 'vi';
        final label = vi
            ? (actor == null
                  ? 'Đã ghim một tin nhắn'
                  : '$actor đã ghim một tin nhắn')
            : (actor == null
                  ? 'A message was pinned'
                  : '$actor pinned a message');
        return Center(
          child: TextButton.icon(
            key: ValueKey('pin-event-${message['id']}'),
            onPressed: _pinJumpLoading
                ? null
                : () => _jumpToPinnedMessage(message),
            style: TextButton.styleFrom(
              foregroundColor: socoMuted,
              textStyle: const TextStyle(fontSize: 12),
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
          icon: const AppIcon(LucideIcons.clipboardList, size: 17),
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
          later['replyToMessageId'] != null ||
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

    Widget row(Json message, {bool marker = false}) {
      final index = indices[_timelineKey(message)]!;
      final previous = index > 0 ? rows[index - 1] : null;
      final next = index + 1 < rows.length ? rows[index + 1] : null;
      final day = dateLabel(message, previous);
      return Column(
        key: ValueKey(_timelineKey(message)),
        children: [
          if (message['id'] == messageGapBefore && !searchingMessages)
            TextButton(
              onPressed: gapLoading ? null : _loadMessageGap,
              child: Text(gapLoading ? 'Đang tải…' : 'Tải tin nhắn ở giữa'),
            ),
          if (day != null) _dayDivider(day),
          for (final event in beforeEvents[message['id']] ?? <Json>[])
            activityMarker(event),
          if (marker)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14),
              child: Row(
                children: [
                  const Expanded(child: Divider()),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                    child: Text(
                      tr(context, 'chat.unreadDivider'),
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ),
                  const Expanded(child: Divider()),
                ],
              ),
            ),
          _messageBubble(
            message,
            joinsPrevious: joins(previous, message),
            joinsNext: joins(message, next),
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
                            : row(rows[anchor - 1 - i]),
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
                      color: Colors.white,
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: IconButton(
                        tooltip: tr(context, 'chat.jumpLatest'),
                        color: socoBlue,
                        onPressed: () => unawaited(_scrollToBottom()),
                        icon: const AppIcon(LucideIcons.arrowDown),
                      ),
                    ),
                  )
                : const SizedBox.shrink(),
          ),
        ),
      ],
    );
  }
}

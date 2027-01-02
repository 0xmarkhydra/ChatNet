part of '../../../../chat_screen.dart';

/// Message timeline, day dividers, friend bar and reply quotes.
extension _ChatTimeline on _ChatScreenState {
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
          ? _t('ui.created')
          : event['kind'] == 'voted'
          ? _t('ui.votedIn')
          : _t('ui.changedTheirVoteIn');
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
      if (DateUtils.isSameDay(now, date)) return _t('noti.today');
      if (DateUtils.isSameDay(
        DateTime(now.year, now.month, now.day - 1),
        date,
      )) {
        return _t('ui.yesterday');
      }
      return MaterialLocalizations.of(context).formatCompactDate(date);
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
    var refreshMembers = false;
    final readerRoomId = active?['id'];
    final readerApi = widget.api;
    final readerGeneration = readerApi.generation;
    for (final entry in lastRead.entries) {
      final reader = _readerProfile(entry.key);
      if (reader != null) {
        (seenBy[entry.value] ??= []).add(reader);
      } else if (mentionMembers.isNotEmpty &&
          active?['type'] == 'group' &&
          _reloadedReaders.add((readerRoomId, entry.key))) {
        refreshMembers = true;
      }
    }
    if (refreshMembers) {
      // Refresh once for all unknown readers in this frame.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted &&
            identical(widget.api, readerApi) &&
            readerApi.generation == readerGeneration &&
            active?['id'] == readerRoomId &&
            active?['type'] == 'group' &&
            mentionLoadingRoomId != readerRoomId) {
          unawaited(_loadMentionMembers(active!));
        }
      });
    }
    Widget timeLabel(Key key, DateTime time) => Padding(
      key: key,
      padding: const EdgeInsets.only(bottom: 8),
      child: Center(
        child: Text(
          _clock(time),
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
              child: Text(
                gapLoading
                    ? _t('ui.loading')
                    : _t('ui.loadTheMessagesInBetween'),
              ),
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
                      _t('ui.unreadMessages'),
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: _tone(const Color(0xFF64748B), (c) => c.text2),
                      ),
                    ),
                  ),
                  Expanded(child: Divider()),
                ],
              ),
            ),
          // The last bubble of a cluster always shows its time below.
          if (_timeShownKey == key && time != null && joins(message, next))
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
                  center: unreadCenterKey,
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
                      key: unreadCenterKey,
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
                      color: _tone(Colors.white, (c) => c.surface2),
                      shape: const CircleBorder(),
                      elevation: 3,
                      child: IconButton(
                        tooltip: _t('ui.goToTheLatestMessage'),
                        color: context.sovo.accent,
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

  void _openConversationSearch() {
    _rebuild(() => searchingMessages = true);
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
        foregroundColor: compact ? SkyColors.ink : context.sovo.accent,
        backgroundColor: Colors.transparent,
        side: BorderSide.none,
        minimumSize: size,
        maximumSize: size,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const CircleBorder(),
      ),
      icon: AppIcon(icon, size: SocoTokens.iconLg),
    );
  }

  Widget _conversationHeaderFrame({
    required bool compact,
    required bool group,
    required Widget child,
  }) {
    const key = ValueKey('conversation-header');
    if (compact) {
      return SkyBar(
        key: key,
        scene: group ? SkyScene.explore : SkyScene.chat,
        child: child,
      );
    }
    return Container(
      key: key,
      constraints: const BoxConstraints(minHeight: 74),
      decoration: context.sovo.isDark
          ? BoxDecoration(
              color: context.sovo.surface,
              border: Border(bottom: BorderSide(color: context.sovo.line)),
            )
          : null,
      child: child,
    );
  }

  Widget _dayDivider(String label) {
    return Center(
      child: Container(
        key: ValueKey('conversation-day-divider-$label'),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: _tone(SovoHues.whiteAE6, (c) => c.surface2),
          border: Border.all(color: _tone(SovoHues.bubbleLine, (c) => c.line)),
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
          style: TextStyle(
            color: _tone(SovoHues.inkFaint, (c) => c.text2),
            fontSize: SocoTokens.caption,
          ),
        ),
      ),
    );
  }

  Widget _friendBar() {
    final relationship = _friendRelationship;
    final status = friendError.isNotEmpty
        ? friendError
        : friendLoading
        ? _t('ui.loadingFriendStatus')
        : switch (relationship) {
            'accepted' => _t('ui.youAreFriends'),
            'incoming' => _t('ui.youHaveAFriendRequest'),
            'outgoing' => _t('ui.friendRequestSent'),
            _ => _t('ui.youAreNotFriendsYet'),
          };
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
      decoration: BoxDecoration(
        color: _tone(Colors.white, (c) => c.surface),
        border: Border(bottom: BorderSide(color: context.sovo.line)),
      ),
      child: Wrap(
        spacing: 8,
        runSpacing: 6,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          AppIcon(
            relationship == 'accepted'
                ? LucideIcons.userCheck
                : LucideIcons.userPlus,
            size: 17,
            color: context.sovo.accent,
          ),
          Text(
            status,
            style: TextStyle(
              color: _tone(SovoHues.inkSoft, (c) => c.text2),
              fontSize: 12,
              fontWeight: FontWeight.w600,
            ),
          ),
          if (friendError.isNotEmpty)
            TextButton(
              onPressed: friendActionBusy || active == null
                  ? null
                  : () => _refreshFriendConnection(active!),
              child: Text(_t('ui.retry')),
            )
          else if (!friendLoading && relationship != 'accepted')
            FilledButton.icon(
              onPressed: friendActionBusy ? null : _friendAction,
              icon: AppIcon(
                relationship == 'outgoing'
                    ? LucideIcons.x
                    : relationship == 'incoming'
                    ? LucideIcons.check
                    : LucideIcons.userPlus,
                size: 17,
              ),
              label: Text(
                relationship == 'outgoing'
                    ? _t('explore.friendCancel')
                    : relationship == 'incoming'
                    ? _t('noti.accept')
                    : _t('map.addFriend'),
              ),
            ),
          if (!friendLoading && relationship == 'incoming')
            TextButton(
              onPressed: friendActionBusy
                  ? null
                  : () => _friendAction(decline: true),
              child: Text(_t('noti.decline')),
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

  ({String name, String? username})? _readerProfile(Object id) {
    if (active?['type'] == 'direct') {
      return (
        name: active?['name']?.toString() ?? '',
        username: active?['otherUsername']?.toString(),
      );
    }
    final member = _mentionMembersById[id];
    return member == null
        ? null
        : (name: member.displayName, username: member.username);
  }

  /// Quoted message: inside the bubble, or on its own above an attachment.
  Widget _replyQuote(Json message, double maxWidth, {required bool onBubble}) {
    final sender = message['replyToSender']?.toString() ?? '';
    final ink = onBubble ? Colors.white : context.sovo.text2;
    final room = active!;
    final Object? name;
    if (sender == widget.api.user['username']) {
      name = widget.api.user['displayName'];
    } else if (sender == room['otherUsername']) {
      name = room['name'];
    } else {
      name = null;
    }
    final author = name?.toString() ?? sender;
    return Semantics(
      button: true,
      child: GestureDetector(
        key: ValueKey('chat-reply-quote-${message['id']}'),
        behavior: HitTestBehavior.opaque,
        onTap: _pinJumpLoading
            ? null
            : () => _jumpToMessage({'id': message['replyToMessageId']}),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: SocoTokens.touch,
            maxWidth: maxWidth,
          ),
          child: DecoratedBox(
            decoration: BoxDecoration(
              border: Border(
                left: BorderSide(
                  width: 3,
                  color: onBubble ? Colors.white : context.sovo.accent,
                ),
              ),
            ),
            child: Padding(
              padding: const EdgeInsets.only(left: 10),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (sender.isNotEmpty)
                    Text(
                      author,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        fontWeight: FontWeight.w700,
                        color: onBubble ? Colors.white : context.sovo.accent,
                      ),
                    ),
                  Text(
                    switch (message['replyToText']?.toString()) {
                      null => _t('ui.messageRecalled'),
                      '' => tr(context, 'chat.pins.attachment'),
                      final text => _messagePreview(text),
                    },
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: SocoTokens.caption, color: ink),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  String _clock(DateTime time) =>
      '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';

  /// MSG-005: switches between the translation and the original in place.
  Widget _translationToggle(
    Json message, {
    required bool translated,
    required bool mine,
  }) => TextButton(
    key: ValueKey('chat-translation-toggle-${message['id']}'),
    style: TextButton.styleFrom(
      foregroundColor: mine ? Colors.white : context.sovo.accent,
      minimumSize: const Size(44, 44),
      padding: EdgeInsets.zero,
      alignment: AlignmentDirectional.centerStart,
      visualDensity: VisualDensity.standard,
      textStyle: Theme.of(context).textTheme.bodySmall,
    ),
    onPressed: () {
      final id = (message['id'] as num).toInt();
      unawaited(HapticFeedback.selectionClick());
      _rebuild(() {
        if (translated) {
          _originalMessageIds.add(id);
        } else {
          _manualTranslationIds.add(id);
          _originalMessageIds.remove(id);
        }
      });
    },
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        const AppIcon(LucideIcons.languages, size: SocoTokens.iconSm),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            tr(
              context,
              translated ? 'chat.actions.original' : 'chat.actions.translation',
            ),
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

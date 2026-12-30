part of '../../../../chat_screen.dart';

/// Drafts, history warm-up, refresh and realtime reconciliation.
extension _ChatSync on _ChatScreenState {
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

  bool get appForeground =>
      WidgetsBinding.instance.lifecycleState == null ||
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  bool get chatVisible =>
      widget.visible &&
      (WidgetsBinding.instance.lifecycleState == null ||
          WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed);

  String? get draftScope => active == null
      ? null
      : ChatLocalState.scope(active!['id'], selectedChannelId);

  List<Json> get pendingOutgoing => localChat.outbox
      .where(
        (row) =>
            row['roomId'] == active?['id'] &&
            row['channelId'] == selectedChannelId,
      )
      .toList();

  void _captureDraft() {
    final key = draftScope;
    if (key == null) return;
    if (messageController.text.isEmpty &&
        pendingAttachments.isEmpty &&
        replyingTo == null) {
      localChat.drafts.remove(key);
    } else {
      localChat.drafts[key] = {
        'text': messageController.text,
        'attachments': pendingAttachments.map((item) => {...item}).toList(),
        'reply': replyingTo,
      };
    }
  }

  void _restoreDraft(Json room, int channel) {
    final draft = localChat.drafts[ChatLocalState.scope(room['id'], channel)];
    final text = draft?['text']?.toString() ?? '';
    messageController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    pendingAttachments = objects(draft?['attachments']);
    replyingTo = draft?['reply'] is Map ? object(draft?['reply']) : null;
  }

  void _saveDraftSoon() {
    _captureDraft();
    if (messageController.text.trim().isNotEmpty) _notifyTyping();
    draftTimer?.cancel();
    if (!localReady || widget.api.isDemo) return;
    draftTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(_persistDraft());
    });
  }

  Future<void> _persistDraft() async {
    try {
      await localChat.persist();
    } catch (_) {
      if (mounted) _show(_t('ui.couldNotSaveTheDraftOn'));
    }
  }

  Future<void> _initLocal() async {
    final state = localChat;
    await outboxChanges?.cancel();
    if (!mounted || !identical(state, localChat)) return;
    outboxChanges = state.changes.stream.listen((result) {
      if (!mounted || !identical(state, localChat)) return;
      _rebuild(() {
        if (result != null &&
            active?['id'] == result['conversationId'] &&
            selectedChannelId == result['channelId']) {
          final byId = {
            for (final item in [...messages, result]) item['id']: item,
          };
          messages = byId.values.toList()
            ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        }
      });
      if (result != null) {
        recentHistory.clear();
        unawaited(_refresh());
      }
    });
    try {
      await state.restore();
    } catch (_) {
      if (mounted) _show(_t('ui.couldNotRestoreDraftsOrThe'));
      return;
    }
    if (!mounted || !identical(state, localChat) || !state.current) return;
    _rebuild(() {
      localReady = true;
      if (active != null &&
          messageController.text.isEmpty &&
          pendingAttachments.isEmpty &&
          replyingTo == null) {
        _restoreDraft(active!, selectedChannelId);
      }
    });
    unawaited(_drainOutbox());
  }

  int? get _timelineAnchor => _pinJumpAnchor ?? unreadMessageId;

  bool get centeredTimeline =>
      !searchingMessages &&
      _timelineAnchor != null &&
      messages.any((m) => m['id'] == _timelineAnchor);

  String _historyKey(Json room, int channel, String language) =>
      '${widget.api.generation}:${widget.api.user['id']}:${room['id']}:$channel:$language';

  void _rememberHistory(
    Json room,
    int channel,
    String language,
    List<Json> rows,
  ) {
    final key = _historyKey(room, channel, language);
    recentHistory.remove(key);
    recentHistory[key] = (
      at: DateTime.now(),
      rows: rows.reversed
          .take(200)
          .toList()
          .reversed
          .map((row) => Map<String, dynamic>.from(row))
          .toList(),
    );
    while (recentHistory.length > 10) {
      recentHistory.remove(recentHistory.keys.first);
    }
  }

  List<Json>? _warmHistory(Json room, int channel) {
    if (room['blockedByMe'] == true ||
        room['blockedByOther'] == true ||
        ((room['unreadCount'] as num?)?.toInt() ?? 0) > 0) {
      return null;
    }
    final key = _historyKey(room, channel, targetLanguage);
    final cached = recentHistory.remove(key);
    if (cached == null ||
        DateTime.now().difference(cached.at) > const Duration(seconds: 30)) {
      return null;
    }
    recentHistory[key] = cached;
    return cached.rows.map((row) => Map<String, dynamic>.from(row)).toList();
  }

  String _channelKey(dynamic roomId) =>
      '${widget.api.generation}:${widget.api.user['id']}:$roomId';

  void _invalidateChannelWarm() {
    channelCacheRevision++;
    channelWarm.clear();
    channelRequests.clear();
  }

  List<Json>? _takeWarmChannels(dynamic roomId) {
    final value = channelWarm.remove(_channelKey(roomId));
    if (value == null ||
        DateTime.now().difference(value.at) > const Duration(seconds: 3)) {
      return null;
    }
    return value.rows;
  }

  Future<List<Json>> _requestChannels(
    dynamic roomId, {
    bool warm = false,
  }) async {
    final key = _channelKey(roomId);
    final pending = channelRequests[key];
    if (pending != null) return pending;
    final revision = channelCacheRevision;
    final future = widget.api
        .request('GET', '/api/conversations/$roomId/channels')
        .then(objects);
    channelRequests[key] = future;
    try {
      final rows = await future;
      if (mounted &&
          warm &&
          revision == channelCacheRevision &&
          key == _channelKey(roomId) &&
          pickerGroup?['id'] != roomId) {
        channelWarm[key] = (at: DateTime.now(), rows: rows);
        while (channelWarm.length > 4) {
          channelWarm.remove(channelWarm.keys.first);
        }
      }
      return rows;
    } finally {
      if (identical(channelRequests[key], future)) channelRequests.remove(key);
    }
  }

  Future<void> _warmRecentGroup() async {
    if (active != null ||
        pickerGroup != null ||
        channelRequests.isNotEmpty ||
        channelWarm.isNotEmpty) {
      return;
    }
    final group = conversations
        .where((room) => room['type'] == 'group' && room['hasTopics'] == true)
        .firstOrNull;
    if (group == null) return;
    try {
      await _requestChannels(group['id'], warm: true);
    } catch (_) {
      /* best effort */
    }
  }

  void _resetPinPresentation() {
    _pinAnimationStarts.clear();
    _reactionBursts.clear();
    _pendingMessagePin = null;
    _pinsLoadedRoom = null;
    _pinsReadRevision++;
  }

  bool get conversationBlocked =>
      active?['blockedByMe'] == true || active?['blockedByOther'] == true;

  List<String> get _typingNames =>
      _typingSenders.values.map((entry) => entry.name).toList();

  void _recordTypingEvent(Json event) {
    final activeId = (active?['id'] as num?)?.toInt();
    final eventRoomId = (event['conversationId'] as num?)?.toInt();
    final senderId = (event['senderId'] as num?)?.toInt();
    if (activeId == null ||
        eventRoomId != activeId ||
        senderId == null ||
        senderId == widget.api.user['id']) {
      return;
    }
    final name = event['displayName']?.toString().trim();
    if (name == null || name.isEmpty) return;
    _typingSenders[senderId]?.timer.cancel();
    _typingSenders[senderId] = (
      name: name,
      timer: Timer(const Duration(seconds: 4), () {
        if (!mounted) return;
        _rebuild(() => _typingSenders.remove(senderId));
      }),
    );
    _rebuild(() {});
  }

  void _notifyTyping() {
    if (widget.api.isDemo) return;
    final roomId = (active?['id'] as num?)?.toInt();
    if (roomId == null) return;
    final now = DateTime.now();
    if (_lastTypingSent != null &&
        now.difference(_lastTypingSent!) < const Duration(seconds: 2)) {
      return;
    }
    _lastTypingSent = now;
    unawaited(
      widget.api
          .request('POST', '/api/conversations/$roomId/typing')
          .catchError((Object _) {}),
    );
  }

  void _onChatLockChanged() {
    if (!mounted) return;
    final open = (active?['id'] as num?)?.toInt();
    if (open != null && _chatLockStore.state.value.isRoomHidden(open)) {
      _leaveOpenRoom();
    }
    // A chat that was just locked must leave the story strip too.
    ref.invalidate(frequentContactsProvider);
    _rebuild(() {});
  }

  /// Closes the open conversation and returns to the full inbox.
  void _leaveOpenRoom() {
    _cancelGroupSwitch();
    _invalidateChannelWarm();
    railNavigationGeneration++;
    railExpandedTarget = true;
    railSplitController.value = 1;
    _closeConversation();
    _rebuild(() {
      pickerGroup = null;
      channels = [];
    });
  }

  void _onDensityChanged() {
    if (mounted) _rebuild(() {});
  }

  Future<void> _refresh() async {
    try {
      final data = objects(
        await widget.api.request('GET', '/api/conversations?limit=25'),
      );
      if (!mounted) return;
      _rebuild(() {
        data.sort(compareConversationRows);
        final freshIds = data.map((item) => item['id']).toSet();
        final merged = [
          ...data,
          for (final item in conversations)
            if (!freshIds.contains(item['id'])) item,
        ];
        merged.sort(compareConversationRows);
        conversations = merged;
        if (conversationOffset <= data.length) {
          hasMoreConversations = data.length == 25;
        }
        if (conversationOffset < data.length) {
          conversationOffset = data.length;
        }
        loading = false;
        error = '';
      });
      await _refreshUnread();
      unawaited(_prefetchOlderGroups());
      unawaited(_warmRecentGroup());
      if (active != null) {
        final replacement = conversations.where(
          (item) => item['id'] == active!['id'],
        );
        if (replacement.isNotEmpty) active = replacement.first;
      }
    } catch (value) {
      if (mounted) {
        _rebuild(() {
          error = value.toString();
          loading = false;
        });
      }
    }
  }

  /// React prefetches older groups independently of the recent direct list.
  /// Preserve those groups on subsequent refreshes and never clear them just
  /// because a later page fetch fails.
  Future<void> _prefetchOlderGroups() async {
    final lastFetch = lastGroupPrefetch;
    if (groupPrefetchBusy ||
        (lastFetch != null &&
            DateTime.now().difference(lastFetch) <
                const Duration(minutes: 2))) {
      return;
    }
    groupPrefetchBusy = true;
    lastGroupPrefetch = DateTime.now();
    try {
      for (var offset = 0; offset < 2000; offset += 100) {
        final page = objects(
          await widget.api.request(
            'GET',
            '/api/conversations?type=group&limit=100&offset=$offset',
          ),
        );
        if (!mounted) return;
        final groups = page.where((item) => item['type'] == 'group').toList();
        if (groups.isNotEmpty) {
          _rebuild(() {
            final newest = {for (final item in groups) item['id']: item};
            final ids = conversations.map((item) => item['id']).toSet();
            conversations = [
              for (final existing in conversations)
                newest[existing['id']] ?? existing,
              for (final group in groups)
                if (!ids.contains(group['id'])) group,
            ]..sort(compareConversationRows);
          });
        }
        if (page.length < 100) break;
      }
    } catch (_) {
      // A stale offline page must not erase the group's last known entry.
    } finally {
      groupPrefetchBusy = false;
    }
  }

  Future<void> _loadMoreConversations() async {
    if (conversationLoadingMore || !hasMoreConversations) return;
    conversationLoadingMore = true;
    if (mounted) _rebuild(() {});
    try {
      final page = objects(
        await widget.api.request(
          'GET',
          '/api/conversations?limit=25&offset=$conversationOffset',
        ),
      );
      if (!mounted) return;
      _rebuild(() {
        conversationOffset += page.length;
        hasMoreConversations = page.length == 25;
        final ids = conversations.map((item) => item['id']).toSet();
        conversations = [
          ...conversations,
          for (final item in page)
            if (!ids.contains(item['id'])) item,
        ]..sort(compareConversationRows);
      });
    } catch (error) {
      _show('${_t('ui.couldNotLoadMoreChats')}: $error');
    } finally {
      conversationLoadingMore = false;
      if (mounted) _rebuild(() {});
    }
  }

  void _checkConversationScroll() {
    if (_railCategoryId != null &&
        (pickerGroup == null || railExpandedTarget) &&
        avatarScrollController.hasClients &&
        avatarScrollController.position.extentAfter < 120) {
      if (_folderHasMore && !_folderLoading) {
        unawaited(_loadFolderPage(more: true));
      }
      return;
    }
    if (!hasMoreConversations || conversationLoadingMore) return;
    final avatarNearEnd =
        avatarScrollController.hasClients &&
        avatarScrollController.position.extentAfter < 120;
    final listNearEnd =
        conversationListScrollController.hasClients &&
        conversationListScrollController.position.extentAfter < 120;
    if (avatarNearEnd || listNearEnd) {
      unawaited(_loadMoreConversations());
    }
  }

  Future<void> _refreshUnread() async {
    final revision = ++unreadRequestRevision;
    final epoch = widget.api.generation;
    try {
      final result = object(
        await widget.api.request('GET', '/api/conversations/unread'),
      );
      final count = result['unreadCount'];
      if (mounted &&
          epoch == widget.api.generation &&
          revision == unreadRequestRevision &&
          count is num &&
          count >= 0) {
        if (_inboxUnread != count.toInt()) {
          _rebuild(() => _inboxUnread = count.toInt());
        }
        widget.onUnreadChanged?.call(count.toInt());
      }
    } catch (_) {
      /* Keep last confirmed count rather than guessing from a page. */
    }
  }

  void _queueRealtime(Json event) {
    if (!mounted) return;
    final type = event['type'];
    if (type == 'conversation.typing') {
      _recordTypingEvent(event);
      return;
    }
    if (type == 'reconnect') unawaited(_drainOutbox());
    if (type == 'message.updated' && _patchReactionUpdate(event)) return;
    if (![
      'reconnect',
      'message',
      'message.updated',
      'conversation.read',
      'conversation.created',
      'conversation.updated',
      'conversation.removed',
      'pins.updated',
      'privacy.updated',
      'friend.updated',
      'category.updated',
      'group.activity',
    ].contains(type)) {
      return;
    }
    pendingEvents.add(event);
    if (reconciling) return;
    reconcileTimer?.cancel();
    reconcileTimer = Timer(const Duration(milliseconds: 120), () {
      if (mounted) unawaited(_reconcile());
    });
  }

  Future<void> _reconcile() async {
    if (!mounted || reconciling || pendingEvents.isEmpty) return;
    reconciling = true;
    final events = [...pendingEvents];
    pendingEvents.clear();
    final epoch = widget.api.generation;
    final roomId = active?['id'];
    final channel = selectedChannelId;
    final pickerId = pickerGroup?['id'];
    bool matches(Json event, dynamic id) =>
        id != null &&
        (event['conversationId'] ??
                object(event['message'])['conversationId']) ==
            id;
    final privacyChanged = events.any(
      (event) =>
          event['type'] == 'privacy.updated' ||
          event['type'] == 'friend.updated',
    );
    final full = events.any(
      (event) => [
        'reconnect',
        'privacy.updated',
        'friend.updated',
      ].contains(event['type']),
    );
    final removed = events.any(
      (event) =>
          event['type'] == 'conversation.removed' &&
          (matches(event, roomId) || matches(event, pickerId)),
    );
    final history =
        full ||
        events.any((event) {
          if (!matches(event, roomId)) return false;
          if (event['type'] == 'conversation.read') return true;
          if (!['message', 'message.updated'].contains(event['type'])) {
            return false;
          }
          final message = object(event['message']);
          return (message['channelId'] as num?)?.toInt() == channel ||
              (message['channelId'] == null && channel == 0) ||
              message.isEmpty;
        });
    try {
      historyCacheRevision++;
      recentHistory.clear();
      if (privacyChanged && active != null) {
        _rebuild(() {
          messages = [];
          hasOlderMessages = false;
          messageGapBefore = null;
          unreadMessageId = null;
          _pinJumpAnchor = null;
          _pinJumpRevision++;
          _pinJumpLoading = false;
          initialTimelinePending = true;
          pinnedMessages = [];
          _resetPinPresentation();
        });
      }
      _invalidateChannelWarm();
      if (events.any((event) => event['type'] == 'conversation.removed')) {
        _rebuild(() {
          conversations.removeWhere(
            (room) => events.any(
              (event) =>
                  event['type'] == 'conversation.removed' &&
                  matches(event, room['id']),
            ),
          );
        });
        if (removed) {
          _closeConversation();
          _rebuild(() {
            pickerGroup = null;
            channels = [];
          });
        }
      }
      await _refresh();
      if (!mounted || epoch != widget.api.generation) return;
      if (full || events.any((event) => event['type'] == 'category.updated')) {
        await _refreshFolders();
      }
      if (mounted && _railCategoryId != null) {
        await _loadFolderPage();
      }
      if (!mounted || epoch != widget.api.generation) return;
      if (pickerId != null &&
          pickerGroup?['id'] == pickerId &&
          (full || events.any((event) => matches(event, pickerId)))) {
        final replacement = conversations
            .where((item) => item['id'] == pickerId)
            .firstOrNull;
        if (replacement != null) _rebuild(() => pickerGroup = replacement);
        try {
          await _reloadGroupChannels((pickerId as num).toInt());
        } catch (_) {}
      }
      if (!mounted || epoch != widget.api.generation) return;
      // Another owner/device may create the first topic while this group
      // is open as an ordinary chat. Keep its current timeline intact.
      if (active?['id'] == roomId &&
          active?['type'] == 'group' &&
          active?['hasTopics'] == true &&
          pickerGroup == null &&
          roomId is num) {
        try {
          await _reloadGroupChannels(roomId.toInt());
        } catch (_) {}
      }
      if (!mounted || epoch != widget.api.generation) return;
      if (!removed &&
          roomId != null &&
          active?['id'] == roomId &&
          selectedChannelId == channel) {
        if (history && chatVisible) {
          await _loadMessages(
            active!,
            channelId: channel,
            resetHistory: privacyChanged,
          );
        }
        if (mounted &&
            active?['id'] == roomId &&
            (full ||
                events.any(
                  (event) =>
                      event['type'] == 'pins.updated' &&
                          matches(event, roomId) ||
                      event['type'] == 'message.updated' &&
                          pinnedMessages.any(
                            (pin) =>
                                object(pin['message'])['id'] ==
                                object(event['message'])['id'],
                          ),
                ))) {
          await _refreshPins(active!);
        }
      }
    } finally {
      reconciling = false;
      if (mounted && pendingEvents.isNotEmpty) {
        reconcileTimer?.cancel();
        reconcileTimer = Timer(const Duration(milliseconds: 120), () {
          if (mounted) unawaited(_reconcile());
        });
      }
    }
  }
}

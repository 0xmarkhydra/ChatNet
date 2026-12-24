part of '../../../../chat_screen.dart';

/// Drafts, history warm-up, loading, realtime and mentions.
extension _ChatSync on _ChatScreenState {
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
      if (mounted) _show('Không lưu được bản nháp trên thiết bị.');
    }
  }

  Future<void> _initLocal() async {
    final state = localChat;
    await outboxChanges?.cancel();
    if (!mounted || !identical(state, localChat)) return;
    outboxChanges = state.changes.stream.listen((result) {
      if (!mounted || !identical(state, localChat)) return;
      _setState(() {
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
      if (mounted) _show('Không khôi phục được bản nháp hoặc hàng đợi.');
      return;
    }
    if (!mounted || !identical(state, localChat) || !state.current) return;
    _setState(() {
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

  Future<void> _refresh() async {
    try {
      final data = objects(
        await widget.api.request('GET', '/api/conversations?limit=25'),
      );
      if (!mounted) return;
      _setState(() {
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
        _setState(() {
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
          _setState(() {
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
    if (mounted) _setState(() {});
    try {
      final page = objects(
        await widget.api.request(
          'GET',
          '/api/conversations?limit=25&offset=$conversationOffset',
        ),
      );
      if (!mounted) return;
      _setState(() {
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
      _show('Không tải thêm được hội thoại: $error');
    } finally {
      conversationLoadingMore = false;
      if (mounted) _setState(() {});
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
          _setState(() => _inboxUnread = count.toInt());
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
    if (type == 'reconnect') unawaited(_drainOutbox());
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
        _setState(() {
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
        _setState(() {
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
          _setState(() {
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
        if (replacement != null) _setState(() => pickerGroup = replacement);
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

  Future<void> _loadMessages(
    Json conversation, {
    int channelId = 0,
    bool resetHistory = false,
  }) async {
    final changedConversation =
        active?['id'] != conversation['id'] || selectedChannelId != channelId;
    if (changedConversation) {
      readAcknowledged.remove(
        ChatLocalState.scope(conversation['id'], channelId),
      );
      _captureDraft();
      if (localReady) unawaited(_persistDraft());
    }
    final generation = ++messageLoadGeneration;
    final cacheRevision = historyCacheRevision;
    final accountGeneration = widget.api.generation;
    final wasAtLatest = !showLatest.value;
    bool current() =>
        mounted &&
        generation == messageLoadGeneration &&
        accountGeneration == widget.api.generation &&
        active?['id'] == conversation['id'] &&
        selectedChannelId == channelId;
    final warm = changedConversation
        ? _warmHistory(conversation, channelId)
        : null;
    if (changedConversation) showLatest.value = false;
    _setState(() {
      active = conversation;
      selectedChannelId = channelId;
      if (conversation['type'] == 'group' &&
          (conversation['hasTopics'] == true || channelId != 0)) {
        pickerGroup = conversation;
      } else {
        pickerGroup = null;
        channels = [];
        generalChannel = null;
      }
      if (changedConversation) {
        _clearTranslationChoices();
        _timeShownKey = null;
        messages = warm ?? [];
        hasOlderMessages = false;
        olderLoading = false;
        unreadMessageId = null;
        initialTimelinePending = true;
        messageGapBefore = null;
        gapLoading = false;
        if (mentionRoomId != (conversation['id'] as num?)?.toInt()) {
          mentionMembers = [];
          mentionRoomId = null;
        }
        pinnedMessages = [];
        _restoreDraft(conversation, channelId);
        _resetPinPresentation();
        _pinJumpAnchor = null;
        _pinJumpRevision++;
        _pinJumpLoading = false;
        searchingMessages = false;
        searchSenderId = null;
        searchDates = null;
        messageSearchController.clear();
        searchDebounce?.cancel();
        searchGeneration++;
        serverSearchResults = null;
        searchHasMore = false;
        searchLoading = false;
      }
      olderLoading = false;
      gapLoading = false;
      loading = messages.isEmpty;
      if (changedConversation) error = '';
      if (changedConversation) {
        friendConnection = null;
        _contactFriends = const {};
        friendLoading = conversation['type'] == 'direct';
        friendError = '';
      }
    });
    if (widget.visible) widget.onConversationChanged(true);
    if (conversation['type'] == 'group' &&
        mentionRoomId != (conversation['id'] as num?)?.toInt()) {
      unawaited(_loadMentionMembers(conversation));
    }
    if (conversation['type'] == 'direct') {
      unawaited(_refreshFriendConnection(conversation));
    }
    try {
      var target = targetLanguage;
      var shouldAutoTranslate = autoTranslate;
      var locale = appLocale;
      final initialTarget = target;
      String historyPath(String language) =>
          '/api/conversations/${conversation['id']}/messages'
          '?target=${Uri.encodeQueryComponent(language)}&channelId=$channelId';
      // Start both independent reads immediately; only use speculative history
      // if the confirmed translation preference still matches its language.
      final historyRequest = widget.api
          .request('GET', '${historyPath(initialTarget)}&limit=200')
          .then(
            (value) => (data: value, failure: null as Object?),
            onError: (Object error) => (data: null, failure: error),
          );
      try {
        final preferences = object(
          await widget.api.request('GET', '/api/preferences'),
        );
        target =
            preferences['targetLanguage']?.toString().trim().toLowerCase() ??
            target;
        shouldAutoTranslate = preferences['autoTranslate'] != false;
        locale = preferences['appLocale']?.toString() ?? locale;
      } catch (_) {
        // Keep last known preferences when only the preference request fails.
      }
      if (!current()) return;
      final path = historyPath(target);
      final result = target == initialTarget
          ? await historyRequest
          : (
              data: await widget.api.request('GET', '$path&limit=200'),
              failure: null,
            );
      if (result.failure != null) throw result.failure!;
      final recent = objects(result.data)
        ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
      if (!current()) return;
      final opening = initialTimelinePending;
      final snapshot = opening
          ? (recent.firstOrNull?['firstUnreadMessageId'] as num?)?.toInt()
          : unreadMessageId;
      final anchor = snapshot != null && snapshot > 0 ? snapshot : null;
      var data = recent;
      int? gap;
      var more = recent.length == 200;
      if (anchor != null && !recent.any((m) => m['id'] == anchor)) {
        final windows = await Future.wait([
          widget.api.request('GET', '$path&limit=20&before=$anchor'),
          widget.api.request('GET', '$path&limit=80&after=${anchor - 1}'),
        ]);
        if (!current()) return;
        final older = objects(windows[0]);
        more = older.length == 20;
        final around = [...older, ...objects(windows[1])]
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        if (around.isNotEmpty &&
            recent.length == 200 &&
            (around.last['id'] as num) < (recent.first['id'] as num)) {
          gap = (recent.first['id'] as num).toInt();
        }
        final byId = {
          for (final m in [...around, ...recent]) m['id']: m,
        };
        data = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
      }
      if (!opening &&
          !resetHistory &&
          !changedConversation &&
          messages.isNotEmpty &&
          data.isNotEmpty) {
        final first = (data.first['id'] as num).toInt();
        final recentStart = recent.isEmpty
            ? first
            : (recent.first['id'] as num).toInt();
        final preserved = messages.where(
          (row) => (row['id'] as num) < recentStart,
        );
        final byId = {
          for (final row in [...preserved, ...data]) row['id']: row,
        };
        data = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        more = hasOlderMessages;
        gap = messageGapBefore ?? gap;
      }
      for (final message in data) {
        if (message['translationLanguage'] != target) {
          message.remove('translatedText');
        }
      }
      if (!current()) return;
      if (cacheRevision == historyCacheRevision &&
          anchor == null &&
          gap == null &&
          conversation['blockedByMe'] != true &&
          conversation['blockedByOther'] != true) {
        _rememberHistory(conversation, channelId, target, data);
      }
      _setState(() {
        messages = data;
        hasOlderMessages = more;
        olderLoading = false;
        unreadMessageId = anchor;
        initialTimelinePending = false;
        messageGapBefore = gap;
        if (targetLanguage != target ||
            (autoTranslate && !shouldAutoTranslate)) {
          _clearTranslationChoices();
        }
        targetLanguage = target;
        autoTranslate = shouldAutoTranslate;
        appLocale = locale;
        loading = false;
        error = '';
      });
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!current()) return;
        if (!opening && wasAtLatest && !searchingMessages) {
          unawaited(_scrollToBottom(animate: false));
        }
        _syncMessageScroll();
      });
      if (chatVisible && !conversationBlocked && current()) {
        await _acknowledgeRead(conversation, channelId, data);
      }
      if (!current()) return;
      if (changedConversation) {
        unawaited(_refreshPins(conversation));
      }
      if (shouldAutoTranslate) {
        await _translateHistoryInBatches(data, target, current);
      }
    } catch (value) {
      if (current()) {
        _setState(() {
          error = value.toString();
          loading = false;
          // Preserve this room's cached messages on a transient failure.
          // Never retain a timeline after an authorization or membership failure.
          if (value is ApiError && [401, 403, 404].contains(value.status)) {
            recentHistory.remove(
              _historyKey(conversation, channelId, targetLanguage),
            );
            messages = [];
          }
        });
      }
    }
  }

  Future<void> _acknowledgeRead(Json room, int channel, List<Json> rows) async {
    if (!chatVisible ||
        active?['id'] != room['id'] ||
        selectedChannelId != channel) {
      return;
    }
    final scope = ChatLocalState.scope(room['id'], channel);
    final latest = rows.fold<int>(
      0,
      (max, row) =>
          (row['id'] as num).toInt() > max ? (row['id'] as num).toInt() : max,
    );
    if (readInFlight.contains(scope) ||
        (readAcknowledged[scope] == latest && room['manualUnread'] != true)) {
      return;
    }
    final epoch = widget.api.generation;
    readInFlight.add(scope);
    try {
      final group = room['type'] == 'group';
      await widget.api.request(
        'POST',
        '/api/conversations/${room['id']}/${group ? 'channel-read' : 'read'}',
        {if (group) 'channelId': channel},
      );
      if (!mounted || epoch != widget.api.generation) return;
      readAcknowledged[scope] = latest;
      if (!group ||
          (channel == 0 &&
              room['hasTopics'] != true &&
              pickerGroup?['id'] != room['id'])) {
        _setState(() {
          conversations = conversations
              .map(
                (item) => item['id'] == room['id']
                    ? {...item, 'unreadCount': 0, 'manualUnread': false}
                    : item,
              )
              .toList();
          if (active?['id'] == room['id']) {
            active = {...active!, 'unreadCount': 0, 'manualUnread': false};
          }
        });
      } else if (pickerGroup?['id'] == room['id']) {
        _invalidateChannelWarm();
        try {
          await _reloadGroupChannels((room['id'] as num).toInt());
        } catch (_) {}
      }
      await _refreshUnread();
    } catch (_) {
      /* retain badge until confirmed */
    } finally {
      readInFlight.remove(scope);
    }
  }

  Future<void> _loadMentionMembers(Json conversation) async {
    final roomId = (conversation['id'] as num?)?.toInt();
    if (roomId == null || conversation['type'] != 'group') return;
    final sequence = ++mentionLoadSequence;
    mentionRoomId = roomId;
    try {
      final response = objects(
        await widget.api.request('GET', '/api/conversations/$roomId/members'),
      );
      if (!mounted ||
          sequence != mentionLoadSequence ||
          active?['id'] != roomId) {
        return;
      }
      _setState(() {
        mentionMembers = [
          for (final item in response)
            if (item['id'] != widget.api.user['id'] &&
                item['username']?.toString().isNotEmpty == true)
              MentionCandidate.fromJson(item),
        ];
      });
    } catch (_) {
      if (mounted &&
          sequence == mentionLoadSequence &&
          active?['id'] == roomId) {
        mentionRoomId = null; // Permit retry when membership loads again.
      }
    }
  }

  MentionQuery? get _mentionQuery {
    if (active?['type'] != 'group' || mentionMembers.isEmpty) {
      return null;
    }
    final cursor = messageController.selection;
    if (!cursor.isValid || !cursor.isCollapsed) return null;
    return findMentionQuery(messageController.text, cursor.baseOffset);
  }

  List<MentionCandidate> get _mentionCandidates {
    final query = _mentionQuery;
    if (query == null) return [];
    return matchMentionMembers(mentionMembers, messageController.text, query);
  }

  void _selectMention(MentionCandidate candidate) {
    final query = _mentionQuery;
    if (query == null) return;
    final result = insertMention(
      messageController.text,
      query,
      candidate.username,
    );
    if (result.text.length > 4000) return;
    messageController.value = TextEditingValue(
      text: result.text,
      selection: TextSelection.collapsed(offset: result.cursor),
    );
    messageFocus.requestFocus();
    _setState(() {});
  }

  void _showMentionProfile(MentionCandidate member) {
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 5, 16, 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              UserAvatar(
                name: member.displayName,
                username: member.username,
                size: 64,
                online: member.online,
                fetchProfileImage: !widget.api.isDemo,
              ),
              const SizedBox(height: 12),
              Text(
                member.displayName,
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '@${member.username}',
                style: TextStyle(color: context.sovo.text2),
              ),
              const SizedBox(height: 14),
              ListTile(
                leading: const Icon(Icons.chat_bubble_outline_rounded),
                title: const Text('Nhắn tin'),
                onTap: () async {
                  Navigator.pop(sheet);
                  try {
                    final room = object(
                      await widget.api.request(
                        'POST',
                        '/api/conversations/direct',
                        {'username': member.username},
                      ),
                    );
                    if (!mounted) return;
                    await _refresh();
                    await _openRoom(room);
                  } catch (error) {
                    _show(error.toString());
                  }
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _refreshFriendConnection(Json conversation) async {
    final otherId = (conversation['otherUserId'] as num?)?.toInt();
    if (conversation['type'] != 'direct' || otherId == null) return;
    try {
      final values = await Future.wait([
        widget.api.request('GET', '/api/friends'),
        widget.api.request('GET', '/api/friends/requests'),
      ]);
      final accepted = objects(
        values[0],
      ).where((item) => item['id'] == otherId).firstOrNull;
      final pending = objects(
        values[1],
      ).where((item) => item['id'] == otherId).firstOrNull;
      if (!mounted || active?['id'] != conversation['id']) return;
      _setState(() {
        _contactFriends = {
          for (final contact in objects(values[0]))
            if (contact['status'] == 'accepted' &&
                contact['blockedByMe'] != true &&
                contact['blockedByOther'] != true &&
                contact['username'] is String)
              contact['username'] as String,
        };
        friendConnection = accepted ?? pending;
        friendLoading = false;
        friendError = '';
      });
    } catch (_) {
      if (!mounted || active?['id'] != conversation['id']) return;
      _setState(() {
        friendLoading = false;
        friendError = 'Chưa tải được trạng thái kết bạn.';
      });
    }
  }

  String get _friendRelationship {
    if (friendConnection?['status'] == 'accepted') return 'accepted';
    if (friendConnection?['direction'] == 'incoming') return 'incoming';
    if (friendConnection?['direction'] == 'outgoing') return 'outgoing';
    return 'none';
  }

  Future<void> _friendAction({bool decline = false}) async {
    final room = active;
    final otherId = (room?['otherUserId'] as num?)?.toInt();
    if (room == null || otherId == null || friendActionBusy) return;
    final relationship = _friendRelationship;
    _setState(() => friendActionBusy = true);
    try {
      if (decline || relationship == 'outgoing') {
        await widget.api.request(
          'DELETE',
          '/api/friends/$otherId?direction=$relationship',
        );
      } else if (relationship == 'incoming') {
        await widget.api.request('POST', '/api/friends/$otherId/accept');
      } else {
        await widget.api.request('POST', '/api/friends/$otherId');
      }
      await _refreshFriendConnection(room);
    } catch (value) {
      _show(value.toString());
      await _refreshFriendConnection(room);
    } finally {
      if (mounted) _setState(() => friendActionBusy = false);
    }
  }

  // The picker stays mounted when retracted; header ownership follows the
  // visible pane, not the retained group payload.
  bool get _showTopicPickerHeader =>
      pickerGroup != null &&
      (!railExpandedTarget || _pendingGroupSwitch != null);
  void _cancelGroupSwitch() {
    _groupSwitchRevision++;
    _pendingGroupSwitch = null;
  }

  Future<void> _animateRail(bool expanded) async {
    if (railExpandedTarget != expanded && mounted) {
      _setState(() => railExpandedTarget = expanded);
    } else {
      railExpandedTarget = expanded;
    }
    final target = expanded ? 1.0 : 0.0;
    final remaining = (target - railSplitController.value).abs();
    final ms = ((expanded ? 220 : 260) * remaining).round();
    if (ms == 0 || MediaQuery.maybeOf(context)?.disableAnimations == true) {
      railSplitController.value = target;
      return;
    }
    // animateTo starts at the live value, even when reversing midway.
    try {
      await railSplitController
          .animateTo(
            target,
            duration: Duration(milliseconds: ms),
            curve: _ChatScreenState._railCurve,
          )
          .orCancel;
    } on TickerCanceled {
      /* a newer target owns the controller */
    }
  }

  void _toggleAvatarSplit() {
    if (pickerGroup == null || active != null) return;
    _cancelGroupSwitch();
    if (!railExpandedTarget) {
      _topicSearchFocus.unfocus();
      _setState(() {
        _topicSearchOpen = false;
        channelSearchController.clear();
      });
    }
    unawaited(_animateRail(!railExpandedTarget));
  }

  /// The picker shares one animated seam with the avatar dock, matching PWA.
  /// Keep both rails mounted and retain their scroll state while it moves.
  Future<void> _prefetchSwitchChannels(Json room) async {
    try {
      await _requestChannels(room['id'], warm: true);
    } catch (_) {
      /* foreground load handles errors */
    }
  }
}

part of '../../../../chat_screen.dart';

/// Loading, reconciling and acknowledging the message timeline.
mixin _ChatTimelineLoading on _ChatScreenBase {
  int unreadRequestRevision = 0;

  final readAcknowledged = <String, int>{};

  final readInFlight = <String>{};

  @override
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
          setState(() => _inboxUnread = count.toInt());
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
    if (type == 'reconnect') {
      _restorePromotedScope();
      if (!widget.api.isLegacyScopeReconnect(event)) {
        unawaited(_drainOutbox());
      }
    }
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
      if (privacyChanged) _invalidateFriendSnapshot();
      historyCacheRevision++;
      recentHistory.clear();
      if (privacyChanged && active != null) {
        setState(() {
          messages = [];
          hasOlderMessages = false;
          messageGapBefore = null;
          unreadMessageId = null;
          _pinJumpAnchor = null;
          _pinJumpRevision++;
          _pinJumpLoading = false;
          _historyStatus = _HistoryStatus.loading;
          initialTimelinePending = true;
        });
      }
      _invalidateChannelWarm();
      if (events.any((event) => event['type'] == 'conversation.removed')) {
        setState(() {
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
          setState(() {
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
        if (replacement != null) setState(() => pickerGroup = replacement);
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
        if (privacyChanged && active?['type'] == 'direct') {
          unawaited(_refreshFriendConnection(active!));
        }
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
                      event['type'] == 'pins.updated' && matches(event, roomId),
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

  @override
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
    setState(() {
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
        _composerToolsExpanded = false;
        _composerMenuOpen = false;
        _clearTranslationChoices();
        messages = warm ?? [];
        hasOlderMessages = false;
        olderLoading = false;
        unreadMessageId = null;
        _pinJumpAnchor = null;
        _pinJumpRevision++;
        _pinJumpLoading = false;
        initialTimelinePending = true;
        messageGapBefore = null;
        gapLoading = false;
        if (mentionRoomId != (conversation['id'] as num?)?.toInt()) {
          mentionMembers = [];
          mentionRoomId = null;
        }
        pinnedMessages = [];
        _resetPinPresentation();
        _restoreDraft(conversation, channelId);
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
      gapLoading = false;
      _historyStatus = _HistoryStatus.loading;
      if (changedConversation) {
        friendConnection = null;
        friendLoading = conversation['type'] == 'direct';
        friendError = '';
      }
    });
    if (widget.visible) widget.onConversationChanged(true);
    if (conversation['type'] == 'group' &&
        mentionRoomId != (conversation['id'] as num?)?.toInt()) {
      unawaited(_loadMentionMembers(conversation));
    }
    if (conversation['type'] == 'direct' && changedConversation) {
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
      if (result.data == null) throw const FormatException();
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
      setState(() {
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
        _historyStatus = _HistoryStatus.ready;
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
      if (current() && _historyStatus == _HistoryStatus.loading) {
        setState(() {
          _historyStatus = _HistoryStatus.failed;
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
      await ChatRepository(
        widget.api,
      ).markRead((room['id'] as num).toInt(), group: group, channelId: channel);
      if (!mounted || epoch != widget.api.generation) return;
      readAcknowledged[scope] = latest;
      if (!group ||
          (channel == 0 &&
              room['hasTopics'] != true &&
              pickerGroup?['id'] != room['id'])) {
        setState(() {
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

  @override
  void _syncMessageScroll() {
    if (!mounted || !scrollController.hasClients) return;
    final position = scrollController.position;
    if (!position.hasContentDimensions) return;
    final olderDistance = centeredTimeline
        ? position.extentBefore
        : position.extentAfter;
    if (olderDistance < 120 &&
        hasOlderMessages &&
        !olderLoading &&
        !loading &&
        !searchingMessages) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) unawaited(_loadOlderMessages());
      });
    }
    showLatest.value =
        (centeredTimeline ? position.extentAfter : position.extentBefore) >= 96;
  }

  @override
  Future<void> _scrollToBottom({bool animate = true}) async {
    if (!scrollController.hasClients) return;
    final generation = messageLoadGeneration;
    for (var pass = 0; pass < 3; pass++) {
      if (!mounted ||
          generation != messageLoadGeneration ||
          !scrollController.hasClients) {
        return;
      }
      final position = scrollController.position;
      final bottom = centeredTimeline
          ? position.maxScrollExtent
          : position.minScrollExtent;
      if ((position.pixels - bottom).abs() < 1) break;
      if (animate && pass == 0) {
        await scrollController.animateTo(
          bottom,
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOut,
        );
      } else {
        scrollController.jumpTo(bottom);
      }
      await WidgetsBinding.instance.endOfFrame;
    }
    _syncMessageScroll();
  }

  @override
  Future<void> _loadOlderMessages() async {
    final room = active;
    if (room == null ||
        messages.isEmpty ||
        !hasOlderMessages ||
        olderLoading ||
        searchingMessages) {
      return;
    }
    final generation = messageLoadGeneration;
    final channel = selectedChannelId;
    final before = messages.first['id'];
    setState(() => olderLoading = true);
    try {
      final data = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/${room['id']}/messages?target=${Uri.encodeQueryComponent(targetLanguage)}&channelId=$channel&limit=80&before=$before',
        ),
      );
      if (!mounted || generation != messageLoadGeneration) return;
      final byId = {
        for (final item in [...data, ...messages]) item['id']: item,
      };
      setState(() {
        messages = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        hasOlderMessages =
            data.length == 80 &&
            data.any((item) => (item['id'] as num) < (before as num));
      });
    } catch (_) {
      if (mounted && generation == messageLoadGeneration) {
        _show('Không tải được tin nhắn cũ.');
      }
    } finally {
      if (mounted && generation == messageLoadGeneration) {
        setState(() => olderLoading = false);
      }
    }
  }

  Future<void> _loadMessageGap() async {
    final before = messageGapBefore;
    final room = active;
    if (before == null || room == null || gapLoading) return;
    final generation = messageLoadGeneration;
    final channel = selectedChannelId;
    setState(() => gapLoading = true);
    try {
      final data = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/${room['id']}/messages?target=${Uri.encodeQueryComponent(targetLanguage)}&channelId=$channel&limit=80&before=$before',
        ),
      );
      if (!mounted || generation != messageLoadGeneration) return;
      final lower = messages.where((m) => (m['id'] as num) < before).lastOrNull;
      final next = data.firstOrNull?['id'] as num?;
      final byId = {
        for (final m in [...data, ...messages]) m['id']: m,
      };
      setState(() {
        messages = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        messageGapBefore =
            data.length == 80 &&
                next != null &&
                lower != null &&
                next > (lower['id'] as num)
            ? next.toInt()
            : null;
      });
    } catch (_) {
      if (mounted && generation == messageLoadGeneration) {
        _show('Không tải được tin nhắn ở giữa');
      }
    } finally {
      if (mounted && generation == messageLoadGeneration) {
        setState(() => gapLoading = false);
      }
    }
  }
}

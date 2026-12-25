part of '../../../../chat_screen.dart';

/// Opening a room, pins, folders, archive, lock and the room actions.
extension _ChatRoom on _ChatScreenState {
  Future<void> _openRoom(Json room) async {
    // A partial navigation payload may omit the topic flag. Prefer the
    // conversation list's metadata; new groups explicitly return false.
    if (room['type'] == 'group' && room['hasTopics'] is! bool) {
      final known = conversations
          .where((item) => item['id'] == room['id'])
          .firstOrNull;
      if (known?['hasTopics'] is bool) {
        room = {...room, ...known!};
      } else {
        final request = ++railNavigationGeneration;
        final epoch = widget.api.generation;
        try {
          final rows = await _requestChannels(room['id']);
          if (!mounted ||
              request != railNavigationGeneration ||
              epoch != widget.api.generation) {
            return;
          }
          room = {
            ...room,
            'hasTopics': rows.any((item) => (item['id'] as num?)?.toInt() != 0),
          };
        } catch (error) {
          if (mounted &&
              request == railNavigationGeneration &&
              epoch == widget.api.generation) {
            _show('${_t('ui.couldNotReadTheChannelList')}: $error');
          }
          return;
        }
      }
    }
    final hasTopics = room['type'] == 'group' && room['hasTopics'] == true;
    if (_pendingGroupSwitch != null) {
      if (room['id'] == pickerGroup?['id']) {
        _cancelGroupSwitch();
        unawaited(_animateRail(false));
        return;
      }
      _pendingGroupSwitch = room;
      if (hasTopics) unawaited(_prefetchSwitchChannels(room));
      return;
    }
    // Reversing the same picker must not invalidate its pending API result.
    if (hasTopics && pickerGroup?['id'] == room['id'] && active == null) {
      _toggleAvatarSplit();
      return;
    }
    if (pickerGroup != null && active == null) {
      _pendingGroupSwitch = room;
      final revision = ++_groupSwitchRevision;
      if (hasTopics) unawaited(_prefetchSwitchChannels(room));
      // Finish retracting the old pane before opening any target room.
      // The latest tap wins while the current animation completes.
      await _animateRail(true);
      if (!mounted || revision != _groupSwitchRevision) return;
      final next = _pendingGroupSwitch;
      _pendingGroupSwitch = null;
      if (next == null) return;
      room = next;
    }
    final navigation = ++railNavigationGeneration;
    if (room['type'] != 'group' || room['hasTopics'] != true) {
      _topicSearchFocus.unfocus();
      _rebuild(() {
        _topicSearchOpen = false;
        pickerGroup = null;
        channels = [];
        generalChannel = null;
        channelSearchController.clear();
      });
      railExpandedTarget = true;
      railSplitController.value = 1;
      await _loadMessages(room);
      return;
    }

    // The outgoing pane has retracted; reveal the new group immediately.
    if (pickerGroup == null || active != null) railSplitController.value = 1;
    railExpandedTarget = false;
    final cachedChannels = _takeWarmChannels(room['id']);
    _captureDraft();
    if (localReady) unawaited(_persistDraft());
    _rebuild(() {
      active = null;
      messageLoadGeneration++;
      pickerGroup = room;
      channels = (cachedChannels ?? <Json>[])
          .where((item) => (item['id'] as num?)?.toInt() != 0)
          .toList();
      generalChannel = cachedChannels
          ?.where((item) => (item['id'] as num?)?.toInt() == 0)
          .firstOrNull;
      channelSearchController.clear();
      _topicSearchOpen = false;
      selectedChannelId = 0;
      channelsLoading = cachedChannels == null;
    });
    widget.onConversationChanged(false);
    // The fixed-width channel pane is already mounted when the seam starts.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && pickerGroup?['id'] == room['id'] && !railExpandedTarget) {
        unawaited(_animateRail(false));
      }
    });
    try {
      final data = await _requestChannels(room['id']);
      if (!mounted ||
          navigation != railNavigationGeneration ||
          pickerGroup?['id'] != room['id']) {
        return;
      }
      if (!data.any((item) => (item['id'] as num?)?.toInt() != 0)) {
        final ordinary = {
          ...room,
          'hasTopics': false,
          'topicNames': <String>[],
        };
        _rebuild(() {
          pickerGroup = null;
          channels = [];
          generalChannel = null;
          channelsLoading = false;
          conversations = conversations
              .map(
                (item) => item['id'] == room['id']
                    ? {...item, 'hasTopics': false, 'topicNames': <String>[]}
                    : item,
              )
              .toList();
        });
        railExpandedTarget = true;
        railSplitController.value = 1;
        await _loadMessages(ordinary);
        return;
      }
      final topicNames = data
          .where((item) => (item['id'] as num?)?.toInt() != 0)
          .map((item) => item['name'].toString())
          .toList();
      _rebuild(() {
        pickerGroup = {...pickerGroup!, 'topicNames': topicNames};
        conversations = conversations
            .map(
              (item) => item['id'] == room['id']
                  ? {...item, 'topicNames': topicNames}
                  : item,
            )
            .toList();
        generalChannel = data
            .where((item) => (item['id'] as num?)?.toInt() == 0)
            .firstOrNull;
        channels = data
            .where((item) => (item['id'] as num?)?.toInt() != 0)
            .toList();
        channelsLoading = false;
      });
    } catch (error) {
      if (!mounted ||
          navigation != railNavigationGeneration ||
          pickerGroup?['id'] != room['id']) {
        return;
      }
      _rebuild(() => channelsLoading = false);
      _show('${_t('ui.couldNotLoadTheChannels')}: $error');
    }
  }

  Future<void> _openChannel(int id) async {
    final group = pickerGroup;
    if (group == null) return;
    _topicSearchFocus.unfocus();
    await _loadMessages(group, channelId: id);
  }

  Future<void> _refreshPins(Json room) async {
    final api = widget.api;
    final epoch = api.generation;
    final revision = ++_pinsReadRevision;
    bool current() =>
        mounted &&
        identical(api, widget.api) &&
        api.generation == epoch &&
        active?['id'] == room['id'] &&
        revision == _pinsReadRevision;
    try {
      final items = objects(
        await api.request('GET', '/api/conversations/${room['id']}/pins'),
      );
      if (!current()) return;
      final oldIds = pinnedMessages
          .map((pin) => object(pin['message'])['id'])
          .toSet();
      final now = DateTime.now();
      _rebuild(() {
        if (_pinsLoadedRoom == room['id']) {
          for (final pin in items) {
            final id = object(pin['message'])['id'];
            if (id is num &&
                !oldIds.contains(id) &&
                _pendingMessagePin?.id != id) {
              _pinAnimationStarts[id] = now;
            }
          }
        }
        _pinsLoadedRoom = room['id'];
        pinnedMessages = items;
        _pinAnimationStarts.removeWhere(
          (id, start) =>
              now.difference(start) > MessagePinBadge.duration &&
              _pendingMessagePin?.id != id,
        );
      });
    } catch (error) {
      // Preserve the last confirmed pins on transient network errors.
      if (current() &&
          error is ApiError &&
          [401, 403, 404].contains(error.status)) {
        _rebuild(() {
          pinnedMessages = [];
          _pinAnimationStarts.clear();
        });
      }
    }
  }

  Future<void> _toggleMessagePin(Json message) async {
    final room = active;
    final id = message['id'];
    if (room == null || id is! num || pinBusy) return;
    final api = widget.api;
    final epoch = api.generation;
    final pinned = _isMessagePinned(message);
    final doneMessage = tr(
      context,
      pinned ? 'chat.pins.unpinned' : 'chat.pins.pinned',
    );
    final failedMessage = tr(context, 'chat.pins.updateFailed');
    final pending = (
      roomId: room['id'],
      epoch: epoch,
      id: id,
      desired: !pinned,
    );
    bool current() =>
        mounted &&
        identical(api, widget.api) &&
        api.generation == epoch &&
        active?['id'] == room['id'] &&
        _pendingMessagePin == pending;
    _rebuild(() {
      pinBusy = true;
      _pendingMessagePin = pending;
      _pinAnimationStarts.removeWhere(
        (_, start) =>
            DateTime.now().difference(start) > MessagePinBadge.duration,
      );
      if (!pinned) _pinAnimationStarts[id] = DateTime.now();
    });
    try {
      await api.request(
        pinned ? 'DELETE' : 'PUT',
        '/api/messages/${id.toInt()}/pin',
      );
      if (!current()) return;
      _rebuild(() {
        pinnedMessages = [
          if (!pinned)
            {
              'message': message,
              'pinnedAt': DateTime.now().toUtc().toIso8601String(),
              'pinnedById': api.user['id'],
              'pinnedByUsername': api.user['username'],
              'pinnedByDisplayName': api.user['displayName'],
            },
          for (final pin in pinnedMessages)
            if (object(pin['message'])['id'] != id) pin,
        ];
      });
      await _refreshPins(room);
      if (current()) _show(doneMessage);
    } catch (_) {
      if (current()) {
        _pinAnimationStarts.remove(id);
        _show(failedMessage);
      }
    } finally {
      if (mounted &&
          (_pendingMessagePin == pending ||
              identical(api, widget.api) && api.generation == epoch)) {
        _rebuild(() {
          if (_pendingMessagePin == pending) _pendingMessagePin = null;
          pinBusy = false;
        });
      }
    }
  }

  Future<void> _toggleConversationPin(Json room) async {
    final id = room['id'];
    if (id is! num || pinBusy) return;
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    final doneMessage = tr(
      context,
      pinned ? 'chat.pins.roomUnpinned' : 'chat.pins.roomPinned',
    );
    final failedMessage = tr(context, 'chat.pins.roomUpdateFailed');
    _rebuild(() => pinBusy = true);
    try {
      await widget.api.request(
        pinned ? 'DELETE' : 'PUT',
        '/api/conversations/${id.toInt()}/pin',
      );
      await _refresh();
      if (mounted) _show(doneMessage);
    } catch (_) {
      if (mounted) _show(failedMessage);
    } finally {
      if (mounted) _rebuild(() => pinBusy = false);
    }
  }

  Future<void> _toggleConversationNotifications(
    Json room, {
    int? muteMinutes,
  }) async {
    if (notificationBusy) return;
    final id = (room['id'] as num?)?.toInt();
    if (id == null) return;
    _rebuild(() => notificationBusy = true);
    final nextMuted = muteMinutes != null || room['muted'] != true;
    try {
      var mentionNotifications = muteMinutes != null || !nextMuted;
      final group = room['type'] == 'group';
      if (group) {
        final current = object(
          await widget.api.request(
            'GET',
            '/api/conversations/$id/notification-settings',
          ),
        );
        if (current['mentionNotifications'] is! bool) {
          throw ApiError(_t('ui.couldNotReadTheGroupS'));
        }
        // Muting normal messages does NOT mute explicit @mentions.
        mentionNotifications = current['mentionNotifications'] == true;
      }
      final result = object(
        await widget.api
            .request('PUT', '/api/conversations/$id/notification-settings', {
              'messageNotifications': muteMinutes != null || !nextMuted,
              'mentionNotifications': mentionNotifications,
              'muteMinutes': ?muteMinutes,
            }),
      );
      if (result['messageNotifications'] is! bool) {
        throw ApiError(_t('ui.theServerDoesNotSupportNotification'));
      }
      if (muteMinutes != null && result['messageNotifications'] == true) {
        throw ApiError(_t('ui.theServerDoesNotSupportTimed'));
      }
      final muted = (group || muteMinutes != null)
          ? result['messageNotifications'] != true
          : result['messageNotifications'] != true &&
                result['mentionNotifications'] != true;
      if (!mounted) return;
      _rebuild(() {
        for (final conversation in conversations) {
          if (conversation['id'] == id) {
            conversation['muted'] = muted;
          }
        }
        if (active?['id'] == id) active!['muted'] = muted;
      });
      _show(
        muted
            ? _t('ui.chatNotificationsAreOff')
            : _t('ui.chatNotificationsAreOn'),
      );
    } catch (error) {
      _show('${_t('ui.couldNotUpdateNotifications')}: $error');
    } finally {
      if (mounted) _rebuild(() => notificationBusy = false);
    }
  }

  Color _folderColor(Object? name) => switch (name) {
    'indigo' => const Color(0xFF4338CA),
    'green' => SovoHues.teal700,
    'orange' => SovoHues.orange700,
    'pink' => SovoHues.pink700,
    'slate' => const Color(0xFF475569),
    _ => const Color(0xFF2563EB),
  };

  Future<void> _moveConversationToFolder(Json room) async {
    try {
      final categories = objects(
        await widget.api.request('GET', '/api/conversation-categories'),
      );
      if (!mounted) return;
      final selected = await showChatChoiceSheet<int>(
        context,
        title: tr(context, 'folderMove.title'),
        confirmLabel: tr(context, 'folderMove.done'),
        createLabel: tr(context, 'folderMove.create'),
        options: [
          for (final category in [
            <String, dynamic>{
              'id': 0,
              'name': tr(context, 'folderMove.none'),
              'color': 'slate',
            },
            ...categories,
          ])
            ChatSheetChoice(
              value: (category['id'] as num).toInt(),
              label: category['name']?.toString() ?? '',
              leading: SovoIconTile(
                LucideIcons.folder,
                color: _folderColor(category['color']),
              ),
            ),
        ],
        selected: ((room['categoryId'] ?? 0) as num).toInt(),
        onCreate: () => unawaited(_manageFolders(createOnly: true)),
      );
      if (selected == null || !mounted) return;
      await widget.api.request(
        'PUT',
        '/api/conversations/${room['id']}/category',
        {'categoryId': selected == 0 ? null : selected},
      );
      if (!mounted) return;
      _rebuild(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['categoryId'] = selected == 0 ? null : selected;
          }
        }
        if (active?['id'] == room['id']) {
          active!['categoryId'] = selected == 0 ? null : selected;
        }
      });
      if (_railCategoryId != null) unawaited(_loadFolderPage());
      _show(_t('ui.chatFoldersUpdated'));
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotUpdateTheFolder')}: $error');
    }
  }

  Future<void> _setReadState(Json room, bool unread) async {
    try {
      await widget.api.request(
        'PUT',
        '/api/conversations/${room['id']}/read-state',
        {'unread': unread},
      );
      if (!mounted) return;
      _rebuild(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['manualUnread'] = unread;
            if (!unread) item['unreadCount'] = 0;
          }
        }
      });
      await _refresh();
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotUpdateTheReadStatus')}: $error');
    }
  }

  Future<void> _chooseMuteDuration(Json room) async {
    final minutes = await showChatChoiceSheet<int>(
      context,
      title: tr(
        context,
        'mute.title',
      ).replaceAll('{name}', room['name']?.toString() ?? ''),
      confirmLabel: tr(context, 'chat.options.mute'),
      selected: 1440,
      options: [
        for (final duration in [60, 240, 1440, 10080, 0])
          ChatSheetChoice(
            value: duration,
            label: tr(context, 'mute.for$duration'),
          ),
      ],
    );
    if (mounted && minutes != null) {
      await _toggleConversationNotifications(
        room,
        muteMinutes: minutes == 0 ? null : minutes,
      );
    }
  }

  Future<void> _openLockedChats() async {
    final hasPin = _chatLockStore.state.value.hasPin;
    final unlocked = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) =>
            ChatLockPinScreen(store: _chatLockStore, setupMode: !hasPin),
      ),
    );
    if (!mounted || unlocked != true) return;
    await _loadLockedRooms();
    if (!mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LockedChatsScreen(
          api: widget.api,
          store: _chatLockStore,
          conversations: conversations,
          onOpenRoom: _openRoom,
        ),
      ),
    );
  }

  /// Lists leave locked conversations out, so read the missing ones by id.
  Future<void> _loadLockedRooms() async {
    final known = conversations.map((room) => room['id']).toSet();
    final missing = _chatLockStore.state.value.lockedRoomIds.difference(known);
    final rows = await Future.wait([
      for (final id in missing)
        ChatRecords(widget.api)
            .conversation(id)
            .then<Json?>((room) => room, onError: (Object _) => null),
    ]);
    if (!mounted) return;
    final loaded = rows.whereType<Json>().toList();
    if (loaded.length < missing.length) _show(_t('groupAdmin.loadFailed'));
    if (loaded.isEmpty) return;
    _rebuild(() {
      final ids = conversations.map((room) => room['id']).toSet();
      conversations = [
        ...conversations,
        for (final room in loaded)
          if (!ids.contains(room['id'])) room,
      ]..sort(compareConversationRows);
    });
  }

  Future<void> _checkArchived() async {
    try {
      final rows = await ChatRecords(widget.api).archived(limit: 1);
      final any = rows.any((room) => room['archived'] == true);
      if (mounted && any != _hasArchived) _rebuild(() => _hasArchived = any);
    } catch (_) {
      // The entry keeps its last state until the next check.
    }
  }

  Future<void> _archiveRoom(Json room) async {
    try {
      await ChatRecords(widget.api).setArchived(room['id'], true);
    } catch (_) {
      if (mounted) _show(_t('chatx.archiveFailed'));
      return;
    }
    if (!mounted) return;
    if (active?['id'] == room['id']) _leaveOpenRoom();
    _rebuild(() {
      conversations = [
        for (final item in conversations)
          if (item['id'] != room['id']) item,
      ];
      _hasArchived = true;
    });
    _show(_t('chatx.archiveDone'));
  }

  Future<void> _openArchived() async {
    final room = await Navigator.of(context).push<Json>(
      MaterialPageRoute(builder: (_) => ArchivedChatsScreen(api: widget.api)),
    );
    if (!mounted) return;
    unawaited(_checkArchived());
    await _refresh();
    if (mounted && room != null) await _openRoom(room);
  }

  Future<void> _toggleRoomLock(Json room) async {
    final id = (room['id'] as num?)?.toInt();
    if (id == null) return;
    final locked = _chatLockStore.state.value.lockedRoomIds.contains(id);
    if (!locked && !_chatLockStore.state.value.hasPin) {
      final created = await Navigator.of(context).push<bool>(
        MaterialPageRoute(
          builder: (_) =>
              ChatLockPinScreen(store: _chatLockStore, setupMode: true),
        ),
      );
      if (!mounted || created != true) return;
    }
    try {
      await _chatLockStore.toggleRoomLock(id, !locked);
    } on ApiError catch (error) {
      if (!mounted) return;
      // The server ended the unlocked session: ask for the PIN and try again.
      if (error.status == 423) {
        final unlocked = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => ChatLockPinScreen(store: _chatLockStore),
          ),
        );
        if (!mounted || unlocked != true) return;
        try {
          return await _chatLockStore.toggleRoomLock(id, !locked);
        } on ApiError {
          if (!mounted) return;
        }
      }
      _show(_t('chatx.lockFailed'));
    }
  }

  List<Json> _selectedMessages() => messages
      .where(
        (m) =>
            m['deleted'] != true &&
            _selectedMessageIds.contains((m['id'] as num?)?.toInt()),
      )
      .toList();

  Future<void> _recallSelectedMessages() async {
    final picked = _selectedMessages();
    if (picked.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          _t('chat.recallMany').replaceFirst('{n}', '${picked.length}'),
        ),
        content: Text(_t('chat.recallManyHint')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(_t('chat.actions.recall')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    _rebuild(() => _selectedMessageIds.clear());
    for (final message in picked) {
      await _recall(message);
    }
  }

  Future<void> _copySelectedMessages() async {
    final lines = messages
        .where((m) {
          final id = (m['id'] as num?)?.toInt();
          return id != null && _selectedMessageIds.contains(id);
        })
        .map((m) => m['text']?.toString() ?? '')
        .where((text) => text.isNotEmpty)
        .join('\n');
    if (lines.isNotEmpty) {
      await Clipboard.setData(ClipboardData(text: lines));
      if (mounted) _show(tr(context, 'common.saved'));
    }
    if (mounted) _rebuild(() => _selectedMessageIds.clear());
  }

  /// Cards have a fixed English text on the server.
  String? _cardLabel(String? text) => switch (text) {
    'Contact card' => _t('chat.composerMenu.contact'),
    'Trip card' => _t('chatx.tripCard'),
    'Location' => _t('chatx.currentLocation'),
    'Live location' => _t('chatx.liveLocation'),
    _ => null,
  };

  String _messagePreview(String text) =>
      _cardLabel(text) ?? conversationMessagePreview(text);

  Future<void> _roomActions(Json room) async {
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    final roomId = (room['id'] as num?)?.toInt();
    final roomLocked =
        roomId != null &&
        _chatLockStore.state.value.lockedRoomIds.contains(roomId);
    final hasUnread =
        room['manualUnread'] == true ||
        ((room['unreadCount'] as num?) ?? 0) > 0;
    final raw = room['lastMessage']?.toString().trim() ?? '';
    final muted = room['muted'] == true;
    await showChatPeekDialog(
      context,
      api: widget.api,
      room: room,
      preview: raw.isNotEmpty
          ? _messagePreview(raw)
          : tr(context, 'inbox.start'),
      onOpen: () => _openRoom(room),
      actions: [
        (
          id: 'read',
          icon: hasUnread ? LucideIcons.checkCheck : LucideIcons.mail,
          label: tr(context, hasUnread ? 'peek.markRead' : 'peek.markUnread'),
          onTap: () => _setReadState(room, !hasUnread),
        ),
        (
          id: 'pin',
          icon: pinned ? LucideIcons.pinOff : LucideIcons.pin,
          label: tr(context, pinned ? 'peek.unpin' : 'peek.pin'),
          onTap: pinBusy ? null : () => _toggleConversationPin(room),
        ),
        (
          id: 'mute',
          icon: muted ? LucideIcons.bell : LucideIcons.bellOff,
          label: tr(
            context,
            muted ? 'chat.options.unmute' : 'chat.options.mute',
          ),
          onTap: notificationBusy
              ? null
              : muted
              ? () => _toggleConversationNotifications(room)
              : () => _chooseMuteDuration(room),
        ),
        (
          id: 'folder',
          icon: LucideIcons.folder,
          label: tr(context, 'folderMove.title'),
          onTap: () => _moveConversationToFolder(room),
        ),
        (
          id: 'lock',
          icon: roomLocked ? LucideIcons.lockOpen : LucideIcons.lock,
          label: tr(
            context,
            roomLocked ? 'chatLock.unlockRoom' : 'chatLock.lockRoom',
          ),
          onTap: () => _toggleRoomLock(room),
        ),
        (
          id: 'archive',
          icon: LucideIcons.archive,
          label: tr(context, 'chatx.archive'),
          onTap: () => _archiveRoom(room),
        ),
        (
          id: 'clear',
          icon: LucideIcons.trash2,
          label: tr(context, 'peek.clearHistory'),
          onTap: () => _clearConversationHistory(room),
        ),
      ],
    );
  }
}

part of '../../../../chat_screen.dart';

/// Saved messages, message actions, scrolling and folders.
extension _ChatInboxActions on _ChatScreenState {
  Future<void> _savedMessages() async {
    final source = await Navigator.of(context).push<SavedSource>(
      MaterialPageRoute(builder: (_) => SavedMessagesScreen(api: widget.api)),
    );
    if (!mounted || source == null) return;
    var room = conversations
        .where((item) => item['id'] == source.conversationId)
        .firstOrNull;
    try {
      room ??= await ChatRecords(
        widget.api,
      ).conversation(source.conversationId);
    } catch (_) {
      if (mounted) _show(_t('groupAdmin.loadFailed'));
      return;
    }
    if (!mounted) return;
    if (room == null) return _show(_t('chatx.sourceGone'));
    await _openRoom(room);
    if (mounted && active?['id'] == source.conversationId) {
      await _jumpToMessage({'id': source.messageId});
    }
  }

  Widget _savedRow() => ListTile(
    key: const ValueKey('saved-messages'),
    onTap: _savedMessages,
    contentPadding: const EdgeInsets.symmetric(horizontal: 16),
    dense: true,
    leading: CircleAvatar(
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: const AppIcon(LucideIcons.bookmark),
    ),
    title: Text(
      tr(context, 'chat.savedTitle'),
      style: const TextStyle(
        fontSize: SocoTokens.subtitle,
        fontWeight: FontWeight.w600,
      ),
    ),
    subtitle: Text(
      tr(context, 'chatx.savedPrivate'),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
    ),
  );

  Future<void> _openMessageActions(
    Json message,
    Widget preview,
    Offset position,
  ) async {
    final roomId = active?['id'];
    final channelId = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
    final structured = isStructuredMessage(message);
    final sticker =
        message['kind'] == 'sticker' || message['kind'] == 'sticker_vi';
    final action = await showMessageContextMenu(
      context,
      preview: preview,
      position: position,
      mine: message['senderId'] == api.user['id'],
      canCopy:
          !structured &&
          !sticker &&
          (message['text']?.toString().isNotEmpty ?? false),
      // The server would forward only the fixed text of a card.
      canForward: !structured,
      canReport: message['senderId'] != api.user['id'] && !api.isDemo,
      isPinned: _isMessagePinned(message),
      canInteract: !conversationBlocked,
      canSave:
          message['deleted'] != true &&
          message['expiresAt'] == null &&
          !const {'contact_card', 'trip_card'}.contains(message['kind']) &&
          ((message['text']?.toString().trim().isNotEmpty ?? false) ||
              objects(message['attachments']).isNotEmpty),
      translationAction: !_canTranslateMessage(message)
          ? null
          : _showsTranslation(message)
          ? 'original'
          : _hasDistinctTranslation(message)
          ? 'translation'
          : 'translate',
      selectedReaction: _visibleReactions(
        message,
      ).where((row) => row['mine'] == true).firstOrNull?['emoji']?.toString(),
    );
    if (!mounted ||
        !identical(api, widget.api) ||
        api.generation != epoch ||
        active?['id'] != roomId ||
        selectedChannelId != channelId ||
        action == null) {
      return;
    }
    final latest = [
      ...messages,
      ...?serverSearchResults,
    ].where((row) => row['id'] == message['id']).firstOrNull;
    if (latest == null || latest['deleted'] == true) return;
    // Everything else is a reaction; the server rejects these when blocked.
    if (conversationBlocked &&
        !const {
          'copy',
          'save',
          'forward',
          'translate',
          'edit',
          'recall',
          'select',
          'report',
        }.contains(action)) {
      return;
    }
    if (action == 'reply') {
      _rebuild(() => replyingTo = latest);
      _saveDraftSoon();
    } else if (action == 'copy') {
      final copied = tr(context, 'chat.actions.copied');
      await Clipboard.setData(ClipboardData(text: latest['text'].toString()));
      if (mounted && identical(api, widget.api) && api.generation == epoch) {
        _show(copied);
      }
    } else if (action == 'save') {
      try {
        await ChatRecords(api).saveMessage(latest['id'] as Object);
        if (mounted) _show(tr(context, 'common.saved'));
      } catch (_) {
        if (mounted) _show(tr(context, 'chatx.saveFailed'));
      }
    } else if (action == 'report') {
      final sent = await showReportSheet(
        context,
        title: tr(context, 'chatx.reportMessage'),
        send: (reason, details) => ChatRecords(
          api,
        ).reportMessage(latest['id'] as Object, reason, details),
      );
      if (sent && mounted) _show(tr(context, 'friend.reportSent'));
    } else if (action == 'select') {
      _rebuild(() => _selectedMessageIds.add((latest['id'] as num).toInt()));
    } else if (action == 'forward') {
      await _forwardMessage(latest);
    } else if (action == 'pin') {
      await _toggleMessagePin(latest);
    } else if (action == 'translate') {
      _toggleMessageTranslation(latest);
    } else if (action == 'edit') {
      if (latest['senderId'] == api.user['id']) await _edit(latest);
    } else if (action == 'recall') {
      if (latest['senderId'] == api.user['id']) await _recall(latest);
    } else if (!RegExp(r'^[a-z_-]+$').hasMatch(action)) {
      // Only emoji reach here; an unknown action word is never sent as one.
      unawaited(_react(latest, action));
    }
  }

  void _toggleMessageTranslation(Json message) {
    if (!_canTranslateMessage(message)) return;
    final id = (message['id'] as num).toInt();
    if (_showsTranslation(message)) {
      _rebuild(() => _originalMessageIds.add(id));
    } else if (_hasDistinctTranslation(message)) {
      _rebuild(() {
        _manualTranslationIds.add(id);
        _originalMessageIds.remove(id);
      });
    } else {
      unawaited(_translate(message));
    }
  }

  Future<void> _newChat() async {
    final room = await Navigator.of(context).push<Json>(
      MaterialPageRoute(
        builder: (_) =>
            NewChatScreen(api: widget.api, onScanQr: widget.onScanQr),
      ),
    );
    if (!mounted || room == null) return;
    await _refresh();
    if (!mounted) return;
    if (room['type'] == 'group') {
      await _openRoom(room);
    } else {
      await _loadMessages(room);
    }
  }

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
    final jumpRevision = _pinJumpRevision;
    final channel = selectedChannelId;
    final before = messages.first['id'];
    _rebuild(() => olderLoading = true);
    try {
      final data = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/${room['id']}/messages?target=${Uri.encodeQueryComponent(targetLanguage)}&channelId=$channel&limit=80&before=$before',
        ),
      );
      if (!mounted ||
          generation != messageLoadGeneration ||
          jumpRevision != _pinJumpRevision) {
        return;
      }
      final byId = {
        for (final item in [...data, ...messages]) item['id']: item,
      };
      _rebuild(() {
        messages = byId.values.toList()
          ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        hasOlderMessages =
            data.length == 80 &&
            data.any((item) => (item['id'] as num) < (before as num));
      });
    } catch (_) {
      if (mounted && generation == messageLoadGeneration) {
        _show(_t('ui.couldNotLoadOlderMessages'));
      }
    } finally {
      if (mounted && generation == messageLoadGeneration) {
        _rebuild(() => olderLoading = false);
      }
    }
  }

  Future<void> _loadMessageGap() async {
    final before = messageGapBefore;
    final room = active;
    if (before == null || room == null || gapLoading) return;
    final generation = messageLoadGeneration;
    final jumpRevision = _pinJumpRevision;
    final channel = selectedChannelId;
    _rebuild(() => gapLoading = true);
    try {
      final data = objects(
        await widget.api.request(
          'GET',
          '/api/conversations/${room['id']}/messages?target=${Uri.encodeQueryComponent(targetLanguage)}&channelId=$channel&limit=80&before=$before',
        ),
      );
      if (!mounted ||
          generation != messageLoadGeneration ||
          jumpRevision != _pinJumpRevision) {
        return;
      }
      final lower = messages.where((m) => (m['id'] as num) < before).lastOrNull;
      final next = data.firstOrNull?['id'] as num?;
      final byId = {
        for (final m in [...data, ...messages]) m['id']: m,
      };
      _rebuild(() {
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
        _show(_t('ui.couldNotLoadTheMessagesIn'));
      }
    } finally {
      if (mounted && generation == messageLoadGeneration) {
        _rebuild(() => gapLoading = false);
      }
    }
  }

  void _show(String text) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
  }

  Widget _inboxBadge(
    int unread,
    bool muted, {
    Key? key,
    bool compact = false,
    bool folderBadge = false,
    bool railBadge = false,
  }) => Container(
    key: key,
    constraints: BoxConstraints(
      minWidth: compact ? 18 : 20,
      minHeight: compact ? 18 : 20,
    ),
    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    alignment: Alignment.center,
    decoration: BoxDecoration(
      color: muted && !folderBadge
          ? (railBadge ? SovoHues.badgeMuted : SovoHues.inkMuted)
          : context.sovo.primary,
      border: railBadge
          ? Border.all(color: SovoHues.badgeRing, width: 1.5)
          : null,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Text(
      unread == 0
          ? '•'
          : railBadge && unread > 99
          ? '99+'
          : compact && unread > 999
          ? '999+'
          : '$unread',
      maxLines: 1,
      style: TextStyle(
        color: !folderBadge && railBadge && muted
            ? SovoHues.navy
            : Colors.white,
        fontSize: compact ? 11 : 13,
        fontWeight: FontWeight.w600,
        height: 1.15,
      ),
    ),
  );

  Future<void> _refreshFolders() async {
    final revision = ++_folderRevision;
    final api = widget.api;
    try {
      final data = objects(
        await api.request('GET', '/api/conversation-categories'),
      );
      if (!mounted ||
          !identical(api, widget.api) ||
          revision != _folderRevision) {
        return;
      }
      _rebuild(() {
        _folderCategories = data;
        if ((_railCategoryId ?? 0) > 0 &&
            !data.any((c) => c['id'] == _railCategoryId)) {
          _railCategoryId = null;

          _folderIds = null;
          _folderPageRevision++;
          _folderLoading = false;
          _folderError = '';
        }
      });
    } catch (_) {
      /* Preserve last successful folders during a network outage. */
    }
  }

  Future<void> _loadFolderPage({bool more = false}) async {
    final category = _railCategoryId;
    if (category == null || (more && (_folderLoading || !_folderHasMore))) {
      return;
    }
    final revision = ++_folderPageRevision;
    final api = widget.api;
    final offset = more ? _folderOffset : 0;
    _rebuild(() {
      _folderLoading = true;
      _folderError = '';
    });
    try {
      final page = objects(
        await api.request(
          'GET',
          '/api/conversations?limit=25&category=$category&offset=$offset',
        ),
      );
      if (!mounted ||
          !identical(api, widget.api) ||
          revision != _folderPageRevision ||
          category != _railCategoryId) {
        return;
      }
      _rebuild(() {
        _folderOffset = offset + page.length;
        _folderHasMore = page.length == 25;
        _folderIds = {
          ...(more ? _folderIds ?? <dynamic>{} : <dynamic>{}),
          ...page.map((room) => room['id']),
        };
        final updated = {for (final room in page) room['id']: room};
        conversations = [
          for (final room in conversations) updated.remove(room['id']) ?? room,
          ...updated.values,
        ]..sort(compareConversationRows);
      });
    } catch (error) {
      if (mounted && revision == _folderPageRevision) {
        _rebuild(
          () => _folderError = '${_t('ui.couldNotLoadFolders')}: $error',
        );
      }
    } finally {
      if (mounted && revision == _folderPageRevision) {
        _rebuild(() => _folderLoading = false);
      }
    }
  }

  void _selectFolder(ChatListFilter filter, {int? category}) {
    if (roomFilter == filter && _railCategoryId == category) return;
    widget.onSearchScopeChanged?.call();
    _rebuild(() {
      roomFilter = filter;
      _railCategoryId = category;

      _folderPageRevision++;
      _folderIds = null;
      _folderOffset = 0;
      _folderLoading = false;
      _folderHasMore = false;
      _folderError = '';
    });
    if (avatarScrollController.hasClients) avatarScrollController.jumpTo(0);
    if (category != null) unawaited(_loadFolderPage());
  }

  Future<void> _refreshFolderInbox() async {
    await _refresh();
    await _refreshFolders();
    if (mounted && _railCategoryId != null) await _loadFolderPage();
  }

  Future<void> _manageFolders({bool createOnly = false}) async {
    await _refreshFolders();
    if (!mounted) return;
    final choice = createOnly
        ? -1
        : await showChatChoiceSheet<int>(
            context,
            title: _t('folders.title'),
            options: [
              ChatSheetChoice(
                value: -1,
                label: _t('ui.createFolder'),
                leading: SovoIconTile(
                  LucideIcons.plus,
                  color: Color(0xFF2563EB),
                ),
              ),
              for (final category in _folderCategories)
                ChatSheetChoice(
                  value: (category['id'] as num).toInt(),
                  label: category['name'].toString(),
                  leading: SovoIconTile(
                    LucideIcons.folder,
                    color: _folderColor(category['color']),
                  ),
                ),
            ],
          );
    if (!mounted || choice == null) return;
    final category = _folderCategories
        .where((c) => c['id'] == choice)
        .firstOrNull;
    var name = category?['name']?.toString() ?? '';
    final result = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          category == null ? _t('ui.createFolder') : _t('ui.editFolder'),
        ),
        content: TextFormField(
          initialValue: name,
          onChanged: (value) => name = value,
          maxLength: 40,
          autofocus: true,
          decoration: InputDecoration(labelText: _t('ui.folderName')),
        ),
        actions: [
          if (category != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: Text(_t('ui.delete')),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t('common.cancel')),
          ),
          TextButton(
            onPressed: () {
              if (name.trim().isNotEmpty) {
                Navigator.pop(context, 'save');
              }
            },
            child: Text(_t('friend.save')),
          ),
        ],
      ),
    );
    name = name.trim();
    if (!mounted || result == null) return;
    try {
      if (result == 'delete') {
        final confirmed = await showDialog<bool>(
          context: context,
          builder: (context) => AlertDialog(
            title: Text(_t('ui.deleteFolder')),
            content: Text(_t('ui.theChatsAreKept')),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: Text(_t('common.cancel')),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: Text(_t('ui.delete')),
              ),
            ],
          ),
        );
        if (!mounted || confirmed != true) return;
        await widget.api.request(
          'DELETE',
          '/api/conversation-categories/$choice',
        );
      } else {
        await widget.api.request(
          category == null ? 'POST' : 'PUT',
          category == null
              ? '/api/conversation-categories'
              : '/api/conversation-categories/$choice',
          {'name': name, 'color': category?['color'] ?? 'blue'},
        );
      }
      await _refreshFolderInbox();
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotUpdateTheFolder')}: $error');
    }
  }

  List<({ChatListFilter filter, int? category, String name})> get _folderTabs =>
      [
        (
          filter: ChatListFilter.all,
          category: null,
          name: tr(context, 'inbox.all'),
        ),
        (
          filter: ChatListFilter.unread,
          category: null,
          name: _t('noti.unread'),
        ),
        (
          filter: ChatListFilter.groups,
          category: null,
          name: _t('callHistory.group'),
        ),
        for (final category in _folderCategories)
          (
            filter: ChatListFilter.all,
            category: (category['id'] as num).toInt(),
            name: category['name'].toString(),
          ),
      ];

  int _folderIndex(
    List<({ChatListFilter filter, int? category, String name})> tabs,
  ) => tabs.indexWhere(
    (tab) => tab.filter == roomFilter && tab.category == _railCategoryId,
  );

  void _swipeFolder(double velocity) {
    if (_showTopicPickerHeader) return;
    final tabs = _folderTabs;
    MobileSubtabBar.selectAdjacent(
      index: _folderIndex(tabs),
      count: tabs.length,
      velocity: velocity,
      onSelected: (index) =>
          _selectFolder(tabs[index].filter, category: tabs[index].category),
    );
  }

  Widget _mobileFolderTabs() {
    final tabs = _folderTabs;
    final badges = <int, Widget>{};
    for (var i = 0; i < tabs.length; i++) {
      final tab = tabs[i];
      final count = tab.category == null && tab.filter == ChatListFilter.all
          ? _inboxUnread
          : filterConversations(conversations, filter: tab.filter)
                .where(
                  (room) =>
                      (tab.category == null ||
                          ((room['categoryId'] as num?)?.toInt() ?? 0) ==
                              tab.category) &&
                      (((room['unreadCount'] as num?)?.toInt() ?? 0) > 0 ||
                          room['manualUnread'] == true),
                )
                .length;
      if (count > 0) {
        badges[i] = _inboxBadge(count, false, compact: true, folderBadge: true);
      }
    }
    return MobileSubtabBar(
      labels: [for (final tab in tabs) tab.name],
      tabKeys: [
        for (final tab in tabs)
          ValueKey('chat-folder-${tab.category ?? tab.filter.name}'),
      ],
      selectedIndex: _folderIndex(tabs),
      onSelected: (index) =>
          _selectFolder(tabs[index].filter, category: tabs[index].category),
      badges: badges,
      longPressActions: {
        for (var i = 0; i < tabs.length; i++)
          if (tabs[i].category != null) i: _manageFolders,
      },
    );
  }
}

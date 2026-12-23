part of '../../../../chat_screen.dart';

/// Saved messages, message actions, folders and channels.
extension _ChatInboxActions on _ChatScreenState {
  Future<void> _savedMessages() async {
    if (!_notesReady) await _readNotes();
    if (!mounted || !_notesReady) return;
    final input = GlobalKey<FormFieldState<String>>();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, update) => Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(sheet).bottom,
          ),
          child: SafeArea(
            child: FractionallySizedBox(
              heightFactor: .82,
              child: Column(
                children: [
                  ListTile(
                    title: Text(tr(sheet, 'chat.savedTitle')),
                    trailing: CloseButton(
                      onPressed: () => Navigator.pop(sheet),
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: _notes.length,
                      itemBuilder: (_, i) => ListTile(
                        title: SelectableText(_notes[i]),
                        trailing: IconButton(
                          tooltip: tr(sheet, 'chat.removeNote'),
                          icon: const AppIcon(LucideIcons.trash2),
                          onPressed: () async {
                            if (await _writeNotes([..._notes]..removeAt(i)) &&
                                sheet.mounted) {
                              update(() {});
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: TextFormField(
                      key: input,
                      maxLines: 2,
                      minLines: 1,
                      decoration: InputDecoration(
                        hintText: tr(sheet, 'chat.localNote'),
                        suffixIcon: IconButton(
                          key: const ValueKey('saved-add'),
                          tooltip: tr(sheet, 'chat.saveText'),
                          icon: const AppIcon(LucideIcons.plus),
                          onPressed: () async {
                            final value =
                                input.currentState?.value?.trim() ?? '';
                            if (value.isNotEmpty &&
                                await _writeNotes([value, ..._notes]) &&
                                sheet.mounted) {
                              if (input.currentState?.value?.trim() == value) {
                                input.currentState?.reset();
                              }
                              update(() {});
                            }
                          },
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _savedRow() => ListTile(
    key: const ValueKey('saved-messages'),
    onTap: _savedMessages,
    contentPadding: const EdgeInsets.symmetric(horizontal: 24),
    dense: true,
    leading: CircleAvatar(
      backgroundColor: Theme.of(context).colorScheme.primaryContainer,
      child: const AppIcon(LucideIcons.bookmark),
    ),
    title: Text(
      tr(context, 'chat.savedTitle'),
      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
    ),
    subtitle: Text(
      _notes.isEmpty ? tr(context, 'chat.localNote') : _notes.first,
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
    final action = await showMessageContextMenu(
      context,
      preview: preview,
      position: position,
      mine: message['senderId'] == api.user['id'],
      canCopy: message['text']?.toString().isNotEmpty ?? false,
      isPinned: _isMessagePinned(message),
      canInteract: !conversationBlocked,
      canSave:
          _notesReady &&
          message['deleted'] != true &&
          message['expiresAt'] == null &&
          (message['text']?.toString().trim().isNotEmpty ?? false),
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
        }.contains(action)) {
      return;
    }
    if (action == 'reply') {
      _setState(() => replyingTo = latest);
      _saveDraftSoon();
    } else if (action == 'copy') {
      final copied = tr(context, 'chat.actions.copied');
      await Clipboard.setData(ClipboardData(text: latest['text'].toString()));
      if (mounted && identical(api, widget.api) && api.generation == epoch) {
        _show(copied);
      }
    } else if (action == 'save') {
      if (await _writeNotes([latest['text'].toString(), ..._notes]) &&
          mounted) {
        _show(tr(context, 'common.saved'));
      }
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
    } else {
      unawaited(_react(latest, action));
    }
  }

  void _toggleMessageTranslation(Json message) {
    if (!_canTranslateMessage(message)) return;
    final id = (message['id'] as num).toInt();
    if (_showsTranslation(message)) {
      _setState(() => _originalMessageIds.add(id));
    } else if (_hasDistinctTranslation(message)) {
      _setState(() {
        _manualTranslationIds.add(id);
        _originalMessageIds.remove(id);
      });
    } else {
      unawaited(_translate(message));
    }
  }

  Future<void> _newDirect() async {
    final controller = TextEditingController();
    final username = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Tạo chat riêng'),
        content: TextField(
          controller: controller,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'Username',
            prefixText: '@',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text.trim()),
            child: const Text('Tạo'),
          ),
        ],
      ),
    );
    controller.dispose();
    if (username == null || username.isEmpty) return;
    try {
      final room = object(
        await widget.api.request('POST', '/api/conversations/direct', {
          'username': username.replaceFirst('@', ''),
        }),
      );
      await _refresh();
      await _loadMessages(room);
    } catch (value) {
      _show(value.toString());
    }
  }

  Future<void> _newChat() async {
    final type = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.person_outline_rounded),
              title: const Text('Chat riêng'),
              subtitle: const Text('Nhắn tin trực tiếp bằng username'),
              onTap: () => Navigator.pop(context, 'direct'),
            ),
            ListTile(
              leading: const Icon(Icons.group_add_outlined),
              title: const Text('Tạo nhóm'),
              subtitle: const Text('Chọn bạn bè và bắt đầu trò chuyện nhóm'),
              onTap: () => Navigator.pop(context, 'group'),
            ),
          ],
        ),
      ),
    );
    if (!mounted || type == null) return;
    if (type == 'direct') {
      await _newDirect();
      return;
    }
    final room = await showCreateGroupDialog(context, widget.api);
    if (!mounted || room == null) return;
    await _refresh();
    await _openRoom(room);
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
    _setState(() => olderLoading = true);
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
      _setState(() {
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
        _setState(() => olderLoading = false);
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
    _setState(() => gapLoading = true);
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
      _setState(() {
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
        _setState(() => gapLoading = false);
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
      color: folderBadge
          ? context.sovo.accent
          : muted
          ? (railBadge || context.sovo.isDark
                ? context.sovo.line
                : context.sovo.text2)
          : context.sovo.primary,
      border: railBadge ? Border.all(color: context.sovo.bg, width: 1.5) : null,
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
        color: !folderBadge && muted && (railBadge || context.sovo.isDark)
            ? context.sovo.text
            : context.sovo.onPrimary,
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
      _setState(() {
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
    _setState(() {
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
      _setState(() {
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
        _setState(() => _folderError = 'Không tải được thư mục: $error');
      }
    } finally {
      if (mounted && revision == _folderPageRevision) {
        _setState(() => _folderLoading = false);
      }
    }
  }

  void _selectFolder(ChatListFilter filter, {int? category}) {
    if (roomFilter == filter && _railCategoryId == category) return;
    widget.onSearchScopeChanged?.call();
    _setState(() {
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
            title: 'Thư mục hội thoại',
            options: [
              ChatSheetChoice(
                value: -1,
                label: 'Tạo thư mục',
                leading: Icon(Icons.add_rounded, color: context.sovo.accent),
              ),
              for (final category in _folderCategories)
                ChatSheetChoice(
                  value: (category['id'] as num).toInt(),
                  label: category['name'].toString(),
                  leading: Icon(
                    Icons.folder_outlined,
                    color: context.sovo.accent,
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
        title: Text(category == null ? 'Tạo thư mục' : 'Sửa thư mục'),
        content: TextFormField(
          initialValue: name,
          onChanged: (value) => name = value,
          maxLength: 40,
          autofocus: true,
          decoration: const InputDecoration(labelText: 'Tên thư mục'),
        ),
        actions: [
          if (category != null)
            TextButton(
              onPressed: () => Navigator.pop(context, 'delete'),
              child: const Text('Xóa'),
            ),
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () {
              if (name.trim().isNotEmpty) {
                Navigator.pop(context, 'save');
              }
            },
            child: const Text('Lưu'),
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
            title: const Text('Xóa thư mục?'),
            content: const Text('Các hội thoại vẫn được giữ lại.'),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Hủy'),
              ),
              TextButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Xóa'),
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
      if (mounted) _show('Không cập nhật được thư mục: $error');
    }
  }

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

  Future<void> _reloadGroupChannels(int roomId) async {
    final epoch = widget.api.generation;
    final navigation = railNavigationGeneration;
    final data = await _requestChannels(roomId);
    if (!mounted ||
        (pickerGroup?['id'] != roomId && active?['id'] != roomId) ||
        epoch != widget.api.generation ||
        navigation != railNavigationGeneration) {
      return;
    }
    final topicRows = data
        .where((item) => (item['id'] as num?)?.toInt() != 0)
        .toList();
    final hasTopics = topicRows.isNotEmpty;
    final room = (active?['id'] == roomId ? active : pickerGroup)!;
    final topicNames = topicRows
        .map((item) => item['name'].toString())
        .toList();
    final updated = <String, dynamic>{
      ...room,
      'hasTopics': hasTopics,
      'topicNames': topicNames,
    };
    if (data.isNotEmpty && data.every((item) => item['unreadCount'] is num)) {
      updated['unreadCount'] = data.fold<int>(
        0,
        (sum, item) => sum + (item['unreadCount'] as num).toInt(),
      );
    }
    final selectedRemoved =
        active?['id'] == roomId &&
        selectedChannelId != 0 &&
        !topicRows.any((item) => item['id'] == selectedChannelId);
    final hadPicker = pickerGroup?['id'] == roomId;
    _setState(() {
      generalChannel = hasTopics
          ? data.where((item) => (item['id'] as num?)?.toInt() == 0).firstOrNull
          : null;
      channels = topicRows;
      conversations = conversations
          .map(
            (item) => item['id'] == roomId
                ? {
                    ...item,
                    'hasTopics': hasTopics,
                    'topicNames': topicNames,
                    if (updated.containsKey('unreadCount'))
                      'unreadCount': updated['unreadCount'],
                  }
                : item,
          )
          .toList();
      pickerGroup = hasTopics ? updated : null;
      if (active?['id'] == roomId) active = updated;
    });
    if (!hasTopics || !hadPicker) {
      railExpandedTarget = !hasTopics;
      railSplitController.value = hasTopics ? 0 : 1;
    }
    if (selectedRemoved && mounted && active?['id'] == roomId) {
      await _loadMessages(updated, channelId: 0);
    }
  }

  Future<void> _editChannelField(Json room, Json channel, String field) async {
    final channelId = (channel['id'] as num?)?.toInt();
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null || channelId == null || channelId == 0) return;
    final name = field == 'name';
    final controller = TextEditingController(
      text: channel[field]?.toString() ?? '',
    );
    final route = DialogRoute<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(name ? 'Đổi tên kênh' : 'Sửa chủ đề kênh'),
        content: TextField(
          controller: controller,
          autofocus: true,
          maxLength: name ? 80 : 500,
          decoration: InputDecoration(
            labelText: name ? 'Tên kênh' : 'Chủ đề kênh',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () =>
                Navigator.pop(dialogContext, controller.text.trim()),
            child: const Text('Lưu'),
          ),
        ],
      ),
    );
    final value = await Navigator.of(context, rootNavigator: true).push(route);
    await route.completed;
    controller.dispose();
    if (value == null ||
        (name && value.isEmpty) ||
        value == channel[field]?.toString()) {
      return;
    }
    try {
      await widget.api
          .request('PATCH', '/api/conversations/$roomId/channels/$channelId', {
            'name': name ? value : channel['name'],
            'description': name ? channel['description'] ?? '' : value,
          });
      await _reloadGroupChannels(roomId);
      _show(name ? 'Đã đổi tên kênh.' : 'Đã sửa chủ đề kênh.');
    } catch (error) {
      _show('Không cập nhật được kênh: $error');
    }
  }

  Future<void> _toggleChannelNotifications(Json room, Json channel) async {
    final roomId = (room['id'] as num?)?.toInt();
    final channelId = (channel['id'] as num?)?.toInt();
    if (roomId == null || channelId == null) return;
    try {
      final current = object(
        await widget.api.request(
          'GET',
          '/api/conversations/$roomId/channels/$channelId/notifications',
        ),
      );
      if (current['muted'] is! bool) {
        throw const ApiError('Không đọc được trạng thái thông báo kênh.');
      }
      final muted = current['muted'] != true;
      await widget.api.request(
        'PUT',
        '/api/conversations/$roomId/channels/$channelId/notifications',
        {'muted': muted},
      );
      await _reloadGroupChannels(roomId);
      _show(muted ? 'Đã tắt thông báo kênh.' : 'Đã bật thông báo kênh.');
    } catch (error) {
      _show('Không cập nhật được thông báo kênh: $error');
    }
  }

  Future<void> _deleteChannel(Json room, Json channel) async {
    final roomId = (room['id'] as num?)?.toInt();
    final channelId = (channel['id'] as num?)?.toInt();
    if (roomId == null || channelId == null || channelId == 0) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa kênh?'),
        content: Text(
          'Xóa kênh "${channel['name']}"? Thành viên sẽ không còn thấy kênh này.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Xóa kênh', style: TextStyle(color: Colors.red)),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await widget.api.request(
        'DELETE',
        '/api/conversations/$roomId/channels/$channelId',
      );
      if (!mounted) return;
      _invalidateChannelWarm();
      _closeConversation();
      _setState(() => selectedChannelId = 0);
      await _reloadGroupChannels(roomId);
      _show('Đã xóa kênh.');
    } catch (error) {
      _show('Không xóa được kênh: $error');
    }
  }

  bool _isGroupSurface(int roomId) =>
      active?['id'] == roomId ||
      (active == null && pickerGroup?['id'] == roomId);

  Future<void> _loadTopicPermission(Json room) async {
    final id = (room['id'] as num?)?.toInt();
    final epoch = widget.api.generation;
    if (id == null ||
        (_topicPermissionRoom == id && _topicPermissionEpoch == epoch)) {
      return;
    }
    _topicPermissionRoom = id;
    _topicPermissionEpoch = epoch;
    _canCreateTopic = false;
    try {
      final members = objects(
        await widget.api.request('GET', '/api/conversations/$id/members'),
      );
      if (!mounted ||
          _topicPermissionRoom != id ||
          epoch != widget.api.generation) {
        return;
      }
      _setState(() {
        _canCreateTopic = members.any(
          (member) =>
              member['id'] == widget.api.user['id'] &&
              member['role'] == 'owner',
        );
      });
    } catch (_) {
      // Do not expose creation controls when ownership cannot be confirmed.
    }
  }

  void _leaveTopicPicker() {
    _cancelGroupSwitch();
    railNavigationGeneration++;
    _topicSearchFocus.unfocus();
    _setState(() {
      pickerGroup = null;
      channels = [];
      generalChannel = null;
      channelsLoading = false;
      _topicSearchOpen = false;
      channelSearchController.clear();
    });
    railExpandedTarget = true;
    railSplitController.value = 1;
  }
}

part of '../../../../chat_screen.dart';

/// Topic header and the conversation sheets opened from the top bar.
extension _ChatTopBar on _ChatScreenState {
  Widget _topicGroupHeader(Json room) {
    final canCreate =
        _topicPermissionRoom == room['id'] &&
        _topicPermissionEpoch == widget.api.generation &&
        _canCreateTopic;
    return Material(
      color: context.sovo.surface,
      child: Container(
        constraints: const BoxConstraints(minHeight: 55),
        decoration: BoxDecoration(
          border: Border(bottom: BorderSide(color: context.sovo.line)),
        ),
        padding: const EdgeInsets.symmetric(horizontal: 6),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('topic-group-back'),
              tooltip: tr(context, 'inbox.topicBack'),
              style: IconButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: context.sovo.text,
              ),
              onPressed: () {
                if (_topicSearchOpen) {
                  _topicSearchFocus.unfocus();
                  _setState(() {
                    _topicSearchOpen = false;
                    channelSearchController.clear();
                  });
                } else {
                  _leaveTopicPicker();
                }
              },
              icon: const Icon(Icons.arrow_back_rounded, size: 23),
            ),
            if (_topicSearchOpen)
              Expanded(
                child: MobileHeaderSearchField(
                  inputKey: const ValueKey('mobile-channel-search'),
                  controller: channelSearchController,
                  focusNode: _topicSearchFocus,
                  onChanged: (_) => _setState(() {}),
                ),
              )
            else ...[
              ConversationAvatarView(
                room: room,
                size: 40,
                fetchProfileImage: !widget.api.isDemo,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: InkWell(
                  onTap: () => _openGroupSettings(room),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room['name']?.toString() ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                          color: context.sovo.text,
                        ),
                      ),
                      Text(
                        "${room['memberCount'] ?? 0} ${tr(context, 'inbox.topicMembers')}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          fontSize: 13,
                          color: context.sovo.text2,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              MobileSearchAction(
                key: const ValueKey('channel-search-open'),
                onPressed: () {
                  _setState(() => _topicSearchOpen = true);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _topicSearchOpen) {
                      _topicSearchFocus.requestFocus();
                    }
                  });
                },
              ),
              MobileHeaderMenu(
                key: const ValueKey('topic-group-menu'),
                tooltip: tr(context, 'inbox.topicMenu'),
                title: tr(context, 'inbox.topicMenu'),
                onSelected: (action) {
                  if (action == 'general') _openChannel(0);
                  if (action == 'create' && canCreate) {
                    _createGroupChannel(room);
                  }
                  if (action == 'settings') _openGroupSettings(room);
                },
                items: [
                  MobileHeaderMenuItem(
                    'general',
                    tr(context, 'inbox.topicOpenGeneral'),
                    Icons.forum_outlined,
                  ),
                  if (canCreate)
                    MobileHeaderMenuItem(
                      'create',
                      tr(context, 'inbox.topicCreate'),
                      Icons.add_rounded,
                    ),
                  MobileHeaderMenuItem(
                    'settings',
                    tr(context, 'inbox.topicSettings'),
                    Icons.settings_outlined,
                  ),
                ],
              ),
            ],
            if (_topicSearchOpen)
              IconButton(
                key: const ValueKey('channel-search-close'),
                tooltip: tr(context, 'common.close'),
                style: IconButton.styleFrom(
                  backgroundColor: Colors.transparent,
                ),
                onPressed: () {
                  _topicSearchFocus.unfocus();
                  _setState(() {
                    _topicSearchOpen = false;
                    channelSearchController.clear();
                  });
                },
                icon: const Icon(Icons.close_rounded),
              ),
          ],
        ),
      ),
    );
  }

  Future<void> _createGroupChannel(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null) return;
    var name = '';
    var topic = '';
    final details = await showDialog<Map<String, String>>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Tạo kênh hội thoại'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('channel-create-name'),
              onChanged: (value) => name = value,
              autofocus: true,
              maxLength: 80,
              decoration: const InputDecoration(labelText: 'Tên kênh'),
            ),
            TextField(
              key: const ValueKey('channel-create-topic'),
              onChanged: (value) => topic = value,
              maxLength: 500,
              decoration: const InputDecoration(labelText: 'Chủ đề kênh'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () {
              if (name.trim().isEmpty) return;
              Navigator.pop(dialogContext, {
                'name': name.trim(),
                'description': topic.trim(),
              });
            },
            child: const Text('Tạo kênh'),
          ),
        ],
      ),
    );
    if (details == null || !mounted || !_isGroupSurface(roomId)) return;
    try {
      final created = object(
        await widget.api.request(
          'POST',
          '/api/conversations/$roomId/channels',
          details,
        ),
      );
      final id = (created['id'] as num?)?.toInt();
      _invalidateChannelWarm();
      await _reloadGroupChannels(roomId);
      if (!mounted || !_isGroupSurface(roomId)) return;
      if (id != null) {
        await _loadMessages({
          ...room,
          ...?(active ?? pickerGroup),
          'hasTopics': true,
        }, channelId: id);
      }
      _show('Đã tạo kênh hội thoại.');
    } catch (error) {
      _show('Không tạo được kênh: $error');
    }
  }

  Future<void> _clearConversationHistory(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Xóa lịch sử trò chuyện?'),
        content: const Text(
          'Toàn bộ tin nhắn trong lịch sử của bạn sẽ bị xóa. '
          'Thao tác này không thể hoàn tác.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Hủy'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text(
              'Xóa lịch sử',
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      recentHistory.clear();
      await widget.api.request('DELETE', '/api/conversations/$roomId/history');
      if (!mounted) return;
      if (active?['id'] == roomId) {
        _setState(() {
          messages = [];
          pinnedMessages = [];
          _resetPinPresentation();
          replyingTo = null;
        });
      }
      await _refresh();
      _show('Đã xóa lịch sử trò chuyện.');
    } catch (error) {
      _show('Không xóa được lịch sử trò chuyện: $error');
    }
  }

  Future<void> _editChatNickname(Json room) async {
    final id = room['otherUserId'];
    if (id == null) return;
    try {
      final contacts = objects(
        await widget.api.request('GET', '/api/contacts'),
      );
      final matches = contacts.where((item) => item['id'] == id);
      if (!mounted) return;
      if (matches.isEmpty) {
        _show('Chỉ có thể đặt tên gợi nhớ cho bạn bè.');
        return;
      }
      final contact = matches.first;
      final result = await showContactMetadataEditor(
        context,
        field: 'nickname',
        initialValue: contact['nickname']?.toString() ?? '',
      );
      if (!mounted || result == null) return;
      await widget.api.request('PUT', '/api/contacts/$id', {
        'nickname': result,
        'note': contact['note'] ?? '',
        'favorite': contact['favorite'] == true,
      });
      if (!mounted) return;
      final displayName = result.isEmpty
          ? contact['displayName']?.toString() ?? room['otherUsername']
          : result;
      _setState(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['name'] = displayName;
          }
        }
        if (active?['id'] == room['id']) {
          active!['name'] = displayName;
        }
      });
      _show('Đã cập nhật tên gợi nhớ.');
    } catch (error) {
      if (mounted) _show('Không lưu được tên gợi nhớ: $error');
    }
  }

  Future<void> _showConversationExtras(Json room, {required bool board}) async {
    if (board) {
      await showGroupActivities(
        context,
        api: widget.api,
        roomId: (room['id'] as num).toInt(),
      );
      return;
    }
    try {
      final data = await widget.api.request(
        'GET',
        board
            ? '/api/conversations/${room['id']}/activities'
            : '/api/contacts/${room['otherUserId']}/common-groups',
      );
      final items = objects(board ? object(data)['activities'] : data);
      if (!mounted) return;
      String filter = 'all';
      await showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, update) => SafeArea(
            child: FractionallySizedBox(
              heightFactor: .72,
              child: Column(
                children: [
                  ChatSheetHeader(
                    title: board ? 'Bảng tin nhóm' : 'Nhóm chung',
                    onClose: () => Navigator.pop(ctx),
                  ),
                  if (board)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          for (final item in {
                            'all': 'Tất cả',
                            'poll': 'Bình chọn',
                            'note': 'Ghi chú',
                            'reminder': 'Nhắc hẹn',
                          }.entries)
                            Padding(
                              padding: const EdgeInsets.only(right: 6),
                              child: ChoiceChip(
                                label: Text(item.value),
                                selected: filter == item.key,
                                onSelected: (_) =>
                                    update(() => filter = item.key),
                              ),
                            ),
                        ],
                      ),
                    ),
                  Expanded(
                    child:
                        items
                            .where(
                              (item) =>
                                  filter == 'all' || item['kind'] == filter,
                            )
                            .isEmpty
                        ? EmptyState(
                            icon: board
                                ? Icons.assignment_outlined
                                : Icons.groups_outlined,
                            title: board
                                ? 'Chưa có hoạt động'
                                : 'Không có nhóm chung',
                            description: board
                                ? 'Các bình chọn, ghi chú và nhắc hẹn sẽ hiển thị tại đây.'
                                : 'Những nhóm cả hai cùng tham gia sẽ hiển thị tại đây.',
                          )
                        : ListView(
                            children: [
                              for (final item in items.where(
                                (item) =>
                                    filter == 'all' || item['kind'] == filter,
                              ))
                                ListTile(
                                  leading: board
                                      ? Icon(switch (item['kind']) {
                                          'poll' => Icons.poll_outlined,
                                          'reminder' => Icons.event_outlined,
                                          _ => Icons.description_outlined,
                                        }, color: context.sovo.accent)
                                      : ConversationAvatarView(
                                          room: {...item, 'type': 'group'},
                                          size: 42,
                                          fetchProfileImage: !widget.api.isDemo,
                                        ),
                                  title: Text(
                                    (board ? item['title'] : item['name'])
                                            ?.toString() ??
                                        '',
                                  ),
                                  subtitle: Text(
                                    board
                                        ? (item['body']?.toString() ?? '')
                                        : '${item['memberCount']} thành viên',
                                  ),
                                  trailing: board && item['pinnedAt'] != null
                                      ? const Icon(Icons.push_pin_outlined)
                                      : null,
                                ),
                            ],
                          ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    } catch (error) {
      if (mounted) _show('Không tải được dữ liệu: $error');
    }
  }

  Future<void> _chooseChatWallpaper(Json room) async {
    final choice = await showChatWallpaperSheet(
      context,
      selected: room['wallpaper']?.toString() ?? 'default',
      options: [
        for (final item in _ChatScreenState._wallpapers.entries)
          (
            value: item.key,
            label: tr(context, 'chat.wallpaper.${item.key}'),
            color: item.value,
          ),
      ],
    );
    if (!mounted || choice == null) return;
    try {
      await widget.api.request(
        'PUT',
        '/api/conversations/${room['id']}/wallpaper',
        {'wallpaper': choice},
      );
      if (!mounted) return;
      _setState(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['wallpaper'] = choice;
          }
        }
        if (active?['id'] == room['id']) {
          active!['wallpaper'] = choice;
        }
      });
      _show(tr(context, 'chat.wallpaperChanged'));
    } catch (_) {
      if (mounted) _show(tr(context, 'chat.wallpaperChangeFailed'));
    }
  }

  Future<void> _editConversationPhoto(
    Json room,
    int channelId,
    Json? channel,
  ) async {
    final roomId = (room['id'] as num).toInt();
    final accountGeneration = widget.api.generation;
    final source = channelId == 0 ? room : channel;
    if (source == null) return;
    final updated = await showConversationPhotoEditor(
      context,
      api: widget.api,
      groupId: roomId,
      channelId: channelId,
      name: source['name']?.toString() ?? '',
      avatarUrl: source['avatarUrl']?.toString() ?? '',
    );
    if (!mounted ||
        updated == null ||
        accountGeneration != widget.api.generation) {
      return;
    }
    _invalidateChannelWarm();
    final avatar = updated['avatarUrl']?.toString() ?? '';
    _setState(() {
      if (channelId == 0) {
        conversations = conversations
            .map(
              (item) =>
                  item['id'] == roomId ? {...item, 'avatarUrl': avatar} : item,
            )
            .toList();
        if (active?['id'] == roomId) active = {...active!, 'avatarUrl': avatar};
        if (pickerGroup?['id'] == roomId) {
          pickerGroup = {...pickerGroup!, 'avatarUrl': avatar};
        }
      } else if (pickerGroup?['id'] == roomId) {
        channels = channels
            .map(
              (item) => item['id'] == channelId
                  ? {...item, 'avatarUrl': avatar}
                  : item,
            )
            .toList();
      }
    });
    _show(channelId == 0 ? 'Đã cập nhật ảnh nhóm.' : 'Đã cập nhật ảnh kênh.');
  }

  Future<void> _showConversationInformation(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    final isGroup = room['type'] == 'group';
    final channelId = isGroup ? selectedChannelId : 0;
    final channel = channelId == 0
        ? generalChannel
        : channels
              .where((item) => (item['id'] as num?)?.toInt() == channelId)
              .firstOrNull;
    var canManageChannel = false;
    var canCreateChannel = false;
    var canEditPhoto = false;
    final accountGeneration = widget.api.generation;
    if (isGroup && roomId != null) {
      try {
        final members = objects(
          await widget.api.request('GET', '/api/conversations/$roomId/members'),
        );
        final own = members
            .where((member) => member['id'] == widget.api.user['id'])
            .firstOrNull;
        canManageChannel = own?['role'] == 'owner' || own?['role'] == 'admin';
        canCreateChannel = own?['role'] == 'owner';
      } catch (_) {
        // Non-mutating actions must remain usable offline or when
        // membership information is temporarily unavailable.
      }
    }
    if (isGroup && roomId != null && (channelId == 0 || channel != null)) {
      try {
        final permission = object(
          await widget.api.request(
            'GET',
            '/api/conversations/$roomId${channelId == 0 ? '' : '/channels/$channelId'}/avatar',
          ),
        );
        canEditPhoto = permission['canUpdateAvatar'] == true;
      } catch (_) {
        /* only offer editing when permitted by the backend */
      }
    }
    if (!mounted ||
        active?['id'] != room['id'] ||
        selectedChannelId != channelId ||
        accountGeneration != widget.api.generation) {
      return;
    }
    final action = await showChatInformationSheet(
      context,
      api: widget.api,
      conversation: room,
      channelId: channelId,
      selectedChannel: channel,
      isDemo: widget.api.isDemo,
      canManageChannel: canManageChannel,
      canEditPhoto: canEditPhoto,
      canCreateChannel: canCreateChannel,
    );
    if (!mounted ||
        active?['id'] != room['id'] ||
        selectedChannelId != channelId ||
        accountGeneration != widget.api.generation ||
        action == null) {
      return;
    }
    switch (action) {
      case ChatInfoAction.viewProfile:
        final username = room['otherUsername']?.toString() ?? '';
        if (username.isNotEmpty) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (routeContext) => FeedVisitorProfile(
                api: widget.api,
                username: username,
                onOpenConversation: (_) => Navigator.of(routeContext).pop(),
              ),
            ),
          );
        }
      case ChatInfoAction.search:
        _openConversationSearch();
      case ChatInfoAction.translation:
        await _showTranslationSettings();
      case ChatInfoAction.callHistory:
        final conversationId = (room['id'] as num?)?.toInt();
        if (conversationId != null) {
          await Navigator.of(context).push<void>(
            MaterialPageRoute<void>(
              builder: (routeContext) => Scaffold(
                appBar: AppBar(
                  title: Text(tr(routeContext, 'chat.callHistory')),
                ),
                body: CallHistoryScreen(
                  api: widget.api,
                  conversationId: conversationId,
                  onOpenConversation: (_) => Navigator.of(routeContext).pop(),
                ),
              ),
            ),
          );
        }
      case ChatInfoAction.editPhoto:
        if (canEditPhoto && roomId != null) {
          await _editConversationPhoto(room, channelId, channel);
        }
      case ChatInfoAction.shared:
        await showSharedContent(
          context,
          widget.api,
          room,
          channelId: channelId,
        );
      case ChatInfoAction.notifications:
        await _toggleConversationNotifications(room);
      case ChatInfoAction.wallpaper:
        await _chooseChatWallpaper(room);
      case ChatInfoAction.nickname:
        await _editChatNickname(room);
      case ChatInfoAction.commonGroups:
        await _showConversationExtras(room, board: false);
      case ChatInfoAction.groupBoard:
        await _showConversationExtras(room, board: true);
      case ChatInfoAction.manageGroup:
        await _openGroupSettings(room);
      case ChatInfoAction.createChannel:
        if (canCreateChannel) await _createGroupChannel(room);
      case ChatInfoAction.clearHistory:
        if (!isGroup) await _clearConversationHistory(room);
      case ChatInfoAction.renameChannel:
      case ChatInfoAction.editChannelTopic:
        if (channel != null && canManageChannel) {
          await _editChannelField(
            room,
            channel,
            action == ChatInfoAction.renameChannel ? 'name' : 'description',
          );
        }
      case ChatInfoAction.channelNotifications:
        if (channel != null) await _toggleChannelNotifications(room, channel);
      case ChatInfoAction.deleteChannel:
        if (channel != null && canManageChannel) {
          await _deleteChannel(room, channel);
        }
    }
  }

  Future<void> _openGroupSettings(Json room) async {
    final left = await showGroupSettings(context, widget.api, room);
    if (left) {
      _cancelGroupSwitch();
      _invalidateChannelWarm();
      railNavigationGeneration++;
      railExpandedTarget = true;
      railSplitController.value = 1;
      _closeConversation();
      _setState(() {
        pickerGroup = null;
        channels = [];
      });
    }
    await _refresh();
  }
}

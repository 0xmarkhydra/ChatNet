part of '../../../../chat_screen.dart';

/// Topic header and the conversation sheets opened from the top bar.
extension _ChatTopBar on _ChatScreenState {
  Widget _topicGroupHeader(Json room) {
    const titleColor = SkyColors.ink;
    const subtitleColor = SkyColors.inkSoft;
    final canCreate =
        _topicPermissionRoom == room['id'] &&
        _topicPermissionEpoch == widget.api.generation &&
        _canCreateTopic;
    return SkyBar(
      scene: SkyScene.explore,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space1),
        child: Row(
          children: [
            IconButton(
              key: const ValueKey('topic-group-back'),
              tooltip: tr(context, 'inbox.topicBack'),
              style: IconButton.styleFrom(
                backgroundColor: Colors.transparent,
                foregroundColor: titleColor,
                minimumSize: const Size.square(SocoTokens.touch),
              ),
              onPressed: () {
                if (_topicSearchOpen) {
                  _topicSearchFocus.unfocus();
                  _rebuild(() {
                    _topicSearchOpen = false;
                    channelSearchController.clear();
                  });
                } else {
                  _leaveTopicPicker();
                }
              },
              icon: const AppIcon(LucideIcons.chevronLeft),
            ),
            if (_topicSearchOpen)
              Expanded(
                child: MobileHeaderSearchField(
                  inputKey: const ValueKey('mobile-channel-search'),
                  controller: channelSearchController,
                  focusNode: _topicSearchFocus,
                  onChanged: (_) => _rebuild(() {}),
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
                        style: const TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w700,
                          color: titleColor,
                        ),
                      ),
                      Text(
                        "${room['memberCount'] ?? 0} ${tr(context, 'inbox.topicMembers')}",
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: SocoTokens.caption,
                          color: subtitleColor,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              MobileSearchAction(
                key: const ValueKey('channel-search-open'),
                color: titleColor,
                onPressed: () {
                  _rebuild(() => _topicSearchOpen = true);
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted && _topicSearchOpen) {
                      _topicSearchFocus.requestFocus();
                    }
                  });
                },
              ),
              MobileHeaderMenu(
                key: const ValueKey('topic-group-menu'),
                color: titleColor,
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
                    LucideIcons.messagesSquare,
                  ),
                  if (canCreate)
                    MobileHeaderMenuItem(
                      'create',
                      tr(context, 'inbox.topicCreate'),
                      LucideIcons.plus,
                    ),
                  MobileHeaderMenuItem(
                    'settings',
                    tr(context, 'inbox.topicSettings'),
                    LucideIcons.settings,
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
                  foregroundColor: titleColor,
                  minimumSize: const Size.square(SocoTokens.touch),
                ),
                onPressed: () {
                  _topicSearchFocus.unfocus();
                  _rebuild(() {
                    _topicSearchOpen = false;
                    channelSearchController.clear();
                  });
                },
                icon: const AppIcon(LucideIcons.x, size: 22),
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
        title: Text(_t('ui.createAChannel')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              key: const ValueKey('channel-create-name'),
              onChanged: (value) => name = value,
              autofocus: true,
              maxLength: 80,
              decoration: InputDecoration(labelText: _t('ui.channelName')),
            ),
            TextField(
              key: const ValueKey('channel-create-topic'),
              onChanged: (value) => topic = value,
              maxLength: 500,
              decoration: InputDecoration(labelText: _t('ui.channelTopic')),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () {
              if (name.trim().isEmpty) return;
              Navigator.pop(dialogContext, {
                'name': name.trim(),
                'description': topic.trim(),
              });
            },
            child: Text(_t('ui.createChannel')),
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
      _show(_t('ui.channelCreated'));
    } catch (error) {
      _show('${_t('ui.couldNotCreateTheChannel')}: $error');
    }
  }

  Future<void> _clearConversationHistory(Json room) async {
    final roomId = (room['id'] as num?)?.toInt();
    if (roomId == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(_t('ui.clearChatHistory')),
        content: Text(_t('ui.allMessagesInYourHistoryWill')),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(_t('common.cancel')),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(
              _t('peek.clearHistory'),
              style: TextStyle(color: Colors.red),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      final result = await widget.api.request(
        'DELETE',
        '/api/conversations/$roomId/history',
      );
      if (!mounted) return;
      final cutoff = result is Map ? result['clearedThroughMessageId'] : null;
      historyCacheRevision++;
      recentHistory.clear();
      if (active?['id'] == roomId) {
        // Ignore history requests started before the server confirmed the cutoff.
        messageLoadGeneration++;
        _rebuild(() {
          messages = messages
              .where(
                (row) =>
                    cutoff is num &&
                    cutoff >= 0 &&
                    row['id'] is num &&
                    (row['id'] as num) > cutoff,
              )
              .toList();
          pinnedMessages = [];
          _resetPinPresentation();
          replyingTo = null;
          loading = false;
          initialTimelinePending = false;
        });
        if (cutoff is! num || cutoff < 0) {
          await _loadMessages(
            active!,
            channelId: selectedChannelId,
            resetHistory: true,
          );
        }
      }
      await _refresh();
      _show(_t('ui.chatHistoryCleared'));
    } catch (error) {
      _show('${_t('ui.couldNotClearTheChatHistory')}: $error');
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
        _show(_t('ui.nicknamesAreOnlyForFriends'));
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
      _rebuild(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['name'] = displayName;
          }
        }
        if (active?['id'] == room['id']) {
          active!['name'] = displayName;
        }
      });
      _show(_t('ui.nicknameUpdated'));
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotSaveTheNickname')}: $error');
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
                    title: board
                        ? _t('ui.groupBoard')
                        : _t('friend.mutualGroups'),
                    onClose: () => Navigator.pop(ctx),
                  ),
                  if (board)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      child: Row(
                        children: [
                          for (final item in {
                            'all': _t('noti.all'),
                            'poll': _t('chat.composerMenu.poll'),
                            'note': _t('profile.noteTitle'),
                            'reminder': _t('chat.composerMenu.reminder'),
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
                                ? LucideIcons.clipboardList
                                : LucideIcons.users,
                            title: board
                                ? _t('activity.empty')
                                : _t('ui.noGroupsInCommon'),
                            description: board
                                ? _t('ui.pollsNotesAndRemindersShowUp')
                                : _t('ui.groupsYouAreBothInShow'),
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
                                          'poll' => LucideIcons.chartColumn,
                                          'reminder' => LucideIcons.calendar,
                                          _ => LucideIcons.fileText,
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
                                        : _t('feedx.members').replaceFirst(
                                            '{n}',
                                            '${item['memberCount']}',
                                          ),
                                  ),
                                  trailing: board && item['pinnedAt'] != null
                                      ? const AppIcon(LucideIcons.pin)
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
      if (mounted) _show('${_t('ui.couldNotLoadTheData')}: $error');
    }
  }

  Future<void> _chooseChatWallpaper(Json room) async {
    final choice = await showChatWallpaperSheet(
      context,
      selected: room['wallpaper']?.toString() ?? 'default',
      onOpenPhotoWallpaper: () => Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => PersonalWallpaperScreen(
            api: widget.api,
            conversationId: (room['id'] as num?)?.toInt(),
          ),
        ),
      ),
      options: [
        for (final item in _wallpapers.entries)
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
      _rebuild(() {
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
    _rebuild(() {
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
    _show(
      channelId == 0
          ? _t('ui.groupPhotoUpdated')
          : _t('ui.channelPhotoUpdated'),
    );
  }

  /// Short "more" sheet of a direct chat. The full settings open from the title.
  Future<void> _showConversationOptions(Json room) async {
    final roomId = (room['id'] as num).toInt();
    final generation = widget.api.generation;
    final locked = _chatLockStore.state.value.lockedRoomIds.contains(roomId);
    final muted = room['muted'] == true;
    final picked = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => ListView(
        key: const ValueKey('conversation-options-sheet'),
        shrinkWrap: true,
        padding: const EdgeInsets.fromLTRB(0, 0, 0, SocoTokens.space4),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              room['name']?.toString() ?? '',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                fontSize: SocoTokens.section,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          for (final (value, icon, label) in [
            ('info', LucideIcons.info, 'chat.options.info'),
            ('search', LucideIcons.search, 'chat.options.search'),
            ('shared', LucideIcons.images, 'chat.options.shared'),
            ('translation', LucideIcons.languages, 'chat.options.translation'),
            (
              'mute',
              muted ? LucideIcons.bell : LucideIcons.bellOff,
              muted ? 'chat.options.unmute' : 'chat.options.mute',
            ),
            (
              'lock',
              locked ? LucideIcons.lockOpen : LucideIcons.lock,
              locked ? 'chatLock.unlockRoom' : 'chatLock.lockRoom',
            ),
            ('archive', LucideIcons.archive, 'chatx.archive'),
          ])
            ListTile(
              key: ValueKey('conversation-option-$value'),
              minTileHeight: 52,
              leading: AppIcon(
                icon,
                size: SocoTokens.iconMd,
                color: sheetContext.sovo.text2,
              ),
              title: Text(
                tr(sheetContext, label),
                style: const TextStyle(
                  fontSize: SocoTokens.body,
                  fontWeight: FontWeight.w600,
                ),
              ),
              onTap: () => Navigator.pop(sheetContext, value),
            ),
        ],
      ),
    );
    if (!mounted ||
        picked == null ||
        active?['id'] != room['id'] ||
        generation != widget.api.generation) {
      return;
    }
    switch (picked) {
      case 'info':
        await _showConversationInformation(room);
      case 'search':
        _openConversationSearch();
      case 'shared':
        await showSharedContent(context, widget.api, room, channelId: 0);
      case 'translation':
        await _showTranslationSettings();
      case 'mute':
        await _toggleConversationNotifications(room);
      case 'lock':
        await _toggleRoomLock(room);
      case 'archive':
        await _archiveRoom(room);
    }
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
    var isOwner = false;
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
        isOwner = own?['role'] == 'owner';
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
      isGroupOwner: isOwner,
      pinnedCount: _channelPins.length,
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
      case ChatInfoAction.call:
      case ChatInfoAction.video:
        await showCallSurface(
          context,
          api: widget.api,
          conversation: room,
          video: action == ChatInfoAction.video,
        );
      case ChatInfoAction.search:
        _openConversationSearch();
      case ChatInfoAction.translation:
        await _showTranslationSettings();
      case ChatInfoAction.callHistory:
        await openConversationCallHistory(
          context,
          api: widget.api,
          conversation: room,
        );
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
      case ChatInfoAction.folder:
        await _moveConversationToFolder(room);
      case ChatInfoAction.archive:
        await _archiveRoom(room);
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
      case ChatInfoAction.leaveGroup:
        await _openGroupSettings(room, leave: true);
      case ChatInfoAction.pinnedMessages:
        await _showPinnedMessages();
      case ChatInfoAction.topics:
        await _showGroupTopics(room, canCreate: isOwner);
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

  Future<void> _showGroupTopics(Json room, {required bool canCreate}) async {
    final roomId = (room['id'] as num).toInt();
    try {
      await _reloadGroupChannels(roomId);
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotLoadTheChannels')}: $error');
      return;
    }
    if (!mounted || active?['id'] != roomId) return;
    const create = -1;
    final search = TextEditingController();
    final picked = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (sheet) => FractionallySizedBox(
        heightFactor: .72,
        child: MobileChannelPicker(
          group: room,
          currentUserId: (widget.api.user['id'] as num?)?.toInt(),
          channels: channels,
          generalChannel: generalChannel ?? const {'id': 0},
          searchController: search,
          loading: false,
          selectedId: selectedChannelId,
          onSearchChanged: () {},
          onSelect: (id) => Navigator.pop(sheet, id),
          canCreate: canCreate,
          onCreate: () => Navigator.pop(sheet, create),
        ),
      ),
    );
    search.dispose();
    if (picked == null || !mounted || active?['id'] != roomId) return;
    if (picked == create) {
      await _createGroupChannel(room);
    } else if (picked != selectedChannelId) {
      await _loadMessages(active!, channelId: picked);
    }
  }

  Future<void> _openGroupSettings(Json room, {bool leave = false}) async {
    final left = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => GroupMembersScreen(
          api: widget.api,
          conversation: room,
          leaveOnOpen: leave,
        ),
      ),
    );
    if (!mounted) return;
    if (left == true) {
      _leaveOpenRoom();
      _rebuild(() {
        conversations = [
          for (final item in conversations)
            if (item['id'] != room['id']) item,
        ];
      });
      unawaited(_checkArchived());
    } else if (active?['type'] == 'group') {
      // Nicknames and members can have changed.
      unawaited(_loadMentionMembers(active!));
    }
    await _refresh();
  }
}

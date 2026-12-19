part of '../../../../chat_screen.dart';

/// Per-conversation settings: pin, mute, read state, nickname, wallpaper and photo.
mixin _ChatConversationSettings on _ChatScreenBase {
  Future<void> _toggleConversationPin(Json room) async {
    final id = room['id'];
    if (id is! num || pinBusy) return;
    final pinned = room['pinnedAt']?.toString().isNotEmpty == true;
    setState(() => pinBusy = true);
    try {
      await widget.api.request(
        pinned ? 'DELETE' : 'PUT',
        '/api/conversations/${id.toInt()}/pin',
      );
      await _refresh();
      if (mounted) {
        _show(
          pinned ? 'Đã bỏ ghim cuộc trò chuyện.' : 'Đã ghim cuộc trò chuyện.',
        );
      }
    } catch (error) {
      _show('Không cập nhật được ghim cuộc trò chuyện: $error');
    } finally {
      if (mounted) setState(() => pinBusy = false);
    }
  }

  Future<void> _toggleConversationNotifications(
    Json room, {
    int? muteMinutes,
  }) async {
    if (notificationBusy) return;
    final id = (room['id'] as num?)?.toInt();
    if (id == null) return;
    setState(() => notificationBusy = true);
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
          throw const ApiError('Không đọc được cấu hình @Tag của nhóm.');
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
        throw const ApiError('Backend chưa hỗ trợ cấu hình thông báo.');
      }
      if (muteMinutes != null && result['messageNotifications'] == true) {
        throw const ApiError(
          'Backend chưa hỗ trợ tắt thông báo theo thời hạn.',
        );
      }
      final muted = (group || muteMinutes != null)
          ? result['messageNotifications'] != true
          : result['messageNotifications'] != true &&
                result['mentionNotifications'] != true;
      if (!mounted) return;
      setState(() {
        for (final conversation in conversations) {
          if (conversation['id'] == id) {
            conversation['muted'] = muted;
          }
        }
        if (active?['id'] == id) active!['muted'] = muted;
      });
      _show(
        muted ? 'Đã tắt thông báo hội thoại.' : 'Đã bật thông báo hội thoại.',
      );
    } catch (error) {
      _show('Không cập nhật được thông báo: $error');
    } finally {
      if (mounted) setState(() => notificationBusy = false);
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
      setState(() {
        for (final item in conversations) {
          if (item['id'] == room['id']) {
            item['manualUnread'] = unread;
            if (!unread) item['unreadCount'] = 0;
          }
        }
      });
      await _refresh();
    } catch (error) {
      if (mounted) _show('Không cập nhật được trạng thái đọc: $error');
    }
  }

  Future<void> _chooseMuteDuration(Json room) async {
    final minutes = await showChatChoiceSheet<int>(
      context,
      title: 'Tắt thông báo',
      compactOptions: true,
      options: [
        for (final duration in {
          60: '1 giờ',
          240: '4 giờ',
          1440: '24 giờ',
          10080: '7 ngày',
        }.entries)
          ChatSheetChoice(
            value: duration.key,
            label: duration.value,
            leading: const AppIcon(
              LucideIcons.bellOff,
              size: 16,
              color: socoBlue,
            ),
          ),
        const ChatSheetChoice(
          value: 0,
          label: 'Vô thời hạn',
          leading: AppIcon(LucideIcons.bellOff, size: 16, color: socoBlue),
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
      setState(() {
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

  static const _defaultWallpaper = Color(0xFFF0F2F5);

  static const _wallpapers = <String, Color>{
    'default': _defaultWallpaper,
    'blue': Color(0xFFDCECFF),
    'green': Color(0xFFDCEEE2),
    'rose': Color(0xFFF9E3EB),
    'sand': Color(0xFFF7ECDA),
  };

  Future<void> _chooseChatWallpaper(Json room) async {
    final choice = await showChatWallpaperSheet(
      context,
      selected: room['wallpaper']?.toString() ?? 'default',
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
      setState(() {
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
    setState(() {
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
      setState(() {
        pickerGroup = null;
        channels = [];
      });
    }
    await _refresh();
  }
}

part of '../../../../chat_screen.dart';

/// Opening and closing conversations and topics.
mixin _ChatNavigation on _ChatScreenBase {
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
            _show('Không xác định được danh sách kênh: $error');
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
      setState(() {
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
    setState(() {
      _composerToolsExpanded = false;
      _composerMenuOpen = false;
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
        setState(() {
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
      setState(() {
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
      setState(() => channelsLoading = false);
      _show('Không tải được danh sách kênh: $error');
    }
  }

  Future<void> _openChannel(int id) async {
    final group = pickerGroup;
    if (group == null) return;
    _topicSearchFocus.unfocus();
    await _loadMessages(group, channelId: id);
  }

  @override
  void _closeConversation() {
    _captureDraft();
    if (localReady) unawaited(_persistDraft());
    setState(() {
      active = null;
      messageLoadGeneration++;
      _clearTranslationChoices();
      unreadMessageId = null;
      _pinJumpAnchor = null;
      _pinJumpRevision++;
      _pinJumpLoading = false;
      messageGapBefore = null;
      messages = [];
      pinnedMessages = [];
      _resetPinPresentation();
      pendingAttachments = [];
      replyingTo = null;
      messageController.clear();
    });
    widget.onConversationChanged(false);
  }
}

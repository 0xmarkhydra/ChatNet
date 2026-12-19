part of '../../../../chat_screen.dart';

/// Group topics: reloading, permissions and the topic picker.
mixin _ChatTopics on _ChatScreenBase {
  @override
  final channelSearchController = TextEditingController();

  @override
  final _topicSearchFocus = FocusNode();

  @override
  bool _topicSearchOpen = false;

  bool _reportedTopicPicker = false;

  int? _topicPermissionRoom;

  int? _topicPermissionEpoch;

  bool _canCreateTopic = false;

  @override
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
    setState(() {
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

  @override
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
      setState(() {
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
    setState(() {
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

part of '../../../../chat_screen.dart';

/// Pinned messages: loading, toggling and jumping to a pin.
mixin _ChatPins on _ChatScreenBase {
  @override
  int? _pinJumpAnchor;

  @override
  int _pinJumpRevision = 0;

  @override
  bool _pinJumpLoading = false;

  @override
  List<Json> pinnedMessages = [];

  final _pinAnimationStarts = <num, DateTime>{};

  ({Object? roomId, int epoch, num id, bool desired})? _pendingMessagePin;

  Object? _pinsLoadedRoom;

  int _pinsReadRevision = 0;

  @override
  void _resetPinPresentation() {
    _pinAnimationStarts.clear();
    _pendingMessagePin = null;
    _pinsLoadedRoom = null;
    _pinsReadRevision++;
  }

  @override
  bool pinBusy = false;

  @override
  Future<void> _refreshPins(Json room) async {
    final api = widget.api;
    final epoch = api.generation;
    final revision = ++_pinsReadRevision;
    try {
      final items = objects(
        await api.request('GET', '/api/conversations/${room['id']}/pins'),
      );
      if (!mounted ||
          !identical(api, widget.api) ||
          api.generation != epoch ||
          active?['id'] != room['id'] ||
          revision != _pinsReadRevision) {
        return;
      }
      final oldIds = pinnedMessages
          .map((pin) => object(pin['message'])['id'])
          .toSet();
      final now = DateTime.now();
      setState(() {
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
    } catch (_) {
      // Preserve the last confirmed pins on transient network errors.
    }
  }

  @override
  Future<void> _toggleMessagePin(Json message) async {
    final room = active;
    final id = message['id'];
    if (room == null || id is! num || pinBusy) return;
    final api = widget.api;
    final epoch = api.generation;
    final pinned = _isMessagePinned(message);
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
    setState(() {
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
      await _refreshPins(room);
      if (current()) {
        _show(pinned ? 'Đã bỏ ghim tin nhắn.' : 'Đã ghim tin nhắn.');
      }
    } catch (error) {
      if (current()) {
        _pinAnimationStarts.remove(id);
        _show('Không cập nhật được ghim tin nhắn: $error');
      }
    } finally {
      if (mounted && identical(api, widget.api) && api.generation == epoch) {
        setState(() {
          if (_pendingMessagePin == pending) _pendingMessagePin = null;
          pinBusy = false;
        });
      }
    }
  }

  List<Json> get _channelPins => pinnedMessages.where((item) {
    final raw = item['message'];
    return raw is Map<String, dynamic> &&
        (raw['channelId'] as num? ?? 0).toInt() == selectedChannelId;
  }).toList();

  bool _isMessagePinned(Json message) {
    if (message['deleted'] == true) return false;
    final pending = _pendingMessagePin;
    if (pending != null &&
        pending.roomId == active?['id'] &&
        pending.epoch == widget.api.generation &&
        pending.id == message['id']) {
      return pending.desired;
    }
    return _channelPins.any(
      (pin) => object(pin['message'])['id'] == message['id'],
    );
  }

  Future<void> _jumpToPinnedMessage(Json message) async {
    final id = (message['id'] as num?)?.toInt();
    final room = active;
    if (id == null || room == null) return;
    final channel = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
    final revision = ++_pinJumpRevision;
    bool current() =>
        mounted &&
        revision == _pinJumpRevision &&
        identical(api, widget.api) &&
        api.generation == epoch &&
        active?['id'] == room['id'] &&
        selectedChannelId == channel;
    setState(() {
      _pinJumpLoading = true;
      if (searchingMessages) {
        searchingMessages = false;
        searchGeneration++;
        searchDebounce?.cancel();
        serverSearchResults = null;
        _messageSearchFocus.unfocus();
      }
    });
    try {
      if (!messages.any((row) => row['id'] == id)) {
        final path =
            '/api/conversations/${room['id']}/messages?target=${Uri.encodeQueryComponent(targetLanguage)}&channelId=$channel';
        final windows = await Future.wait([
          api.request('GET', '$path&limit=20&before=$id'),
          api.request('GET', '$path&limit=80&after=${id - 1}'),
        ]);
        if (!current()) return;
        final older = objects(windows[0]);
        final around = [...older, ...objects(windows[1])];
        if (!around.any((row) => row['id'] == id && row['deleted'] != true)) {
          _show('Tin nhắn không còn khả dụng.');
          return;
        }
        // Keep the recent contiguous window and at most one explicit gap.
        final recent = messages
            .where(
              (row) =>
                  messageGapBefore == null ||
                  (row['id'] as num) >= messageGapBefore!,
            )
            .toList();
        final overlap = around.any(
          (row) => recent.any((m) => m['id'] == row['id']),
        );
        final byId = {
          for (final row in [...around, ...recent]) row['id']: row,
        };
        setState(() {
          messages = byId.values.toList()
            ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
          hasOlderMessages = older.length == 20;
          messageGapBefore =
              !overlap &&
                  recent.isNotEmpty &&
                  (around.last['id'] as num) < (recent.first['id'] as num)
              ? (recent.first['id'] as num).toInt()
              : null;
        });
      }
      if (!current()) return;
      setState(() => _pinJumpAnchor = id);
      await WidgetsBinding.instance.endOfFrame;
      if (!current() || !scrollController.hasClients) return;
      final position = scrollController.position;
      if (!position.hasContentDimensions) return;
      await scrollController.animateTo(
        0.0
            .clamp(position.minScrollExtent, position.maxScrollExtent)
            .toDouble(),
        duration: SocoTokens.motionNormal,
        curve: Curves.easeOutCubic,
      );
      if (current()) _syncMessageScroll();
    } catch (_) {
      if (current()) _show('Không thể tìm tin nhắn đã ghim.');
    } finally {
      if (current()) setState(() => _pinJumpLoading = false);
    }
  }

  Future<void> _showPinnedMessages() async {
    final room = active;
    if (room == null || _channelPins.isEmpty) return;
    final channel = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
    final selected = await showModalBottomSheet<Json>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => PinnedMessagesSheet(
        pins: _channelPins,
        authorLabel: _replyAuthor,
        directUsername: room['otherUsername']?.toString(),
        viewerId: api.user['id'],
        fetchProfileImage: !api.isDemo,
      ),
    );
    if (!mounted ||
        selected == null ||
        !identical(api, widget.api) ||
        api.generation != epoch ||
        active?['id'] != room['id'] ||
        selectedChannelId != channel) {
      return;
    }
    await _jumpToPinnedMessage(selected);
  }
}

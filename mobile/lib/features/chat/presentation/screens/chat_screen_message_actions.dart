part of '../../../../chat_screen.dart';

/// Sending, retrying, recalling and reacting to messages.
mixin _ChatMessageActions on _ChatScreenBase {
  @override
  Future<void> _send({
    List<Json> attachments = const [],
    bool quickLike = false,
  }) async {
    final text = quickLike ? '👍' : messageController.text.trim();
    final outgoingAttachments = quickLike
        ? <Json>[]
        : [...pendingAttachments, ...attachments];
    if (active == null ||
        conversationBlocked ||
        uploading ||
        !localReady ||
        (text.isEmpty && outgoingAttachments.isEmpty)) {
      return;
    }
    if (localChat.outbox.length >= 100) {
      _show('Hàng đợi đã đầy. Thử gửi lại tin nhắn đang chờ.');
      return;
    }
    final room = active!;
    final channel = selectedChannelId;
    final scope = draftScope;
    final state = localChat;
    if (!state.current) return;
    final id = ChatLocalState.clientId();
    final row = <String, dynamic>{
      'clientId': id,
      'roomId': room['id'],
      'channelId': channel,
      'status': 'saving',
      'createdAt': DateTime.now().toUtc().toIso8601String(),
      if (!quickLike && replyingTo != null) 'reply': {...replyingTo!},
      'body': <String, dynamic>{
        'text': text,
        'clientId': id,
        if (room['type'] == 'group') 'channelId': channel,
        if (!quickLike && replyingTo != null)
          'replyToMessageId': replyingTo!['id'],
        if (outgoingAttachments.isNotEmpty) 'attachments': outgoingAttachments,
      },
    };
    _captureDraft();
    setState(() {
      state.outbox.add(row);
      if (!quickLike) {
        messageController.clear();
        pendingAttachments = [];
        replyingTo = null;
        if (scope != null) state.drafts.remove(scope);
      }
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && identical(state, localChat) && draftScope == scope) {
        unawaited(_scrollToBottom());
      }
    });
    try {
      await state.persistQueued(row);
      if (!mounted || !identical(state, localChat) || !state.current) return;
    } catch (_) {
      // Retain the unsent bubble rather than overwrite a newer draft.
      // The row is not sendable until retry has persisted it successfully.
      row['status'] = 'failed';
      if (state.current) {
        state.changes.add(null);
        // Best effort only: storage may still be unavailable.
        unawaited(state.persist().catchError((Object _) {}));
      }
      if (mounted && identical(state, localChat) && state.current) {
        _show('Không lưu được hàng đợi. Tin nhắn chưa được gửi.');
      }
      return;
    }
    unawaited(_drainOutbox());
  }

  @override
  Future<void> _drainOutbox() async {
    if (!mounted || !localReady || _legacyRebindPending || !appForeground) {
      return;
    }
    try {
      await localChat.drain(foreground: () => mounted && appForeground);
    } catch (_) {
      // A later foreground retry can recover a transient storage failure.
    }
  }

  Future<void> _retryOutgoing(Json row) async {
    try {
      await localChat.retry(row);
      await _drainOutbox();
    } catch (_) {
      if (mounted) _show('Không lưu được yêu cầu gửi lại.');
    }
  }

  Future<void> _recall(Json message) async {
    try {
      final updated = object(
        await widget.api.request('DELETE', '/api/messages/${message['id']}'),
      );
      _replaceMessage(updated);
    } catch (value) {
      _show(value.toString());
    }
  }

  final _pendingReactions = <String, List<Json>>{};

  String _reactionKey(Json message) =>
      '${widget.api.generation}:${message['id']}';

  List<Json> _visibleReactions(Json message) =>
      _pendingReactions[_reactionKey(message)] ?? objects(message['reactions']);

  Future<void> _react(Json message, String emoji) async {
    final api = widget.api;
    final epoch = api.generation;
    final key = _reactionKey(message);
    if (_pendingReactions.containsKey(key)) return;
    final optimistic = optimisticMessageReactions(
      objects(message['reactions']),
      emoji,
    );
    setState(() => _pendingReactions[key] = optimistic);
    bool current() =>
        mounted && identical(api, widget.api) && api.generation == epoch;
    try {
      final updated = object(
        await api.request('POST', '/api/messages/${message['id']}/reactions', {
          'emoji': emoji,
        }),
      );
      if (current()) _replaceMessage(updated);
    } catch (value) {
      if (current()) _show(value.toString());
    } finally {
      if (identical(_pendingReactions[key], optimistic)) {
        if (mounted) {
          setState(() => _pendingReactions.remove(key));
        } else {
          _pendingReactions.remove(key);
        }
      }
    }
  }

  void _replaceMessage(Json updated) {
    if (!mounted) return;
    setState(() {
      messages = [
        for (final item in messages)
          if (item['id'] == updated['id']) updated else item,
      ];
      final search = serverSearchResults;
      if (search != null) {
        serverSearchResults = [
          for (final item in search)
            if (item['id'] == updated['id']) updated else item,
        ];
      }
    });
  }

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
      isPinned: pinnedMessages.any(
        (row) => object(row['message'])['id'] == message['id'],
      ),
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
        conversationBlocked ||
        action == null) {
      return;
    }
    final latest = [
      ...messages,
      ...?serverSearchResults,
    ].where((row) => row['id'] == message['id']).firstOrNull;
    if (latest == null || latest['deleted'] == true) return;
    if (action == 'reply') {
      setState(() => replyingTo = latest);
      _saveDraftSoon();
    } else if (action == 'copy') {
      await Clipboard.setData(ClipboardData(text: latest['text'].toString()));
      if (mounted && identical(api, widget.api) && api.generation == epoch) {
        _show('Đã sao chép tin nhắn.');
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
}

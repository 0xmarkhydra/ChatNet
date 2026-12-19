part of '../../../../chat_screen.dart';

/// Composer drafts and the local outbox, including the legacy session rebind.
mixin _ChatDrafts on _ChatScreenBase {
  @override
  bool _legacyRebindPending = false;

  bool _legacyRebindLoading = false;

  // The text can remain visible, but implicit lifecycle saves cannot claim it.
  bool _preserveUnboundComposer = false;

  bool _persistEditsAfterLegacyRebind = false;

  final _legacyRebindEdits = <String, Json?>{};

  @override
  String? get draftScope => active == null
      ? null
      : ChatLocalState.scope(active!['id'], selectedChannelId);

  @override
  List<Json> get pendingOutgoing => localChat.outbox
      .where(
        (row) =>
            row['roomId'] == active?['id'] &&
            row['channelId'] == selectedChannelId,
      )
      .toList();

  @override
  void _captureDraft({bool explicitEdit = false}) {
    final key = draftScope;
    if (key == null || _preserveUnboundComposer) return;
    if (_legacyRebindPending && !explicitEdit) return;
    final draft =
        messageController.text.isEmpty &&
            pendingAttachments.isEmpty &&
            replyingTo == null
        ? null
        : <String, dynamic>{
            'text': messageController.text,
            'attachments': pendingAttachments.map((item) => {...item}).toList(),
            'reply': replyingTo,
          };
    if (_legacyRebindPending) {
      _legacyRebindEdits[key] = draft;
      return;
    }
    _applyDraft(key, draft);
  }

  void _applyDraft(String key, Json? draft) {
    if (draft == null) {
      localChat.drafts.remove(key);
    } else {
      localChat.drafts[key] = draft;
    }
  }

  @override
  void _restoreDraft(Json room, int channel) {
    _preserveUnboundComposer = _legacyRebindPending;
    final draft = localChat.drafts[ChatLocalState.scope(room['id'], channel)];
    final text = draft?['text']?.toString() ?? '';
    messageController.value = TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
    pendingAttachments = objects(draft?['attachments']);
    replyingTo = draft?['reply'] is Map ? object(draft?['reply']) : null;
  }

  @override
  void _saveDraftSoon() {
    _preserveUnboundComposer = false;
    _captureDraft(explicitEdit: true);
    draftTimer?.cancel();
    if (_legacyRebindPending || !localReady || widget.api.isDemo) return;
    draftTimer = Timer(const Duration(milliseconds: 350), () {
      unawaited(_persistDraft());
    });
  }

  @override
  Future<void> _persistDraft() async {
    final state = localChat;
    if (_legacyRebindPending || _preserveUnboundComposer || !state.current) {
      return;
    }
    await _persistScopedDrafts(state);
  }

  Future<void> _persistScopedDrafts(ChatLocalState state) async {
    try {
      await state.persist();
    } catch (_) {
      if (mounted && identical(state, localChat) && state.current) {
        _show('Không lưu được bản nháp trên thiết bị.');
      }
    }
  }

  void _onLegacyChatScopeReady() {
    if (!mounted || localChat.key != null) return;
    final api = widget.api;
    if (!identical(api, localChat.api) ||
        api.generation != localChat.generation ||
        api.chatStateStorageKey == null) {
      return;
    }
    draftTimer?.cancel();
    localChat = ChatLocalState.shared(api);
    _legacyRebindPending = true;
    _preserveUnboundComposer = true;
    _persistEditsAfterLegacyRebind = true;
    _restorePromotedScope();
  }

  @override
  void _restorePromotedScope() {
    if (!_legacyRebindPending || _legacyRebindLoading || !localChat.current) {
      return;
    }
    final state = localChat;
    _legacyRebindLoading = true;
    unawaited(
      _initLocal(preserveComposer: true).whenComplete(() {
        if (mounted && identical(state, localChat))
          _legacyRebindLoading = false;
      }),
    );
  }

  Future<void> _initLocal({bool preserveComposer = false}) async {
    final state = localChat;
    await outboxChanges?.cancel();
    if (!mounted || !identical(state, localChat)) return;
    outboxChanges = state.changes.stream.listen((result) {
      if (!mounted || !identical(state, localChat) || !state.current) return;
      setState(() {
        if (result != null &&
            active?['id'] == result['conversationId'] &&
            selectedChannelId == result['channelId']) {
          final byId = {
            for (final item in [...messages, result]) item['id']: item,
          };
          messages = byId.values.toList()
            ..sort((a, b) => (a['id'] as num).compareTo(b['id'] as num));
        }
      });
      if (result != null) {
        recentHistory.clear();
        unawaited(_refresh());
      }
    });
    try {
      await state.restore();
    } catch (_) {
      if (mounted && identical(state, localChat) && state.current) {
        _show('Không khôi phục được bản nháp hoặc hàng đợi.');
      }
      return;
    }
    if (!mounted || !identical(state, localChat) || !state.current) return;
    if (preserveComposer) {
      final hasExplicitEdits = _legacyRebindEdits.isNotEmpty;
      setState(() {
        localReady = true;
        _legacyRebindPending = false;
        _legacyRebindEdits.forEach(_applyDraft);
        _legacyRebindEdits.clear();
      });
      if (hasExplicitEdits) unawaited(_persistScopedDrafts(state));
      return;
    }
    setState(() {
      localReady = true;
      if (active != null &&
          messageController.text.isEmpty &&
          pendingAttachments.isEmpty &&
          replyingTo == null) {
        _restoreDraft(active!, selectedChannelId);
      }
    });
    unawaited(_drainOutbox());
  }
}

part of '../../../../chat_screen.dart';

/// Pinned jumps, sending, attachments and translation.
extension _ChatSend on _ChatScreenState {
  String _replyAuthor(Json message) => messageAuthorLabel(
    message: message,
    viewer: widget.api.user,
    room: active ?? {},
    fallback: tr(context, 'chat.pins.unknownUser'),
  );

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

  Future<void> _jumpToMessage(Json message) async {
    final id = (message['id'] as num?)?.toInt();
    final room = active;
    if (id == null || room == null) return;
    final channel = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
    var revision = ++_pinJumpRevision;
    final goneMessage = tr(context, 'chat.pins.gone');
    final failedMessage = tr(context, 'chat.pins.jumpFailed');
    bool current() =>
        mounted &&
        revision == _pinJumpRevision &&
        identical(api, widget.api) &&
        api.generation == epoch &&
        active?['id'] == room['id'] &&
        selectedChannelId == channel;
    _rebuild(() {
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
          _show(goneMessage);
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
        // Also discards history loads started while this jump was in flight.
        revision = ++_pinJumpRevision;
        _rebuild(() {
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
      _rebuild(() => _pinJumpAnchor = id);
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
      if (current()) _show(failedMessage);
    } finally {
      if (current()) _rebuild(() => _pinJumpLoading = false);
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
    await _jumpToMessage(selected);
  }

  Widget _pinnedPanel() {
    final pins = _channelPins;
    if (pins.isEmpty) return const SizedBox.shrink();
    final message = object(pins.first['message']);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
      child: Material(
        key: const ValueKey('conversation-pinned-panel'),
        color: context.sovo.surface,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          side: BorderSide(color: context.sovo.line),
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        ),
        child: ListTile(
          key: ValueKey('pinned-message-${message['id']}'),
          dense: true,
          leading: AppIcon(
            LucideIcons.pin,
            color: context.sovo.accent,
            size: 19,
          ),
          title: Text(
            message['text']?.toString().trim().isNotEmpty == true
                ? message['text'].toString()
                : tr(context, 'chat.pins.attachment'),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          onTap: _pinJumpLoading ? null : _showPinnedMessages,
          trailing: pins.length > 1
              ? IconButton(
                  key: const ValueKey('pinned-messages-expand'),
                  tooltip: tr(context, 'chat.pins.viewAll'),
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.transparent,
                    side: BorderSide.none,
                  ),
                  onPressed: _pinJumpLoading ? null : _showPinnedMessages,
                  icon: const AppIcon(LucideIcons.chevronDown, size: 20),
                )
              : null,
        ),
      ),
    );
  }

  void _closeConversation() {
    _captureDraft();
    if (localReady) unawaited(_persistDraft());
    _rebuild(() {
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

  Future<void> _send({
    List<Json> attachments = const [],
    bool quickLike = false,
    String? sharedText,
    String? stickerSlug,
    bool stickerCaptionVi = false,
    bool replaceDraft = false,
  }) async {
    final text = quickLike
        ? '👍'
        : (stickerSlug ?? sharedText ?? messageController.text.trim());
    final ownsDraft =
        (!quickLike && sharedText == null && stickerSlug == null) ||
        replaceDraft;
    final outgoingAttachments = quickLike || stickerSlug != null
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
      _show(_t('ui.theQueueIsFullTryResending'));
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
      if (ownsDraft && replyingTo != null) 'reply': {...replyingTo!},
      'body': <String, dynamic>{
        'text': text,
        if (stickerSlug != null)
          'kind': stickerCaptionVi ? 'sticker_vi' : 'sticker',
        'clientId': id,
        if (room['type'] == 'group') 'channelId': channel,
        if (ownsDraft && replyingTo != null)
          'replyToMessageId': replyingTo!['id'],
        if (outgoingAttachments.isNotEmpty) 'attachments': outgoingAttachments,
      },
    };
    _captureDraft();
    _rebuild(() {
      state.outbox.add(row);
      if (ownsDraft) {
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
        _show(_t('ui.couldNotSaveTheQueueThe'));
      }
      return;
    }
    unawaited(_drainOutbox());
  }

  Future<void> _drainOutbox() async {
    if (!mounted || !localReady || !appForeground) return;
    try {
      await localChat.drain(foreground: () => mounted && appForeground);
    } catch (_) {
      // A later foreground retry can recover a transient storage failure.
    }
  }

  // Pending messages are a presentation-only projection. Never put synthetic
  // identifiers in the history cache, read acknowledgements or message API.
  List<Json> _timelineRows(List<Json> confirmed) {
    if (searchingMessages) return confirmed;
    final acknowledged = {
      for (final message in confirmed)
        if (message['clientId'] != null) message['clientId'],
    };
    return [
      ...confirmed,
      for (final row in pendingOutgoing)
        if (!acknowledged.contains(row['clientId']))
          {
            ...object(row['body']),
            'id': 'outbox-${row['clientId']}',
            'senderId': widget.api.user['id'],
            'createdAt': row['createdAt'],
            if (row['reply'] is Map) ...{
              'replyToSender': object(row['reply'])['sender'],
              'replyToText':
                  object(row['reply'])['kind'] == 'sticker' ||
                      object(row['reply'])['kind'] == 'sticker_vi'
                  ? '[Sticker]'
                  : object(row['reply'])['text'],
            },
            '_outboxRow': row,
          },
    ];
  }

  Object _timelineKey(Json message) {
    final clientId = message['clientId'];
    return clientId is String && clientId.isNotEmpty
        ? 'client-$clientId'
        : message['id'];
  }

  String _deliveryLabel(String state) {
    final labels = switch (_composerLocale()) {
      'en' => ('Sending', 'Sent', 'Seen', 'Not sent'),
      'zh' => ('发送中', '已发送', '已读', '发送失败'),
      'ja' => ('送信中', '送信済み', '既読', '送信失敗'),
      'ko' => ('전송 중', '전송됨', '읽음', '전송 실패'),
      _ => ('Đang gửi', _t('ui.sent'), 'Đã xem', 'Không gửi được'),
    };
    return switch (state) {
      'failed' => labels.$4,
      'seen' => labels.$3,
      'sent' => labels.$2,
      _ => labels.$1,
    };
  }

  Future<void> _retryOutgoing(Json row) async {
    try {
      await localChat.retry(row);
      await _drainOutbox();
    } catch (_) {
      if (mounted) _show(_t('ui.couldNotSaveTheResendRequest'));
    }
  }

  Future<void> _pickAttachment({bool mediaOnly = false}) async {
    final api = widget.api;
    final epoch = api.generation;
    final roomId = active?['id'];
    final channelId = selectedChannelId;
    if (roomId == null || uploading) return;
    final remaining = 10 - pendingAttachments.length;
    if (remaining <= 0) {
      _show(_t('ui.aMessageCanHaveUpTo'));
      return;
    }
    final files = await FilePicker.pickFiles(
      type: mediaOnly ? FileType.media : FileType.any,
    );
    if (files.isEmpty ||
        !mounted ||
        !identical(api, widget.api) ||
        api.generation != epoch ||
        active?['id'] != roomId ||
        selectedChannelId != channelId) {
      return;
    }
    _rebuild(() => uploading = true);
    final staged = <Json>[];
    try {
      for (final file in files.take(remaining)) {
        final bytes = await file.readAsBytes();
        if (!identical(api, widget.api) || api.generation != epoch) return;
        staged.add(
          await api.upload(
            'chat',
            file.name,
            lookupMimeType(file.name, headerBytes: bytes) ??
                'application/octet-stream',
            bytes,
          ),
        );
      }
      if (mounted &&
          identical(api, widget.api) &&
          api.generation == epoch &&
          active?['id'] == roomId &&
          selectedChannelId == channelId) {
        _rebuild(() => pendingAttachments.addAll(staged));
        staged.clear();
        _saveDraftSoon();
      }
    } catch (value) {
      if (api.generation == epoch) _show(value.toString());
    } finally {
      unawaited(
        api.discardChatMedia(staged.map((a) => '${a['storageRef']}'), epoch),
      );
      if (mounted) _rebuild(() => uploading = false);
    }
  }

  void _clearTranslationChoices() {
    _translationRevision++;
    _originalMessageIds.clear();
    _manualTranslationIds.clear();
  }

  /// Translates the draft into another language and, if the person takes the
  /// translation, puts it in the composer. They still press send themselves.
  Future<void> _translateDraft() async {
    final text = messageController.text.trim();
    if (text.isEmpty) return;
    final api = widget.api;
    final epoch = api.generation;
    final result = await showComposerTranslateSheet(
      context,
      text: text,
      initialTarget:
          _draftTranslateTarget ?? (targetLanguage == 'en' ? 'vi' : 'en'),
      translate: (text, target) async {
        final response = object(
          await api.request('POST', '/api/translate', {
            'text': text,
            'target': target,
          }),
        );
        final translated = (response['translatedText'] ?? '').toString().trim();
        if (translated.isEmpty) throw const FormatException();
        return translated;
      },
      onTargetChanged: (target) => _draftTranslateTarget = target,
    );
    // Replace only the draft that was translated, in the same account.
    if (result == null ||
        !mounted ||
        api.generation != epoch ||
        messageController.text.trim() != text) {
      return;
    }
    messageController.value = TextEditingValue(
      text: result,
      selection: TextSelection.collapsed(offset: result.length),
    );
    _rebuild(() {});
  }

  bool _canTranslateMessage(Json message) {
    final text = message['text']?.toString().trim() ?? '';
    return message['senderId'] != widget.api.user['id'] &&
        message['kind'] != 'sticker' &&
        message['kind'] != 'sticker_vi' &&
        message['deleted'] != true &&
        !isStructuredMessage(message) &&
        !isGiphyMedia(text) &&
        _translationLetters.hasMatch(text);
  }

  bool _hasDistinctTranslation(Json message) {
    final original = message['text']?.toString().trim() ?? '';
    final translated = message['translatedText']?.toString().trim() ?? '';
    return _canTranslateMessage(message) &&
        message['translationLanguage'] == targetLanguage &&
        translated.isNotEmpty &&
        translated != original;
  }

  bool _showsTranslation(Json message) {
    final id = (message['id'] as num).toInt();
    return _hasDistinctTranslation(message) &&
        (autoTranslate || _manualTranslationIds.contains(id)) &&
        !_originalMessageIds.contains(id);
  }

  Future<void> _translateHistoryInBatches(
    List<Json> rows,
    String target,
    bool Function() current,
  ) async {
    final candidates = rows.reversed
        .where(
          (message) =>
              _canTranslateMessage(message) &&
              (message['translatedText']?.toString().isEmpty ?? true),
        )
        .toList();
    // Prioritize recent messages; avoid starting hundreds of translations at once.
    for (
      var offset = 0;
      offset < candidates.length && current() && autoTranslate;
      offset += 4
    ) {
      await Future.wait(
        candidates
            .skip(offset)
            .take(4)
            .map(
              (message) => _translate(message, target: target, silent: true),
            ),
      );
    }
  }

  Future<void> _translate(
    Json message, {
    String? target,
    bool silent = false,
  }) async {
    if (!_canTranslateMessage(message) || (silent && !autoTranslate)) return;
    final language = target ?? targetLanguage;
    final visit = messageLoadGeneration;
    final api = widget.api;
    final epoch = api.generation;
    final id = (message['id'] as num).toInt();
    final original = message['text'];
    final translationRevision = _translationRevision;
    try {
      final result = object(
        await widget.api.request('POST', '/api/translate', {
          'text': message['text'],
          'target': language,
          'messageId': message['id'],
        }),
      );
      if (!mounted ||
          visit != messageLoadGeneration ||
          language != targetLanguage ||
          !identical(api, widget.api) ||
          api.generation != epoch ||
          translationRevision != _translationRevision ||
          (silent && !autoTranslate)) {
        return;
      }
      _rebuild(() {
        for (final row in [message, ...messages]) {
          if (row['id'] != id ||
              row['text'] != original ||
              row['deleted'] == true) {
            continue;
          }
          row['translatedText'] = result['translatedText'];
          row['translationLanguage'] = language;
        }
        if (!silent) {
          _manualTranslationIds.add(id);
          _originalMessageIds.remove(id);
        }
      });
    } catch (value) {
      if (!silent) _show(value.toString());
    }
  }

  Future<void> _saveTranslationSettings({String? target, bool? enabled}) async {
    final nextTarget = target ?? _accountTarget;
    final nextEnabled = enabled ?? _accountAuto;
    try {
      final updated = object(
        await widget.api.request('PUT', '/api/preferences', {
          'targetLanguage': nextTarget,
          'autoTranslate': nextEnabled,
          'appLocale': appLocale,
        }),
      );
      if (!mounted) return;
      _accountTarget = updated['targetLanguage']?.toString() ?? nextTarget;
      _accountAuto = updated['autoTranslate'] != false;
      appLocale = updated['appLocale']?.toString() ?? appLocale;
      await _applyTranslation();
    } catch (value) {
      _show(value.toString());
    }
  }

  /// Uses the stored account and conversation settings for the open messages.
  Future<void> _applyTranslation() async {
    _rebuild(() {
      final (language, enabled) = _effectiveTranslation(
        _roomTranslation,
        _accountTarget,
        _accountAuto,
      );
      if (targetLanguage != language) _clearTranslationChoices();
      targetLanguage = language;
      autoTranslate = enabled;
      if (!autoTranslate) _clearTranslationChoices();
      for (final message in messages) {
        if (message['translationLanguage'] != targetLanguage) {
          message.remove('translatedText');
        }
      }
    });
    recentHistory.clear();
    if (!autoTranslate) return;
    final visit = messageLoadGeneration;
    final language = targetLanguage;
    await _translateHistoryInBatches(
      messages,
      language,
      () =>
          mounted &&
          visit == messageLoadGeneration &&
          language == targetLanguage &&
          autoTranslate,
    );
  }

  Future<void> _showTranslationSettings() async {
    var selected = _accountTarget;
    var enabled = _accountAuto;
    final roomId = active?['id'];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (context, setSheetState) {
          final scheme = Theme.of(context).colorScheme;
          return SafeArea(
            child: ConstrainedBox(
              key: const ValueKey('chat-translation-sheet'),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.sizeOf(context).height * .8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ChatSheetHeader(
                    title: tr(sheetContext, 'chat.translationSettingsTitle'),
                    closeKey: const ValueKey('chat-translation-close'),
                    onClose: () => Navigator.pop(sheetContext),
                  ),
                  Flexible(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                      child: Column(
                        children: [
                          if (roomId != null)
                            ConversationTranslationSection(
                              api: widget.api,
                              roomId: roomId as Object,
                              accountTarget: selected,
                              languageName: languageName,
                              pickLanguage: (language) => showLanguagePicker(
                                sheetContext,
                                selected: language,
                                title: tr(
                                  sheetContext,
                                  'profile.translationLanguage',
                                ),
                              ),
                              onSaved: (settings) {
                                if (!mounted || active?['id'] != roomId) return;
                                _roomTranslation = settings;
                                unawaited(_applyTranslation());
                              },
                            ),
                          Material(
                            color: scheme.surfaceContainerLow,
                            borderRadius: BorderRadius.circular(12),
                            clipBehavior: Clip.antiAlias,
                            child: ListTileTheme(
                              data: ListTileThemeData(
                                minTileHeight: 56,
                                visualDensity: VisualDensity.standard,
                                iconColor: scheme.primary,
                                subtitleTextStyle: Theme.of(context)
                                    .textTheme
                                    .bodySmall
                                    ?.copyWith(color: scheme.onSurfaceVariant),
                              ),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  ListTile(
                                    minTileHeight: 56,
                                    visualDensity: VisualDensity.standard,
                                    leading: const AppIcon(
                                      LucideIcons.sparkles,
                                    ),
                                    title: Text(
                                      tr(context, 'translation.title'),
                                    ),
                                    subtitle: Text(
                                      tr(context, 'translation.subtitle'),
                                    ),
                                    trailing: Switch(
                                      key: const ValueKey(
                                        'chat-auto-translate',
                                      ),
                                      value: enabled,
                                      onChanged: (value) {
                                        setSheetState(() => enabled = value);
                                        _saveTranslationSettings(
                                          enabled: value,
                                        );
                                      },
                                    ),
                                  ),
                                  const Divider(height: 1),
                                  ConstrainedBox(
                                    key: const ValueKey(
                                      'chat-translation-language',
                                    ),
                                    constraints: const BoxConstraints(
                                      minHeight: 56,
                                    ),
                                    child: ListTile(
                                      leading: const AppIcon(
                                        LucideIcons.languages,
                                      ),
                                      title: Text(
                                        tr(
                                          context,
                                          'profile.translationLanguage',
                                        ),
                                      ),
                                      subtitle: Text(languageName(selected)),
                                      trailing: const AppIcon(
                                        LucideIcons.chevronRight,
                                      ),
                                      onTap: () async {
                                        final target = await showLanguagePicker(
                                          sheetContext,
                                          selected: selected,
                                          title: tr(
                                            sheetContext,
                                            'profile.translationLanguage',
                                          ),
                                        );
                                        if (target == null ||
                                            !context.mounted) {
                                          return;
                                        }
                                        setSheetState(() => selected = target);
                                        await _saveTranslationSettings(
                                          target: target,
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

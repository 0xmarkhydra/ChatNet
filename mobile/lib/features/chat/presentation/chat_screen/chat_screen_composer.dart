part of '../../../../chat_screen.dart';

/// Composer, quick replies and composer menu.
extension _ChatComposer on _ChatScreenState {
  Future<void> _showQuickReplies({String? query}) async {
    final roomId = active?['id'];
    final channelId = selectedChannelId;
    try {
      var items = objects(
        await widget.api.request('GET', '/api/chat/quick-replies'),
      );
      if (!mounted ||
          roomId != active?['id'] ||
          channelId != selectedChannelId) {
        return;
      }
      final chosen = await showModalBottomSheet<String>(
        context: context,
        showDragHandle: true,
        isScrollControlled: true,
        builder: (sheetContext) => StatefulBuilder(
          builder: (ctx, update) {
            Future<void> edit(Json? existing) async {
              var shortcut = existing?['key']?.toString() ?? '';
              var body = existing?['text']?.toString() ?? '';
              final formKey = GlobalKey<FormState>();
              final result = await showDialog<Json>(
                context: ctx,
                builder: (dialogContext) => AlertDialog(
                  title: Text(_t('ui.quickReplies')),
                  content: Form(
                    key: formKey,
                    child: SingleChildScrollView(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          TextFormField(
                            initialValue: shortcut,
                            maxLength: 32,
                            enabled: existing == null,
                            decoration: InputDecoration(
                              labelText: _t('ui.shortcutEGThanks'),
                            ),
                            validator: (value) =>
                                RegExp(
                                  r'^[a-z0-9_-]{1,32}$',
                                ).hasMatch(value ?? '')
                                ? null
                                : _t('ui.useOnlyAZ09'),
                            onChanged: (value) => shortcut = value.trim(),
                          ),
                          TextFormField(
                            initialValue: body,
                            maxLength: 4000,
                            maxLines: 3,
                            decoration: InputDecoration(
                              labelText: _t('activity.body'),
                            ),
                            validator: (value) => (value ?? '').trim().isEmpty
                                ? _t('ui.enterTheText')
                                : null,
                            onChanged: (value) => body = value,
                          ),
                        ],
                      ),
                    ),
                  ),
                  actions: [
                    TextButton(
                      onPressed: () => Navigator.pop(dialogContext),
                      child: Text(_t('common.cancel')),
                    ),
                    FilledButton(
                      onPressed: () {
                        if (formKey.currentState?.validate() == true) {
                          Navigator.pop(dialogContext, {
                            'key': shortcut,
                            'text': body.trim(),
                          });
                        }
                      },
                      child: Text(_t('friend.save')),
                    ),
                  ],
                ),
              );
              if (!mounted || result == null || !ctx.mounted) return;
              try {
                await widget.api.request(
                  'PUT',
                  '/api/chat/quick-replies/${result['key']}',
                  {'text': result['text']},
                );
                final fresh = objects(
                  await widget.api.request('GET', '/api/chat/quick-replies'),
                );
                if (ctx.mounted) update(() => items = fresh);
              } catch (error) {
                if (mounted)
                  _show('${_t('ui.couldNotSaveTheQuickReply')}: $error');
              }
            }

            Future<void> remove(Json item) async {
              try {
                await widget.api.request(
                  'DELETE',
                  '/api/chat/quick-replies/${item['key']}',
                );
                if (ctx.mounted) {
                  update(
                    () => items = items
                        .where((row) => row['key'] != item['key'])
                        .toList(),
                  );
                }
              } catch (error) {
                if (mounted)
                  _show('${_t('ui.couldNotDeleteTheQuickReply')}: $error');
              }
            }

            final visible = items
                .where(
                  (item) =>
                      query == null ||
                      (item['key']?.toString() ?? '').startsWith(
                        query.toLowerCase(),
                      ),
                )
                .toList();
            return SafeArea(
              child: FractionallySizedBox(
                heightFactor: .65,
                child: Column(
                  children: [
                    ChatSheetHeader(
                      title: _t('ui.quickReplies'),
                      onClose: () => Navigator.pop(sheetContext),
                      action: IconButton(
                        icon: const AppIcon(LucideIcons.plus),
                        tooltip: _t('ui.createTemplate'),
                        onPressed: () => edit(null),
                      ),
                    ),
                    Expanded(
                      child: visible.isEmpty
                          ? EmptyState(
                              icon: LucideIcons.zap,
                              title: _t('ui.noMatchingTemplate'),
                              description: _t('ui.createATemplateToInsertText'),
                            )
                          : ListView(
                              children: [
                                for (final item in visible)
                                  ListTile(
                                    title: Text('/${item['key']}'),
                                    subtitle: Text(
                                      item['text']?.toString() ?? '',
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onTap: () => Navigator.pop(
                                      sheetContext,
                                      item['text']?.toString(),
                                    ),
                                    trailing: query != null
                                        ? null
                                        : Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              IconButton(
                                                icon: const AppIcon(
                                                  LucideIcons.pencil,
                                                ),
                                                tooltip: _t('ui.editTemplate'),
                                                onPressed: () => edit(item),
                                              ),
                                              IconButton(
                                                icon: const AppIcon(
                                                  LucideIcons.trash2,
                                                ),
                                                tooltip: _t(
                                                  'ui.deleteTemplate',
                                                ),
                                                onPressed: () => remove(item),
                                              ),
                                            ],
                                          ),
                                  ),
                              ],
                            ),
                    ),
                  ],
                ),
              ),
            );
          },
        ),
      );
      if (!mounted ||
          chosen == null ||
          roomId != active?['id'] ||
          channelId != selectedChannelId) {
        return;
      }
      if (RegExp(
        r'^/[a-z0-9_-]*$',
        caseSensitive: false,
      ).hasMatch(messageController.text)) {
        _rebuild(
          () => messageController.value = TextEditingValue(
            text: chosen,
            selection: TextSelection.collapsed(offset: chosen.length),
          ),
        );
      } else {
        if (messageController.text.length + chosen.length <= 4000) {
          _insertEmoji(chosen);
        }
      }
    } catch (error) {
      if (mounted) _show('${_t('ui.couldNotLoadQuickReplies')}: $error');
    }
  }

  Future<void> _addGeneratedMedia(
    String name,
    String mime,
    Future<Uint8List?> Function() choose,
  ) async {
    final roomId = active?['id'];
    final channel = selectedChannelId;
    final api = widget.api;
    final epoch = api.generation;
    if (roomId == null ||
        uploading ||
        conversationBlocked ||
        pendingAttachments.length >= 10) {
      return;
    }
    bool current() =>
        mounted &&
        active?['id'] == roomId &&
        selectedChannelId == channel &&
        identical(api, widget.api) &&
        api.generation == epoch;
    var ownUpload = false;
    try {
      final data = await choose();
      if (data == null || !current()) return;
      ownUpload = true;
      _rebuild(() => uploading = true);
      final attachment = await api.upload('chat', name, mime, data);
      if (current()) {
        _rebuild(() => pendingAttachments.add(attachment));
        _saveDraftSoon();
      } else {
        unawaited(api.discardChatMedia(['${attachment['storageRef']}'], epoch));
      }
    } catch (e) {
      if (current()) _show(e.toString());
    } finally {
      if (ownUpload && mounted && widget.api.generation == epoch && uploading) {
        _rebuild(() => uploading = false);
      }
    }
  }

  Future<void> _openComposerPanel(String tab, bool Function() current) async {
    if (tab == 'emoji') return _showComposerMenu(emojiOnly: true);
    final choice = tab == 'sticker'
        ? await showStickerPicker(
            context,
            loadPacks: () async {
              final loaded = parseStickerPacksResponse(
                await widget.api.request('GET', '/api/stickers/packs'),
              );
              if (mounted && loaded.isNotEmpty) _stickerPacks = loaded;
              return loaded;
            },
          )
        : await showGiphyPicker(context);
    if (!mounted || choice == null || !current()) return;
    if (choice.startsWith('@tab:')) {
      return _openComposerPanel(choice.substring(5), current);
    }
    if (tab == 'sticker') {
      final bundled = bundledStickerForSelection(choice);
      if (bundled != null) {
        await _send(
          stickerSlug: bundled.slug,
          stickerCaptionVi:
              bundled.memeViUrl != null &&
              choice == 'asset:assets${bundled.memeViUrl}',
        );
        return;
      }
      if (choice.startsWith('asset:') || choice.startsWith('url:')) {
        await _addGeneratedMedia(
          'sticker.webp',
          'image/webp',
          () => loadCatalogStickerBytes(choice),
        );
      } else {
        await _addGeneratedMedia(
          'sticker.png',
          'image/png',
          () => createStickerPng(choice),
        );
      }
    } else if (isGiphyMedia(choice)) {
      final old = messageController.text;
      messageController.text = old.isEmpty ? choice : '$old\n$choice';
      messageController.selection = TextSelection.collapsed(
        offset: messageController.text.length,
      );
      _rebuild(() {});
      _saveDraftSoon();
    }
  }

  Future<void> _showComposerMenu({bool emojiOnly = false}) async {
    final room = active;
    if (room == null || conversationBlocked) return;
    final roomId = (room['id'] as num).toInt();
    final channel = selectedChannelId;
    final epoch = widget.api.generation;
    bool current() =>
        mounted &&
        active?['id'] == roomId &&
        selectedChannelId == channel &&
        epoch == widget.api.generation;
    if (!emojiOnly) {
      final picked = await showComposerMenuSheet(
        context,
        group: room['type'] == 'group',
        cards: channel == 0 && !widget.api.isDemo,
      );
      if (mounted && picked != null && current()) {
        await _runComposerAction(picked);
      }
      return;
    }
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: .46,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            children: [
              const ComposerPanelTabs(current: 'emoji'),
              GridView.count(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                crossAxisCount: 8,
                mainAxisSpacing: 4,
                crossAxisSpacing: 4,
                children: [
                  for (final emoji in chatStickers)
                    InkWell(
                      onTap: () => Navigator.pop(ctx, 'emoji:$emoji'),
                      child: Center(
                        child: Text(
                          emoji,
                          style: const TextStyle(fontSize: 26),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (!mounted || action == null || !current()) return;
    await _runComposerAction(action);
  }

  /// Sends a card and shows it. Returns the new message, or null on failure.
  Future<Json?> _sendCard(Json room, Future<Json> Function() send) async {
    final Json sent;
    try {
      sent = await send();
    } catch (error) {
      if (mounted) {
        final status = error is ApiError ? error.status : null;
        _show(_t(status == 429 ? 'chatx.locationTooFast' : 'chatx.sendFailed'));
      }
      return null;
    }
    if (mounted && active?['id'] == room['id'] && selectedChannelId == 0) {
      await _loadMessages(active!);
      if (mounted) unawaited(_scrollToBottom());
    }
    return sent;
  }

  Future<void> _runComposerAction(String action) async {
    final room = active;
    if (room == null || conversationBlocked) return;
    final roomId = (room['id'] as num).toInt();
    final channel = selectedChannelId;
    final epoch = widget.api.generation;
    bool current() =>
        mounted &&
        active?['id'] == roomId &&
        selectedChannelId == channel &&
        epoch == widget.api.generation;
    if (!mounted || !current()) return;
    if (action.startsWith('@tab:')) {
      await _openComposerPanel(action.substring(5), current);
      return;
    }
    if (action.startsWith('emoji:')) {
      _insertEmoji(action.substring(6));
      return;
    }
    switch (action) {
      case 'like':
        await _send(quickLike: true);
      case 'file':
        await _pickAttachment();
      case 'media':
        await _pickAttachment(mediaOnly: true);
      case 'quick':
        await _showQuickReplies();
      case 'contact':
        if (!mounted) return;
        final username = await pickContactCardUsername(context, widget.api);
        if (username == null || !mounted || !current()) return;
        // Topics and the demo take a contact only as a profile link.
        if (channel == 0 && !widget.api.isDemo) {
          await _sendCard(
            room,
            () => ChatRecords(widget.api).sendContact(roomId, username),
          );
        } else {
          await _send(sharedText: contactCardUrl(username));
        }
      case 'trip':
        final trip = await pickTrip(context, widget.api);
        if (trip == null || !mounted || !current()) return;
        await _sendCard(
          room,
          () => ChatRecords(widget.api).sendTrip(roomId, trip),
        );
      case 'location':
        final minutes = await pickLocationShare(context);
        if (minutes == null || !mounted || !current()) return;
        final point = await devicePoint();
        if (!mounted || !current()) return;
        if (point == null) return _show(_t('safety.noPlace'));
        final api = widget.api;
        final sent = await _sendCard(
          room,
          () => ChatRecords(api).sendLocation(
            roomId,
            point.latitude,
            point.longitude,
            minutes: minutes,
          ),
        );
        final id = (sent?['id'] as num?)?.toInt();
        if (minutes > 0 && id != null) {
          LiveLocationSender.keep(
            api,
            id,
            DateTime.now().add(Duration(minutes: minutes)),
          );
        }
      case 'voice':
        if (!mounted) return;
        await _recordVoice();
      case 'sticker':
      case 'gif':
        if (!mounted) return;
        await _openComposerPanel(action, current);
      case 'schedule':
        if (!mounted) return;
        await showScheduledChat(
          context,
          api: widget.api,
          roomId: roomId,
          channelId: channel,
          draft: messageController.text,
        );
      case 'poll':
      case 'note':
      case 'reminder':
        if (!mounted) return;
        await showGroupActivities(
          context,
          api: widget.api,
          roomId: roomId,
          createKind: action,
        );
    }
  }

  String _composerLocale() => appLocale == 'auto'
      ? WidgetsBinding.instance.platformDispatcher.locale.languageCode
      : appLocale.split(RegExp('[-_]')).first;

  String _composerHint(BuildContext context) {
    const key = 'common.ui.messageEllipsis';
    final translated = tr(context, key);
    if (translated != key) return translated;
    return switch (_composerLocale()) {
      'en' => 'Enter a message…',
      'zh' => '输入消息…',
      'ja' => 'メッセージを入力…',
      'ko' => '메시지 입력…',
      _ => 'Nhập tin nhắn…',
    };
  }

  String _compactComposerHint() => switch (_composerLocale()) {
    'en' => 'Message',
    'zh' => '消息',
    'ja' => 'メッセージ',
    'ko' => '메시지',
    _ => _t('friend.message'),
  };

  String _emojiTooltip() => switch (_composerLocale()) {
    'zh' => '表情符号',
    'ja' => '絵文字',
    'ko' => '이모지',
    _ => 'Emoji',
  };

  String _voiceTooltip() => switch (_composerLocale()) {
    'en' => 'Voice message',
    'zh' => '语音消息',
    'ja' => '音声メッセージ',
    'ko' => '음성 메시지',
    _ => 'Tin nhắn thoại',
  };

  Future<void> _recordVoice() => _addGeneratedMedia(
    'voice.wav',
    'audio/wav',
    () => showVoiceRecorder(context),
  );

  /// Light keeps its original colour; dark takes the matching Sovo role.
  Color _tone(Color light, Color Function(SovoColors colors) dark) =>
      context.sovo.isDark ? dark(context.sovo) : light;

  Color get _mutedText => context.sovo.text2;

  Color _wallpaperColor(Object? name) => _tone(
    _wallpapers[name] ?? _defaultWallpaper,
    (c) => _darkWallpapers[name] ?? c.bg,
  );

  Widget _composer({required double availableHeight}) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final hasMessageContent =
        messageController.text.trim().isNotEmpty ||
        pendingAttachments.isNotEmpty;
    return Container(
      key: const ValueKey('conversation-composer'),
      decoration: compact
          ? BoxDecoration(
              color: context.sovo.surface,
              border: Border(top: BorderSide(color: context.sovo.line)),
            )
          : null,
      padding: EdgeInsets.fromLTRB(
        compact ? 4 : 11,
        compact ? 8 : (replyingTo == null ? 9 : 6),
        compact ? 4 : 11,
        MediaQuery.paddingOf(context).bottom + (compact ? 8 : 9),
      ),
      child: Column(
        children: [
          if (replyingTo case final reply?)
            ComposerReplyPreview(
              key: const ValueKey('composer-reply-preview'),
              sender: (reply['senderDisplayName'] ?? reply['sender'] ?? '')
                  .toString()
                  .trim(),
              quote: reply['kind'] == 'sticker' || reply['kind'] == 'sticker_vi'
                  ? tr(context, 'chat.composerMenu.sticker')
                  : reply['text']?.toString().trim() ?? '',
              onClear: () {
                _rebuild(() => replyingTo = null);
                _saveDraftSoon();
              },
            ),
          if (pendingAttachments.isNotEmpty)
            LayoutBuilder(
              builder: (context, constraints) {
                final scaled = MediaQuery.textScalerOf(context).scale(12);
                final rowHeight = (scaled * 2.6 + 10)
                    .clamp(48.0, 86.0)
                    .toDouble();
                return SizedBox(
                  height: rowHeight + 5,
                  child: ListView.separated(
                    key: const ValueKey('composer-pending-attachments'),
                    primary: false,
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.only(bottom: 5),
                    itemCount: pendingAttachments.length,
                    separatorBuilder: (_, _) => const SizedBox(width: 6),
                    itemBuilder: (context, index) {
                      final attachment = pendingAttachments[index];
                      return SizedBox(
                        width: constraints.maxWidth
                            .clamp(0.0, 240.0)
                            .toDouble(),
                        child: PendingComposerAttachment(
                          key: ObjectKey(attachment),
                          name:
                              (attachment['name'] ??
                                      attachment['fileName'] ??
                                      '')
                                  .toString()
                                  .trim(),
                          onRemove: uploading
                              ? null
                              : () {
                                  _rebuild(
                                    () => pendingAttachments.removeAt(index),
                                  );
                                  _saveDraftSoon();
                                  final ref = attachment['storageRef'];
                                  if (localReady && ref is String) {
                                    unawaited(
                                      localChat.discardRemovedMedia(ref),
                                    );
                                  }
                                },
                        ),
                      );
                    },
                  ),
                );
              },
            ),
          if (RegExp(
            r'^/[a-z0-9_-]*$',
            caseSensitive: false,
          ).hasMatch(messageController.text))
            TextButton.icon(
              onPressed: () =>
                  _showQuickReplies(query: messageController.text.substring(1)),
              icon: const AppIcon(LucideIcons.zap),
              label: Text(_t('ui.chooseAQuickReply')),
            ),
          if (_mentionCandidates.isNotEmpty)
            ComposerMentionSuggestions(
              matches: _mentionCandidates,
              availableHeight: availableHeight,
              fetchProfileImages: !widget.api.isDemo,
              onSelect: _selectMention,
            ),
          _buildStickerSuggestionBar(),
          _composerInputRow(compact: compact, hasContent: hasMessageContent),
        ],
      ),
    );
  }

  Widget _buildStickerSuggestionBar() {
    final draft = messageController.text.trim();
    if (draft.isEmpty ||
        draft == _dismissedStickerDraft ||
        pendingAttachments.isNotEmpty ||
        uploading ||
        conversationBlocked ||
        !localReady) {
      return const SizedBox.shrink();
    }
    final items = suggestCatalogStickers(_stickerPacks, draft, limit: 6);
    if (items.isEmpty) return const SizedBox.shrink();
    return StickerSuggestionBar(
      items: items,
      onDismiss: () => _rebuild(() => _dismissedStickerDraft = draft),
      onSelect: (selection) async {
        final bundled = bundledStickerForSelection(selection);
        if (bundled != null) {
          await _send(
            stickerSlug: bundled.slug,
            stickerCaptionVi:
                bundled.memeViUrl != null &&
                selection == 'asset:assets${bundled.memeViUrl}',
            replaceDraft: true,
          );
          return;
        }
        await _addGeneratedMedia(
          'sticker.webp',
          'image/webp',
          () => loadCatalogStickerBytes(selection),
        );
      },
    );
  }

  Widget _composerInputRow({required bool compact, required bool hasContent}) {
    // The photo shortcut makes room for the text; "+" still offers it.
    final showsMedia = !hasContent && MediaQuery.sizeOf(context).width >= 340;
    final canTranslateDraft = _translationLetters.hasMatch(
      messageController.text,
    );
    final sovo = context.sovo;
    final disabled = uploading || conversationBlocked || !localReady;
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
      borderSide: BorderSide.none,
    );
    ButtonStyle action(Color color) => IconButton.styleFrom(
      foregroundColor: color,
      backgroundColor: Colors.transparent,
      side: BorderSide.none,
      fixedSize: const Size.square(SocoTokens.touch),
      minimumSize: const Size.square(SocoTokens.touch),
      maximumSize: const Size.square(SocoTokens.touch),
      padding: EdgeInsets.zero,
      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      visualDensity: VisualDensity.standard,
      shape: const CircleBorder(),
    );
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        IconButton(
          key: const ValueKey('composer-plus-action'),
          tooltip: tr(context, 'ui.moreOptions'),
          style: action(sovo.text),
          onPressed: disabled ? null : _showComposerMenu,
          icon: uploading
              ? const SizedBox.square(
                  dimension: 18,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const AppIcon(LucideIcons.plus, size: SocoTokens.iconLg),
        ),
        if (!compact)
          IconButton(
            key: const ValueKey('composer-file-action'),
            tooltip: tr(context, 'ui.attachFile'),
            style: action(sovo.text2),
            onPressed: disabled ? null : _pickAttachment,
            icon: const AppIcon(LucideIcons.paperclip),
          ),
        Expanded(
          child: TextField(
            key: const ValueKey('composer-message-input'),
            controller: messageController,
            focusNode: messageFocus,
            enabled: localReady && !conversationBlocked,
            minLines: 1,
            maxLines: 5,
            maxLength: 4000,
            style: TextStyle(fontSize: 15, height: 22 / 15, color: sovo.text),
            onChanged: (_) => _rebuild(() {}),
            decoration: InputDecoration(
              hintText: compact
                  ? _compactComposerHint()
                  : _composerHint(context),
              hintMaxLines: 1,
              hintStyle: TextStyle(color: sovo.text2),
              counterText: '',
              filled: true,
              fillColor: sovo.surface2,
              isDense: true,
              contentPadding: const EdgeInsets.fromLTRB(14, 11, 0, 11),
              suffixIconConstraints: BoxConstraints.tightFor(
                width:
                    SocoTokens.touch *
                    (1 + (showsMedia ? 1 : 0) + (canTranslateDraft ? 1 : 0)),
                height: SocoTokens.touch,
              ),
              suffixIcon: Row(
                children: [
                  if (canTranslateDraft)
                    IconButton(
                      key: const ValueKey('composer-translate-action'),
                      tooltip: tr(context, 'chat.translateDraft'),
                      style: action(sovo.text2),
                      onPressed: disabled ? null : _translateDraft,
                      icon: const AppIcon(LucideIcons.languages),
                    ),
                  IconButton(
                    key: const ValueKey('composer-emoji-action'),
                    tooltip: _emojiTooltip(),
                    style: action(sovo.text2),
                    onPressed: disabled
                        ? null
                        : () => _showComposerMenu(emojiOnly: true),
                    icon: const AppIcon(LucideIcons.smile),
                  ),
                  if (showsMedia)
                    IconButton(
                      key: const ValueKey('composer-quick-media'),
                      tooltip: tr(context, 'ui.attachMedia'),
                      style: action(sovo.text2),
                      onPressed: disabled
                          ? null
                          : () => _pickAttachment(mediaOnly: true),
                      icon: const AppIcon(LucideIcons.image),
                    ),
                ],
              ),
              border: inputBorder,
              enabledBorder: inputBorder,
              focusedBorder: inputBorder,
              disabledBorder: inputBorder,
            ),
          ),
        ),
        if (hasContent)
          IconButton(
            key: const ValueKey('composer-primary-action'),
            tooltip: tr(context, 'chat.composer.send'),
            style: action(Colors.white),
            onPressed: disabled ? null : () => _send(),
            // 40 px disc inside the 44 px touch target.
            icon: Container(
              width: SocoTokens.controlMd,
              height: SocoTokens.controlMd,
              decoration: BoxDecoration(
                color: disabled ? sovo.text2 : sovo.primary,
                shape: BoxShape.circle,
              ),
              child: const Center(
                child: AppIcon(LucideIcons.sendHorizontal, color: Colors.white),
              ),
            ),
          )
        else
          IconButton(
            key: const ValueKey('composer-voice-action'),
            tooltip: _voiceTooltip(),
            style: action(sovo.accent),
            onPressed: disabled ? null : _recordVoice,
            icon: const AppIcon(LucideIcons.mic, size: SocoTokens.iconLg),
          ),
      ],
    );
  }
}

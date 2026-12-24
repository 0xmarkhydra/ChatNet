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
                  title: const Text('Tin nhắn nhanh'),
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
                            decoration: const InputDecoration(
                              labelText: 'Từ khóa (vd: camon)',
                            ),
                            validator: (value) =>
                                RegExp(
                                  r'^[a-z0-9_-]{1,32}$',
                                ).hasMatch(value ?? '')
                                ? null
                                : 'Chỉ dùng a-z, 0-9, _ và -',
                            onChanged: (value) => shortcut = value.trim(),
                          ),
                          TextFormField(
                            initialValue: body,
                            maxLength: 4000,
                            maxLines: 3,
                            decoration: const InputDecoration(
                              labelText: 'Nội dung',
                            ),
                            validator: (value) => (value ?? '').trim().isEmpty
                                ? 'Nhập nội dung'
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
                      child: const Text('Hủy'),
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
                      child: const Text('Lưu'),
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
                if (mounted) _show('Không lưu được tin nhắn nhanh: $error');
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
                if (mounted) _show('Không xóa được tin nhắn nhanh: $error');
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
                      title: 'Tin nhắn nhanh',
                      onClose: () => Navigator.pop(sheetContext),
                      action: IconButton(
                        icon: const Icon(Icons.add),
                        tooltip: 'Tạo mẫu',
                        onPressed: () => edit(null),
                      ),
                    ),
                    Expanded(
                      child: visible.isEmpty
                          ? const EmptyState(
                              icon: Icons.flash_on_outlined,
                              title: 'Chưa có mẫu phù hợp',
                              description:
                                  'Tạo mẫu để chèn nội dung nhanh bằng /từ khóa.',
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
                                                tooltip: 'Sửa mẫu',
                                                onPressed: () => edit(item),
                                              ),
                                              IconButton(
                                                icon: const Icon(
                                                  Icons.delete_outline,
                                                ),
                                                tooltip: 'Xóa mẫu',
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
        _setState(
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
      if (mounted) _show('Không tải được tin nhắn nhanh: $error');
    }
  }

  Future<void> _addGeneratedMedia(
    String name,
    String mime,
    Future<Uint8List?> Function() choose,
  ) async {
    final roomId = active?['id'];
    final channel = selectedChannelId;
    final epoch = widget.api.generation;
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
        widget.api.generation == epoch;
    var ownUpload = false;
    try {
      final data = await choose();
      if (data == null || !current()) return;
      ownUpload = true;
      _setState(() => uploading = true);
      final attachment = await widget.api.upload('chat', name, mime, data);
      if (current()) {
        _setState(() => pendingAttachments.add(attachment));
        _saveDraftSoon();
      }
    } catch (e) {
      if (current()) _show(e.toString());
    } finally {
      if (ownUpload && mounted && widget.api.generation == epoch && uploading) {
        _setState(() => uploading = false);
      }
    }
  }

  Future<void> _openComposerPanel(String tab, bool Function() current) async {
    if (tab == 'emoji') return _showComposerMenu(emojiOnly: true);
    final choice = tab == 'sticker'
        ? await showStickerPicker(context)
        : await showGiphyPicker(context);
    if (!mounted || choice == null || !current()) return;
    if (choice.startsWith('@tab:')) {
      return _openComposerPanel(choice.substring(5), current);
    }
    if (tab == 'sticker') {
      await _addGeneratedMedia(
        'sticker.png',
        'image/png',
        () => createStickerPng(choice),
      );
    } else if (isGiphyMedia(choice)) {
      final old = messageController.text;
      messageController.text = old.isEmpty ? choice : '$old\n$choice';
      messageController.selection = TextSelection.collapsed(
        offset: messageController.text.length,
      );
      _setState(() {});
      _saveDraftSoon();
    }
  }

  Widget _composerMenuPanel(Json room) {
    void onPick(String action) {
      _setState(() => _composerMenuOpen = false);
      unawaited(_runComposerAction(action));
    }

    return Container(
      key: const ValueKey('composer-menu-panel'),
      color: context.sovo.surface,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: LayoutBuilder(
        builder: (context, constraints) {
          // Tiles keep their usual shape, but grow with larger text so the
          // two-line labels never clip (Emoji, voice etc. live only here).
          final cellWidth = (constraints.maxWidth - SocoTokens.space2 * 2) / 3;
          final labelHeight =
              MediaQuery.textScalerOf(context).scale(SocoTokens.caption) *
              1.35 *
              2;
          final needed =
              SocoTokens.iconLg + SocoTokens.space1 + labelHeight + 12;
          final extent = needed > cellWidth / 1.35 ? needed : cellWidth / 1.35;
          return GridView(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 3,
              mainAxisExtent: extent,
              mainAxisSpacing: SocoTokens.space2,
              crossAxisSpacing: SocoTokens.space2,
            ),
            children: [
              for (final item in <(String, String, IconData)>[
                ('media', 'Ảnh / video', LucideIcons.images),
                ('file', 'Tệp', LucideIcons.paperclip),
                ('voice', 'Ghi âm', LucideIcons.mic),
                ('@tab:emoji', 'Emoji', LucideIcons.smile),
                ('sticker', 'Sticker', LucideIcons.sticker),
                ('gif', 'GIF', LucideIcons.imagePlay),
                ('quick', 'Tin nhắn nhanh', LucideIcons.zap),
                (
                  'contact',
                  tr(context, 'chat.contactCard'),
                  LucideIcons.userRound,
                ),
                ('schedule', 'Hẹn giờ gửi', LucideIcons.clock),
                if (room['type'] == 'group') ...[
                  ('poll', 'Bình chọn', LucideIcons.chartNoAxesColumn),
                  ('note', 'Ghi chú nhóm', LucideIcons.fileText),
                  ('reminder', 'Nhắc hẹn nhóm', LucideIcons.calendar),
                ],
              ])
                Material(
                  color: context.sovo.isDark
                      ? context.sovo.surface2
                      : context.sovo.bg,
                  borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                    onTap: () => onPick(item.$1),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        AppIcon(
                          item.$3,
                          color: context.sovo.accent,
                          size: SocoTokens.iconLg,
                        ),
                        const SizedBox(height: SocoTokens.space1),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          child: Text(
                            item.$2,
                            textAlign: TextAlign.center,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: SocoTokens.caption,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }

  /// The full menu sits under the composer so the input stays visible;
  /// only the emoji list still opens as a sheet.
  Future<void> _showComposerMenu({bool emojiOnly = false}) async {
    if (!emojiOnly) {
      if (active == null || conversationBlocked) return;
      _setState(() => _composerMenuOpen = !_composerMenuOpen);
      return;
    }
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
    final action = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: FractionallySizedBox(
          heightFactor: emojiOnly ? .46 : .72,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 18),
            children: [
              if (emojiOnly) const ComposerPanelTabs(current: 'emoji'),
              if (emojiOnly)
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
        await _send(sharedText: contactCardUrl(username));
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
    _ => 'Nhắn tin',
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
    _ChatScreenState._wallpapers[name] ?? _ChatScreenState._defaultWallpaper,
    (c) => _ChatScreenState._darkWallpapers[name] ?? c.bg,
  );

  void _foldComposerActions() {
    if (messageController.text == _composerText) return;
    _composerText = messageController.text;
    _composerActionsExpanded = false;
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
    _setState(() {});
  }

  Widget _composer({required double availableHeight}) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
    // Below this, the mic squeezes the input; the + menu keeps every action.
    final narrow = MediaQuery.sizeOf(context).width < 340;
    final scheme = Theme.of(context).colorScheme;
    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
      borderSide: BorderSide.none,
    );
    final hasMessageContent =
        messageController.text.trim().isNotEmpty ||
        pendingAttachments.isNotEmpty;
    return Container(
      key: const ValueKey('conversation-composer'),
      decoration: compact
          ? BoxDecoration(color: _wallpaperColor(active?['wallpaper']))
          : null,
      padding: EdgeInsets.fromLTRB(
        compact ? 8 : 11,
        compact ? 6 : (replyingTo == null ? 9 : 6),
        compact ? 8 : 11,
        MediaQuery.paddingOf(context).bottom + (compact ? 6 : 9),
      ),
      child: Column(
        children: [
          if (replyingTo case final reply?)
            ComposerReplyPreview(
              key: const ValueKey('composer-reply-preview'),
              sender: (reply['senderDisplayName'] ?? reply['sender'] ?? '')
                  .toString()
                  .trim(),
              quote: reply['text']?.toString().trim() ?? '',
              onClear: () {
                _setState(() => replyingTo = null);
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
                                  _setState(
                                    () => pendingAttachments.removeAt(index),
                                  );
                                  _saveDraftSoon();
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
              label: const Text('Chọn tin nhắn nhanh'),
            ),
          if (_mentionCandidates.isNotEmpty)
            ComposerMentionSuggestions(
              matches: _mentionCandidates,
              availableHeight: availableHeight,
              fetchProfileImages: !widget.api.isDemo,
              onSelect: _selectMention,
            ),
          if (_composerMenuOpen && active != null) _composerMenuPanel(active!),
          ListenableBuilder(
            listenable: messageFocus,
            builder: (context, _) {
              final typing =
                  compact &&
                  (messageController.text.isNotEmpty ||
                      (messageFocus.hasFocus &&
                          (MediaQuery.viewInsetsOf(context).bottom > 0 ||
                              _keyboardVisible)));
              final actionsShown = !typing || _composerActionsExpanded;
              final canTranslateDraft = _ChatScreenState._translationLetters
                  .hasMatch(messageController.text);
              final disabled = uploading || conversationBlocked || !localReady;
              final duration = MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : SocoTokens.motionNormal;
              final actionStyle = IconButton.styleFrom(
                foregroundColor: context.sovo.accent,
                backgroundColor: Colors.transparent,
                fixedSize: const Size.square(SocoTokens.touch),
                minimumSize: const Size.square(SocoTokens.touch),
                maximumSize: const Size.square(SocoTokens.touch),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                shape: const CircleBorder(),
              );
              final quickActions = !actionsShown
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: const ValueKey('composer-quick-media'),
                          tooltip: tr(context, 'ui.attachMedia'),
                          style: actionStyle,
                          onPressed: disabled
                              ? null
                              : () => _pickAttachment(mediaOnly: true),
                          icon: const AppIcon(LucideIcons.images, size: 21),
                        ),
                        if (!compact)
                          IconButton(
                            key: ValueKey('composer-file-action'),
                            tooltip: tr(context, 'ui.attachFile'),
                            style: actionStyle,
                            onPressed: disabled ? null : _pickAttachment,
                            icon: const AppIcon(
                              LucideIcons.paperclip,
                              size: 21,
                            ),
                          ),
                        if (!narrow)
                          IconButton(
                            key: const ValueKey('composer-voice-action'),
                            tooltip: _voiceTooltip(),
                            style: actionStyle,
                            onPressed: disabled ? null : _recordVoice,
                            icon: const AppIcon(LucideIcons.mic, size: 21),
                          ),
                      ],
                    );
              return Row(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  if (!actionsShown)
                    IconButton(
                      key: const ValueKey('composer-expand-actions'),
                      tooltip: tr(context, 'ui.moreOptions'),
                      style: actionStyle,
                      onPressed: disabled
                          ? null
                          : () => _setState(
                              () => _composerActionsExpanded = true,
                            ),
                      icon: const AppIcon(LucideIcons.chevronRight, size: 24),
                    )
                  else
                    IconButton(
                      key: ValueKey('composer-plus-action'),
                      tooltip: tr(context, 'ui.moreOptions'),
                      style: actionStyle,
                      onPressed: disabled ? null : () => _showComposerMenu(),
                      icon: uploading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : AnimatedRotation(
                              turns: 0,
                              duration: duration,
                              curve: Curves.easeOutCubic,
                              child: const AppIcon(LucideIcons.plus, size: 24),
                            ),
                    ),
                  if (duration == Duration.zero)
                    quickActions
                  else
                    AnimatedSize(
                      duration: duration,
                      curve: Curves.easeInOutCubic,
                      alignment: Alignment.centerLeft,
                      child: quickActions,
                    ),
                  const SizedBox(width: SocoTokens.space1),
                  Expanded(
                    child: TextField(
                      key: const ValueKey('composer-message-input'),
                      controller: messageController,
                      focusNode: messageFocus,
                      enabled: localReady && !conversationBlocked,
                      minLines: 1,
                      maxLines: 5,
                      maxLength: 4000,
                      style: TextStyle(
                        fontSize: 15,
                        height: 22 / 15,
                        color: compact ? scheme.onSurface : null,
                      ),
                      onChanged: (_) => _setState(() {}),
                      decoration: InputDecoration(
                        hintText: compact
                            ? _compactComposerHint()
                            : _composerHint(context),
                        hintMaxLines: 1,
                        hintStyle: compact
                            ? TextStyle(color: scheme.onSurfaceVariant)
                            : null,
                        counterText: '',
                        filled: true,
                        fillColor: context.sovo.isDark
                            ? context.sovo.surface2
                            : compact
                            ? context.sovo.surface
                            : SocoTokens.surfaceInput,
                        isDense: true,
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: SocoTokens.space3,
                          vertical: 11,
                        ),
                        suffixIconConstraints: BoxConstraints.tightFor(
                          width: SocoTokens.touch * (canTranslateDraft ? 2 : 1),
                          height: SocoTokens.touch,
                        ),
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (canTranslateDraft)
                              IconButton(
                                key: const ValueKey(
                                  'composer-translate-action',
                                ),
                                tooltip: tr(context, 'chat.translateDraft'),
                                style: actionStyle,
                                onPressed: disabled ? null : _translateDraft,
                                icon: const AppIcon(
                                  LucideIcons.languages,
                                  size: 21,
                                ),
                              ),
                            IconButton(
                              key: const ValueKey('composer-emoji-action'),
                              tooltip: _emojiTooltip(),
                              style: actionStyle,
                              onPressed: disabled
                                  ? null
                                  : () => _showComposerMenu(emojiOnly: true),
                              icon: const AppIcon(LucideIcons.smile, size: 21),
                            ),
                          ],
                        ),
                        border: inputBorder,
                        enabledBorder: inputBorder,
                        focusedBorder: inputBorder,
                      ),
                    ),
                  ),
                  const SizedBox(width: SocoTokens.space1),
                  IconButton(
                    key: const ValueKey('composer-primary-action'),
                    tooltip: hasMessageContent ? 'Gửi tin nhắn' : 'Gửi Like',
                    style: actionStyle,
                    onPressed: disabled
                        ? null
                        : hasMessageContent
                        ? () => _send()
                        : () => _send(quickLike: true),
                    icon: hasMessageContent
                        ? const AppIcon(LucideIcons.send, size: 21)
                        : const AppIcon(LucideIcons.thumbsUp, size: 21),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

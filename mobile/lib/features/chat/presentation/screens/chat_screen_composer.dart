part of '../../../../chat_screen.dart';

/// Composer tools: emoji, quick actions, generated media, voice and attachments.
mixin _ChatComposer on _ChatScreenBase {
  @override
  bool _composerToolsExpanded = false;

  Future<void> _pickAttachment({bool mediaOnly = false}) async {
    final roomId = active?['id'];
    final channelId = selectedChannelId;
    if (roomId == null || uploading) return;
    final remaining = 10 - pendingAttachments.length;
    if (remaining <= 0) {
      _show('Một tin nhắn có tối đa 10 tệp đính kèm.');
      return;
    }
    final files = await FilePicker.pickFiles(
      type: mediaOnly ? FileType.media : FileType.any,
    );
    if (files.isEmpty ||
        !mounted ||
        active?['id'] != roomId ||
        selectedChannelId != channelId) {
      return;
    }
    setState(() => uploading = true);
    try {
      final staged = <Json>[];
      for (final file in files.take(remaining)) {
        final bytes = await file.readAsBytes();
        staged.add(
          await widget.api.upload(
            'chat',
            file.name,
            lookupMimeType(file.name, headerBytes: bytes) ??
                'application/octet-stream',
            bytes,
          ),
        );
      }
      if (mounted &&
          active?['id'] == roomId &&
          selectedChannelId == channelId) {
        setState(() => pendingAttachments.addAll(staged));
        _saveDraftSoon();
      }
    } catch (value) {
      _show(value.toString());
    } finally {
      if (mounted) setState(() => uploading = false);
    }
  }

  void _insertEmoji(String emoji) {
    final selection = messageController.selection;
    final text = messageController.text;
    final start = selection.isValid ? selection.start : text.length;
    final end = selection.isValid ? selection.end : start;
    final updated = text.replaceRange(start, end, emoji);
    if (updated.length > 4000) return;
    messageController.value = TextEditingValue(
      text: updated,
      selection: TextSelection.collapsed(offset: start + emoji.length),
    );
    setState(() {});
    _saveDraftSoon();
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
      setState(() => uploading = true);
      final attachment = await widget.api.upload('chat', name, mime, data);
      if (current()) {
        setState(() => pendingAttachments.add(attachment));
        _saveDraftSoon();
      }
    } catch (e) {
      if (current()) _show(e.toString());
    } finally {
      if (ownUpload && mounted && widget.api.generation == epoch && uploading) {
        setState(() => uploading = false);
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
      setState(() {});
      _saveDraftSoon();
    }
  }

  Widget _composerMenuPanel(Json room) {
    void onPick(String action) {
      setState(() => _composerMenuOpen = false);
      unawaited(_runComposerAction(action));
    }

    final viewport = MediaQuery.sizeOf(context);
    // Scaffold strips the keyboard inset from its body's MediaQuery, so read
    // it from the view to cap the panel against the space really left.
    final keyboard = MediaQueryData.fromView(
      View.of(context),
    ).viewInsets.bottom;
    final available = viewport.height - keyboard;
    final compact = viewport.width <= 760;
    return Container(
      key: const ValueKey('composer-menu-panel'),
      constraints: compact ? BoxConstraints(maxHeight: available * 0.4) : null,
      color: Colors.white,
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: GridView.count(
        shrinkWrap: true,
        primary: false,
        crossAxisCount: 3,
        mainAxisExtent: compact
            ? SocoTokens.iconLg +
                  SocoTokens.space4 +
                  MediaQuery.textScalerOf(context).scale(SocoTokens.caption) * 3
            : null,
        childAspectRatio: 1.35,
        mainAxisSpacing: SocoTokens.space2,
        crossAxisSpacing: SocoTokens.space2,
        children: [
          for (final item in <(String, String, IconData)>[
            ('media', 'Ảnh / video', LucideIcons.images),
            ('file', 'Tệp', LucideIcons.paperclip),
            ('voice', 'Ghi âm', LucideIcons.mic),
            ('@tab:emoji', 'Emoji', LucideIcons.smile),
            ('sticker', 'Sticker', LucideIcons.sticker),
            ('gif', 'GIF', LucideIcons.imagePlay),
            ('quick', 'Tin nhắn nhanh', LucideIcons.zap),
            ('schedule', 'Hẹn giờ gửi', LucideIcons.clock),
            if (room['type'] == 'group') ...[
              ('poll', 'Bình chọn', LucideIcons.chartNoAxesColumn),
              ('note', 'Ghi chú nhóm', LucideIcons.fileText),
              ('reminder', 'Nhắc hẹn nhóm', LucideIcons.calendar),
            ],
          ])
            Material(
              color: socoCanvas,
              borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
              child: InkWell(
                borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                onTap: () => onPick(item.$1),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AppIcon(item.$3, color: socoBlue, size: SocoTokens.iconLg),
                    const SizedBox(height: SocoTokens.space1),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      child: Text(
                        item.$2,
                        textAlign: TextAlign.center,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: SocoTokens.caption),
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  @override
  bool _composerMenuOpen = false;

  /// The full menu sits under the composer so the input stays visible;
  /// only the emoji list still opens as a sheet.
  Future<void> _showComposerMenu({bool emojiOnly = false}) async {
    if (!emojiOnly) {
      if (active == null || conversationBlocked) return;
      setState(() => _composerMenuOpen = !_composerMenuOpen);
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

  @override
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
}

part of '../../../../chat_screen.dart';

/// The composer row: reply and attachment previews, tools, text field and
/// the send or like button. State lives in chat_screen_composer.dart.
extension _ChatComposerView on _ChatScreenState {
  Widget _composer({required double availableHeight}) {
    final compact = MediaQuery.sizeOf(context).width <= 760;
    final scheme = Theme.of(context).colorScheme;
    OutlineInputBorder inputBorder({bool focused = false}) =>
        OutlineInputBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
          borderSide: !compact
              ? BorderSide.none
              : BorderSide(
                  color: focused ? scheme.primary : scheme.outlineVariant,
                ),
        );
    final hasMessageContent =
        messageController.text.trim().isNotEmpty ||
        pendingAttachments.isNotEmpty;
    return Container(
      key: const ValueKey('conversation-composer'),
      decoration: compact
          ? BoxDecoration(
              color: scheme.surface,
              border: Border(top: BorderSide(color: scheme.outlineVariant)),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x0F0F172A),
                  blurRadius: 12,
                  offset: Offset(0, -3),
                ),
              ],
            )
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
                _update(() => replyingTo = null);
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
                                  _update(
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
              label: Text(tr(context, 'chat.composer.quickReplies')),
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
              final showTools = !typing || _composerToolsExpanded;
              final disabled = uploading || conversationBlocked || !localReady;
              final duration = MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : SocoTokens.motionNormal;
              final actionStyle = IconButton.styleFrom(
                foregroundColor: socoBlue,
                backgroundColor: Colors.transparent,
                fixedSize: const Size.square(SocoTokens.touch),
                minimumSize: const Size.square(SocoTokens.touch),
                maximumSize: const Size.square(SocoTokens.touch),
                padding: EdgeInsets.zero,
                tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                visualDensity: VisualDensity.standard,
                shape: const CircleBorder(),
              );
              final Widget tools = !showTools
                  ? const SizedBox.shrink()
                  : Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          key: const ValueKey('composer-quick-media'),
                          tooltip: tr(context, 'chat.composer.attachMedia'),
                          style: actionStyle,
                          onPressed: disabled
                              ? null
                              : () => _pickAttachment(mediaOnly: true),
                          icon: const AppIcon(LucideIcons.images, size: 21),
                        ),
                        IconButton(
                          key: const ValueKey('composer-file-action'),
                          tooltip: tr(context, 'ui.attachFile'),
                          style: actionStyle,
                          onPressed: disabled ? null : _pickAttachment,
                          icon: const AppIcon(LucideIcons.paperclip, size: 21),
                        ),
                        IconButton(
                          key: const ValueKey('composer-voice-action'),
                          tooltip: _voiceTooltip(),
                          style: actionStyle,
                          onPressed: disabled ? null : _recordVoice,
                          icon: const AppIcon(LucideIcons.mic, size: 21),
                        ),
                      ],
                    );
              return TextFieldTapRegion(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    IconButton(
                      key: const ValueKey('composer-plus-action'),
                      tooltip: !showTools
                          ? tr(context, 'chat.composer.showTools')
                          : tr(context, 'chat.composer.moreTools'),
                      style: actionStyle,
                      onPressed: disabled
                          ? null
                          : !showTools
                          ? () => _update(() => _composerToolsExpanded = true)
                          : () => _showComposerMenu(),
                      icon: uploading
                          ? const SizedBox.square(
                              dimension: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : AppIcon(
                              showTools
                                  ? LucideIcons.plus
                                  : LucideIcons.chevronRight,
                              size: 24,
                            ),
                    ),
                    // A zero-length AnimatedSize relayouts itself mid-layout,
                    // so reduced motion swaps the tools without it.
                    if (duration == Duration.zero)
                      tools
                    else
                      AnimatedSize(
                        duration: duration,
                        curve: Curves.easeInOutCubic,
                        alignment: Alignment.centerLeft,
                        child: tools,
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
                        onTap: () {
                          if (_composerToolsExpanded) {
                            _update(() => _composerToolsExpanded = false);
                          }
                        },
                        onChanged: (_) {
                          if (_persistEditsAfterLegacyRebind) _saveDraftSoon();
                          _update(() {});
                        },
                        decoration: InputDecoration(
                          hintText: compact
                              ? _compactComposerHint()
                              : _composerHint(context),
                          hintStyle: compact
                              ? TextStyle(color: scheme.onSurfaceVariant)
                              : null,
                          counterText: '',
                          filled: true,
                          fillColor: compact
                              ? scheme.surfaceContainerLow
                              : SocoTokens.surfaceInput,
                          isDense: true,
                          contentPadding: EdgeInsets.symmetric(
                            horizontal: SocoTokens.space3,
                            vertical: compact ? 15 : 11,
                          ),
                          suffixIconConstraints: const BoxConstraints.tightFor(
                            width: SocoTokens.touch,
                            height: SocoTokens.touch,
                          ),
                          suffixIcon: IconButton(
                            key: const ValueKey('composer-emoji-action'),
                            tooltip: _emojiTooltip(),
                            style: actionStyle,
                            onPressed: disabled
                                ? null
                                : () => _showComposerMenu(emojiOnly: true),
                            icon: const AppIcon(LucideIcons.smile, size: 21),
                          ),
                          border: inputBorder(),
                          enabledBorder: inputBorder(),
                          focusedBorder: inputBorder(focused: true),
                        ),
                      ),
                    ),
                    const SizedBox(width: SocoTokens.space1),
                    IconButton(
                      key: const ValueKey('composer-primary-action'),
                      tooltip: tr(
                        context,
                        hasMessageContent
                            ? 'chat.composer.send'
                            : 'chat.composer.sendLike',
                      ),
                      style: compact && hasMessageContent
                          ? actionStyle.copyWith(
                              foregroundColor: WidgetStateProperty.resolveWith(
                                (states) =>
                                    states.contains(WidgetState.disabled)
                                    ? null
                                    : scheme.onPrimary,
                              ),
                              backgroundColor: WidgetStateProperty.resolveWith(
                                (states) =>
                                    states.contains(WidgetState.disabled)
                                    ? null
                                    : scheme.primary,
                              ),
                            )
                          : actionStyle,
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
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}

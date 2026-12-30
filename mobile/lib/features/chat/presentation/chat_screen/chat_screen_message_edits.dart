part of '../../../../chat_screen.dart';

/// Editing, recalling, reacting to and forwarding messages.
extension _ChatMessageEdits on _ChatScreenState {
  Future<void> _edit(Json message) async {
    final originalText = message['text']?.toString() ?? '';
    var draft = originalText;
    final text = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_t('ui.editMessage')),
        content: TextFormField(
          initialValue: originalText,
          onChanged: (value) => draft = value,
          autofocus: true,
          maxLength: 4000,
          minLines: 1,
          maxLines: 5,
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(_t('common.cancel')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, draft.trim()),
            child: Text(_t('friend.save')),
          ),
        ],
      ),
    );
    if (text == null || text.isEmpty || text == message['text']) return;
    try {
      final updated = object(
        await widget.api.request('PATCH', '/api/messages/${message['id']}', {
          'text': text,
        }),
      );
      _replaceMessage(updated);
    } catch (value) {
      _show(value.toString());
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

  String _reactionKey(Json message) =>
      '${widget.api.generation}:${message['id']}';

  List<Json> _visibleReactions(Json message) =>
      _pendingReactions[_reactionKey(message)] ?? objects(message['reactions']);

  /// The server keeps one reaction per viewer and toggles the same emoji
  /// off. Every tap updates the screen at once; the requests then follow
  /// the latest wish, so quick changes ("❤️ then 😂", or a tap to undo)
  /// are never lost, and a burst of taps costs at most one extra request.
  Future<void> _react(Json message, String emoji) async {
    final api = widget.api;
    final epoch = api.generation;
    final key = _reactionKey(message);
    final id = message['id'];
    final visible = _visibleReactions(message);
    final wanted = mineReactionEmoji(visible) == emoji ? null : emoji;
    final burstKey = '$id:$emoji';
    _rebuild(() {
      _pendingReactions[key] = optimisticMessageReactions(visible, emoji);
      _reactionTargets[key] = wanted;
      _reactionBursts.removeWhere(
        (_, start) => DateTime.now().difference(start) > ReactionBurst.duration,
      );
      if (wanted != null) {
        _reactionBursts[burstKey] = DateTime.now();
      } else {
        _reactionBursts.remove(burstKey);
      }
    });
    if (wanted != null) unawaited(HapticFeedback.lightImpact());
    // A request for this message is already running; it reads the new wish
    // when it returns.
    if (!_reactionsInFlight.add(key)) return;
    bool current() =>
        mounted && identical(api, widget.api) && api.generation == epoch;
    Json? shown() => [
      ...messages,
      ...pinnedMessages.map((pin) => object(pin['message'])),
    ].where((row) => row['id'] == id).firstOrNull;
    Json server = shown() ?? message;
    try {
      // Each round moves the server one step towards the wish; two rounds
      // cover any change, the rest guards against a misbehaving server.
      for (var round = 0; round < 4 && current(); round++) {
        final want = _reactionTargets[key];
        final have = mineReactionEmoji(objects(server['reactions']));
        if (want == have) break;
        server = object(
          await api.request('POST', '/api/messages/$id/reactions', {
            // Sending the current emoji again takes it off.
            'emoji': want ?? have,
          }),
        );
        if (!current()) break;
        // A realtime update that already has this change is at least as new
        // as the answer and may hold a later reaction from someone else.
        final row = shown();
        if (row == null ||
            mineReactionEmoji(objects(row['reactions'])) !=
                mineReactionEmoji(objects(server['reactions']))) {
          _replaceMessage(server);
        }
      }
    } catch (_) {
      if (mounted && current()) {
        _reactionBursts.remove(burstKey);
        _show(tr(context, 'feedx.reactionFailed'));
      }
    } finally {
      // Nothing awaits between the last check above and here, so no tap can
      // slip in after the loop decided it was done.
      _reactionsInFlight.remove(key);
      _reactionTargets.remove(key);
      if (mounted) {
        _rebuild(() => _pendingReactions.remove(key));
      } else {
        _pendingReactions.remove(key);
      }
    }
  }

  void _replaceMessage(Json updated) {
    if (!mounted) return;
    // A reaction-only change keeps the rest of the message as it is, so
    // freshly re-signed media links do not reload images on every tap.
    Json merged(Json item) => isReactionOnlyUpdate(item, updated)
        ? {...item, 'reactions': updated['reactions']}
        : updated;
    _rebuild(() {
      messages = [
        for (final item in messages)
          if (item['id'] == updated['id']) merged(item) else item,
      ];
      pinnedMessages = [
        for (final pin in pinnedMessages)
          if (object(pin['message'])['id'] == updated['id'])
            {...pin, 'message': merged(object(pin['message']))}
          else
            pin,
      ];
      final search = serverSearchResults;
      if (search != null) {
        serverSearchResults = [
          for (final item in search)
            if (item['id'] == updated['id']) merged(item) else item,
        ];
      }
    });
  }

  /// Someone reacted to a message in the open timeline: patch that one
  /// message instead of reloading the inbox and the whole history.
  bool _patchReactionUpdate(Json event) {
    final message = object(event['message']);
    final room = active?['id'];
    if (message.isEmpty || room == null) return false;
    if ((event['conversationId'] ?? message['conversationId']) != room) {
      return false;
    }
    final channel = (message['channelId'] as num?)?.toInt() ?? 0;
    if (channel != selectedChannelId) return false;
    final existing = messages
        .where((row) => row['id'] == message['id'])
        .firstOrNull;
    if (existing == null || !isReactionOnlyUpdate(existing, message)) {
      return false;
    }
    _replaceMessage(message);
    return true;
  }

  Future<void> _forwardMessage(
    Json message, {
    List<Json> rest = const [],
  }) async {
    var searchQuery = '';
    var busy = false;
    var failure = '';
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, refreshSheet) {
          final needle = searchQuery.trim().toLowerCase();
          final destinations = conversations
              .where(
                (room) =>
                    room['blockedByMe'] != true &&
                    room['blockedByOther'] != true &&
                    (room['name']?.toString() ?? '').toLowerCase().contains(
                      needle,
                    ),
              )
              .toList();

          Future<void> send(Json destination) async {
            if (busy || message['deleted'] == true) return;
            refreshSheet(() {
              busy = true;
              failure = '';
            });
            try {
              for (final item in [message, ...rest]) {
                await widget.api.request(
                  'POST',
                  '/api/conversations/${destination['id']}/messages',
                  {
                    'clientId': DateTime.now().microsecondsSinceEpoch
                        .toString(),
                    'text': item['text']?.toString() ?? '',
                    'forwarded': true,
                    // The server copies attachments from the source message.
                    'forwardSourceMessageId': item['id'],
                  },
                );
              }
              if (!sheetContext.mounted) return;
              Navigator.pop(sheetContext);
              _show(
                _t(
                  'ui.forwardedTo',
                ).replaceFirst('{name}', '${destination['name']}'),
              );
              unawaited(_refresh());
            } catch (error) {
              if (sheetContext.mounted) {
                refreshSheet(() => failure = error.toString());
              }
            } finally {
              if (sheetContext.mounted) refreshSheet(() => busy = false);
            }
          }

          return Padding(
            padding: EdgeInsets.only(
              bottom: MediaQuery.viewInsetsOf(sheetContext).bottom
                  .clamp(0.0, MediaQuery.sizeOf(sheetContext).height * .32)
                  .toDouble(),
            ),
            child: SizedBox(
              height:
                  (MediaQuery.sizeOf(sheetContext).height -
                      MediaQuery.viewInsetsOf(sheetContext).bottom
                          .clamp(
                            0.0,
                            MediaQuery.sizeOf(sheetContext).height * .32,
                          )
                          .toDouble()) *
                  .7,
              child: Column(
                children: [
                  Padding(
                    padding: EdgeInsets.symmetric(horizontal: 18, vertical: 7),
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: Text(
                        _t('ui.forwardMessage'),
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: context.sovo.text,
                          fontSize: 18,
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(18, 3, 18, 12),
                    child: Text(
                      message['text']?.toString().isNotEmpty == true
                          ? message['text'].toString()
                          : _t('chat.pins.attachment'),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: context.sovo.text2),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    child: TextField(
                      autofocus: true,
                      onChanged: (value) =>
                          refreshSheet(() => searchQuery = value),
                      decoration: InputDecoration(
                        prefixIcon: AppIcon(LucideIcons.search),
                        hintText: _t('ui.searchPeopleOrGroups'),
                      ),
                    ),
                  ),
                  if (failure.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        failure,
                        style: const TextStyle(color: Colors.redAccent),
                      ),
                    ),
                  if (busy) const LinearProgressIndicator(minHeight: 2),
                  Expanded(
                    child: ListView.builder(
                      padding: const EdgeInsets.symmetric(vertical: 7),
                      itemCount: destinations.length,
                      itemBuilder: (_, index) {
                        final room = destinations[index];
                        return ListTile(
                          enabled: !busy,
                          leading: UserAvatar(
                            name: room['name']?.toString() ?? '',
                            username: room['otherUsername']?.toString(),
                            group: room['type'] == 'group',
                            size: 43,
                            fetchProfileImage: !widget.api.isDemo,
                          ),
                          title: Text(
                            room['name']?.toString() ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                          subtitle: Text(
                            room['type'] == 'group'
                                ? _t('callHistory.group')
                                : _t('ui.direct'),
                          ),
                          trailing: AppIcon(
                            LucideIcons.arrowRight,
                            color: context.sovo.accent,
                          ),
                          onTap: () => send(room),
                        );
                      },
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

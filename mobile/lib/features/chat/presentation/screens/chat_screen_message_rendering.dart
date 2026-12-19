part of '../../../../chat_screen.dart';

/// Small timeline pieces: row keys, delivery labels, dividers and reply previews.
mixin _ChatMessageRendering on _ChatScreenBase {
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
              'replyToDisplayName': object(row['reply'])['senderDisplayName'],
              'replyToText': object(row['reply'])['text'],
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
      _ => ('Đang gửi', 'Đã gửi', 'Đã xem', 'Không gửi được'),
    };
    return switch (state) {
      'failed' => labels.$4,
      'seen' => labels.$3,
      'sent' => labels.$2,
      _ => labels.$1,
    };
  }

  Widget _olderControl() => hasOlderMessages && !searchingMessages
      ? TextButton(
          onPressed: olderLoading ? null : _loadOlderMessages,
          child: Text(olderLoading ? 'Đang tải…' : 'Tải thêm tin nhắn cũ'),
        )
      : const SizedBox.shrink();

  Widget _chatAction({
    required String tooltip,
    required bool compact,
    required bool veryNarrow,
    required VoidCallback onPressed,
    required IconData icon,
    Key? key,
  }) {
    final size = Size.square(compact ? SocoTokens.touch : SocoTokens.controlMd);
    return IconButton(
      key: key,
      tooltip: tooltip,
      onPressed: onPressed,
      style: IconButton.styleFrom(
        foregroundColor: const Color(0xFF3265D7),
        backgroundColor: Colors.transparent,
        minimumSize: size,
        maximumSize: size,
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        shape: const CircleBorder(),
      ),
      icon: AppIcon(
        icon,
        size: compact ? SocoTokens.iconMd : SocoTokens.iconLg,
      ),
    );
  }

  Widget _dayDivider([String label = 'Cuộc trò chuyện']) {
    return Center(
      child: Container(
        key: ValueKey('conversation-day-divider-$label'),
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 5),
        decoration: BoxDecoration(
          color: const Color(0xE6FFFFFF),
          border: Border.all(color: const Color(0xFFE5EAF2)),
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [
            BoxShadow(
              color: Color(0x0A3C5064),
              blurRadius: 8,
              offset: Offset(0, 2),
            ),
          ],
        ),
        child: Text(
          label,
          style: const TextStyle(color: Color(0xFF7D8998), fontSize: 11),
        ),
      ),
    );
  }

  Future<void> _openStoryReference(Json story, Object? roomId) async {
    if (!mounted ||
        !chatVisible ||
        active?['id'] != roomId ||
        conversationBlocked) {
      return;
    }
    final storyId = story['id'] as int;
    final generation = widget.api.generation;
    final author = story['author'] as String;
    await showDialog<void>(
      context: context,
      barrierColor: Colors.black,
      builder: (_) => FeedStoryViewer(
        api: widget.api,
        stories: [story],
        initialIndex: 0,
        referenceMode: true,
        onSeen: (_) {},
        onDelete: (_) {},
        onProfile: (_) {},
        validateReference: () async {
          if (!mounted ||
              widget.api.generation != generation ||
              active?['id'] != roomId ||
              conversationBlocked) {
            return false;
          }
          final fresh = await readStoryReplyReferences(widget.api, [storyId]);
          return mounted &&
              widget.api.generation == generation &&
              active?['id'] == roomId &&
              !conversationBlocked &&
              findStoryReplyReference(fresh, storyId, author) != null;
        },
      ),
    );
  }

  @override
  String _replyAuthor(Json message) => messageAuthorLabel(
    message: message,
    viewer: widget.api.user,
    room: active ?? {},
    fallback: _composerLocale() == 'vi' ? 'Người dùng' : 'User',
  );

  Widget _replyPreview(Json message, {required bool mine}) {
    final sourceId = message['replyToMessageId'];
    final pending = message['_outboxRow'] as Json?;
    final original =
        messages.where((row) => row['id'] == sourceId).firstOrNull ??
        (pending?['reply'] is Map ? object(pending?['reply']) : null);
    final targetUsername = message['replyToSender']?.toString();
    final ownUsername = widget.api.user['username']?.toString();
    final targetId = original?['senderId'];
    final viewerId = widget.api.user['id'];
    final targetIsMe = targetId != null
        ? targetId == viewerId
        : targetUsername != null &&
              targetUsername.isNotEmpty &&
              targetUsername == ownUsername;
    final actorUsername = message['sender']?.toString();
    final targetIsSender = targetId != null
        ? targetId == message['senderId']
        : targetUsername != null &&
              targetUsername.isNotEmpty &&
              targetUsername == actorUsername;
    final target = _replyAuthor({
      'senderId': targetId,
      'sender': targetUsername,
      'senderDisplayName':
          message['replyToDisplayName'] ?? original?['senderDisplayName'],
    });
    final quote = message['replyToText']?.toString().trim() ?? '';
    final vi = _composerLocale() == 'vi';
    final previewText = original?['deleted'] == true
        ? (vi ? 'Tin nhắn đã thu hồi' : 'Message recalled')
        : quote.isNotEmpty
        ? quote
        : objects(original?['attachments']).isNotEmpty
        ? (vi ? 'Tệp đính kèm' : 'Attachment')
        : (vi ? 'Tin nhắn' : 'Message');
    return MessageReplyPreview(
      key: ValueKey('chat-reply-preview-${message['id']}'),
      attribution: replyAttribution(
        locale: _composerLocale(),
        mine: mine,
        targetIsMe: targetIsMe,
        targetIsSender: targetIsSender,
        author: _replyAuthor(message),
        target: target,
      ),
      text: previewText,
      mine: mine,
    );
  }
}

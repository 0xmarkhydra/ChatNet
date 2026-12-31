import 'dart:async';
import 'dart:convert';
import 'dart:math';
import '../api.dart';

/// Session-scoped drafts and durable, idempotent outgoing messages.
class ChatLocalState {
  ChatLocalState(this.api)
    : generation = api.generation,
      key = api.chatStateStorageKey;
  static final _instances = Expando<ChatLocalState>();
  static ChatLocalState shared(Api api) {
    final existing = _instances[api];
    if (existing != null && existing.current) return existing;
    return _instances[api] = ChatLocalState(api);
  }

  final Api api;
  final int generation;
  final String? key;
  final drafts = <String, Json>{};
  // Unsent Story replies are session memory only, never included in persist().
  final storyReplyDrafts =
      <int, ({String text, String? clientId, bool failed})>{};
  final storyReplyInFlight = <int>{};
  final outbox = <Json>[];
  Future<void> _writes = Future.value();
  bool get current => api.generation == generation && api.session != null;
  static String scope(dynamic room, int channel) => '$room:$channel';
  static String clientId() {
    final random = Random.secure();
    return List.generate(
      16,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
  }

  Future<void>? _restoring;
  Future<void> restore() =>
      _restoring ??= _restore().catchError((Object error, StackTrace stack) {
        _restoring = null;
        Error.throwWithStackTrace(error, stack);
      });

  Future<void> _restore() async {
    if (key == null) return;
    final raw = await api.storage.read(key: key!);
    if (!current || raw == null) return;
    final data = object(jsonDecode(raw));
    for (final entry in object(data['drafts']).entries) {
      if (RegExp(r'^[1-9][0-9]*:[0-9]+$').hasMatch(entry.key)) {
        drafts[entry.key] = object(entry.value);
      }
    }
    final ids = <String>{};
    for (final row in objects(data['outbox'])) {
      final id = row['clientId'];
      final body = object(row['body']);
      final recipient = row['recipient'];
      final unresolved =
          row['roomId'] == null &&
          recipient is String &&
          recipient.trim().isNotEmpty &&
          row['channelId'] == 0;
      final resolved = row['roomId'] is num && (row['roomId'] as num) > 0;
      if (id is! String ||
          !RegExp(r'^[a-f0-9]{32}$').hasMatch(id) ||
          !ids.add(id) ||
          body['clientId'] != id ||
          (!unresolved && !resolved) ||
          row['channelId'] is! num ||
          (body['channelId'] != null && body['channelId'] is! num) ||
          (body['channelId'] ?? 0) != row['channelId']) {
        continue;
      }
      outbox.add({
        ...row,
        'status': row['status'] == 'failed' ? 'failed' : 'queued',
      });
      if (outbox.length >= 100) break;
    }
  }

  bool _draining = false;
  bool get draining => _draining;
  final changes = StreamController<Json?>.broadcast();

  /// Verify the direct recipient and encryption mode before persisting a reply.
  Future<int> resolveStoryReplyRoom(String author) async {
    if (!current) throw const ApiError('Session changed.');
    final recipient = author.trim().toLowerCase();
    final room = object(
      await api.request('POST', '/api/conversations/direct', {
        'username': recipient,
      }),
    );
    final id = room['id'];
    if (!current ||
        id is! int ||
        id <= 0 ||
        room['type'] != 'direct' ||
        room['otherUsername']?.toString().toLowerCase() != recipient ||
        room['blockedByMe'] == true ||
        room['blockedByOther'] == true) {
      throw const ApiError('Story reply recipient unavailable.');
    }
    await _requireLegacyStoryReply(id);
    return id;
  }

  Future<void> _requireLegacyStoryReply(int room) async {
    if (!current) throw const ApiError('Session changed.');
    final status = object(
      await api.request('GET', '/api/conversations/$room/e2ee/status'),
    );
    if (!current ||
        status['mode'] != 'legacy' ||
        status['autoEnabled'] == true) {
      throw const ApiError('Story reply encryption not verified.', 409);
    }
  }

  /// Persist before allowing the sender to see the row.
  Future<void> enqueue(Json row) async {
    await restore();
    if (!current) throw const ApiError('Phiên đã thay đổi.');
    final existing = outbox
        .where((item) => item['clientId'] == row['clientId'])
        .firstOrNull;
    if (existing != null) {
      if (row['storyReply'] == true) {
        final prior = object(existing['body']);
        final next = object(row['body']);
        if (existing['roomId'] != row['roomId'] ||
            prior['text'] != next['text'] ||
            prior['replyToStoryId'] != next['replyToStoryId']) {
          throw const ApiError('Conflicting Story reply intent.', 409);
        }
      }
      if (existing['status'] == 'saving') {
        throw const ApiError('Tin nhắn đang được lưu.');
      }
      return;
    }
    if (outbox.length >= 100) throw const ApiError('Hàng đợi đã đầy.');
    row['status'] = 'saving';
    outbox.add(row);
    try {
      await persistQueued(row);
    } catch (_) {
      outbox.remove(row);
      changes.add(null);
      rethrow;
    }
  }

  Future<void> retry(Json row) async {
    if (!current || !outbox.contains(row) || row['status'] != 'failed') return;
    row['status'] = 'saving';
    changes.add(null);
    try {
      await persistQueued(row);
    } catch (_) {
      row['status'] = 'failed';
      changes.add(null);
      rethrow;
    }
  }

  Future<void> persistQueued(Json row) async {
    // Keep the in-memory status non-sendable until storage acknowledges it.
    await persist();
    if (!current) throw const ApiError('Phiên đã thay đổi.');
    row['status'] = 'queued';
    changes.add(null);
  }

  Future<void> drain({required bool Function() foreground}) async {
    if (_draining || !current || !foreground()) return;
    _draining = true;
    try {
      await restore();
      final attempted = <String>{};
      while (current && foreground()) {
        final row = outbox
            .where(
              (item) =>
                  item['status'] == 'queued' &&
                  !attempted.contains(item['clientId']),
            )
            .firstOrNull;
        if (row == null) break;
        attempted.add(row['clientId'] as String);
        var room = row['roomId'];
        final channel = row['channelId'];
        row['status'] = 'sending';
        changes.add(null);
        try {
          if (room == null) {
            final recipient = row['recipient'];
            if (recipient is! String || recipient.trim().isEmpty) {
              row['status'] = 'failed';
              changes.add(null);
              await persist();
              continue;
            }
            final direct = object(
              await api.request('POST', '/api/conversations/direct', {
                'username': recipient,
              }),
            );
            if (!current) return;
            room = direct['id'];
            if (room is! num || room <= 0) {
              throw const ApiError('Không mở được hội thoại.');
            }
            row['roomId'] = room;
            await persist();
            changes.add(null);
            if (!current || !foreground()) {
              row['status'] = 'queued';
              if (current) await persist();
              return;
            }
          }
          final body = object(row['body']);
          final storyId = body['replyToStoryId'];
          if (row['storyReply'] == true || storyId != null) {
            if (room is! int ||
                channel != 0 ||
                body['replyToMessageId'] != null ||
                (storyId != null && (storyId is! int || storyId <= 0))) {
              throw const ApiError('Invalid Story reply intent.', 409);
            }
            await _requireLegacyStoryReply(room);
            if (!current || !foreground()) {
              if (current) {
                row['status'] = 'queued';
                await persist();
              }
              return;
            }
          }
          final result = object(
            await api.request(
              'POST',
              '/api/conversations/$room/messages',
              body,
            ),
          );
          if (!current) return;
          if (result['id'] is! int ||
              (result['id'] as int) <= 0 ||
              result['conversationId'] != room ||
              (result['channelId'] ?? 0) != channel) {
            throw const ApiError('Chưa xác nhận được tin nhắn.');
          }
          if (storyId != null &&
              (result['clientId'] != row['clientId'] ||
                  (result['deleted'] == true
                      ? result['replyToStoryId'] != null
                      : result['replyToStoryId'] != storyId))) {
            throw const ApiError('Unverified Story reply receipt.', 409);
          }
          if (result['clientId'] != row['clientId']) {
            throw const ApiError('Chưa xác nhận được tin nhắn.');
          }
          outbox.remove(row);
          changes.add({
            ...result,
            'conversationId': room,
            'channelId': channel,
          });
          try {
            await persist();
          } catch (_) {
            /* retry with the original clientId on restore */
          }
        } catch (error) {
          if (!current) return;
          final status = error is ApiError ? error.status : null;
          final permanent =
              status != null &&
              status >= 400 &&
              status < 500 &&
              status != 408 &&
              status != 429;
          row['status'] = permanent ? 'failed' : 'queued';
          changes.add(null);
          try {
            await persist();
          } catch (_) {}
          if (!permanent) break;
        }
      }
    } finally {
      _draining = false;
    }
  }

  /// Discard an upload the user took out of the composer. The saved copy must
  /// drop it first, or a restored draft would point at a deleted file. A
  /// scheduled message holds text only, so drafts and the outbox are all uses.
  Future<void> discardRemovedMedia(String ref) async {
    try {
      await persist();
    } catch (_) {
      return;
    }
    bool uses(Json holder) =>
        objects(holder['attachments']).any((item) => item['storageRef'] == ref);
    if (!current ||
        drafts.values.any(uses) ||
        outbox.any((row) => uses(object(row['body'])))) {
      return;
    }
    await api.discardChatMedia([ref], generation);
  }

  Future<void> persist() {
    if (!current) return Future.error(const ApiError('Phiên đã thay đổi.'));
    if (key == null) {
      return api.isDemo
          ? Future.value()
          : Future.error(
              const ApiError('Không xác định được phiên để lưu bản nháp.'),
            );
    }
    final next = _writes.catchError((Object _) {}).then((_) async {
      if (!current) throw const ApiError('Phiên đã thay đổi.');
      final encoded = jsonEncode({'drafts': drafts, 'outbox': outbox});
      await api.storage.write(key: key!, value: encoded);
    });
    _writes = next;
    return next;
  }
}

import 'package:mime/mime.dart';

import '../api.dart';
import '../models/models.dart';

/// Transport adapters use the existing authenticated API instance. Keeping the
/// same Api preserves refresh-token rotation, the secure session and DemoApi.
class ChatRepository {
  const ChatRepository(this.api);
  final Api api;

  Future<List<Conversation>> conversations({
    int limit = 25,
    int offset = 0,
  }) async {
    final items = await conversationRows(limit: limit, offset: offset);
    return List.unmodifiable(items.map(Conversation.fromJson));
  }

  /// Inbox rows retain UI metadata not represented by the strict DTO.
  Future<List<Json>> conversationRows({int limit = 25, int? offset}) async {
    final page = offset == null ? '' : '&offset=$offset';
    return objects(
      await api.request('GET', '/api/conversations?limit=$limit$page'),
    );
  }

  Future<List<ChatMessage>> messages(
    int conversationId, {
    int channelId = 0,
    String? targetLanguage,
  }) async {
    final query = [
      if (targetLanguage != null)
        'target=${Uri.encodeQueryComponent(targetLanguage)}',
      'channelId=$channelId',
    ].join('&');
    final result = objects(
      await api.request(
        'GET',
        '/api/conversations/$conversationId/messages?$query',
      ),
    );
    return List.unmodifiable(result.map(ChatMessage.fromJson));
  }

  /// Acknowledges a direct chat, or one channel of a group. Groups keep a
  /// read position per channel, so they use the channel-read endpoint.
  Future<void> markRead(
    int conversationId, {
    required bool group,
    int channelId = 0,
  }) async {
    await api.request(
      'POST',
      '/api/conversations/$conversationId/${group ? 'channel-read' : 'read'}',
      {if (group) 'channelId': channelId},
    );
  }

  /// Forwards a message to another conversation. Attachments are copied
  /// into new uploads so the copy never points at the source room's media.
  Future<void> forwardMessage(Json message, int destinationId) async {
    final attachments = <Json>[];
    for (final item in objects(message['attachments'])) {
      final bytes = await api.downloadForForward(item);
      final name = item['name']?.toString() ?? 'attachment';
      final type =
          item['contentType']?.toString() ??
          lookupMimeType(name, headerBytes: bytes) ??
          'application/octet-stream';
      attachments.add(await api.upload('chat', name, type, bytes));
    }
    await api.request('POST', '/api/conversations/$destinationId/messages', {
      'clientId': DateTime.now().microsecondsSinceEpoch.toString(),
      'text': message['text']?.toString() ?? '',
      'forwarded': true,
      'attachments': attachments,
    });
  }

  Future<void> setPinned(int conversationId, bool pinned) async {
    await api.request(
      pinned ? 'PUT' : 'DELETE',
      '/api/conversations/$conversationId/pin',
    );
  }

  Future<void> setReadState(int conversationId, {required bool unread}) async {
    await api.request('PUT', '/api/conversations/$conversationId/read-state', {
      'unread': unread,
    });
  }

  /// Turns message notifications for a conversation on or off and returns
  /// whether it is muted afterwards. In a group, muting messages leaves the
  /// member's @mention setting as it is. [muteMinutes] mutes for that long.
  Future<bool> setNotifications(
    int conversationId, {
    required bool group,
    required bool mute,
    int? muteMinutes,
  }) async {
    final path = '/api/conversations/$conversationId/notification-settings';
    // A timed mute is sent as notifications-on plus muteMinutes; a backend
    // that supports it answers with messageNotifications false.
    final messages = muteMinutes != null || !mute;
    var mentions = messages;
    if (group) {
      final current = object(await api.request('GET', path));
      if (current['mentionNotifications'] is! bool) {
        throw const ApiError('Không đọc được cấu hình @Tag của nhóm.');
      }
      mentions = current['mentionNotifications'] == true;
    }
    final result = object(
      await api.request('PUT', path, {
        'messageNotifications': messages,
        'mentionNotifications': mentions,
        'muteMinutes': ?muteMinutes,
      }),
    );
    if (result['messageNotifications'] is! bool) {
      throw const ApiError('Backend chưa hỗ trợ cấu hình thông báo.');
    }
    if (muteMinutes != null && result['messageNotifications'] == true) {
      throw const ApiError('Backend chưa hỗ trợ tắt thông báo theo thời hạn.');
    }
    return (group || muteMinutes != null)
        ? result['messageNotifications'] != true
        : result['messageNotifications'] != true &&
              result['mentionNotifications'] != true;
  }

  /// Flips a group channel's mute from the server's current value, so two
  /// devices never toggle from stale state. Returns the new muted value.
  Future<bool> toggleChannelMute(int conversationId, int channelId) async {
    final path =
        '/api/conversations/$conversationId/channels/$channelId/notifications';
    final current = object(await api.request('GET', path));
    if (current['muted'] is! bool) {
      throw const ApiError('Không đọc được trạng thái thông báo kênh.');
    }
    final muted = current['muted'] != true;
    await api.request('PUT', path, {'muted': muted});
    return muted;
  }

  Future<List<GroupMember>> members(int conversationId) async {
    final result = objects(
      await api.request('GET', '/api/conversations/$conversationId/members'),
    );
    return List.unmodifiable(result.map(GroupMember.fromJson));
  }
}

class FeedRepository {
  const FeedRepository(this.api);
  final Api api;

  Future<List<FeedPost>> posts({
    int limit = 15,
    int? before,
    bool saved = false,
  }) async {
    final scope = saved ? '&scope=saved' : '';
    final cursor = before == null ? '' : '&before=$before';
    final data = objects(
      await api.request('GET', '/api/posts?limit=$limit$scope$cursor'),
    );
    return List.unmodifiable(data.map(FeedPost.fromJson));
  }

  Future<FeedCommentPage> commentPage(
    int postId, {
    CommentSortOrder sort = CommentSortOrder.newest,
    String? cursor,
    int? root,
    int? focus,
  }) async {
    final query = Uri(
      queryParameters: {
        'limit': '10',
        'sort': sort.name,
        'cursor': ?cursor,
        if (root != null) 'root': root.toString(),
        if (focus != null) 'focus': focus.toString(),
      },
    ).query;
    return FeedCommentPage.fromJson(
      object(await api.request('GET', '/api/posts/$postId/comments?$query')),
    );
  }

  Future<List<Story>> stories() async {
    final data = objects(
      await api.request('GET', '/api/stories?includeText=true'),
    );
    return List.unmodifiable(data.map(Story.fromJson));
  }
}

class ContactsRepository {
  const ContactsRepository(this.api);
  final Api api;

  Future<List<FriendConnection>> friends() async {
    final data = objects(await api.request('GET', '/api/friends'));
    return List.unmodifiable(data.map(FriendConnection.fromJson));
  }

  Future<List<FriendSearchResult>> suggestions() async {
    final data = objects(await api.request('GET', '/api/users/suggestions'));
    return List.unmodifiable(data.map(FriendSearchResult.fromJson));
  }

  Future<List<FriendSearchResult>> search(String keyword) async {
    final query = keyword.trim();
    final text = query.startsWith('@') ? query.substring(1) : query;
    if (text.isEmpty) return const [];
    final result = objects(
      await api.request(
        'GET',
        '/api/users/search?q=${Uri.encodeQueryComponent(text)}',
      ),
    );
    return List.unmodifiable(result.map(FriendSearchResult.fromJson));
  }
}

class CallsRepository {
  const CallsRepository(this.api);
  final Api api;

  Future<List<CallHistoryRecord>> history() async {
    final data = objects(await api.request('GET', '/api/calls/history'));
    return List.unmodifiable(data.map(CallHistoryRecord.fromJson));
  }
}

class ProfileRepository {
  const ProfileRepository(this.api);
  final Api api;

  Future<ProfileMediaState> load() async {
    return ProfileMediaState.fromJson(
      object(await api.request('GET', '/api/profile')),
    );
  }

  Future<UserPrivacy> privacy() async {
    return UserPrivacy.fromJson(
      object(await api.request('GET', '/api/privacy')),
    );
  }

  Future<UserPreferences> preferences() async {
    return UserPreferences.fromJson(
      object(await api.request('GET', '/api/preferences')),
    );
  }
}

/// UI may call existing endpoint-specific mutations through Api until its
/// controllers are ported; these typed repositories own all server reads.

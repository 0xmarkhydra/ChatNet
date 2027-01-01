import '../api.dart';
import '../core/api/entity_store.dart';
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
    final items = objects(
      await api.request(
        'GET',
        '/api/conversations?limit=$limit&offset=$offset',
      ),
    );
    return List.unmodifiable(items.map(Conversation.fromJson));
  }

  /// Direct chats with the people the user writes to most, best match first.
  Future<List<Json>> frequentContacts({int limit = 12}) async => [
    for (final room in objects(
      await api.request(
        'GET',
        '/api/conversations?type=direct&sort=frequent&limit=$limit',
      ),
    ))
      if (room['blockedByMe'] != true && room['blockedByOther'] != true) room,
  ];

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

  Future<void> markRead(int conversationId, {int channelId = 0}) async {
    await api.request('POST', '/api/conversations/$conversationId/read', {
      'channelId': channelId,
    });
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
  }) => _posts(limit: limit, before: before, scope: saved ? 'saved' : null);

  /// Own posts and posts by accepted friends, filtered by the feed service.
  Future<List<FeedPost>> friendsPosts({int limit = 15, int? before}) =>
      _posts(limit: limit, before: before, scope: 'following');

  Future<List<FeedPost>> _posts({
    required int limit,
    required String? scope,
    int? before,
  }) async {
    final scopeQuery = scope == null ? '' : '&scope=$scope';
    final cursor = before == null ? '' : '&before=$before';
    final data = objects(
      await api.request('GET', '/api/posts?limit=$limit$scopeQuery$cursor'),
    );
    return List.unmodifiable(data.map(FeedPost.fromJson));
  }

  Future<dynamic> _rankedResponse({required int limit, String? cursor}) {
    final query = Uri(
      queryParameters: {
        'ranked': '1',
        'limit': limit.toString(),
        'cursor': ?cursor,
      },
    ).query;
    return api.request('GET', '/api/posts?$query');
  }

  /// Fetches the server-ranked order and its independent pagination cursor.
  Future<RankedFeedPage> rankedPosts({int limit = 15, String? cursor}) async =>
      RankedFeedPage.fromJson(
        object(await _rankedResponse(limit: limit, cursor: cursor)),
      );

  /// A legacy server may ignore ranked=1 and return its original array.
  /// Only that explicit response shape falls back; errors remain retryable.
  Future<({List<FeedPost> posts, bool ranked, String? nextCursor})>
  timelineHead({int limit = 15}) async {
    if (api.isDemo) {
      return (posts: await posts(limit: limit), ranked: false, nextCursor: null);
    }
    final response = await _rankedResponse(limit: limit);
    if (response is List) {
      return (
        posts: List<FeedPost>.unmodifiable(
          objects(response).map(FeedPost.fromJson),
        ),
        ranked: false,
        nextCursor: null,
      );
    }
    final page = RankedFeedPage.fromJson(object(response));
    return (posts: page.posts, ranked: true, nextCursor: page.nextCursor);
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
    final generation = api.generation;
    Object? result;
    try {
      result = await api.request('GET', api.isDemo ? '/api/friends' : '/api/v1/entities/friends');
    } on ApiError catch (error) {
      if (api.isDemo || error.status != 404 || generation != api.generation) rethrow;
      result = await api.request('GET', '/api/friends');
    }
    if (generation != api.generation) throw const ApiError('Session changed.');
    final data = objects(readSnapshot(result, 'friendConnections', 'friends'));
    return List.unmodifiable(data.map(FriendConnection.fromJson));
  }

  Future<List<FriendSearchResult>> suggestions() async {
    final data = objects(await api.request('GET', '/api/users/suggestions'));
    return List.unmodifiable(data.map(FriendSearchResult.fromJson));
  }

  Future<List<FriendSearchResult>> search(String keyword) async {
    final text = keyword.trim().replaceFirst('@', '');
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

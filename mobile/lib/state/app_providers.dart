import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../api.dart';
import '../data/chatnet_repositories.dart';
import '../models/models.dart';

/// One Api per authenticated session. Override in the ProviderScope at the
/// application boundary; tests can inject DemoApi without network access.
final apiProvider = Provider<Api>(
  (ref) => throw StateError('apiProvider requires a session-scoped override'),
);

final chatRepositoryProvider = Provider<ChatRepository>(
  (ref) => ChatRepository(ref.watch(apiProvider)),
);
final feedRepositoryProvider = Provider<FeedRepository>(
  (ref) => FeedRepository(ref.watch(apiProvider)),
);
final contactsRepositoryProvider = Provider<ContactsRepository>(
  (ref) => ContactsRepository(ref.watch(apiProvider)),
);
final callsRepositoryProvider = Provider<CallsRepository>(
  (ref) => CallsRepository(ref.watch(apiProvider)),
);
final profileRepositoryProvider = Provider<ProfileRepository>(
  (ref) => ProfileRepository(ref.watch(apiProvider)),
);

class SessionSnapshot {
  const SessionSnapshot({
    required this.isSignedIn,
    required this.isDemo,
    this.userId,
  });
  final bool isSignedIn;
  final bool isDemo;
  final int? userId;
}

final sessionSnapshotProvider = Provider<SessionSnapshot>((ref) {
  final api = ref.watch(apiProvider);
  return SessionSnapshot(
    isSignedIn: api.session != null,
    isDemo: api.isDemo,
    userId: api.user['id'] is int ? api.user['id'] as int : null,
  );
});

/// One replayable SSE subscription per provider container, shared by consumers.
final sessionEventsProvider = Provider.autoDispose<Stream<Json>>((ref) {
  final api = ref.watch(apiProvider);
  return api
      .events()
      .map((_) => api.lastRealtimeEvent)
      .asBroadcastStream(onCancel: (subscription) => subscription.cancel());
});

final presenceEventsProvider = StreamProvider.autoDispose<Json>(
  (ref) => ref
      .watch(sessionEventsProvider)
      .where((event) => event['type'] == 'presence.changed'),
);

final realtimeEventProvider = StreamProvider.autoDispose<Json>((ref) async* {
  var revision = 0;
  await for (final event in ref.watch(sessionEventsProvider)) {
    if (event['type'] == 'presence.changed') continue;
    yield {...event, '_revision': ++revision};
  }
});

final realtimeRevisionProvider = Provider.autoDispose<AsyncValue<int>>(
  (ref) => ref
      .watch(realtimeEventProvider)
      .whenData((event) => event['_revision'] as int),
);

/// Screens awaiting these providers own their retry actions. Automatic
/// retries can leave an imperative read waiting while nobody listens.
Duration? _noRetry(int retryCount, Object error) => null;

class ConversationsNotifier extends AsyncNotifier<List<Conversation>> {
  @override
  Future<List<Conversation>> build() {
    return ref.watch(chatRepositoryProvider).conversations();
  }

  Future<void> refresh() async {
    final repo = ref.read(chatRepositoryProvider);
    state = const AsyncLoading();
    final result = await AsyncValue.guard(repo.conversations);
    if (ref.mounted) state = result;
  }
}

final conversationsProvider =
    AsyncNotifierProvider<ConversationsNotifier, List<Conversation>>(
      ConversationsNotifier.new,
    );

class MessageQuery {
  const MessageQuery(
    this.conversationId, {
    this.channelId = 0,
    this.targetLanguage,
  });

  final int conversationId;
  final int channelId;
  final String? targetLanguage;

  @override
  bool operator ==(Object other) =>
      other is MessageQuery &&
      other.conversationId == conversationId &&
      other.channelId == channelId &&
      other.targetLanguage == targetLanguage;

  @override
  int get hashCode => Object.hash(conversationId, channelId, targetLanguage);
}

final messagesProvider = FutureProvider.autoDispose
    .family<List<ChatMessage>, MessageQuery>(
      (ref, query) => ref
          .watch(chatRepositoryProvider)
          .messages(
            query.conversationId,
            channelId: query.channelId,
            targetLanguage: query.targetLanguage,
          ),
    );

/// Shared, session-scoped Story data; opening an inbox never fetches per avatar.
final storiesProvider = FutureProvider<List<Story>>((ref) {
  return ref.watch(feedRepositoryProvider).stories();
});

/// Fills the inbox story strip with people when few of them have a story.
final frequentContactsProvider = FutureProvider<List<Json>>(
  (ref) => ref.watch(chatRepositoryProvider).frequentContacts(),
);

enum AvatarStoryStatus { none, seen, unseen }

Map<String, AvatarStoryStatus> avatarStoryStatuses(
  Iterable<Story> stories,
  Set<int> seen,
  DateTime now,
) {
  final result = <String, AvatarStoryStatus>{};
  for (final story in stories) {
    final expiry = DateTime.tryParse(story.expiresAt);
    if (expiry == null || !expiry.isAfter(now)) continue;
    if (result[story.author] != AvatarStoryStatus.unseen) {
      result[story.author] = seen.contains(story.id)
          ? AvatarStoryStatus.seen
          : AvatarStoryStatus.unseen;
    }
  }
  return result;
}

class SeenStoriesNotifier extends AsyncNotifier<Set<int>> {
  @override
  Future<Set<int>> build() async {
    final api = ref.watch(apiProvider);
    final scope = api.chatStateStorageKey;
    if (scope == null || api.isDemo) return {};
    try {
      final raw = await api.storage.read(key: '$scope.storySeen');
      final value = raw == null ? null : jsonDecode(raw);
      return value is List ? value.whereType<int>().take(500).toSet() : {};
    } catch (_) {
      return {};
    }
  }

  Future<void> markSeen(int id) async {
    await future;
    if (!ref.mounted) return;
    final old = state.value ?? {};
    if (old.contains(id)) return;
    final all = [...old, id];
    final next = all.skip(all.length > 500 ? all.length - 500 : 0).toSet();
    state = AsyncData(next);
    final api = ref.read(apiProvider);
    final scope = api.chatStateStorageKey;
    if (scope == null || api.isDemo) return;
    try {
      await api.storage.write(
        key: '$scope.storySeen',
        value: jsonEncode(next.toList()),
      );
    } catch (_) {
      // Seen remains available in memory if storage is unavailable.
    }
  }
}

final seenStoriesProvider =
    AsyncNotifierProvider<SeenStoriesNotifier, Set<int>>(
      SeenStoriesNotifier.new,
    );

final avatarStoryStatusesProvider = Provider<Map<String, AvatarStoryStatus>>((
  ref,
) {
  final stories = ref.watch(storiesProvider).value ?? const <Story>[];
  final seen = ref.watch(seenStoriesProvider).value ?? const <int>{};
  final now = DateTime.now();
  DateTime? nextExpiry;
  for (final story in stories) {
    final expiry = DateTime.tryParse(story.expiresAt);
    if (expiry != null &&
        expiry.isAfter(now) &&
        (nextExpiry == null || expiry.isBefore(nextExpiry))) {
      nextExpiry = expiry;
    }
  }
  if (nextExpiry != null && !ref.watch(apiProvider).isDemo) {
    final timer = Timer(nextExpiry.difference(now), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return avatarStoryStatuses(stories, seen, now);
});

class FeedSnapshot {
  const FeedSnapshot({
    required this.posts,
    required this.stories,
    this.ranked = false,
    this.nextCursor,
  });
  final List<FeedPost> posts;
  final List<Story> stories;
  final bool ranked;
  final String? nextCursor;
}

class FeedNotifier extends AsyncNotifier<FeedSnapshot> {
  @override
  Future<FeedSnapshot> build() async {
    final repo = ref.watch(feedRepositoryProvider);
    // An optional Story failure must not hide an otherwise available feed.
    final timeline = await repo.timelineHead();
    List<Story> stories;
    try {
      stories = await repo.stories();
    } catch (_) {
      stories = const [];
    }
    return FeedSnapshot(
      posts: timeline.posts,
      stories: stories,
      ranked: timeline.ranked,
      nextCursor: timeline.nextCursor,
    );
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}

final feedProvider = AsyncNotifierProvider<FeedNotifier, FeedSnapshot>(
  FeedNotifier.new,
  retry: _noRetry,
);

class ContactsSnapshot {
  const ContactsSnapshot({required this.friends, required this.suggestions});
  final List<FriendConnection> friends;
  final List<FriendSearchResult> suggestions;
}

class ContactsNotifier extends AsyncNotifier<ContactsSnapshot> {
  @override
  Future<ContactsSnapshot> build() async {
    final repo = ref.watch(contactsRepositoryProvider);
    // Suggestions are optional: keep known friends if discovery is down.
    final friends = await repo.friends();
    List<FriendSearchResult> suggestions;
    try {
      suggestions = await repo.suggestions();
    } catch (_) {
      suggestions = const [];
    }
    return ContactsSnapshot(friends: friends, suggestions: suggestions);
  }

  Future<void> refresh() async {
    ref.invalidateSelf();
    await future;
  }
}

final contactsProvider =
    AsyncNotifierProvider<ContactsNotifier, ContactsSnapshot>(
      ContactsNotifier.new,
      retry: _noRetry,
    );

class CallHistoryNotifier extends AsyncNotifier<List<CallHistoryRecord>> {
  @override
  Future<List<CallHistoryRecord>> build() {
    return ref.watch(callsRepositoryProvider).history();
  }

  Future<void> refresh() async {
    final repo = ref.read(callsRepositoryProvider);
    state = const AsyncLoading();
    final result = await AsyncValue.guard(repo.history);
    if (ref.mounted) state = result;
  }
}

final callHistoryProvider =
    AsyncNotifierProvider<CallHistoryNotifier, List<CallHistoryRecord>>(
      CallHistoryNotifier.new,
      retry: _noRetry,
    );

final profileProvider = FutureProvider<ProfileMediaState>(
  (ref) => ref.watch(profileRepositoryProvider).load(),
  retry: _noRetry,
);
final privacyProvider = FutureProvider<UserPrivacy>(
  (ref) => ref.watch(profileRepositoryProvider).privacy(),
  retry: _noRetry,
);
final preferencesProvider = FutureProvider<UserPreferences>(
  (ref) => ref.watch(profileRepositoryProvider).preferences(),
  retry: _noRetry,
);

/// The notifier lives with the user session, so a logout discards request
/// results and caches belonging to the previous user.
class SearchContactsNotifier extends AsyncNotifier<List<FriendSearchResult>> {
  Timer? _debounce;
  int _generation = 0;

  @override
  List<FriendSearchResult> build() {
    ref.onDispose(() {
      _generation++;
      _debounce?.cancel();
    });
    return const [];
  }

  void search(String text) {
    _debounce?.cancel();
    final generation = ++_generation;
    final query = text.trim();
    if (query.isEmpty) {
      state = const AsyncData([]);
      return;
    }
    state = const AsyncLoading();
    _debounce = Timer(const Duration(milliseconds: 320), () async {
      final result = await AsyncValue.guard(
        () => ref.read(contactsRepositoryProvider).search(query),
      );
      if (ref.mounted && generation == _generation) state = result;
    });
  }
}

final contactSearchProvider =
    AsyncNotifierProvider<SearchContactsNotifier, List<FriendSearchResult>>(
      SearchContactsNotifier.new,
    );

/// OTP transport state belongs to the authenticated session boundary; the
/// widget retains only the countdown/field controllers for presentation.
class EmailAuthNotifier extends AsyncNotifier<EmailChallenge?> {
  @override
  EmailChallenge? build() => null;

  Future<EmailChallenge> start(String email) async {
    final address = email.trim();
    if (!address.contains('@')) {
      throw const FormatException('Nhập email hợp lệ.');
    }
    return _challenge('POST', '/api/auth/email/start', {
      'email': address,
    }, fallbackEmail: address);
  }

  Future<EmailChallenge> startRegistration({
    required String email,
    required String username,
    required String displayName,
    required String password,
  }) => _challenge('POST', '/api/auth/register/start', {
    'email': email.trim(),
    'username': username.trim(),
    'displayName': displayName.trim(),
    'password': password,
  }, fallbackEmail: email.trim());

  Future<EmailChallenge> resend() async {
    final challenge = state.asData?.value;
    if (challenge == null) throw StateError('Không có mã xác minh.');
    return _challenge('POST', '/api/auth/email/resend', {
      'token': challenge.verificationToken,
    }, fallbackEmail: challenge.emailMasked);
  }

  /// Returns the ticket of the second step when the account asks for one.
  Future<String?> verify(String code) async {
    final challenge = state.asData?.value;
    if (challenge == null || code.trim().length != 6) {
      throw const FormatException('Mã xác minh không hợp lệ.');
    }
    final api = ref.read(apiProvider);
    final payload = object(
      await api.request('POST', '/api/auth/email/verify', {
        'token': challenge.verificationToken,
        'code': code.trim(),
      }),
    );
    if (!ref.mounted) throw const ApiError('Phiên đã thay đổi.');
    if (payload['twoFactorRequired'] == true) return '${payload['ticket']}';
    await api.authenticate(payload);
    if (ref.mounted) ref.invalidate(sessionSnapshotProvider);
    return null;
  }

  void reset() => state = const AsyncData(null);

  Future<EmailChallenge> _challenge(
    String method,
    String path,
    Json request, {
    required String fallbackEmail,
  }) async {
    final previous = state;
    state = const AsyncLoading();
    final result = await AsyncValue.guard(() async {
      final payload = object(
        await ref.read(apiProvider).request(method, path, request),
      );
      return EmailChallenge.fromJson(payload, requestedEmail: fallbackEmail);
    });
    if (!ref.mounted) throw const ApiError('Phiên đã thay đổi.');
    if (result.hasError) {
      state = previous;
      Error.throwWithStackTrace(result.error!, result.stackTrace!);
    }
    final challenge = result.requireValue;
    state = AsyncData(challenge);
    return challenge;
  }
}

final emailAuthProvider =
    AsyncNotifierProvider<EmailAuthNotifier, EmailChallenge?>(
      EmailAuthNotifier.new,
    );

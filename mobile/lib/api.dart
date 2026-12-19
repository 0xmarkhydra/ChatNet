import 'dart:async';
import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart'
    show ValueListenable, ValueNotifier, debugPrint;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import 'package:dio/dio.dart';

import 'core/api/session_revocation_frame.dart';
import 'core/storage/session_credentials.dart';
import 'data/feed_create_queue.dart';

typedef Json = Map<String, dynamic>;

final _topicRevisions = Expando<ValueNotifier<int>>();

extension FeedPreferenceChanges on Api {
  ValueNotifier<int> get topicRevision =>
      _topicRevisions[this] ??= ValueNotifier<int>(0);
}

String profileAssetUrl(String username, String kind, {dynamic version}) {
  final uri = Uri.parse(
    Api.baseUrl,
  ).resolve('/api/users/${Uri.encodeComponent(username)}/$kind');
  return version == null || version.toString().isEmpty
      ? uri.toString()
      : uri.replace(queryParameters: {'v': version.toString()}).toString();
}

/// Resolve API-relative image URLs without changing signed absolute URLs.
String? resolveAvatarImageUrl(String? value) {
  final url = value?.trim();
  if (url == null || url.isEmpty) return null;
  final uri = Uri.tryParse(url);
  if (uri == null) return null;
  if (uri.hasScheme) {
    return (uri.scheme == 'http' || uri.scheme == 'https') &&
            uri.host.isNotEmpty
        ? url
        : null;
  }
  final resolved = Uri.parse(Api.baseUrl).resolveUri(uri);
  return resolved.host.isEmpty ? null : resolved.toString();
}

/// Keep profile and conversation avatars consistent with the Web client.
String? avatarImageUrl({
  required String name,
  String? username,
  String? imageUrl,
  bool group = false,
  bool fetchProfileImage = true,
}) {
  final supplied = resolveAvatarImageUrl(imageUrl);
  if (supplied != null) return supplied;
  if (group || !fetchProfileImage) return null;
  final account = (username?.trim().isNotEmpty == true ? username! : name)
      .trim();
  return account.isEmpty ? null : profileAssetUrl(account, 'avatar');
}

Json object(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  throw const FormatException('Phản hồi máy chủ không hợp lệ.');
}

List<Json> objects(dynamic value) {
  if (value == null) return [];
  if (value is! List) throw const FormatException('Danh sách không hợp lệ.');
  return value.map(object).toList();
}

class ApiError implements Exception {
  final String message;
  final int? status;
  const ApiError(this.message, [this.status]);
  @override
  String toString() => message;
}

class _ConfirmedRefreshDenial extends ApiError {
  const _ConfirmedRefreshDenial(String message) : super(message, 401);
}

class _FeedCreateHttpError extends ApiError implements FeedQueueHttpFailure {
  const _FeedCreateHttpError(super.message, [super.status, this.retryAfterAt]);
  @override
  final int? retryAfterAt;
}

/// Ambiguous outcome eligible for one exact same-key replay, when opted in.
class _FeedCreateUnconfirmed extends _FeedCreateHttpError {
  const _FeedCreateUnconfirmed(super.message, [super.status]);
}

int? _feedRetryAfter(List<String>? values) {
  if (values == null || values.isEmpty) return null;
  if (values.length != 1) return 8640000000000000;
  final seconds = int.tryParse(values.single);
  if (seconds != null && seconds >= 0 && seconds <= 86400) {
    return DateTime.now().millisecondsSinceEpoch + seconds * 1000;
  }
  // Unknown or absolute-date Retry-After: defer to manual review rather
  // than risk replaying before the server's deadline.
  return 8640000000000000;
}

class Api {
  Api({
    http.Client? client,
    Dio? dio,
    http.Client Function()? eventClientFactory,
    this.storage = const FlutterSecureStorage(),
    this.feedCreateIdempotency = const bool.fromEnvironment(
      'FEED_CREATE_IDEMPOTENCY',
    ),
    this.feedCreateReplay = const bool.fromEnvironment('FEED_CREATE_REPLAY'),
    this.feedCreatePersistence = const bool.fromEnvironment(
      'FEED_CREATE_PERSISTENCE',
    ),
  }) : _eventClientFactory = eventClientFactory ?? http.Client.new,
       client = client ?? http.Client(),
       dio =
           dio ??
           Dio(
             BaseOptions(
               connectTimeout: const Duration(seconds: 30),
               receiveTimeout: const Duration(seconds: 30),
               sendTimeout: const Duration(seconds: 30),
             ),
           );

  static const baseUrl = String.fromEnvironment(
    'API_URL',
    defaultValue: 'https://api-chat.codelocal.cloud',
  );
  static const siteUrl = String.fromEnvironment(
    'WEB_URL',
    defaultValue: 'https://chat.codelocal.cloud',
  );
  final http.Client
  client; // Only for Server-Sent Events; Dio handles REST and media.
  final Dio dio;
  final FlutterSecureStorage storage;
  // Do not enable either flag before the deployed backend receipt contract is verified.
  final bool feedCreateIdempotency;
  final bool feedCreateReplay;
  final bool feedCreatePersistence;
  Json? session;
  int generation = 0;
  Future<void>? _refreshing;
  int? _refreshEpoch;
  int _eventSubscription = 0;
  http.Client? _eventClient;
  final http.Client Function() _eventClientFactory;
  bool _isDisposed = false;
  bool _terminalRevoked = false;
  // The server publishes the revocation frame before answering logout; a
  // user-initiated logout must still finish its own local cleanup.
  bool _loggingOut = false;
  final sessionRevocations = ValueNotifier<int>(0);
  final _legacyChatScopeUpgrades = ValueNotifier<int>(0);
  ValueListenable<int> get legacyChatScopeUpgrades => _legacyChatScopeUpgrades;
  // Reconcile the first promoted transport connection without an outbox kick.
  ({int generation, String scope})? _pendingLegacyScopeReconnect;
  Json? _legacyScopeReconnect;

  bool isLegacyScopeReconnect(Json event) =>
      identical(event, _legacyScopeReconnect);

  static final _credentialStores = Expando<SessionCredentialStore>();
  late final _credentials = _credentialStores[storage] ??=
      SessionCredentialStore(
        read: (key) => storage.read(key: key),
        write: (key, value) => storage.write(key: key, value: value),
        delete: (key) => storage.delete(key: key),
      );
  bool get isDemo => false;
  Json get user => object(session?['user'] ?? <String, dynamic>{});

  Uri uri(String path) {
    final base = Uri.parse(baseUrl);
    if (base.scheme != 'https' &&
        !(base.scheme == 'http' &&
            ['localhost', '127.0.0.1', '10.0.2.2'].contains(base.host))) {
      throw const ApiError('API_URL phải dùng HTTPS.');
    }
    return base.resolve(path);
  }

  Future<void> restore() async {
    final epoch = generation;
    Json? restored;
    await _credentials.serial(() async {
      if (generation != epoch || _isDisposed || _terminalRevoked) return;
      final raw = await _credentials.read(SessionCredentialStore.credentialKey);
      if (raw == null || generation != epoch || _isDisposed) return;
      try {
        final saved = object(jsonDecode(raw));
        _validateSession(saved);
        try {
          if (await _credentials.isRevoked(_chatStorageKey(saved))) return;
        } on Object {
          debugPrint('Unable to verify saved session state.');
          return;
        }
        if (generation == epoch && !_isDisposed) {
          session = saved;
          restored = saved;
        }
      } on FormatException {
        if (generation == epoch && !_isDisposed) {
          await _credentials.delete(SessionCredentialStore.credentialKey);
        }
      }
    });
    if (generation != epoch ||
        _isDisposed ||
        !identical(session, restored) ||
        _legacyAccount(restored) == null) {
      return;
    }
    try {
      // Outside the credential lock: refresh serializes its own commit.
      await _refreshCurrent(deadline: const Duration(seconds: 2));
    } on Object {
      // Leave a transiently unavailable legacy credential intact for the
      // normal protected-request refresh path. Verified denial revokes it.
    }
  }

  void _validateSession(Json value) {
    if (value['token'] is! String ||
        (value['token'] as String).isEmpty ||
        value['refreshToken'] is! String ||
        value['user'] is! Map ||
        object(value['user'])['id'] is! int) {
      throw const FormatException('Phiên đăng nhập không hợp lệ.');
    }
  }

  Future<void> authenticate(Json value) async {
    _validateSession(value);
    await _credentials.serial(() async {
      if (_isDisposed || await _credentials.isRevoked(_chatStorageKey(value))) {
        throw const ApiError('Session changed.');
      }
      await _credentials.write(
        SessionCredentialStore.credentialKey,
        jsonEncode(value),
      );
      if (_isDisposed) throw const ApiError('Session changed.');
      generation++;
      _terminalRevoked = false;
      session = value;
    });
  }

  Future<void> updateUser(Json profile) async {
    final epoch = generation;
    await _credentials.serial(() async {
      if (session == null || generation != epoch) return;
      final value = {
        ...session!,
        'user': {
          ...user,
          'username': profile['username'],
          'displayName': profile['displayName'],
        },
        if (profile['token'] is String) 'token': profile['token'],
      };
      await _credentials.write(
        SessionCredentialStore.credentialKey,
        jsonEncode(value),
      );
      if (generation == epoch) session = value;
    });
  }

  String? get chatStateStorageKey => isDemo ? null : _chatStorageKey(session);

  Json? _accessClaims(Object? token) {
    if (token is! String) return null;
    try {
      return object(
        jsonDecode(
          utf8.decode(
            base64Url.decode(base64Url.normalize(token.split('.')[1])),
          ),
        ),
      );
    } on Object {
      return null;
    }
  }

  static final _legacyRefreshToken = RegExp(r'^[A-Za-z0-9_-]{43}$');
  static final _sessionId = RegExp(
    r'^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$',
  );

  // The pre-SID writer stored a signed account JWT and an opaque refresh token.
  // Read the claims only to recognize that shape, not to authorize a session.
  int? _legacyAccount(Json? value) {
    final owner = value?['user'];
    final token = value?['token'];
    final refresh = value?['refreshToken'];
    if (owner is! Map ||
        token is! String ||
        token.split('.').length != 3 ||
        refresh is! String ||
        !_legacyRefreshToken.hasMatch(refresh)) {
      return null;
    }
    final account = owner['id'];
    final claims = _accessClaims(token);
    if (account is! int ||
        account <= 0 ||
        claims == null ||
        claims['uid'] != account ||
        claims.containsKey('sid')) {
      return null;
    }
    return account;
  }

  String? _chatStorageKey(Json? value) {
    if (value == null) return null;
    try {
      final sid = _accessClaims(value['token'])?['sid'];
      final userId = object(value['user'])['id'];
      if (userId is! int || sid is! String || sid.isEmpty) return null;
      return 'soco.chat.$userId.$sid';
    } on Object {
      return null;
    }
  }

  bool _ownsStoredCredential(String? raw, Json previous, String? scope) {
    if (raw == null) return false;
    try {
      final saved = object(jsonDecode(raw));
      if (scope != null) return _chatStorageKey(saved) == scope;
      return saved['refreshToken'] == previous['refreshToken'];
    } on FormatException {
      return false;
    }
  }

  Future<void> logout() async {
    final previous = session;
    final epoch = generation;
    // Clear locally only after server acknowledges revocation.
    if (session != null) {
      _loggingOut = true;
      try {
        await request('POST', '/api/auth/logout', {
          'refreshToken': session!['refreshToken'],
        });
      } finally {
        _loggingOut = false;
      }
    }
    if (generation != epoch) return;
    final chatKey = chatStateStorageKey;
    generation++;
    session = null;
    await _credentials.serial(() async {
      final raw = await _credentials.read(SessionCredentialStore.credentialKey);
      if (raw == null ||
          (previous != null && _ownsStoredCredential(raw, previous, chatKey))) {
        await _credentials.delete(SessionCredentialStore.credentialKey);
      }
      if (chatKey != null) {
        try {
          await storage.delete(key: chatKey);
        } on Object {
          return;
        }
      }
    });
  }

  Future<void> _revokeSession(int epoch) async {
    final previous = session;
    if (previous == null || generation != epoch || _isDisposed || _loggingOut) {
      return;
    }
    final scope = chatStateStorageKey;
    generation++;
    _terminalRevoked = true;
    session = null;
    final cleanup = _credentials.serial(
      () => _credentials.invalidate(
        scope,
        (raw) => _ownsStoredCredential(raw, previous, scope),
      ),
    );
    _closeEventClient();
    sessionRevocations.value++;
    try {
      await cleanup;
    } on Object {
      debugPrint('Unable to durably record session revocation.');
    }
  }

  Future<void> refreshToken() => _refreshCurrent();

  Future<void> _refreshCurrent({Duration? deadline}) {
    final epoch = generation;
    final inflight = _refreshing;
    if (_refreshEpoch == epoch && inflight != null) return inflight;
    _refreshEpoch = epoch;
    return _refreshing = _refresh(epoch, deadline).whenComplete(() {
      if (_refreshEpoch == epoch) _refreshing = null;
    });
  }

  Future<void> _refresh(int epoch, Duration? deadline) async {
    final refresh = session?['refreshToken'];
    final account = user['id'];
    final legacyAccount = _legacyAccount(session);
    final scope = chatStateStorageKey;
    if (refresh == null) throw const ApiError('Cần đăng nhập lại.', 401);
    final Json result;
    try {
      final response = _send('POST', '/api/auth/refresh', {
        'refreshToken': refresh,
      });
      result = object(
        await (deadline == null ? response : response.timeout(deadline)),
      );
    } on _ConfirmedRefreshDenial {
      await _revokeSession(epoch);
      rethrow;
    }
    _validateSession(result);
    final nextScope = isDemo ? null : _chatStorageKey(result);
    if ((account is int &&
            account > 0 &&
            object(result['user'])['id'] != account) ||
        (scope != null && nextScope != scope)) {
      throw const FormatException('Refresh returned a different session.');
    }
    if (legacyAccount != null) {
      final claims = _accessClaims(result['token']);
      final sid = claims?['sid'];
      if (result['refreshToken'] != refresh ||
          claims?['uid'] != legacyAccount ||
          sid is! String ||
          !_sessionId.hasMatch(sid) ||
          nextScope == null) {
        throw const FormatException('Refresh returned a different session.');
      }
    }
    await _credentials.serial(() async {
      if (epoch != generation) throw const ApiError('Phiên đã thay đổi.');
      if (legacyAccount != null && await _credentials.isRevoked(nextScope)) {
        throw const FormatException('Refresh returned a different session.');
      }
      if (epoch != generation) throw const ApiError('Phiên đã thay đổi.');
      await _credentials.write(
        SessionCredentialStore.credentialKey,
        jsonEncode(result),
      );
      if (epoch != generation) return;
      session = result;
      if (legacyAccount != null && scope == null && nextScope != null) {
        _pendingLegacyScopeReconnect = (generation: epoch, scope: nextScope);
        _legacyChatScopeUpgrades.value++;
      }
    });
  }

  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (feedCreateIdempotency &&
        !isDemo &&
        method == 'POST' &&
        body != null &&
        isFeedCreatePath(path)) {
      return _requestFeedCreate(path, body);
    }
    final epoch = generation;
    try {
      return await _send(method, path, body);
    } on ApiError catch (error) {
      if (error.status != 401 ||
          session == null ||
          path.startsWith('/api/auth/') ||
          epoch != generation) {
        rethrow;
      }
      await refreshToken();
      if (epoch != generation) throw const ApiError('Phiên đã thay đổi.');
      // A 401 rejects the request before mutation. Never retry network failures.
      return _send(method, path, body);
    }
  }

  /// Recap drafts own a stable UUID and immutable payload, stored in the
  /// account-scoped editor before the first submission.
  Future<dynamic> publishTravelRecap(Json body, String key) async {
    if (session == null ||
        body['travelTripId'] is! String ||
        !RegExp(r'^[0-9a-f-]{36}$').hasMatch(key)) {
      throw const ApiError('Invalid recap draft');
    }
    final epoch = generation;
    try {
      return await _send('POST', '/api/posts', body, idempotencyKey: key);
    } on ApiError catch (error) {
      if (error.status != 401 || session == null || epoch != generation)
        rethrow;
      await refreshToken();
      if (epoch != generation) throw const ApiError('Phiên đã thay đổi.');
      return _send('POST', '/api/posts', body, idempotencyKey: key);
    }
  }

  FeedCreateQueue _feedQueue() {
    final sessionScope = chatStateStorageKey;
    if (sessionScope == null ||
        isDemo ||
        !feedCreateIdempotency ||
        !feedCreatePersistence) {
      throw const ApiError('Feed recovery is unavailable.');
    }
    final epoch = generation;
    return FeedCreateQueue(
      scope: '$baseUrl:$sessionScope',
      read: (key) => storage.read(key: key),
      write: (key, value) => storage.write(key: key, value: value),
      isCurrent: () =>
          epoch == generation && chatStateStorageKey == sessionScope,
    );
  }

  /// Read the journal for this authenticated session only; no network call.
  Future<List<FeedCreateIntent>> pendingFeedCreates() => _feedQueue().list();

  /// Explicit recovery entry point. The caller must reconcile the returned
  /// authoritative record into its cache. No timer or online listener invokes it.
  Future<dynamic> recoverFeedCreate(
    String key, {
    required Future<void> Function(FeedCreateIntent, dynamic) reconcile,
  }) async {
    if (!feedCreateReplay) throw const ApiError('Feed replay is disabled.');
    return _feedQueue().submit<dynamic>(
      key,
      (row) => _sendFeedIntent(row, allowReplay: false),
      (value) => _confirmedFeedCreateForKey(value),
      reconcile: reconcile,
      confirmationId: (value) => value['id'] as int,
      readConfirmed: _readConfirmedFeedCreate,
    );
  }

  bool get supportsFeedDraftRecovery =>
      !isDemo &&
      session != null &&
      chatStateStorageKey != null &&
      feedCreateIdempotency &&
      feedCreatePersistence;

  FeedCreateIntent newFeedDraft(String path, Json body) {
    if (!supportsFeedDraftRecovery || !isFeedCreatePath(path)) {
      throw const ApiError('Feed recovery is unavailable.');
    }
    final random = Random.secure();
    return FeedCreateIntent(
      key: base64UrlEncode(List<int>.generate(24, (_) => random.nextInt(256))),
      path: path,
      body: jsonEncode(body),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
  }

  /// Submit a caller-owned immutable draft. The key is the draft identity,
  /// allocated once by the editor. The queue owns the submitted payload until
  /// the editor has reconciled it; the caller must not invent a key on retry.
  Future<dynamic> submitFeedDraft(
    FeedCreateIntent draft, {
    required Future<void> Function(FeedCreateIntent, dynamic) reconcile,
  }) async {
    final queue = _feedQueue();
    await queue.enqueue(draft, requireNew: true);
    return queue.submit<dynamic>(
      draft.key,
      (row) => _sendFeedIntent(row, allowReplay: false),
      _confirmedFeedCreateForKey,
      reconcile: reconcile,
      confirmationId: (value) => value['id'] as int,
      readConfirmed: _readConfirmedFeedCreate,
    );
  }

  /// Only queued, never-attempted entries may be discarded.
  Future<void> discardUnsentFeedCreate(String key) =>
      _feedQueue().discardQueued(key);

  // All three create endpoints return a positive resource ID. The path-specific
  // response check runs inside _sendFeedIntent before a journal can be removed.
  bool _confirmedFeedCreateForKey(dynamic value) =>
      value is Map && value['id'] is int && value['id'] > 0;

  bool _validFeedCreateResponse(FeedCreateIntent intent, dynamic result) {
    final comment = RegExp(
      r'^/api/posts/([1-9]\d*)/comments$',
    ).firstMatch(intent.path);
    return _confirmedFeedCreateForKey(result) &&
        (comment == null ||
            (result['id'].toString() == comment.group(1) &&
                result['comments'] is List)) &&
        (intent.path != '/api/stories' ||
            result['attachment'] is Map ||
            (result['text'] is String && result['background'] is String));
  }

  /// The journal has a validated ACK. Use read-only endpoints, never another
  /// create, even when the acknowledged object is no longer visible.
  Future<dynamic> _readConfirmedFeedCreate(
    FeedCreateIntent intent,
    int id,
  ) async {
    final epoch = generation;
    final scope = chatStateStorageKey;
    void requireCurrent() {
      if (session == null ||
          scope == null ||
          generation != epoch ||
          chatStateStorageKey != scope) {
        throw const ApiError('Phiên đã thay đổi.');
      }
    }

    requireCurrent();
    dynamic result;
    if (intent.path == '/api/stories') {
      final rows = objects(
        await request('GET', '/api/stories?includeText=true'),
      );
      result = rows.where((row) => row['id'] == id).firstOrNull;
    } else {
      result = await request('GET', '/api/posts/$id');
    }
    requireCurrent();
    if (!_validFeedCreateResponse(intent, result) || result['id'] != id) {
      throw const ApiError(
        'Nội dung đã xác nhận không còn khả dụng để đồng bộ.',
      );
    }
    return result;
  }

  Future<dynamic> _requestFeedCreate(String path, Json body) async {
    if (session == null || user['id'] is! int) {
      throw const ApiError('Cần đăng nhập lại.', 401);
    }
    final random = Random.secure();
    final row = FeedCreateIntent(
      key: base64UrlEncode(List<int>.generate(24, (_) => random.nextInt(256))),
      path: path,
      body: jsonEncode(body),
      createdAt: DateTime.now().millisecondsSinceEpoch,
    );
    if (!feedCreatePersistence) {
      return _sendFeedIntent(row, allowReplay: feedCreateReplay);
    }
    final queue = _feedQueue();
    await queue.enqueue(row);
    // Durable submissions count each explicit attempt; no hidden second send.
    return queue.submit<dynamic>(
      row.key,
      (intent) => _sendFeedIntent(intent, allowReplay: false),
      _confirmedFeedCreateForKey,
    );
  }

  Future<dynamic> _sendFeedIntent(
    FeedCreateIntent intent, {
    required bool allowReplay,
  }) async {
    final epoch = generation;
    final account = user['id'];
    final sessionScope = chatStateStorageKey;
    if (session == null || account is! int) {
      throw const ApiError('Cần đăng nhập lại.', 401);
    }
    var refreshed = false;

    void requireCurrent() {
      if (session == null ||
          epoch != generation ||
          user['id'] != account ||
          chatStateStorageKey != sessionScope) {
        throw const ApiError('Phiên đã thay đổi.');
      }
    }

    Future<dynamic> send() async {
      requireCurrent();
      dynamic result;
      try {
        result = await _send(
          'POST',
          intent.path,
          null,
          serializedBody: intent.body,
          idempotencyKey: intent.key,
        );
      } on ApiError catch (error) {
        requireCurrent();
        if (error.status != 401 || refreshed) rethrow;
        refreshed = true;
        await refreshToken();
        requireCurrent();
        result = await _send(
          'POST',
          intent.path,
          null,
          serializedBody: intent.body,
          idempotencyKey: intent.key,
        );
      }
      requireCurrent();
      if (feedCreatePersistence && !_validFeedCreateResponse(intent, result)) {
        throw const ApiError('Chưa xác nhận được nội dung từ máy chủ.');
      }
      return result;
    }

    try {
      return await send();
    } on _FeedCreateUnconfirmed catch (firstError) {
      requireCurrent();
      if (!allowReplay) rethrow;
      try {
        return await send();
      } catch (_) {
        requireCurrent();
        throw firstError;
      }
    }
  }

  Future<dynamic> _send(
    String method,
    String path,
    Json? body, {
    String? serializedBody,
    String? idempotencyKey,
  }) async {
    // Parsing error payloads ourselves keeps status codes available to the
    // 401 refresh flow. Only the gated Feed create path may replay.
    if (_terminalRevoked || _isDisposed) {
      throw const ApiError('Session changed.');
    }
    final target = uri(path);
    final segments = target.pathSegments;
    final isRefresh =
        method == 'POST' &&
        segments.length == 3 &&
        segments[0] == 'api' &&
        segments[1] == 'auth' &&
        segments[2] == 'refresh';
    try {
      final response = await dio.requestUri<String>(
        target,
        data: serializedBody ?? (body == null ? null : jsonEncode(body)),
        options: Options(
          method: method,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          followRedirects: !isRefresh,
          headers: {
            'Accept': 'application/json',
            if (session != null) 'Authorization': 'Bearer ${session!['token']}',
            if (body != null || serializedBody != null)
              'Content-Type': 'application/json',
            'Idempotency-Key': ?idempotencyKey,
          },
        ),
      );
      final status = response.statusCode ?? 0;
      final ambiguous =
          idempotencyKey != null &&
          const [502, 503, 504].contains(status) &&
          response.headers['retry-after'] == null;
      ApiError failure(String message) => ambiguous
          ? _FeedCreateUnconfirmed(message, status)
          : idempotencyKey == null
          ? ApiError(message, status)
          : _FeedCreateHttpError(
              message,
              status,
              _feedRetryAfter(response.headers['retry-after']),
            );
      dynamic data;
      try {
        final raw = response.data ?? '';
        data = raw.isEmpty ? null : jsonDecode(raw);
      } on FormatException {
        throw failure('Máy chủ trả dữ liệu không hợp lệ ($status).');
      }
      if (isRefresh &&
          status == 401 &&
          response.realUri == target &&
          data is Map &&
          data['error'] is String) {
        throw _ConfirmedRefreshDenial(data['error'] as String);
      }
      if (status < 200 || status >= 300) {
        throw failure(
          data is Map && data['error'] is String
              ? data['error'] as String
              : 'Yêu cầu thất bại ($status).',
        );
      }
      return data;
    } on DioException catch (error) {
      if (error.type == DioExceptionType.connectionTimeout ||
          error.type == DioExceptionType.sendTimeout ||
          error.type == DioExceptionType.receiveTimeout) {
        const message =
            'Mạng quá chậm. Kiểm tra dữ liệu trước khi thử gửi lại.';
        throw idempotencyKey == null
            ? const ApiError(message)
            : const _FeedCreateUnconfirmed(message);
      }
      const message = 'Không kết nối được máy chủ. Bản nháp vẫn được giữ.';
      if (idempotencyKey != null &&
          error.type == DioExceptionType.connectionError) {
        throw const _FeedCreateUnconfirmed(message);
      }
      throw const ApiError(message);
    }
  }

  /// Download a forwarded attachment using the current user's permission,
  /// then re-upload it as the sender rather than copying another user's storageRef.
  Future<Uint8List> downloadForForward(Json attachment) async {
    final raw = attachment['url']?.toString() ?? '';
    final parsed = Uri.tryParse(raw);
    if (parsed == null || raw.isEmpty || parsed.userInfo.isNotEmpty) {
      throw const ApiError('Tệp không có đường dẫn tải hợp lệ.');
    }
    final target = parsed.hasScheme ? parsed : uri(raw);
    final localHttp =
        target.scheme == 'http' &&
        ['localhost', '127.0.0.1', '10.0.2.2'].contains(target.host);
    if (target.userInfo.isNotEmpty ||
        (target.scheme != 'https' && !localHttp)) {
      throw const ApiError('Địa chỉ tải tệp không an toàn.');
    }

    final kind = (attachment['contentType']?.toString() ?? '').split('/').first;
    final limitMb = switch (kind) {
      'image' => 20,
      'video' => 150,
      'audio' => 40,
      _ => 50,
    };
    final limit = limitMb * 1024 * 1024;
    final origin = Uri.parse(baseUrl);
    final sameOrigin =
        target.scheme == origin.scheme &&
        target.host == origin.host &&
        target.port == origin.port;
    // Signed external URLs must never receive the user's bearer token.
    final response = await dio.getUri<ResponseBody>(
      target,
      options: Options(
        responseType: ResponseType.stream,
        validateStatus: (_) => true,
        headers: {
          if (session != null && sameOrigin)
            'Authorization': 'Bearer ${session!['token']}',
        },
      ),
    );
    final status = response.statusCode ?? 0;
    if (status < 200 || status >= 300) {
      throw ApiError('Không thể tải tệp để chuyển tiếp ($status).', status);
    }
    final contentLength = int.tryParse(
      response.headers.value('content-length') ?? '',
    );
    if (contentLength != null && contentLength > limit) {
      throw ApiError('Tệp chuyển tiếp vượt quá $limitMb MB.');
    }
    final bytes = BytesBuilder(copy: false);
    final body = response.data;
    if (body == null) throw const ApiError('Tệp đính kèm trống.');
    await for (final part in body.stream.timeout(
      const Duration(seconds: 120),
    )) {
      if (bytes.length + part.length > limit) {
        throw ApiError('Tệp chuyển tiếp vượt quá $limitMb MB.');
      }
      bytes.add(part);
    }
    if (bytes.isEmpty) throw const ApiError('Tệp đính kèm trống.');
    return bytes.takeBytes();
  }

  Future<Json> upload(
    String scope,
    String name,
    String contentType,
    Uint8List bytes,
  ) async {
    final kind = contentType.split('/').first;
    final maxMb = switch (kind) {
      'image' => 20,
      'video' => 150,
      'audio' => 40,
      _ => 50,
    };
    if (bytes.isEmpty || bytes.length > maxMb * 1024 * 1024) {
      throw ApiError('Tệp phải có dữ liệu và không quá $maxMb MB.');
    }
    if (scope != 'chat' && kind != 'image' && kind != 'video') {
      throw const ApiError('Chỉ chọn ảnh hoặc video.');
    }
    final data = object(
      await request('POST', '/api/media/presign', {
        'scope': scope,
        'name': name,
        'sizeBytes': bytes.length,
        'contentType': contentType,
      }),
    );
    final url = Uri.tryParse(data['uploadUrl']?.toString() ?? '');
    if (url == null || url.scheme != 'https' || url.userInfo.isNotEmpty) {
      throw const ApiError('Địa chỉ tải tệp không an toàn.');
    }
    Response<void> response;
    try {
      response = await dio.putUri<void>(
        url,
        data: bytes,
        options: Options(
          contentType: contentType,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 120),
          receiveTimeout: const Duration(seconds: 120),
          // Presigned upload requests must not inherit the session token.
          headers: {'Content-Type': contentType},
        ),
      );
    } on DioException catch (error) {
      // Browsers block the direct S3 PUT when bucket CORS lacks this origin;
      // the backend relay streams the same bytes to S3 with a scoped token.
      final relayToken = data['relayToken']?.toString() ?? '';
      if (error.type != DioExceptionType.connectionError ||
          relayToken.isEmpty) {
        rethrow;
      }
      response = await dio.putUri<void>(
        Uri.parse(baseUrl).replace(
          path: '/api/media/relay',
          queryParameters: {'ref': data['storageRef'].toString()},
        ),
        data: bytes,
        options: Options(
          contentType: contentType,
          responseType: ResponseType.plain,
          validateStatus: (_) => true,
          sendTimeout: const Duration(seconds: 120),
          receiveTimeout: const Duration(seconds: 120),
          headers: {
            'Content-Type': contentType,
            'Authorization': 'Bearer ${session!['token']}',
            'X-ChatNet-Relay-Token': relayToken,
          },
        ),
      );
    }
    if ((response.statusCode ?? 0) < 200 || (response.statusCode ?? 0) >= 300) {
      throw const ApiError('Tải tệp thất bại. Chưa gửi nội dung.');
    }
    return {
      'storageRef': data['storageRef'],
      'name': name,
      'sizeBytes': bytes.length,
      'contentType': contentType,
      'kind': data['kind'],
      'url': data['downloadUrl'],
    };
  }

  Json lastRealtimeEvent = const {'type': 'reconnect'};

  void _closeEventClient() {
    final current = _eventClient;
    _eventClient = null;
    current?.close();
  }

  Stream<void> events() async* {
    final eventGeneration = generation;
    final subscription = ++_eventSubscription;
    bool current() =>
        session != null &&
        generation == eventGeneration &&
        subscription == _eventSubscription;
    var immediateRetry = true;
    _closeEventClient();
    while (current()) {
      final streamClient = _eventClientFactory();
      _eventClient = streamClient;
      try {
        final scope = chatStateStorageKey;
        final req = http.Request('GET', uri('/api/events'));
        req.followRedirects = false;
        req.headers['Authorization'] = 'Bearer ${session!['token']}';
        req.headers['Accept'] = 'text/event-stream';
        final response = await streamClient
            .send(req)
            .timeout(const Duration(seconds: 30));
        if (!current()) return;
        if (response.statusCode == 401 && immediateRetry) {
          immediateRetry = false;
          await refreshToken();
          if (current()) continue;
        } else if (response.statusCode == 200) {
          immediateRetry = true;
          final revocationFrame = SessionRevocationFrame();
          final pending = _pendingLegacyScopeReconnect;
          if (pending != null &&
              pending.generation == eventGeneration &&
              pending.scope == scope) {
            _pendingLegacyScopeReconnect = null;
            final reconnect = Map<String, dynamic>.unmodifiable({
              'type': 'reconnect',
            });
            _legacyScopeReconnect = reconnect;
            lastRealtimeEvent = reconnect;
          } else {
            lastRealtimeEvent = const {'type': 'reconnect'};
          }
          yield null; // Reconcile on every connect: server has no replay cursor.
          await for (final line
              in response.stream
                  .transform(utf8.decoder)
                  .transform(const LineSplitter())
                  .timeout(const Duration(seconds: 50))) {
            if (!current()) return;
            if (revocationFrame.addLine(line)) {
              if (chatStateStorageKey == scope) {
                await _revokeSession(eventGeneration);
              }
              return;
            }
            if (line.startsWith('data:')) {
              try {
                final data = object(jsonDecode(line.substring(5).trim()));
                if (data['type'] is! String) continue;
                lastRealtimeEvent = data;
                yield null;
              } catch (_) {
                /* ignore malformed frames */
              }
            }
          }
        }
      } catch (_) {
        // Foreground refresh exposes failures; reconnect with bounded backoff.
      } finally {
        if (identical(_eventClient, streamClient)) _closeEventClient();
      }
      if (!current()) return;
      await Future<void>.delayed(const Duration(seconds: 5));
      immediateRetry = true;
    }
  }

  void dispose() {
    if (_isDisposed) return;
    _isDisposed = true;
    generation++;
    session = null;
    _closeEventClient();
    _legacyChatScopeUpgrades.dispose();
    sessionRevocations.dispose();
    client.close();
    dio.close(force: true);
  }
}

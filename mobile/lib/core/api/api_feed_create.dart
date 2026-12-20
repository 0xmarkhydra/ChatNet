part of '../../api.dart';

/// Feed create journal: idempotent post, comment and story creation that
/// survives restarts, plus explicit recovery. Mixed into [Api]; the members
/// below are provided by it.
mixin _ApiFeedCreate {
  Json? get session;
  int get generation;
  String? get chatStateStorageKey;
  bool get isDemo;
  bool get feedCreateIdempotency;
  bool get feedCreateReplay;
  bool get feedCreatePersistence;
  FlutterSecureStorage get storage;
  Json get user;
  Future<dynamic> request(String method, String path, [Json? body]);
  Future<void> refreshToken();
  Future<dynamic> _send(
    String method,
    String path,
    Json? body, {
    String? serializedBody,
    String? idempotencyKey,
  });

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
      if (error.status != 401 || session == null || epoch != generation) {
        rethrow;
      }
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
      scope: '${Api.baseUrl}:$sessionScope',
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
}

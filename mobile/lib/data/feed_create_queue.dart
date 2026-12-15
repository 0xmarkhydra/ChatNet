import 'dart:convert';

typedef FeedQueueRead = Future<String?> Function(String key);
typedef FeedQueueWrite = Future<void> Function(String key, String value);

/// Only HTTP failures from the original keyed create transport implement this.
abstract interface class FeedQueueHttpFailure {
  int? get status;
  int? get retryAfterAt;
}

const feedQueueMaxAgeMs = 24 * 60 * 60 * 1000;

bool isFeedCreatePath(String path) =>
    path == '/api/posts' ||
    path == '/api/stories' ||
    RegExp(r'^/api/posts/[1-9]\d*/comments$').hasMatch(path);

bool validFeedCreateKey(String key) =>
    RegExp(r'^[A-Za-z0-9_-]{22,100}$').hasMatch(key);

class FeedQueueError implements Exception {
  const FeedQueueError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// A serialized request, scoped to a server and authenticated session.
/// No token, local file, or mutable request object is persisted.
class FeedCreateIntent {
  const FeedCreateIntent({
    required this.key,
    required this.path,
    required this.body,
    required this.createdAt,
    this.attempts = 0,
    this.nextAttemptAt = 0,
    this.requiresReview = false,
    this.confirmedId,
  });

  final String key;
  final String path;
  final String body;
  final int createdAt;
  final int attempts;
  final int nextAttemptAt;
  final bool requiresReview;

  /// Server ACK identity only; never persist its response or signed URLs.
  final int? confirmedId;

  String get state => confirmedId != null
      ? 'acknowledged'
      : requiresReview
      ? 'review'
      : attempts == 0
      ? 'queued'
      : 'unconfirmed';

  Map<String, dynamic> toJson() => {
    'key': key,
    'path': path,
    'body': body,
    'createdAt': createdAt,
    'attempts': attempts,
    'nextAttemptAt': nextAttemptAt,
    'requiresReview': requiresReview,
    if (confirmedId != null) 'confirmedId': confirmedId,
  };

  static FeedCreateIntent decode(dynamic value) {
    if (value is! Map<String, dynamic> ||
        value['key'] is! String ||
        !validFeedCreateKey(value['key']) ||
        value['path'] is! String ||
        !isFeedCreatePath(value['path']) ||
        value['body'] is! String ||
        value['createdAt'] is! int ||
        value['createdAt'] < 0 ||
        value['attempts'] is! int ||
        value['attempts'] < 0 ||
        value['attempts'] > 8 ||
        value['nextAttemptAt'] is! int ||
        value['nextAttemptAt'] < 0 ||
        (value.containsKey('requiresReview') &&
            value['requiresReview'] is! bool) ||
        (value['requiresReview'] == true && value['attempts'] == 0) ||
        (value.containsKey('confirmedId') &&
            (value['confirmedId'] is! int ||
                value['confirmedId'] <= 0 ||
                value['attempts'] == 0 ||
                value['requiresReview'] == true))) {
      throw const FeedQueueError('Invalid Feed journal record');
    }
    final body = value['body'] as String;
    if (utf8.encode(body).length > 128000 ||
        jsonDecode(body) is! Map<String, dynamic>) {
      throw const FeedQueueError('Invalid Feed journal body');
    }
    return FeedCreateIntent(
      key: value['key'],
      path: value['path'],
      body: body,
      createdAt: value['createdAt'],
      attempts: value['attempts'],
      nextAttemptAt: value['nextAttemptAt'],
      requiresReview: value['requiresReview'] == true,
      confirmedId: value['confirmedId'] as int?,
    );
  }
}

/// No background jobs. Recovery is explicit and uses only the stored intent.
/// In-process locks protect read/modify/write across instances in one isolate.
/// A native multi-isolate or multi-process consumer requires a transactional
/// storage implementation before it can be enabled.
class FeedCreateQueue {
  FeedCreateQueue({
    required String scope,
    required this.read,
    required this.write,
    required this.isCurrent,
    int Function()? now,
  }) : storageKey = 'soco.feed.queue.v1.${base64UrlEncode(utf8.encode(scope))}',
       now = now ?? (() => DateTime.now().millisecondsSinceEpoch) {
    if (scope.isEmpty) throw const FeedQueueError('Missing Feed journal scope');
  }

  final String storageKey;
  final FeedQueueRead read;
  final FeedQueueWrite write;
  final bool Function() isCurrent;
  final int Function() now;
  static final _locks = <String, Future<void>>{};
  static final _sending = <String>{};
  static const maxItems = 20;
  static const maxBytes = 512000;

  void _requireCurrent() {
    if (!isCurrent()) throw const FeedQueueError('Feed session changed');
  }

  Future<T> _locked<T>(Future<T> Function() action) async {
    final previous = _locks[storageKey] ?? Future<void>.value();
    final done = previous.then((_) => action());
    final tail = done.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    _locks[storageKey] = tail;
    try {
      return await done;
    } finally {
      if (identical(_locks[storageKey], tail)) _locks.remove(storageKey);
    }
  }

  Future<List<FeedCreateIntent>> _read() async {
    _requireCurrent();
    final raw = await read(storageKey);
    _requireCurrent();
    if (raw == null) return [];
    if (utf8.encode(raw).length > maxBytes) {
      throw const FeedQueueError('Feed journal too large');
    }
    final decoded = jsonDecode(raw);
    if (decoded is! List || decoded.length > maxItems) {
      throw const FeedQueueError('Invalid Feed journal');
    }
    final rows = decoded.map(FeedCreateIntent.decode).toList();
    if (rows.map((r) => r.key).toSet().length != rows.length) {
      throw const FeedQueueError('Duplicate Feed journal keys');
    }
    return rows;
  }

  Future<void> _write(List<FeedCreateIntent> rows) async {
    _requireCurrent();
    final raw = jsonEncode(rows.map((row) => row.toJson()).toList());
    if (rows.length > maxItems || utf8.encode(raw).length > maxBytes) {
      throw const FeedQueueError('Feed journal full');
    }
    await write(storageKey, raw);
    _requireCurrent();
  }

  Future<List<FeedCreateIntent>> list() =>
      _locked(() async => List.unmodifiable(await _read()));

  Future<void> enqueue(
    FeedCreateIntent intent, {
    bool requireNew = false,
  }) => _locked(() async {
    final row = FeedCreateIntent.decode(intent.toJson());
    final rows = await _read();
    final existing = rows.where((r) => r.key == row.key).firstOrNull;
    if (existing != null) {
      if (requireNew) {
        throw const FeedQueueError(
          'Draft already submitted; recover the existing intent',
        );
      }
      if (existing.path != row.path || existing.body != row.body) {
        throw const FeedQueueError('Feed key reused with another request');
      }
      return;
    }
    if (row.attempts != 0 ||
        row.nextAttemptAt != 0 ||
        row.requiresReview ||
        row.confirmedId != null) {
      throw const FeedQueueError('New intent must be queued');
    }
    // Until recovery UX is implemented, fail closed for unresolved writes on
    // the same route rather than silently inventing a second intent.
    if (rows.any((r) => r.path == row.path)) {
      throw const FeedQueueError('Previous Feed submission needs confirmation');
    }
    await _write([...rows, row]);
  });

  Future<void> discardQueued(String key) => _locked(() async {
    final rows = await _read();
    final row = rows.where((r) => r.key == key).firstOrNull;
    if (row == null ||
        row.attempts != 0 ||
        _sending.contains('$storageKey:$key')) {
      throw const FeedQueueError('Only an unsent draft can be discarded');
    }
    await _write(rows.where((r) => r.key != key).toList());
  });

  Future<T> submit<T>(
    String key,
    Future<T> Function(FeedCreateIntent) send,
    bool Function(T) isConfirmed, {
    Future<void> Function(FeedCreateIntent, T)? reconcile,
    int Function(T)? confirmationId,
    Future<T> Function(FeedCreateIntent, int)? readConfirmed,
  }) async {
    if ((confirmationId == null) != (readConfirmed == null) ||
        (confirmationId != null && reconcile == null)) {
      throw const FeedQueueError('Incomplete Feed reconciliation contract');
    }
    _requireCurrent();
    final lock = '$storageKey:$key';
    if (!_sending.add(lock)) {
      throw const FeedQueueError('Feed submission already sending');
    }
    try {
      var row = await _locked(() async {
        final rows = await _read();
        final original = rows.where((r) => r.key == key).firstOrNull;
        if (original == null) {
          throw const FeedQueueError('No pending Feed submission');
        }
        if (original.confirmedId != null) {
          if (readConfirmed == null || reconcile == null) {
            throw const FeedQueueError(
              'Confirmed Feed submission requires reconciliation',
            );
          }
          return original;
        }
        if (original.requiresReview ||
            now() < original.createdAt ||
            original.attempts >= 8 ||
            now() - original.createdAt > feedQueueMaxAgeMs ||
            now() < original.nextAttemptAt) {
          throw const FeedQueueError('Feed replay deferred or requires review');
        }
        final attempt = original.attempts + 1;
        final marked = FeedCreateIntent(
          key: original.key,
          path: original.path,
          body: original.body,
          createdAt: original.createdAt,
          attempts: attempt,
          nextAttemptAt: now() + (1000 << (attempt - 1)),
        );
        // Persist uncertainty BEFORE the network call.
        await _write(rows.map((r) => r.key == key ? marked : r).toList());
        return marked;
      });
      _requireCurrent();
      final T result;
      final priorConfirmation = row.confirmedId;
      if (priorConfirmation != null) {
        // Once the acknowledgement is durable, never issue another POST.
        result = await readConfirmed!(row, priorConfirmation);
      } else {
        try {
          result = await send(row);
        } on FeedQueueHttpFailure catch (error) {
          _requireCurrent();
          await _locked(() async {
            final rows = await _read();
            final latest = rows.where((r) => r.key == key).firstOrNull;
            if (latest == null ||
                latest.attempts != row.attempts ||
                latest.body != row.body ||
                latest.path != row.path) {
              throw const FeedQueueError(
                'Feed intent changed during submission',
              );
            }
            final status = error.status;
            if (row.attempts == 1 &&
                const [400, 413, 415, 422].contains(status)) {
              await _write(rows.where((r) => r.key != key).toList());
              return;
            }
            final retryAt = error.retryAfterAt ?? 0;
            final updated = FeedCreateIntent(
              key: row.key,
              path: row.path,
              body: row.body,
              createdAt: row.createdAt,
              attempts: row.attempts,
              nextAttemptAt: retryAt > row.nextAttemptAt
                  ? retryAt
                  : row.nextAttemptAt,
              requiresReview: const [
                400,
                403,
                404,
                409,
                410,
                413,
                415,
                422,
              ].contains(status),
            );
            // The attempt and default backoff are already durable.
            if (latest.createdAt == updated.createdAt &&
                latest.nextAttemptAt == updated.nextAttemptAt &&
                latest.requiresReview == updated.requiresReview &&
                latest.confirmedId == updated.confirmedId) {
              return;
            }
            await _write(rows.map((r) => r.key == key ? updated : r).toList());
          });
          rethrow;
        }
      }
      _requireCurrent();
      if (!isConfirmed(result)) {
        throw const FeedQueueError('Feed result not confirmed');
      }
      if (confirmationId != null) {
        final id = confirmationId(result);
        if (id <= 0 || (priorConfirmation != null && id != priorConfirmation)) {
          throw const FeedQueueError('Feed confirmation identity mismatch');
        }
        if (priorConfirmation == null) {
          final acknowledged = FeedCreateIntent(
            key: row.key,
            path: row.path,
            body: row.body,
            createdAt: row.createdAt,
            attempts: row.attempts,
            nextAttemptAt: row.nextAttemptAt,
            confirmedId: id,
          );
          await _locked(() async {
            final rows = await _read();
            final current = rows.where((r) => r.key == key).firstOrNull;
            if (current == null ||
                current.path != row.path ||
                current.body != row.body ||
                current.attempts != row.attempts ||
                current.confirmedId != null) {
              throw const FeedQueueError('Feed intent changed before ACK');
            }
            await _write(
              rows.map((r) => r.key == key ? acknowledged : r).toList(),
            );
          });
          row = acknowledged;
        }
      }
      _requireCurrent();
      await reconcile?.call(row, result);
      _requireCurrent();
      await _locked(() async {
        final rows = await _read();
        final current = rows.where((r) => r.key == key).firstOrNull;
        if (current == null ||
            current.path != row.path ||
            current.body != row.body ||
            current.attempts != row.attempts ||
            current.confirmedId != row.confirmedId) {
          throw const FeedQueueError('Feed intent changed during submission');
        }
        await _write(rows.where((r) => r.key != key).toList());
      });
      return result;
    } finally {
      _sending.remove(lock);
    }
  }
}

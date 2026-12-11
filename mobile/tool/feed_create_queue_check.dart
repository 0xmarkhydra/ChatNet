// Standalone deterministic checks: dart tool/feed_create_queue_check.dart
// Uses no Flutter engine, plugin, or network.
import 'dart:io';
import 'package:soco/data/feed_create_queue.dart';

void check(bool condition, String name) {
  if (!condition) throw StateError(name);
}

Future<void> rejects(Future<dynamic> Function() operation, String name) async {
  try {
    await operation();
  } catch (_) {
    return;
  }
  throw StateError('Expected rejection: $name');
}

class FakeHttpFailure implements Exception, FeedQueueHttpFailure {
  const FakeHttpFailure(this.status, [this.retryAfterAt]);
  @override
  final int status;
  @override
  final int? retryAfterAt;
}

Future<void> main() async {
  final storage = <String, String>{};
  var time = 10000;
  var current = true;
  var onlineCalls = 0;
  var failWrite = false;

  FeedCreateQueue queue(String scope) => FeedCreateQueue(
    scope: scope,
    read: (key) async => storage[key],
    write: (key, value) async {
      if (failWrite) throw StateError('disk failure');
      storage[key] = value;
    },
    isCurrent: () => current,
    now: () => time,
  );

  const key = 'intent_aaaaaaaaaaaaaaaaaaaa';
  const body = '{"content":"draft","attachments":[{"url":"original"}]}';
  const intent = FeedCreateIntent(
    key: key,
    path: '/api/posts',
    body: body,
    createdAt: 10000,
  );
  var original = queue('server-a:7:session-1');
  await original.enqueue(intent);
  check(
    (await original.list()).single.state == 'queued',
    'queued before sending',
  );
  await original.enqueue(intent);
  check((await original.list()).length == 1, 'idempotent enqueue');
  await rejects(
    () => original.enqueue(
      const FeedCreateIntent(
        key: key,
        path: '/api/posts',
        body: '{}',
        createdAt: 10000,
      ),
    ),
    'key conflict',
  );
  await rejects(
    () => original.enqueue(
      const FeedCreateIntent(
        key: 'intent_bbbbbbbbbbbbbbbbbbbb',
        path: '/api/posts',
        body: body,
        createdAt: 10000,
      ),
    ),
    'unconfirmed route lock',
  );
  await rejects(
    () => original.enqueue(
      const FeedCreateIntent(
        key: 'intent_cccccccccccccccccccc',
        path: '/api/posts/42/like',
        body: body,
        createdAt: 10000,
      ),
    ),
    'reject toggle',
  );
  stdout.writeln('PASS: admission, duplicate and route checks');

  failWrite = true;
  await rejects(
    () => original.submit(key, (_) async {
      onlineCalls++;
      return 1;
    }, (n) => n > 0),
    'persist failure before network',
  );
  check(onlineCalls == 0, 'no network after journal failure');
  failWrite = false;
  await rejects(
    () => original.submit(key, (row) async {
      onlineCalls++;
      check(
        row.body == body && row.key == key && row.attempts == 1,
        'immutable request',
      );
      check(
        (await original.list()).single.state == 'unconfirmed',
        'marked before sending',
      );
      throw StateError('lost ACK');
    }, (n) => n > 0),
    'lost acknowledgement',
  );
  check(onlineCalls == 1, 'one network attempt');
  stdout.writeln('PASS: write-ahead journal and lost ACK');

  // Recreate the queue, as after process restart.
  original = queue('server-a:7:session-1');
  final stored = (await original.list()).single;
  check(
    stored.key == key && stored.body == body && stored.attempts == 1,
    'restart restores exact intent',
  );
  check(
    (await queue('server-a:8:session-2').list()).isEmpty,
    'account isolation',
  );
  check(
    (await queue('server-b:7:session-1').list()).isEmpty,
    'server isolation',
  );
  check(
    (await queue('server-a:7:session-2').list()).isEmpty,
    'session isolation',
  );
  await rejects(
    () => original.submit(key, (_) async {
      onlineCalls++;
      return 1;
    }, (n) => n > 0),
    'backoff',
  );
  check(onlineCalls == 1, 'no network before deadline');
  time += 1000;
  await rejects(
    () => original.submit(key, (_) async {
      onlineCalls++;
      return 0;
    }, (n) => n > 0),
    'invalid acknowledgement',
  );
  check((await original.list()).single.attempts == 2, 'invalid ACK retained');
  stdout.writeln('PASS: restart, isolation, backoff, invalid ACK');

  time += 2000;
  final pending = original.submit(key, (row) async {
    onlineCalls++;
    check(row.key == key && row.body == body, 'replay identity');
    await rejects(
      () => original.submit(key, (_) async => 3, (n) => n > 0),
      'parallel duplicate',
    );
    current = false;
    return 42;
  }, (n) => n > 0);
  await rejects(() => pending, 'session changed while sending');
  current = true;
  check((await original.list()).single.attempts == 3, 'stale ACK retained');
  time += 4000;
  final confirmed = await original.submit(key, (row) async {
    check(row.body == body && row.key == key, 'same payload on recovery');
    return 42;
  }, (n) => n == 42);
  check(
    confirmed == 42 && (await original.list()).isEmpty,
    'ACK removes journal',
  );
  stdout.writeln('PASS: concurrent guard, stale session, validated ACK');

  await original.enqueue(intent);
  time += 100000;
  for (var i = 0; i < 8; i++) {
    await rejects(
      () => original.submit(key, (_) async => 0, (n) => n > 0),
      'uncertain result',
    );
    time += 1000000;
  }
  await rejects(
    () => original.submit(key, (_) async => 42, (n) => n > 0),
    'attempt cap',
  );
  check(
    (await original.list()).single.attempts == 8,
    'attempt cap retains pending',
  );
  stdout.writeln('PASS: bounded attempts and manual review');

  storage[original.storageKey] = 'invalid-json';
  await rejects(() => original.list(), 'corrupt journal');
  check(
    storage[original.storageKey] == 'invalid-json',
    'corrupt journal not deleted',
  );
  stdout.writeln('PASS: corrupted storage fails closed');
  // Separate journal for the HTTP classification and recovery lifecycle.
  time = 20000;
  final recovery = queue('server-a:7:session-recovery');
  FeedCreateIntent fresh(String key) => FeedCreateIntent(
    key: key,
    path: '/api/posts',
    body: body,
    createdAt: time,
  );
  await recovery.enqueue(fresh(key));
  await rejects(
    () => recovery.submit<int>(
      key,
      (_) async => throw const FakeHttpFailure(400),
      (n) => n > 0,
    ),
    'first definitive validation error',
  );
  check((await recovery.list()).isEmpty, 'validation releases route');
  await recovery.enqueue(fresh(key));
  await rejects(
    () => recovery.submit<int>(
      key,
      (_) async => throw FakeHttpFailure(429, time + 60000),
      (n) => n > 0,
    ),
    'rate limit',
  );
  check(
    (await recovery.list()).single.nextAttemptAt == time + 60000,
    'Retry-After persisted',
  );
  time += 1000;
  var sent = false;
  await rejects(
    () => recovery.submit<int>(key, (_) async {
      sent = true;
      return 42;
    }, (n) => n > 0),
    'server deadline',
  );
  check(!sent, 'no send before Retry-After');
  time += 59000;
  await rejects(
    () => recovery.submit<int>(
      key,
      (_) async => throw const FakeHttpFailure(409),
      (n) => n > 0,
    ),
    'conflict after ambiguous attempt',
  );
  check(
    (await recovery.list()).single.state == 'review',
    'conflict retains review record',
  );
  time += 100000;
  await rejects(
    () => recovery.submit<int>(key, (_) async {
      sent = true;
      return 42;
    }, (n) => n > 0),
    'manual review blocks replay',
  );
  check(!sent, 'no network in review');
  await rejects(
    () => recovery.discardQueued(key),
    'attempted intent cannot be discarded',
  );
  stdout.writeln('PASS: definitive rejection, Retry-After, permanent review');

  final local = queue('server-a:7:session-local');
  await local.enqueue(fresh(key));
  await local.discardQueued(key);
  check((await local.list()).isEmpty, 'unsent intent discarded');
  await local.enqueue(fresh(key));
  await rejects(
    () => local.submit<int>(
      key,
      (_) async => 42,
      (n) => n == 42,
      reconcile: (_, _) async => throw StateError('cache commit interrupted'),
    ),
    'cache commit failed',
  );
  check(
    (await local.list()).single.key == key,
    'failed reconciliation retains key',
  );
  time += 1000;
  var reconciled = false;
  final result = await local.submit<int>(
    key,
    (_) async => 42,
    (n) => n == 42,
    reconcile: (row, value) async {
      check(
        row.key == key && row.body == body && value == 42,
        'recovery identity',
      );
      check(
        (await local.list()).single.key == key,
        'record retained during reconciliation',
      );
      reconciled = true;
    },
  );
  check(
    result == 42 && reconciled && (await local.list()).isEmpty,
    'reconciled before removal',
  );
  await local.enqueue(fresh(key));
  time += feedQueueMaxAgeMs + 1;
  await rejects(
    () => local.submit<int>(key, (_) async {
      sent = true;
      return 42;
    }, (n) => n > 0),
    'expired intent',
  );
  check(
    !sent && (await local.list()).length == 1,
    'expired entry retained without network',
  );
  await local.discardQueued(key);
  stdout.writeln(
    'PASS: unsent discard, reconciliation failure, successful recovery, expiry',
  );
  // The durable ACK path must never issue another create once confirmed.
  final ackQueue = queue('server-a:7:session-ack');
  await ackQueue.enqueue(fresh(key));
  var posts = 0;
  var reads = 0;
  Future<int> create(FeedCreateIntent row) async {
    posts++;
    check(row.confirmedId == null, 'create before ACK only');
    return 42;
  }

  Future<int> readAck(FeedCreateIntent row, int id) async {
    reads++;
    check(row.confirmedId == id && id == 42, 'read exact acknowledged ID');
    return id;
  }

  await rejects(
    () => ackQueue.submit<int>(
      key,
      create,
      (n) => n > 0,
      confirmationId: (n) => n,
      readConfirmed: readAck,
      reconcile: (row, _) async {
        check(row.confirmedId == 42, 'ACK stored before callback');
        check(
          (await ackQueue.list()).single.state == 'acknowledged',
          'durable ACK visible',
        );
        throw StateError('process interrupted during local reconciliation');
      },
    ),
    'interrupted local commit',
  );
  final restored = queue('server-a:7:session-ack');
  check((await restored.list()).single.confirmedId == 42, 'ACK restored');
  await rejects(
    () => restored.discardQueued(key),
    'cannot discard confirmed resource',
  );
  await rejects(
    () => restored.enqueue(fresh('intent_bbbbbbbbbbbbbbbbbbbb')),
    'route remains locked until local sync',
  );
  await rejects(
    () => restored.submit<int>(key, create, (n) => n > 0),
    'legacy caller must not resend ACK',
  );
  time += feedQueueMaxAgeMs + 1;
  await rejects(
    () => restored.submit<int>(
      key,
      create,
      (n) => n > 0,
      confirmationId: (n) => n,
      readConfirmed: (_, _) async => 43,
      reconcile: (_, _) async =>
          throw StateError('wrong resource must not reconcile'),
    ),
    'identity mismatch',
  );
  await rejects(
    () => restored.submit<int>(
      key,
      create,
      (n) => n > 0,
      confirmationId: (n) => n,
      readConfirmed: (_, _) async => throw const FakeHttpFailure(404),
      reconcile: (_, _) async =>
          throw StateError('missing resource must not reconcile'),
    ),
    'missing read retains ACK',
  );
  check(
    (await restored.list()).single.confirmedId == 42 && posts == 1,
    'no second POST',
  );
  await rejects(
    () => restored.submit<int>(
      key,
      create,
      (n) => n > 0,
      confirmationId: (n) => n,
      readConfirmed: readAck,
      reconcile: (_, _) async {
        current = false;
      },
    ),
    'session changed during reconciliation',
  );
  current = true;
  check(
    (await restored.list()).single.confirmedId == 42,
    'session guard retains ACK',
  );
  final synced = await restored.submit<int>(
    key,
    create,
    (n) => n > 0,
    confirmationId: (n) => n,
    readConfirmed: readAck,
    reconcile: (row, id) async {
      check(row.confirmedId == id, 'same confirmation after restart');
      await rejects(
        () => restored.submit<int>(
          key,
          create,
          (n) => n > 0,
          confirmationId: (n) => n,
          readConfirmed: readAck,
          reconcile: (_, _) async {},
        ),
        'duplicate sync',
      );
    },
  );
  check(
    synced == 42 && posts == 1 && reads == 2 && (await restored.list()).isEmpty,
    'GET-only recovery then release',
  );
  stdout.writeln(
    'PASS: durable ACK, restart, read-only synchronization, identity and session guards',
  );
  // A new draft is admitted exactly once. Reopening a route must recover
  // the original key, never treat the persisted payload as a new draft.
  time = 10000;
  final comments = queue('server-a:7:session-comment-draft');
  final commentDraft = FeedCreateIntent(
    key: key,
    path: '/api/posts/42/comments',
    body: '{"content":"same","parentId":77}',
    createdAt: time,
  );
  await comments.enqueue(commentDraft, requireNew: true);
  await rejects(
    () => comments.enqueue(commentDraft, requireNew: true),
    'duplicate initial admission',
  );
  await rejects(
    () => comments.enqueue(
      FeedCreateIntent(
        key: 'intent_bbbbbbbbbbbbbbbbbbbb',
        path: commentDraft.path,
        body: commentDraft.body,
        createdAt: time,
      ),
      requireNew: true,
    ),
    'same route blocked, independent draft',
  );
  var commentPosts = 0;
  Future<int> sendComment(FeedCreateIntent row) async {
    commentPosts++;
    check(
      row.key == key && row.body == commentDraft.body,
      'reply identity and payload',
    );
    return 42;
  }

  time--;
  await rejects(
    () => comments.submit<int>(key, sendComment, (n) => n > 0),
    'clock moved backwards',
  );
  check(commentPosts == 0, 'no write with inconsistent clock');
  time++;
  await rejects(
    () => comments.submit<int>(
      key,
      sendComment,
      (n) => n > 0,
      confirmationId: (n) => n,
      readConfirmed: (_, id) async => id,
      reconcile: (_, _) async => throw StateError('editor disposed'),
    ),
    'editor closed before settlement',
  );
  final reopened = queue('server-a:7:session-comment-draft');
  final pendingComment = (await reopened.list()).single;
  check(
    pendingComment.confirmedId == 42 &&
        pendingComment.body == commentDraft.body,
    'reopen restores submitted reply',
  );
  await rejects(
    () => reopened.enqueue(commentDraft, requireNew: true),
    'initial path cannot resubmit acknowledged draft',
  );
  await reopened.submit<int>(
    pendingComment.key,
    sendComment,
    (n) => n > 0,
    confirmationId: (n) => n,
    readConfirmed: (_, id) async => id,
    reconcile: (row, _) async {
      check(
        row.key == pendingComment.key && row.path == commentDraft.path,
        'settle original draft only',
      );
    },
  );
  check(
    commentPosts == 1 && (await reopened.list()).isEmpty,
    'reopen settles via read only',
  );
  final nextDraft = FeedCreateIntent(
    key: 'intent_bbbbbbbbbbbbbbbbbbbb',
    path: commentDraft.path,
    body: commentDraft.body,
    createdAt: time,
  );
  await reopened.enqueue(nextDraft, requireNew: true);
  check(
    (await reopened.list()).single.key == nextDraft.key,
    'distinct new draft with identical text allowed after settlement',
  );
  stdout.writeln(
    'PASS: draft admission, reply identity, clock guard and reopen settlement',
  );
  stdout.writeln('ALL FEED QUEUE CHECKS PASSED');
}

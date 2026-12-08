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
  stdout.writeln('ALL FEED QUEUE CHECKS PASSED');
}

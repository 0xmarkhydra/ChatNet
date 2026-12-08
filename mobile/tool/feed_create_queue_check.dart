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
  stdout.writeln('ALL FEED QUEUE CHECKS PASSED');
}

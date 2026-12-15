import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/data/feed_create_queue.dart';

const _key = 'abcdefghijklmnopqrstuv';
const _now = 10000;

class _HttpFailure implements FeedQueueHttpFailure {
  const _HttpFailure(this.status, {this.retryAfterAt});

  @override
  final int status;
  @override
  final int? retryAfterAt;
}

class _Journal {
  String? value;
  Object? writeError;
  final writes = <String>[];

  FeedCreateQueue queue() => FeedCreateQueue(
    scope: 'fixture-api:test-session',
    isCurrent: () => true,
    now: () => _now,
    read: (_) async => value,
    write: (_, encoded) async {
      if (writeError case final Object error) throw error;
      writes.add(encoded);
      value = encoded;
    },
  );
}

FeedCreateIntent draft({
  int attempts = 0,
  int nextAttemptAt = 0,
  bool requiresReview = false,
}) => FeedCreateIntent(
  key: _key,
  path: '/api/posts',
  body: '{"text":"test"}',
  createdAt: _now,
  attempts: attempts,
  nextAttemptAt: nextAttemptAt,
  requiresReview: requiresReview,
);

void main() {
  String encoded(FeedCreateIntent row) => jsonEncode([row.toJson()]);
  final marked = encoded(draft(attempts: 1, nextAttemptAt: _now + 1000));

  for (final testCase in [
    (const _HttpFailure(500), false, _now + 1000, false, '500 unchanged'),
    (const _HttpFailure(429), false, _now + 1000, false, '429 unchanged'),
    (
      const _HttpFailure(429, retryAfterAt: _now + 60000),
      true,
      _now + 60000,
      false,
      '429 with backoff',
    ),
    (const _HttpFailure(403), true, _now + 1000, true, '403 review'),
    (const _HttpFailure(400), true, 0, false, '400 discard'),
  ]) {
    final (failure, writesAgain, nextAttemptAt, review, label) = testCase;
    test('persists only changed failure state: $label', () async {
      final journal = _Journal();
      final queue = journal.queue();
      await queue.enqueue(draft());
      journal.writes.clear();
      var attempts = 0;

      await expectLater(
        queue.submit<int>(_key, (row) async {
          attempts++;
          expect(row.attempts, 1);
          expect(journal.value, marked);
          throw failure;
        }, (_) => false),
        throwsA(same(failure)),
      );

      final expected = failure.status == 400
          ? '[]'
          : encoded(
              draft(
                attempts: 1,
                nextAttemptAt: nextAttemptAt,
                requiresReview: review,
              ),
            );
      expect(attempts, 1);
      expect(journal.value, expected);
      expect(journal.writes, [marked, if (writesAgain) expected]);
    });
  }

  test('still surfaces failed persistence for a required update', () async {
    final journal = _Journal();
    final queue = journal.queue();
    await queue.enqueue(draft());
    journal.writes.clear();
    final writeError = StateError('fixture storage write failed');

    await expectLater(
      queue.submit<int>(_key, (_) async {
        expect(journal.value, marked);
        journal.writeError = writeError;
        throw const _HttpFailure(403);
      }, (_) => false),
      throwsA(same(writeError)),
    );
    expect(journal.value, marked);
    expect(journal.writes, [marked]);
  });
}

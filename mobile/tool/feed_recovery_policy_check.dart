// Deterministic presentation-policy checks; no Flutter engine or network.
import 'dart:io';
import 'package:soco/data/feed_create_queue.dart';
import 'package:soco/features/feed/data/feed_recovery_policy.dart';

void check(bool value, String label) {
  if (!value) throw StateError(label);
}

void main() {
  const now = 100000;
  FeedCreateIntent intent({
    int createdAt = now,
    int attempts = 0,
    int retryAt = 0,
    bool review = false,
  }) => FeedCreateIntent(
    key: 'intent_aaaaaaaaaaaaaaaaaaaa',
    path: '/api/posts',
    body: '{}',
    createdAt: createdAt,
    attempts: attempts,
    nextAttemptAt: retryAt,
    requiresReview: review,
  );
  FeedRecoveryPolicy policy(FeedCreateIntent row, {bool available = true}) =>
      FeedRecoveryPolicy.forIntent(
        row,
        now: now,
        reconciliationAvailable: available,
      );
  final queued = policy(intent());
  check(
    queued.status == FeedRecoveryStatus.queued &&
        queued.canRetry &&
        queued.canDiscard,
    'queued',
  );
  final unconfirmed = policy(intent(attempts: 1));
  check(
    unconfirmed.status == FeedRecoveryStatus.unconfirmed &&
        unconfirmed.canRetry &&
        !unconfirmed.canDiscard,
    'uncertain',
  );
  final waiting = policy(intent(attempts: 1, retryAt: now + 1000));
  check(
    waiting.status == FeedRecoveryStatus.deferred &&
        !waiting.canRetry &&
        !waiting.canDiscard,
    'backoff',
  );
  final deadline = policy(intent(attempts: 1, retryAt: now));
  check(deadline.canRetry, 'retry deadline reached');
  for (final row in [
    intent(attempts: 8),
    intent(attempts: 1, review: true),
    intent(attempts: 1, createdAt: now - feedQueueMaxAgeMs - 1),
    intent(attempts: 1, retryAt: now + feedQueueMaxAgeMs + 1),
    intent(createdAt: now + 1),
  ]) {
    final result = policy(row);
    check(
      result.status == FeedRecoveryStatus.review && !result.canRetry,
      'review overrides retry',
    );
  }
  final expiredQueued = policy(intent(createdAt: now - feedQueueMaxAgeMs - 1));
  check(
    expiredQueued.canDiscard && !expiredQueued.canRetry,
    'expired unsent may be removed',
  );
  check(
    !policy(intent(attempts: 1), available: false).canRetry,
    'no retry before reconciliation owner',
  );
  final acknowledged = FeedCreateIntent(
    key: 'intent_aaaaaaaaaaaaaaaaaaaa',
    path: '/api/posts',
    body: '{}',
    createdAt: now - feedQueueMaxAgeMs - 1,
    attempts: 8,
    nextAttemptAt: now + 1000,
    confirmedId: 42,
  );
  final ack = policy(acknowledged);
  check(
    ack.status == FeedRecoveryStatus.acknowledged &&
        ack.canRetry &&
        !ack.canDiscard,
    'acknowledged uses read-only sync, not replay deadlines',
  );
  check(
    !policy(acknowledged, available: false).canRetry,
    'sync requires reconciliation owner',
  );
  stdout.writeln(
    'PASS: queued, uncertain, backoff, expiry, review, discard and reconciliation gate',
  );
}

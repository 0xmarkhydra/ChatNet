import '../../../data/feed_create_queue.dart';

enum FeedRecoveryStatus { queued, unconfirmed, deferred, review, acknowledged }

/// Presentation policy only. The journal remains the final authority for
/// admission, time limits, session identity and exclusive submission.
class FeedRecoveryPolicy {
  const FeedRecoveryPolicy({
    required this.status,
    required this.canRetry,
    required this.canDiscard,
  });

  final FeedRecoveryStatus status;
  final bool canRetry;
  final bool canDiscard;

  factory FeedRecoveryPolicy.forIntent(
    FeedCreateIntent intent, {
    required int now,
    required bool reconciliationAvailable,
  }) {
    if (intent.confirmedId != null) {
      return FeedRecoveryPolicy(
        status: FeedRecoveryStatus.acknowledged,
        canRetry: reconciliationAvailable,
        canDiscard: false,
      );
    }
    final expired =
        now < intent.createdAt || now - intent.createdAt > feedQueueMaxAgeMs;
    final review =
        expired ||
        intent.requiresReview ||
        intent.attempts >= 8 ||
        intent.nextAttemptAt - intent.createdAt > feedQueueMaxAgeMs;
    final deferred = now < intent.nextAttemptAt;
    return FeedRecoveryPolicy(
      status: review
          ? FeedRecoveryStatus.review
          : deferred
          ? FeedRecoveryStatus.deferred
          : intent.attempts == 0
          ? FeedRecoveryStatus.queued
          : FeedRecoveryStatus.unconfirmed,
      canRetry: reconciliationAvailable && !review && !deferred,
      canDiscard: intent.attempts == 0,
    );
  }
}

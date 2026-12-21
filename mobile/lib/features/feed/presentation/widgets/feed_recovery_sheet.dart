import 'dart:async';

import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../data/feed_create_queue.dart';
import '../../../../localization.dart';
import '../../data/feed_recovery_policy.dart';

typedef FeedRecoveryReconcile =
    Future<void> Function(FeedCreateIntent intent, dynamic response);

/// The sheet receives session-scoped actions, never mutable composer data.
/// Retry is intentionally unavailable without a real reconciliation owner.
class FeedRecoveryAccess {
  const FeedRecoveryAccess({
    required this.isCurrent,
    required this.read,
    required this.discard,
    this.recover,
  });

  final bool Function() isCurrent;
  final Future<List<FeedCreateIntent>> Function() read;
  final Future<void> Function(String key) discard;
  final Future<void> Function(String key)? recover;

  static bool available(Api api) =>
      !api.isDemo &&
      api.session != null &&
      api.chatStateStorageKey != null &&
      api.feedCreateIdempotency &&
      api.feedCreatePersistence;

  factory FeedRecoveryAccess.fromApi(
    Api api, {
    FeedRecoveryReconcile? reconcile,
  }) {
    final epoch = api.generation;
    final scope = api.chatStateStorageKey;
    bool isCurrent() =>
        available(api) &&
        api.generation == epoch &&
        api.chatStateStorageKey == scope;
    void requireCurrent() {
      if (!isCurrent()) throw const FeedQueueError('Feed session changed');
    }

    return FeedRecoveryAccess(
      isCurrent: isCurrent,
      read: () async {
        requireCurrent();
        final rows = await api.pendingFeedCreates();
        requireCurrent();
        return rows;
      },
      discard: (key) async {
        requireCurrent();
        await api.discardUnsentFeedCreate(key);
        requireCurrent();
      },
      recover: api.feedCreateReplay && reconcile != null
          ? (key) async {
              requireCurrent();
              await api.recoverFeedCreate(
                key,
                reconcile: (intent, response) async {
                  requireCurrent();
                  await reconcile(intent, response);
                  requireCurrent();
                },
              );
              requireCurrent();
            }
          : null,
    );
  }
}

class FeedRecoveryAction extends StatelessWidget {
  const FeedRecoveryAction({
    super.key,
    required this.api,
    this.reconcile,
    this.style,
  });

  final Api api;
  final FeedRecoveryReconcile? reconcile;
  final ButtonStyle? style;

  @override
  Widget build(BuildContext context) {
    if (!FeedRecoveryAccess.available(api)) return const SizedBox.shrink();
    return IconButton(
      key: const ValueKey('feed-recovery-open'),
      tooltip: tr(context, 'feed.recovery.title'),
      style: style,
      icon: const Icon(Icons.history_rounded, size: SocoTokens.iconMd),
      onPressed: () {
        final access = FeedRecoveryAccess.fromApi(api, reconcile: reconcile);
        if (!access.isCurrent()) return;
        unawaited(
          showModalBottomSheet<void>(
            context: context,
            useSafeArea: true,
            isScrollControlled: true,
            isDismissible: false,
            enableDrag: false,
            showDragHandle: false,
            builder: (context) => FeedRecoverySheet(access: access),
          ),
        );
      },
    );
  }
}

class FeedRecoverySheet extends StatefulWidget {
  const FeedRecoverySheet({super.key, required this.access, this.now = _clock});

  final FeedRecoveryAccess access;
  final int Function() now;

  static int _clock() => DateTime.now().millisecondsSinceEpoch;

  @override
  State<FeedRecoverySheet> createState() => _FeedRecoverySheetState();
}

class _FeedRecoverySheetState extends State<FeedRecoverySheet>
    with WidgetsBindingObserver {
  List<FeedCreateIntent> _rows = const [];
  bool _loading = true;
  String? _busy;
  String? _notice;
  int _revision = 0;
  Timer? _ticker;

  bool get _current => mounted && widget.access.isCurrent();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    // Read storage only. Opening, resuming and time ticks never send requests.
    unawaited(_load());
    _ticker = Timer.periodic(const Duration(seconds: 5), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && _busy == null) {
      unawaited(_load());
    }
  }

  @override
  void dispose() {
    _revision++;
    _ticker?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _load() async {
    if (!_current) return;
    final revision = ++_revision;
    setState(() => _loading = true);
    try {
      final rows = await widget.access.read();
      if (!_current || revision != _revision) return;
      setState(() {
        _rows = List.unmodifiable(rows);
        if (_notice == 'storageUnavailable') _notice = null;
      });
    } catch (_) {
      if (!_current || revision != _revision) return;
      setState(() {
        _rows = const [];
        _notice = 'storageUnavailable';
      });
    } finally {
      if (_current && revision == _revision) {
        setState(() => _loading = false);
      }
    }
  }

  FeedRecoveryPolicy _policy(FeedCreateIntent row) =>
      FeedRecoveryPolicy.forIntent(
        row,
        now: widget.now(),
        reconciliationAvailable: widget.access.recover != null,
      );

  Future<void> _act(FeedCreateIntent row, {required bool discard}) async {
    if (!_current || _busy != null || _loading) return;
    final policy = _policy(row);
    if (discard ? !policy.canDiscard : !policy.canRetry) return;
    if (discard) {
      // Ask first, so the row doesn't show a "sending" progress bar while
      // the user is only being asked to confirm.
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr(context, 'feed.recovery.discard')),
          content: Text(tr(context, 'feed.recovery.discardConfirm')),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr(context, 'common.close')),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr(context, 'feed.recovery.discard')),
            ),
          ],
        ),
      );
      if (!mounted || !_current || confirmed != true) return;
      if (_busy != null || _loading || !_policy(row).canDiscard) return;
    }
    setState(() {
      _busy = row.key;
      _notice = null;
    });
    try {
      if (discard) {
        await widget.access.discard(row.key);
        if (_current) setState(() => _notice = 'discarded');
      } else {
        // Recheck the deadline and session at the actual user action boundary.
        final recover = widget.access.recover;
        if (!_current || recover == null || !_policy(row).canRetry) return;
        await recover(row.key);
        if (_current) setState(() => _notice = 'confirmed');
      }
    } catch (_) {
      if (_current) setState(() => _notice = 'actionFailed');
    } finally {
      if (_current) {
        await _load();
        if (_current) setState(() => _busy = null);
      }
    }
  }

  String _kind(FeedCreateIntent row) => row.path == '/api/stories'
      ? 'feed.recovery.story'
      : row.path == '/api/posts'
      ? 'feed.recovery.post'
      : 'feed.recovery.comment';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final current = widget.access.isCurrent();
    return PopScope(
      canPop: _busy == null || !current,
      child: SafeArea(
        top: false,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(context).height * .80,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 8, 4),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        tr(context, 'feed.recovery.title'),
                        style: theme.textTheme.titleLarge,
                      ),
                    ),
                    IconButton(
                      key: const ValueKey('feed-recovery-refresh'),
                      tooltip: tr(context, 'feed.recovery.refresh'),
                      onPressed: current && !_loading && _busy == null
                          ? () => unawaited(_load())
                          : null,
                      icon: const Icon(Icons.refresh_rounded),
                    ),
                    IconButton(
                      tooltip: tr(context, 'common.close'),
                      onPressed: _busy == null || !current
                          ? () => Navigator.of(context).pop()
                          : null,
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
              ),
              const Divider(height: 1),
              if (current && _loading) const LinearProgressIndicator(),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  padding: const EdgeInsets.all(SocoTokens.space4),
                  children: [
                    if (!current)
                      Text(tr(context, 'feed.recovery.sessionChanged'))
                    else ...[
                      Text(
                        tr(context, 'feed.recovery.hint'),
                        style: theme.textTheme.bodySmall,
                      ),
                      if (widget.access.recover == null)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: Text(
                            tr(context, 'feed.recovery.retryUnavailable'),
                            style: theme.textTheme.bodySmall,
                          ),
                        ),
                      if (_notice != null)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Semantics(
                            liveRegion: true,
                            child: Text(tr(context, 'feed.recovery.$_notice')),
                          ),
                        ),
                      if (!_loading &&
                          _rows.isEmpty &&
                          _notice != 'storageUnavailable')
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 24),
                          child: Center(
                            child: Text(tr(context, 'feed.recovery.empty')),
                          ),
                        ),
                      for (final row in _rows) _tile(context, row),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tile(BuildContext context, FeedCreateIntent row) {
    final theme = Theme.of(context);
    final policy = _policy(row);
    final busy = _busy == row.key;
    final enabled = !_loading && _busy == null;
    return Padding(
      padding: const EdgeInsets.only(top: SocoTokens.space3),
      child: DecoratedBox(
        decoration: BoxDecoration(
          border: Border.all(color: theme.colorScheme.outlineVariant),
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
        ),
        child: Padding(
          padding: const EdgeInsets.all(SocoTokens.space3),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(tr(context, _kind(row)), style: theme.textTheme.titleMedium),
              const SizedBox(height: SocoTokens.space1),
              Text(
                tr(
                  context,
                  busy
                      ? 'feed.recovery.sending'
                      : 'feed.recovery.${policy.status.name}',
                ),
                style: theme.textTheme.bodySmall,
              ),
              if (policy.status == FeedRecoveryStatus.review)
                Text(
                  tr(context, 'feed.recovery.reviewHint'),
                  style: theme.textTheme.bodySmall,
                ),
              if (busy)
                const Padding(
                  padding: EdgeInsets.only(top: 8),
                  child: LinearProgressIndicator(),
                ),
              if (widget.access.recover != null || policy.canDiscard)
                Wrap(
                  spacing: SocoTokens.space2,
                  children: [
                    if (widget.access.recover != null &&
                        policy.status != FeedRecoveryStatus.review)
                      OutlinedButton(
                        key: ValueKey('feed-recovery-retry-${row.key}'),
                        onPressed: enabled && policy.canRetry
                            ? () => unawaited(_act(row, discard: false))
                            : null,
                        child: Text(
                          tr(
                            context,
                            row.confirmedId == null
                                ? 'common.retry'
                                : 'feed.recovery.sync',
                          ),
                        ),
                      ),
                    if (policy.canDiscard)
                      TextButton(
                        key: ValueKey('feed-recovery-discard-${row.key}'),
                        onPressed: enabled
                            ? () => unawaited(_act(row, discard: true))
                            : null,
                        child: Text(tr(context, 'feed.recovery.discard')),
                      ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}

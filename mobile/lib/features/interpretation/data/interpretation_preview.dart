import 'dart:async';

typedef TranslationDraft = ({
  String original,
  String target,
  String translation,
});
typedef _Query = ({String original, String target});

/// Coalesce unstable recognition results. At most one speculative HTTP
/// request runs at once; stale drafts can never replace newer speech.
class InterpretationPreview {
  InterpretationPreview({
    required this.translate,
    required this.onChanged,
    required this.canRequest,
  });
  final Future<String> Function(String original, String target) translate;
  final void Function(TranslationDraft?) onChanged;
  final bool Function() canRequest;
  _Query? _desired, _activeQuery;
  Future<String>? _active;
  TranslationDraft? _cached;
  Timer? _timer;
  DateTime? _lastStart;
  int _epoch = 0, _activeEpoch = -1;

  bool get busy => _active != null;

  void offer(String original, String target) {
    original = original.trim();
    if (original.isEmpty) {
      reset();
      return;
    }
    final next = (original: original, target: target);
    if (_desired == next) return;
    _desired = next;
    final cached = _cached;
    if (cached != null &&
        (cached.target != target || !original.startsWith(cached.original))) {
      _cached = null;
      onChanged(null);
    }
    _schedule();
  }

  void _schedule() {
    if (_active != null || _timer != null || _desired == null) return;
    final elapsed = _lastStart == null
        ? 900
        : DateTime.now().difference(_lastStart!).inMilliseconds;
    final delay = (900 - elapsed).clamp(250, 900).toInt();
    _timer = Timer(Duration(milliseconds: delay), () {
      _timer = null;
      final desired = _desired;
      if (desired == null || _active != null || !canRequest()) return;
      if (_cached?.original == desired.original &&
          _cached?.target == desired.target) {
        return;
      }
      final epoch = _epoch;
      _lastStart = DateTime.now();
      final future = Future.sync(
        () => translate(desired.original, desired.target),
      );
      _active = future;
      _activeQuery = desired;
      _activeEpoch = epoch;
      unawaited(
        future
            .then<void>((text) {
              final current = _desired;
              if (_epoch != epoch ||
                  current == null ||
                  current.target != desired.target ||
                  !current.original.startsWith(desired.original)) {
                return;
              }
              _cached = (
                original: desired.original,
                target: desired.target,
                translation: text,
              );
              onChanged(_cached);
            }, onError: (Object _, StackTrace _) {})
            .whenComplete(() {
              if (!identical(_active, future)) return;
              _active = null;
              _activeQuery = null;
              if (_desired != null &&
                  (_epoch != epoch || _desired != desired)) {
                _schedule();
              }
            }),
      );
    });
  }

  /// Reuse only exactly matching text and target; partial results are never
  /// stored as completed messages. Futures cannot cancel transport here, so
  /// keep the outstanding request accounted for until it settles.
  Future<String>? take(String original, String target) {
    final cached = _cached;
    final active = _active;
    final query = _activeQuery;
    final exact =
        query?.original == original &&
        query?.target == target &&
        _activeEpoch == _epoch;
    reset();
    if (cached?.original == original && cached?.target == target) {
      return Future.value(cached!.translation);
    }
    return exact ? active : null;
  }

  void reset({bool notify = true}) {
    _epoch++;
    _timer?.cancel();
    _timer = null;
    _desired = null;
    _cached = null;
    if (notify) onChanged(null);
  }
}

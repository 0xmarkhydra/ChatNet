import 'dart:async';

import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../../models/story_reply_reference.dart';

typedef StoryReplyPreview = ({
  Map<int, StoryReplyReference> stories,
  bool busy,
  Future<void> Function(int, String?) open,
});

/// One memory-only reference set per authorized conversation timeline.
class StoryReplyPreviewScope extends StatefulWidget {
  const StoryReplyPreviewScope({
    super.key,
    required this.ids,
    required this.enabled,
    required this.scopeKey,
    required this.load,
    required this.onOpen,
    required this.child,
  });

  final List<int> ids;
  final bool enabled;
  final String scopeKey;
  final Future<Map<int, StoryReplyReference>> Function(List<int>) load;
  final Future<void> Function(StoryReplyReference) onOpen;
  final Widget child;

  static StoryReplyPreview? of(BuildContext context) => context
      .dependOnInheritedWidgetOfExactType<_StoryReplyPreviewData>()
      ?.value;

  @override
  State<StoryReplyPreviewScope> createState() => _StoryReplyPreviewScopeState();
}

class _StoryReplyPreviewScopeState extends State<StoryReplyPreviewScope>
    with WidgetsBindingObserver {
  Map<int, StoryReplyReference> stories = {};
  bool busy = false;
  bool opening = false;
  bool foreground = true;
  int revision = 0;
  Timer? refreshTimer;
  Timer? expiryTimer;

  bool get enabled => widget.enabled && foreground && widget.ids.isNotEmpty;

  @override
  void initState() {
    super.initState();
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    foreground = lifecycle == null || lifecycle == AppLifecycleState.resumed;
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh(clear: true));
    refreshTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (enabled && !busy && !opening) unawaited(_refresh());
    });
  }

  @override
  void didUpdateWidget(covariant StoryReplyPreviewScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.scopeKey != widget.scopeKey ||
        !listEquals(oldWidget.ids, widget.ids)) {
      unawaited(_refresh(clear: true));
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    foreground = state == AppLifecycleState.resumed;
    unawaited(_refresh(clear: true));
  }

  void _scheduleExpiry() {
    expiryTimer?.cancel();
    final expiries =
        stories.values.map(storyReplyExpiry).whereType<DateTime>().toList()
          ..sort();
    if (expiries.isEmpty) return;
    expiryTimer = Timer(expiries.first.difference(DateTime.now()), () {
      if (!mounted) return;
      final now = DateTime.now();
      setState(
        () => stories = {
          for (final entry in stories.entries)
            if (activeStoryReplyReference(entry.value, now))
              entry.key: entry.value,
        },
      );
      _scheduleExpiry();
    });
  }

  Future<void> _refresh({bool clear = false}) async {
    final ticket = ++revision;
    if (!enabled) {
      expiryTimer?.cancel();
      if (stories.isNotEmpty || busy) {
        setState(() {
          stories = {};
          busy = false;
        });
      }
      return;
    }
    if (clear) {
      expiryTimer?.cancel();
      setState(() {
        stories = {};
        busy = true;
      });
    }
    try {
      final result = await widget.load(List<int>.of(widget.ids));
      if (!mounted || ticket != revision || !enabled) return;
      setState(() {
        stories = result;
        busy = false;
      });
      _scheduleExpiry();
    } catch (_) {
      if (!mounted || ticket != revision) return;
      setState(() {
        stories = {};
        busy = false;
      });
    }
  }

  Future<void> _open(int id, String? author) async {
    if (!enabled || opening || !widget.ids.contains(id) || author == null) {
      return;
    }
    opening = true;
    final ticket = revision;
    try {
      final fresh = await widget.load([id]);
      if (!mounted || ticket != revision || !enabled) return;
      final story = findStoryReplyReference(fresh, id, author);
      if (story == null) {
        setState(() => stories = {...stories}..remove(id));
        _scheduleExpiry();
        return;
      }
      setState(() => stories = {...stories, id: story});
      _scheduleExpiry();
      await widget.onOpen(story);
    } catch (_) {
      if (mounted && ticket == revision) {
        setState(() => stories = {...stories}..remove(id));
      }
    } finally {
      opening = false;
    }
  }

  @override
  void dispose() {
    revision++;
    refreshTimer?.cancel();
    expiryTimer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => _StoryReplyPreviewData(
    value: (stories: stories, busy: busy, open: _open),
    child: widget.child,
  );
}

class _StoryReplyPreviewData extends InheritedWidget {
  const _StoryReplyPreviewData({required this.value, required super.child});
  final StoryReplyPreview value;
  @override
  bool updateShouldNotify(_StoryReplyPreviewData oldWidget) =>
      oldWidget.value.stories != value.stories ||
      oldWidget.value.busy != value.busy;
}

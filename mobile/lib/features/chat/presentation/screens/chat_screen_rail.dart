part of '../../../../chat_screen.dart';

/// The avatar rail animation and switching between groups.
mixin _ChatRail on _ChatScreenBase {
  @override
  bool railExpandedTarget = true;

  // The picker stays mounted when retracted; header ownership follows the
  // visible pane, not the retained group payload.
  @override
  bool get _showTopicPickerHeader =>
      pickerGroup != null &&
      (!railExpandedTarget || _pendingGroupSwitch != null);

  @override
  Json? _pendingGroupSwitch;

  @override
  int _groupSwitchRevision = 0;

  @override
  void _cancelGroupSwitch() {
    _groupSwitchRevision++;
    _pendingGroupSwitch = null;
  }

  static const _railCurve = Cubic(.22, 1, .36, 1);

  @override
  Future<void> _animateRail(bool expanded) async {
    if (railExpandedTarget != expanded && mounted) {
      setState(() => railExpandedTarget = expanded);
    } else {
      railExpandedTarget = expanded;
    }
    final target = expanded ? 1.0 : 0.0;
    final remaining = (target - railSplitController.value).abs();
    final ms = ((expanded ? 220 : 260) * remaining).round();
    if (ms == 0 || MediaQuery.maybeOf(context)?.disableAnimations == true) {
      railSplitController.value = target;
      return;
    }
    // animateTo starts at the live value, even when reversing midway.
    try {
      await railSplitController
          .animateTo(
            target,
            duration: Duration(milliseconds: ms),
            curve: _railCurve,
          )
          .orCancel;
    } on TickerCanceled {
      /* a newer target owns the controller */
    }
  }

  @override
  void _toggleAvatarSplit() {
    if (pickerGroup == null || active != null) return;
    _cancelGroupSwitch();
    if (!railExpandedTarget) {
      _topicSearchFocus.unfocus();
      setState(() {
        _topicSearchOpen = false;
        channelSearchController.clear();
      });
    }
    unawaited(_animateRail(!railExpandedTarget));
  }

  /// The picker shares one animated seam with the avatar dock, matching PWA.
  /// Keep both rails mounted and retain their scroll state while it moves.
  @override
  Future<void> _prefetchSwitchChannels(Json room) async {
    try {
      await _requestChannels(room['id'], warm: true);
    } catch (_) {
      /* foreground load handles errors */
    }
  }
}

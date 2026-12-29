import 'dart:math' as math;

/// Shared mobile scroll chrome: the page header hides after meaningful
/// downward content travel and comes back only when the page is scrolled
/// back to its top (or [reveal] is called, as by the back-to-top arrow).
/// Scrolling up in the middle of a page keeps the header away.
class MobileScrollChrome {
  bool hidden = false;
  double _distance = 0;
  int _lastDirection = 0;
  double? _lastRange;
  double? _lastTop;
  String? _lastSource;

  void resetMomentum() {
    _distance = 0;
    _lastDirection = 0;
  }

  void reset() {
    hidden = false;
    _lastRange = null;
    _lastTop = null;
    _lastSource = null;
    resetMomentum();
  }

  bool reveal() {
    if (!hidden) return false;
    hidden = false;
    resetMomentum();
    return true;
  }

  /// Returns true only if the header/footer visibility actually changed.
  ///
  /// [isUserDrag] distinguishes direct touch movement from post-fling bounce.
  /// [isChat] prevents inert nested scrollables or end-of-list rubber banding
  /// from unexpectedly showing bars after the Chat list was collapsed.
  /// [isDirectWheel] confirms an actual wheel signal, not a layout update.
  /// [hideOffset] overrides the adaptive hide threshold for a specific page.
  bool update({
    required double offset,
    required double scrollRange,
    required double delta,
    bool isUserDrag = false,
    bool isDirectWheel = false,
    bool isChat = false,
    double? hideOffset,
    String source = 'page',
  }) {
    // In Chat, the avatar rail and channel list are independent scrollports.
    // Mixing their offsets and ranges causes phantom hide/reveal transitions.
    if (_lastSource != source) {
      _lastSource = source;
      _lastRange = null;
      _lastTop = null;
      resetMomentum();
    }
    final wasHidden = hidden;
    final range = math.max(0.0, scrollRange);
    final top = offset.clamp(0.0, range).toDouble();
    final previousRange = _lastRange;
    final previousTop = _lastTop;
    _lastRange = range;
    _lastTop = top;

    // Back at the top of a real page: the header returns, whatever the last
    // step was. A slow drift onto the top ends with sub-pixel steps, and a
    // feed of mixed-height posts changes its range on the way; neither may
    // leave the header away at the top.
    if (hidden && range > 2 && top <= 1 && delta <= 0) {
      reveal();
      return true;
    }

    if (range <= 2) {
      // A viewport resize or an unrelated short list cannot undo a hide.
      // Only a deliberate reverse drag can recover the chrome at an edge.
      if (isUserDrag && delta < -6) reveal();
      return wasHidden != hidden;
    }

    // Header animation changes the viewport extent. Discard synthetic
    // ballistic/programmatic corrections, but never swallow an intentional
    // finger swipe just because the preceding gesture toggled the chrome.
    if (!isDirectWheel &&
        previousRange != null &&
        (range - previousRange).abs() > 0.5) {
      resetMomentum();
      if (!isUserDrag) return false;
    }

    if (hidden &&
        !isUserDrag &&
        !isDirectWheel &&
        previousTop != null &&
        top >= range - 12 &&
        previousTop >= previousRange! - 12) {
      resetMomentum();
      return false;
    }

    if (delta.abs() < 1) return false;
    final direction = delta > 0 ? 1 : -1;

    // Never interpret ballistic bounce on Chat as a reverse gesture, unless
    // the fling has carried the list all the way back to its top.
    if (isChat && hidden && direction < 0 && !isUserDrag && top > 1) {
      resetMomentum();
      return false;
    }

    _distance = _lastDirection == direction
        ? _distance + math.min(delta.abs(), 60)
        : math.min(delta.abs(), 60);
    _lastDirection = direction;
    final hideAfter = hideOffset ?? math.min(90.0, math.max(20.0, range * .3));
    if (!hidden && direction > 0 && top > hideAfter && _distance >= 20) {
      hidden = true;
      resetMomentum();
    } else if (hidden && direction < 0 && top <= 1) {
      // Only the top of the page brings the header back.
      reveal();
    }
    return hidden != wasHidden;
  }
}

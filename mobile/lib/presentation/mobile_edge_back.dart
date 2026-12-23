import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/scheduler.dart' show TickerCanceled;
import 'package:flutter/widgets.dart';

import '../core/widgets/sky_scene.dart';

/// Interactive back navigation, started at the left edge of an inline chat.
/// The previous pane stays mounted, preserving its list and scroll position.
class MobileSwipeBack extends StatefulWidget {
  const MobileSwipeBack({
    super.key,
    required this.onBack,
    required this.background,
    required this.conversationKey,
    this.conversation,
  });

  final VoidCallback onBack;
  final Widget background;
  final Key? conversationKey;
  final Widget? conversation;

  /// Wider than the Android system gesture inset, narrower than a bubble's left.
  static const edge = 48.0;

  @override
  State<MobileSwipeBack> createState() => _MobileSwipeBackState();
}

class _MobileSwipeBackState extends State<MobileSwipeBack>
    with SingleTickerProviderStateMixin {
  late final AnimationController _progress = AnimationController(vsync: this);
  bool? _rightward;
  bool _settling = false;
  bool _pointerCancelled = false;
  int _revision = 0;

  @override
  void didUpdateWidget(covariant MobileSwipeBack oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.conversationKey != widget.conversationKey) {
      _revision++;
      _settling = false;
      _rightward = null;
      _progress.reset();
    }
  }

  void _start(DragStartDetails details) {
    if (_settling) return;
    _rightward = null;
    _pointerCancelled = false;
    _progress.stop();
  }

  void _update(DragUpdateDetails details, double width) {
    if (_settling || width <= 0 || details.delta.dx == 0) return;
    _rightward ??= details.delta.dx > 0;
    if (_rightward != true) return;
    _progress.value = (_progress.value + details.delta.dx / width)
        .clamp(0.0, 1.0)
        .toDouble();
  }

  void _end(DragEndDetails details, double width) {
    if (_settling) return;
    // A cancelled pointer also reports onEnd; the Listener below flags it
    // right after, so decide on the next microtask.
    scheduleMicrotask(() {
      if (!mounted) return;
      if (_pointerCancelled) {
        _settle(false);
      } else {
        _decide(details, width);
      }
    });
  }

  void _decide(DragEndDetails details, double width) {
    if (_settling) return;
    final velocity = details.primaryVelocity ?? 0;
    final distance = _progress.value * width;
    final commit =
        _rightward == true &&
        velocity >= -350 &&
        (_progress.value >= .35 || (distance >= 48 && velocity >= 650));
    _settle(commit);
  }

  Future<void> _settle(bool commit) async {
    if (_settling || widget.conversation == null) return;
    _rightward = null;
    final revision = ++_revision;
    final target = commit ? 1.0 : 0.0;
    if (_progress.value == target && !commit) return;
    setState(() => _settling = true);
    try {
      await _progress
          .animateTo(
            target,
            duration: MediaQuery.of(context).disableAnimations
                ? Duration.zero
                : const Duration(milliseconds: 200),
            curve: Curves.easeOutCubic,
          )
          .orCancel;
    } on TickerCanceled {
      return;
    }
    if (!mounted || revision != _revision) return;
    if (commit) {
      // The owner removes the foreground and resets this controller on the
      // same widget update, so the outgoing chat never flashes back.
      widget.onBack();
    } else {
      setState(() => _settling = false);
    }
  }

  @override
  void dispose() {
    _progress.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final foreground = widget.conversation;
    final hasConversation = foreground != null;
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        return AnimatedBuilder(
          animation: _progress,
          builder: (context, _) {
            final progress = hasConversation ? _progress.value : 0.0;
            return ClipRect(
              // The inbox scene continues behind the status bar.
              clipper: SkySlotClipper(
                hasConversation ? 0 : skyTopInset(context),
              ),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Offstage(
                    offstage: hasConversation && progress == 0,
                    child: IgnorePointer(
                      ignoring: hasConversation,
                      child: ExcludeSemantics(
                        excluding: hasConversation,
                        child: ExcludeFocus(
                          excluding: hasConversation,
                          child: widget.background,
                        ),
                      ),
                    ),
                  ),
                  if (foreground != null)
                    Transform.translate(
                      offset: Offset(progress * width, 0),
                      child: IgnorePointer(
                        key: const ValueKey('mobile-swipe-back-panel'),
                        ignoring: _settling,
                        child: Listener(
                          onPointerCancel: (_) => _pointerCancelled = true,
                          child: RawGestureDetector(
                            behavior: HitTestBehavior.opaque,
                            gestures: {
                              _EdgeDragRecognizer:
                                  GestureRecognizerFactoryWithHandlers<
                                    _EdgeDragRecognizer
                                  >(
                                    () => _EdgeDragRecognizer(debugOwner: this),
                                    (recognizer) => recognizer
                                      ..dragStartBehavior =
                                          DragStartBehavior.down
                                      ..gestureSettings =
                                          MediaQuery.maybeGestureSettingsOf(
                                            context,
                                          )
                                      ..onStart = _start
                                      ..onUpdate = ((details) =>
                                          _update(details, width))
                                      ..onEnd = ((details) =>
                                          _end(details, width))
                                      ..onCancel = (() => _settle(false)),
                                  ),
                            },
                            child: foreground,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        );
      },
    );
  }
}

class _EdgeDragRecognizer extends HorizontalDragGestureRecognizer {
  _EdgeDragRecognizer({super.debugOwner})
    : super(supportedDevices: const {PointerDeviceKind.touch});

  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.localPosition.dx <= MobileSwipeBack.edge &&
      super.isPointerAllowed(event);
}

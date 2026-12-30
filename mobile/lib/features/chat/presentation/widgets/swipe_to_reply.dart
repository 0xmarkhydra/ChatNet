import 'dart:async';

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../presentation/mobile_edge_back.dart';
import '../../../../core/theme/sovo_colors.dart';

/// Drag a message to the left to reply. Rightward drags are never claimed, so
/// the conversation's swipe-back keeps them.
class SwipeToReply extends StatefulWidget {
  const SwipeToReply({
    super.key,
    required this.child,
    required this.onReply,
    required this.label,
  });

  final Widget child;
  final VoidCallback? onReply;
  final String label;

  @override
  State<SwipeToReply> createState() => _SwipeToReplyState();
}

class _SwipeToReplyState extends State<SwipeToReply> {
  static const _trigger = 56.0;
  static const _limit = 72.0;

  double _distance = 0;
  bool _dragging = false;

  @override
  void didUpdateWidget(SwipeToReply oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Removing the recognizer mid-drag fires neither onEnd nor onCancel.
    if (widget.onReply == null) {
      _distance = 0;
      _dragging = false;
    }
  }

  void _drag(double dx) {
    final wasArmed = _distance >= _trigger;
    setState(() => _distance += dx);
    final armed = _distance >= _trigger;
    // One tap of the motor each time the drag crosses the reply point, so
    // the user feels when letting go will reply.
    if (armed != wasArmed) {
      unawaited(
        armed ? HapticFeedback.mediumImpact() : HapticFeedback.selectionClick(),
      );
    }
  }

  void _finish(bool commit) {
    final reply = commit && _distance >= _trigger;
    setState(() {
      _distance = 0;
      _dragging = false;
    });
    if (reply) widget.onReply?.call();
  }

  @override
  Widget build(BuildContext context) {
    final offset = _distance.clamp(0.0, _limit);
    return Semantics(
      customSemanticsActions: widget.onReply == null
          ? null
          : {CustomSemanticsAction(label: widget.label): widget.onReply!},
      child: RawGestureDetector(
        behavior: HitTestBehavior.translucent,
        gestures: {
          if (widget.onReply != null)
            _ReplyDragRecognizer:
                GestureRecognizerFactoryWithHandlers<_ReplyDragRecognizer>(
                  () => _ReplyDragRecognizer(debugOwner: this),
                  (recognizer) => recognizer
                    ..dragStartBehavior = DragStartBehavior.down
                    // Match the swipe-back detector, or it wins on real devices.
                    ..gestureSettings = MediaQuery.maybeGestureSettingsOf(
                      context,
                    )
                    ..onStart = ((_) => setState(() => _dragging = true))
                    ..onUpdate = ((details) => _drag(details.delta.dx))
                    ..onEnd = ((_) => _finish(true))
                    ..onCancel = (() => _finish(false)),
                ),
        },
        child: Stack(
          children: [
            if (offset > 0)
              Positioned.fill(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: Opacity(
                    opacity: (offset / _trigger).clamp(0.0, 1.0),
                    // The arrow grows a little once letting go will reply.
                    child: AnimatedScale(
                      key: const ValueKey('swipe-reply-icon'),
                      scale: offset >= _trigger ? 1.25 : 1,
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : SocoTokens.motionFast,
                      curve: Curves.easeOutBack,
                      child: AppIcon(
                        LucideIcons.reply,
                        color: context.sovo.accent,
                      ),
                    ),
                  ),
                ),
              ),
            AnimatedContainer(
              duration: _dragging || MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 120),
              transform: Matrix4.translationValues(offset, 0, 0),
              child: widget.child,
            ),
          ],
        ),
      ),
    );
  }
}

class _ReplyDragRecognizer extends HorizontalDragGestureRecognizer {
  _ReplyDragRecognizer({super.debugOwner})
    : super(supportedDevices: const {PointerDeviceKind.touch});

  // The left edge belongs to swipe-back.
  @override
  bool isPointerAllowed(PointerEvent event) =>
      event.position.dx > MobileSwipeBack.edge && super.isPointerAllowed(event);

  @override
  bool hasSufficientGlobalDistanceToAccept(
    PointerDeviceKind pointerDeviceKind,
    double? deviceTouchSlop,
  ) =>
      globalDistanceMoved > 0 &&
      super.hasSufficientGlobalDistanceToAccept(
        pointerDeviceKind,
        deviceTouchSlop,
      );
}

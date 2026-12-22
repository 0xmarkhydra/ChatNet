import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/soco_dark_theme.dart';
import '../../../../core/theme/soco_motion_preference.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

/// CH-02b / CH-02c: asymmetric corner radii for clustered message bubbles.
/// Joined inner edges tighten from 18px to 6px so clusters read as one thought.
BorderRadius clusterBubbleRadius({
  required bool mine,
  required bool joinsPrevious,
  required bool joinsNext,
}) {
  const outer = Radius.circular(18);
  const inner = Radius.circular(6);
  if (mine) {
    return BorderRadius.only(
      topLeft: outer,
      bottomLeft: outer,
      topRight: joinsPrevious ? inner : outer,
      bottomRight: joinsNext ? inner : outer,
    );
  }
  return BorderRadius.only(
    topRight: outer,
    bottomRight: outer,
    topLeft: joinsPrevious ? inner : outer,
    bottomLeft: joinsNext ? inner : outer,
  );
}

/// CH-02e: drag a message right to trigger reply, with smooth spring-back.
class SwipeToReplyWrapper extends StatefulWidget {
  const SwipeToReplyWrapper({
    super.key,
    required this.child,
    required this.onReply,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback onReply;
  final bool enabled;

  @override
  State<SwipeToReplyWrapper> createState() => _SwipeToReplyWrapperState();
}

class _SwipeToReplyWrapperState extends State<SwipeToReplyWrapper> {
  static const _threshold = 56.0;
  static const _maxDrag = 84.0;
  double _dx = 0;

  void _reset() {
    if (_dx != 0) setState(() => _dx = 0);
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    final colors = Theme.of(context).colorScheme;
    final progress = (_dx / _threshold).clamp(0.0, 1.0);
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragUpdate: (details) {
        if (details.delta.dx > 0 || _dx > 0) {
          setState(() => _dx = (_dx + details.delta.dx).clamp(0.0, _maxDrag));
        }
      },
      onHorizontalDragEnd: (_) {
        if (_dx >= _threshold) widget.onReply();
        _reset();
      },
      onHorizontalDragCancel: _reset,
      child: Stack(
        alignment: Alignment.centerLeft,
        children: [
          if (_dx > 4)
            Opacity(
              opacity: progress,
              child: Transform.scale(
                scale: 0.75 + 0.25 * progress,
                child: Container(
                  width: 34,
                  height: 34,
                  margin: const EdgeInsets.only(left: 4),
                  decoration: BoxDecoration(
                    color: colors.surfaceContainer,
                    shape: BoxShape.circle,
                  ),
                  child: Center(
                    child: AppIcon(
                      LucideIcons.reply,
                      size: 16,
                      color: colors.primary,
                    ),
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: _dx == 0
                ? (MediaQuery.disableAnimationsOf(context)
                      ? Duration.zero
                      : SocoTokens.motionFast)
                : Duration.zero,
            curve: Curves.easeOutCubic,
            transform: Matrix4.translationValues(_dx, 0, 0),
            child: widget.child,
          ),
        ],
      ),
    );
  }
}

/// CH-04a / CH-04c: double-tap a message to trigger a heart reaction + burst.
class DoubleTapHeartBurst extends StatefulWidget {
  const DoubleTapHeartBurst({
    super.key,
    required this.child,
    required this.onDoubleTap,
    this.enabled = true,
  });

  final Widget child;
  final VoidCallback onDoubleTap;
  final bool enabled;

  @override
  State<DoubleTapHeartBurst> createState() => _DoubleTapHeartBurstState();
}

class _DoubleTapHeartBurstState extends State<DoubleTapHeartBurst>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 520),
  );
  bool _show = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _trigger() {
    widget.onDoubleTap();
    if (MediaQuery.disableAnimationsOf(context) ||
        (SocoMotionScope.maybeOf(context)?.value ?? false)) {
      return;
    }
    setState(() => _show = true);
    _controller.forward(from: 0).whenComplete(() {
      if (mounted) setState(() => _show = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onDoubleTap: _trigger,
      child: Stack(
        alignment: Alignment.center,
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (_show)
            IgnorePointer(
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) {
                  final t = _controller.value;
                  final scale = t < 0.35
                      ? 0.4 + (t / 0.35) * 0.85
                      : 1.25 - ((t - 0.35) / 0.65) * 0.35;
                  final opacity = t < 0.7 ? 1.0 : (1.0 - (t - 0.7) / 0.3);
                  return Transform.translate(
                    offset: Offset(0, -24 * t),
                    child: Transform.scale(
                      scale: scale,
                      child: Opacity(
                        opacity: opacity.clamp(0.0, 1.0),
                        child: const AppIcon(
                          LucideIcons.heart,
                          size: 32,
                          color: SocoTokens.reactionLike,
                        ),
                      ),
                    ),
                  );
                },
              ),
            ),
        ],
      ),
    );
  }
}

/// CH-05a / CH-05c: live 3-dot typing indicator pill; honors Reduce Motion.
class SocoTypingIndicator extends StatefulWidget {
  const SocoTypingIndicator({super.key, required this.names});

  final List<String> names;

  @override
  State<SocoTypingIndicator> createState() => _SocoTypingIndicatorState();
}

class _SocoTypingIndicatorState extends State<SocoTypingIndicator>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  );

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        (SocoMotionScope.maybeOf(context)?.value ?? false);
    if (reduced) {
      _controller.stop();
      _controller.value = 0.5;
    } else if (!_controller.isAnimating) {
      _controller.repeat();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.names.isEmpty) return const SizedBox.shrink();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    final reduced =
        MediaQuery.disableAnimationsOf(context) ||
        (SocoMotionScope.maybeOf(context)?.value ?? false);
    final accent = dark ? SocoDarkColors.accentText : colors.primary;
    final label = widget.names.length == 1
        ? tr(
            context,
            'chat.typingSingle',
          ).replaceAll('{name}', widget.names.first)
        : tr(
            context,
            'chat.typingMultiple',
          ).replaceAll('{count}', '${widget.names.length}');
    return Semantics(
      liveRegion: true,
      label: label,
      child: Padding(
        key: const ValueKey('chat-typing-indicator'),
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 6),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(SocoTokens.radiusFull),
                border: Border.all(
                  color: accent.withValues(alpha: dark ? 0.5 : 0.35),
                ),
              ),
              child: AnimatedBuilder(
                animation: _controller,
                builder: (context, _) => Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    for (var i = 0; i < 3; i++) ...[
                      if (i > 0) const SizedBox(width: 5),
                      _dot(i, accent, reduced: reduced),
                    ],
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: SocoTokens.caption,
                  color: accent,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _dot(int index, Color color, {required bool reduced}) {
    final phase = (_controller.value * 2 * math.pi) - (index * 0.9);
    final wave = (math.sin(phase) + 1) / 2;
    final alpha = (0.35 + wave * 0.65).clamp(0.35, 1.0);
    final dy = reduced ? 0.0 : -wave * 3.5;
    return Transform.translate(
      offset: Offset(0, dy),
      child: Container(
        width: 7,
        height: 7,
        decoration: BoxDecoration(
          color: color.withValues(alpha: alpha),
          shape: BoxShape.circle,
        ),
      ),
    );
  }
}

/// CH-03e: bottom action bar displayed while multi-selecting messages.
class MultiSelectActionBar extends StatelessWidget {
  const MultiSelectActionBar({
    super.key,
    required this.count,
    required this.onCancel,
    required this.onCopy,
    required this.onForward,
    required this.onDelete,
  });

  final int count;
  final VoidCallback onCancel;
  final VoidCallback? onCopy;
  final VoidCallback? onForward;
  final VoidCallback? onDelete;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Material(
      key: const ValueKey('chat-multi-select-bar'),
      color: colors.surface,
      child: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: SocoTokens.space2,
          vertical: SocoTokens.space1,
        ),
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        child: SafeArea(
          top: false,
          child: Row(
            children: [
              IconButton(
                tooltip: tr(context, 'common.cancel'),
                onPressed: onCancel,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(SocoTokens.touch),
                ),
                icon: const AppIcon(LucideIcons.x, size: 18),
              ),
              Expanded(
                child: Text(
                  tr(
                    context,
                    'chat.selectedCount',
                  ).replaceAll('{count}', '$count'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: SocoTokens.label,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              IconButton(
                tooltip: tr(context, 'chat.multiCopy'),
                onPressed: count == 0 ? null : onCopy,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(SocoTokens.touch),
                ),
                icon: const AppIcon(LucideIcons.copy, size: 18),
              ),
              IconButton(
                tooltip: tr(context, 'chat.multiForward'),
                onPressed: count == 0 ? null : onForward,
                style: IconButton.styleFrom(
                  minimumSize: const Size.square(SocoTokens.touch),
                ),
                icon: const AppIcon(LucideIcons.forward, size: 18),
              ),
              IconButton(
                tooltip: tr(context, 'chat.multiDelete'),
                onPressed: count == 0 ? null : onDelete,
                style: IconButton.styleFrom(
                  foregroundColor: colors.error,
                  minimumSize: const Size.square(SocoTokens.touch),
                ),
                icon: const AppIcon(LucideIcons.trash2, size: 18),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

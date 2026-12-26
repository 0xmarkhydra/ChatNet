import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/soco_motion_preference.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

/// CH-02b / CH-02c: asymmetric corner radii for clustered message bubbles.
/// Joined inner edges tighten from 18px to 6px so clusters read as one thought.
/// A message on its own points down at its sender with the same 6px corner.
BorderRadius clusterBubbleRadius({
  required bool mine,
  required bool joinsPrevious,
  required bool joinsNext,
}) {
  const outer = Radius.circular(18);
  const inner = Radius.circular(6);
  final tail = joinsNext || !joinsPrevious;
  if (mine) {
    return BorderRadius.only(
      topLeft: outer,
      bottomLeft: outer,
      topRight: joinsPrevious ? inner : outer,
      bottomRight: tail ? inner : outer,
    );
  }
  return BorderRadius.only(
    topRight: outer,
    bottomRight: outer,
    topLeft: joinsPrevious ? inner : outer,
    bottomLeft: tail ? inner : outer,
  );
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
  // Created up front: a lazy controller first touched in dispose() would
  // build a ticker on a deactivated element and throw.
  late final AnimationController _controller;
  bool _show = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 520),
    );
  }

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
    _syncMotion();
  }

  @override
  void didUpdateWidget(SocoTypingIndicator oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncMotion();
  }

  /// The dots move only while someone is typing.
  void _syncMotion() {
    final still =
        widget.names.isEmpty ||
        MediaQuery.disableAnimationsOf(context) ||
        (SocoMotionScope.maybeOf(context)?.value ?? false);
    if (still) {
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
    final accent = dark ? context.sovo.accent : colors.primary;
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
    required this.onRecall,
  });

  final int count;
  final VoidCallback onCancel;
  final VoidCallback? onCopy;
  final VoidCallback? onForward;

  /// Null when the selection has messages from other people.
  final VoidCallback? onRecall;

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
              for (final (key, icon, action) in [
                ('chat.multiForward', LucideIcons.forward, onForward),
                ('chat.multiCopy', LucideIcons.copy, onCopy),
                ('chat.actions.recall', LucideIcons.undo2, onRecall),
              ])
                Tooltip(
                  message: tr(context, key),
                  child: TextButton(
                    onPressed: count == 0 ? null : action,
                    style: TextButton.styleFrom(
                      foregroundColor: action == onRecall
                          ? colors.error
                          : context.sovo.accent,
                      minimumSize: const Size(60, SocoTokens.touch),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 6,
                      ),
                      textStyle: const TextStyle(
                        fontFamily: 'Be Vietnam Pro',
                        fontSize: SocoTokens.caption,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppIcon(icon, size: SocoTokens.iconMd),
                        const SizedBox(height: 2),
                        Text(tr(context, key)),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

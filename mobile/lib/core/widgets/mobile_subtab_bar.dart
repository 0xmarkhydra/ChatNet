import 'package:flutter/material.dart';

import '../theme/soco_tokens.dart';
import '../theme/sovo_colors.dart';

/// Inbox-style tabs shared by compact primary screens.
class MobileSubtabBar extends StatefulWidget {
  const MobileSubtabBar({
    super.key,
    required this.labels,
    required this.tabKeys,
    required this.selectedIndex,
    required this.onSelected,
    this.badges = const {},
    this.longPressActions = const {},
    this.scrollKey,
  }) : assert(labels.length == tabKeys.length);

  static const _touchHeight = 44.0;
  static const _verticalInset = 1.0;
  static const height = _touchHeight + 2 * _verticalInset;
  final List<String> labels;
  final List<Key> tabKeys;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Map<int, Widget> badges;
  final Map<int, VoidCallback> longPressActions;
  final Key? scrollKey;

  /// Match the inbox swipe threshold; a slow drag or a boundary swipe is a no-op.
  static void selectAdjacent({
    required int index,
    required int count,
    required double velocity,
    required ValueChanged<int> onSelected,
  }) {
    if (index < 0 || velocity.abs() < 350) return;
    final next = index + (velocity < 0 ? 1 : -1);
    if (next >= 0 && next < count) onSelected(next);
  }

  @override
  State<MobileSubtabBar> createState() => _MobileSubtabBarState();
}

class _MobileSubtabBarState extends State<MobileSubtabBar> {
  final _anchors = <Key, GlobalKey>{};

  @override
  void initState() {
    super.initState();
    if (widget.selectedIndex > 0) {
      _revealSelection(ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
    }
  }

  @override
  void didUpdateWidget(covariant MobileSubtabBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    final oldIndex = oldWidget.selectedIndex;
    final nextIndex = widget.selectedIndex;
    if (oldIndex != nextIndex) {
      _revealSelection(
        nextIndex > oldIndex
            ? ScrollPositionAlignmentPolicy.keepVisibleAtEnd
            : ScrollPositionAlignmentPolicy.keepVisibleAtStart,
      );
    }
  }

  void _revealSelection(ScrollPositionAlignmentPolicy policy) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted ||
          widget.selectedIndex < 0 ||
          widget.selectedIndex >= widget.tabKeys.length) {
        return;
      }
      final target =
          _anchors[widget.tabKeys[widget.selectedIndex]]?.currentContext;
      if (target == null) return;
      // Keep the enclosing vertical page at its current offset.
      final box = target.findRenderObject();
      if (box == null || !box.attached) return;
      Scrollable.of(target, axis: Axis.horizontal).position.ensureVisible(
        box,
        alignmentPolicy: policy,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 180),
        curve: Curves.easeOutCubic,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.sovo;
    final primary = Theme.of(context).colorScheme.primary;
    _anchors.removeWhere((key, _) => !widget.tabKeys.contains(key));
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: MobileSubtabBar._verticalInset,
      ),
      child: SizedBox(
        height: MobileSubtabBar._touchHeight,
        width: double.infinity,
        child: SingleChildScrollView(
          key: widget.scrollKey,
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < widget.labels.length; i++)
                Semantics(
                  key: _anchors.putIfAbsent(widget.tabKeys[i], GlobalKey.new),
                  selected: i == widget.selectedIndex,
                  button: true,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => widget.onSelected(i),
                    onLongPress: widget.longPressActions[i],
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 4,
                      ),
                      child: AnimatedContainer(
                        key: widget.tabKeys[i],
                        duration: duration,
                        curve: Curves.easeOutCubic,
                        alignment: Alignment.center,
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                        decoration: BoxDecoration(
                          color: i == widget.selectedIndex
                              ? primary
                              : colors.surface,
                          border: Border.all(
                            color: i == widget.selectedIndex
                                ? primary
                                : colors.line,
                          ),
                          borderRadius: BorderRadius.circular(18),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              widget.labels[i],
                              style: TextStyle(
                                fontSize: SocoTokens.label,
                                color: i == widget.selectedIndex
                                    ? Colors.white
                                    : colors.text,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (widget.badges[i] != null) ...[
                              const SizedBox(width: 5),
                              SizedBox(height: 18, child: widget.badges[i]!),
                            ],
                          ],
                        ),
                      ),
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

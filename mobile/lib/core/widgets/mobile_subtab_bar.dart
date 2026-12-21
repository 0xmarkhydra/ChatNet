import 'package:flutter/material.dart';

import '../theme/soco_tokens.dart';
import '../theme/sovo_colors.dart';

/// A compact, independently scrollable filter strip shared by the mobile
/// inbox, contacts directory and Explore. It is placed outside the body scroll.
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
    _revealSelection(ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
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
      Scrollable.ensureVisible(
        target,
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
    _anchors.removeWhere((key, _) => !widget.tabKeys.contains(key));
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final c = context.sovo;
    // Filter chips: 34 tall; selected = primarySoft, others = line outline.
    return SizedBox(
      height: 46,
      width: double.infinity,
      child: SingleChildScrollView(
        key: widget.scrollKey,
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(
          horizontal: SocoTokens.space4,
          vertical: 6,
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (var i = 0; i < widget.labels.length; i++) ...[
              if (i > 0) const SizedBox(width: SocoTokens.space2),
              Semantics(
                key: _anchors.putIfAbsent(widget.tabKeys[i], GlobalKey.new),
                selected: i == widget.selectedIndex,
                button: true,
                child: InkWell(
                  key: widget.tabKeys[i],
                  borderRadius: BorderRadius.circular(17),
                  onTap: () => widget.onSelected(i),
                  onLongPress: widget.longPressActions[i],
                  child: AnimatedContainer(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: SocoTokens.space3,
                    ),
                    decoration: BoxDecoration(
                      color: i == widget.selectedIndex
                          ? c.primarySoft
                          : Colors.transparent,
                      border: Border.all(
                        color: i == widget.selectedIndex
                            ? c.primarySoft
                            : c.line,
                      ),
                      borderRadius: BorderRadius.circular(17),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          widget.labels[i],
                          style: TextStyle(
                            fontSize: 14,
                            color: i == widget.selectedIndex
                                ? c.onPrimarySoft
                                : c.text2,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (widget.badges[i] != null) ...[
                          const SizedBox(width: 6),
                          SizedBox(height: 18, child: widget.badges[i]!),
                        ],
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

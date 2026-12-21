import 'package:flutter/material.dart';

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
    this.useDarkPalette = false,
  }) : assert(labels.length == tabKeys.length);

  final List<String> labels;
  final List<Key> tabKeys;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final Map<int, Widget> badges;
  final Map<int, VoidCallback> longPressActions;
  final Key? scrollKey;

  /// Opt in only where the surrounding screen uses the native dark palette.
  final bool useDarkPalette;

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
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = widget.useDarkPalette && theme.brightness == Brightness.dark;
    final background = dark ? scheme.surface : Colors.white;
    final line = dark ? scheme.outlineVariant : const Color(0xFFF0F1F3);
    final selectedFill = dark
        ? scheme.surfaceContainerHigh
        : const Color(0xFFE8F0F7);
    final selectedInk = dark ? scheme.secondary : const Color(0xFF397FB8);
    final ink = dark ? scheme.onSurfaceVariant : const Color(0xFF74787D);
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      child: Container(
        height: 38,
        width: double.infinity,
        decoration: BoxDecoration(
          color: background,
          borderRadius: BorderRadius.circular(19),
          border: Border.all(color: line),
          boxShadow: const [
            BoxShadow(
              color: Color(0x14000000),
              blurRadius: 3,
              offset: Offset(0, 1),
            ),
          ],
        ),
        padding: const EdgeInsets.all(3),
        clipBehavior: Clip.antiAlias,
        child: SingleChildScrollView(
          key: widget.scrollKey,
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var i = 0; i < widget.labels.length; i++)
                Semantics(
                  key: _anchors.putIfAbsent(widget.tabKeys[i], GlobalKey.new),
                  selected: i == widget.selectedIndex,
                  button: true,
                  child: InkWell(
                    key: widget.tabKeys[i],
                    borderRadius: BorderRadius.circular(15),
                    onTap: () => widget.onSelected(i),
                    onLongPress: widget.longPressActions[i],
                    child: AnimatedContainer(
                      duration: duration,
                      curve: Curves.easeOutCubic,
                      alignment: Alignment.center,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      decoration: BoxDecoration(
                        color: i == widget.selectedIndex
                            ? selectedFill
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(15),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            widget.labels[i],
                            style: TextStyle(
                              fontSize: 14,
                              color: i == widget.selectedIndex
                                  ? selectedInk
                                  : ink,
                              fontWeight: i == widget.selectedIndex
                                  ? FontWeight.w700
                                  : FontWeight.w600,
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
            ],
          ),
        ),
      ),
    );
  }
}

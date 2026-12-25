import 'package:flutter/material.dart';

import '../../localization.dart';
import '../theme/soco_tokens.dart';
import '../theme/sovo_colors.dart';
import 'app_icon.dart';

/// Inbox-style tabs shared by compact primary screens.
///
/// An arrow at the trailing edge folds the row down to the selected filter
/// and opens it again. The row keeps its height either way, so screens that
/// reserve [height] for it never jump. Each screen remembers its own choice
/// for the rest of the session.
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

  /// Folded rows, by screen, for this session.
  static final _folded = <Object, bool>{};

  /// Opens every row again. For tests.
  @visibleForTesting
  static void resetFolding() => _folded.clear();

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

  /// Screens pass a key for their row; the chat folders use their first tab.
  Object get _screen =>
      widget.key ?? (widget.tabKeys.isEmpty ? widget : widget.tabKeys.first);

  bool get _folded => MobileSubtabBar._folded[_screen] ?? false;

  /// Only rows with a real choice can fold.
  bool get _canFold => widget.labels.length > 1;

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

  void _toggle() {
    setState(() => MobileSubtabBar._folded[_screen] = !_folded);
    if (!_folded) {
      _revealSelection(ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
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

  Widget _chip(BuildContext context, int i, Duration duration) {
    final colors = context.sovo;
    final primary = Theme.of(context).colorScheme.primary;
    final selected = i == widget.selectedIndex;
    return Semantics(
      key: _anchors.putIfAbsent(widget.tabKeys[i], GlobalKey.new),
      selected: selected,
      button: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        // A folded row opens when its one chip is tapped.
        onTap: _folded && selected ? _toggle : () => widget.onSelected(i),
        onLongPress: widget.longPressActions[i],
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
          child: AnimatedContainer(
            key: widget.tabKeys[i],
            duration: duration,
            curve: Curves.easeOutCubic,
            alignment: Alignment.center,
            padding: const EdgeInsets.symmetric(horizontal: 14),
            decoration: BoxDecoration(
              color: selected ? primary : colors.surface,
              border: Border.all(color: selected ? primary : colors.line),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.labels[i],
                  style: TextStyle(
                    fontSize: SocoTokens.label,
                    color: selected ? Colors.white : colors.text,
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
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = context.sovo;
    _anchors.removeWhere((key, _) => !widget.tabKeys.contains(key));
    final duration = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : const Duration(milliseconds: 180);
    final folded = _canFold && _folded;
    final visible = [
      for (var i = 0; i < widget.labels.length; i++)
        if (!folded || i == widget.selectedIndex) i,
    ];
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: MobileSubtabBar._verticalInset,
      ),
      child: SizedBox(
        height: MobileSubtabBar._touchHeight,
        width: double.infinity,
        child: Row(
          children: [
            Expanded(
              child: SingleChildScrollView(
                key: widget.scrollKey,
                scrollDirection: Axis.horizontal,
                padding: EdgeInsets.only(left: 12, right: _canFold ? 4 : 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (final i in visible) _chip(context, i, duration),
                  ],
                ),
              ),
            ),
            if (_canFold)
              Padding(
                padding: const EdgeInsets.only(right: 6),
                child: IconButton(
                  key: const ValueKey('subtab-fold-toggle'),
                  tooltip: tr(
                    context,
                    folded ? 'filters.expand' : 'filters.collapse',
                  ),
                  constraints: const BoxConstraints.tightFor(
                    width: MobileSubtabBar._touchHeight,
                    height: MobileSubtabBar._touchHeight,
                  ),
                  onPressed: _toggle,
                  icon: AnimatedRotation(
                    duration: duration,
                    curve: Curves.easeOutCubic,
                    // Points left to fold the row, right to open it again.
                    turns: folded ? .5 : 0,
                    child: AppIcon(
                      LucideIcons.chevronLeft,
                      size: 20,
                      color: colors.text2,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

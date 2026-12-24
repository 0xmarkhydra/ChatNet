import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/theme/sovo_hues.dart';

/// CH-01d: horizontal swipe left/right wrapper for an inbox conversation row.
/// Snaps back after triggering the callback instead of dismissing the row.
class InboxSwipeRow extends StatelessWidget {
  const InboxSwipeRow({
    super.key,
    required this.rowKey,
    required this.child,
    required this.onSwipeRight,
    required this.onSwipeLeft,
    required this.rightLabel,
    required this.leftLabel,
    this.rightIcon = LucideIcons.pin,
    this.leftIcon = LucideIcons.bellOff,
  });

  final Key rowKey;
  final Widget child;
  final VoidCallback onSwipeRight;
  final VoidCallback onSwipeLeft;
  final String rightLabel;
  final String leftLabel;
  final IconData rightIcon;
  final IconData leftIcon;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Dismissible(
      key: rowKey,
      direction: DismissDirection.horizontal,
      dismissThresholds: const {
        DismissDirection.startToEnd: 0.25,
        DismissDirection.endToStart: 0.25,
      },
      confirmDismiss: (direction) async {
        if (direction == DismissDirection.startToEnd) {
          onSwipeRight();
        } else if (direction == DismissDirection.endToStart) {
          onSwipeLeft();
        }
        return false;
      },
      background: Container(
        alignment: AlignmentDirectional.centerStart,
        padding: const EdgeInsetsDirectional.only(start: SocoTokens.space4),
        decoration: BoxDecoration(
          color: dark ? colors.surfaceContainer : SocoTokens.accentSoft,
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            AppIcon(
              rightIcon,
              size: 18,
              color: dark ? colors.secondary : colors.primary,
            ),
            const SizedBox(width: 6),
            Text(
              rightLabel,
              style: TextStyle(
                fontSize: SocoTokens.label,
                fontWeight: FontWeight.w700,
                color: dark ? colors.secondary : colors.primary,
              ),
            ),
          ],
        ),
      ),
      secondaryBackground: Container(
        alignment: AlignmentDirectional.centerEnd,
        padding: const EdgeInsetsDirectional.only(end: SocoTokens.space4),
        decoration: BoxDecoration(
          color: dark ? SovoHues.orange950 : SovoHues.orange50,
          borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              leftLabel,
              style: TextStyle(
                fontSize: SocoTokens.label,
                fontWeight: FontWeight.w700,
                color: dark ? SovoHues.orange300 : SovoHues.amber700,
              ),
            ),
            const SizedBox(width: 6),
            AppIcon(
              leftIcon,
              size: 18,
              color: dark ? SovoHues.orange300 : SovoHues.amber700,
            ),
          ],
        ),
      ),
      child: child,
    );
  }
}

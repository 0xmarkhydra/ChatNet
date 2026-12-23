import 'package:flutter/material.dart';

import '../../theme/sovo_tokens.dart';
import '../app_icon.dart';

/// A filter or choice chip. Selected chips fill with the primary colour.
class SovoChip extends StatelessWidget {
  const SovoChip({
    super.key,
    required this.label,
    this.selected = false,
    this.onSelected,
    this.icon,
    this.count,
  });

  final String label;
  final bool selected;

  /// Called with the new selected state; null makes the chip read-only.
  final ValueChanged<bool>? onSelected;
  final IconData? icon;

  /// Optional number shown after the label (unread, results).
  final int? count;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    final fg = selected ? c.onPrimary : c.text2;
    return Semantics(
      button: onSelected != null,
      selected: selected,
      child: ConstrainedBox(
        // Visually 36px tall, with a 48px touch target around it.
        constraints: const BoxConstraints(minHeight: kMinInteractiveDimension),
        child: Center(
          widthFactor: 1,
          child: Material(
            color: selected ? c.primary : c.surface2,
            shape: const StadiumBorder(),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: onSelected == null ? null : () => onSelected!(!selected),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 36),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: SovoSpace.s3),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      if (icon != null) ...[
                        AppIcon(icon!, size: SovoSize.iconSm, color: fg),
                        const SizedBox(width: SovoSpace.s1 + 2),
                      ],
                      Text(
                        label,
                        style: SovoText.labelStyle(context).copyWith(
                          color: fg,
                          fontWeight: selected
                              ? FontWeight.w800
                              : FontWeight.w600,
                        ),
                      ),
                      if (count != null) ...[
                        const SizedBox(width: SovoSpace.s1 + 2),
                        Text(
                          count! > 99 ? '99+' : '$count',
                          style: SovoText.meta(context).copyWith(
                            color: selected ? c.onPrimary : c.text3,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

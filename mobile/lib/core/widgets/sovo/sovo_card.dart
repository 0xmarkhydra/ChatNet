import 'package:flutter/material.dart';

import '../../theme/sovo_tokens.dart';

/// A surface for grouped content: white (or the dark surface) with a hairline
/// border and the card radius. Tappable when [onTap] is set.
class SovoCard extends StatelessWidget {
  const SovoCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(SovoSpace.s4),
    this.onTap,
    this.selected = false,
  });

  final Widget child;
  final EdgeInsetsGeometry padding;
  final VoidCallback? onTap;

  /// Outline the card in the primary colour.
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    return Material(
      color: c.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: SovoRadius.card,
        side: BorderSide(
          color: selected ? c.primary : c.line,
          width: selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}

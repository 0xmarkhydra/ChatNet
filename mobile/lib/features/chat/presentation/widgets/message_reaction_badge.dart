import 'package:flutter/material.dart';

/// A compact reaction pill inside a full-size participant-list tap target.
class MessageReactionBadge extends StatelessWidget {
  const MessageReactionBadge({
    super.key,
    required this.label,
    required this.onPressed,
  });

  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        minimumSize: const Size.square(44),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        foregroundColor: colors.onSurface,
        shape: const StadiumBorder(),
      ),
      child: Container(
        constraints: const BoxConstraints(minHeight: 25),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: ShapeDecoration(
          color: colors.surfaceContainerLow,
          shape: StadiumBorder(side: BorderSide(color: colors.outlineVariant)),
        ),
        child: Text(
          label,
          style: Theme.of(
            context,
          ).textTheme.labelMedium?.copyWith(color: colors.onSurface),
        ),
      ),
    );
  }
}

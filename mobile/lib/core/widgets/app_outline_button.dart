import 'package:flutter/material.dart';
import 'package:shadcn_ui/shadcn_ui.dart';

import '../theme/soco_tokens.dart';

/// Source-owned SocCO outline action using the Shadcn primitive.
class AppOutlineButton extends StatelessWidget {
  const AppOutlineButton({
    super.key,
    required this.onPressed,
    required this.child,
  });

  final VoidCallback? onPressed;
  final Widget child;

  @override
  Widget build(BuildContext context) => ShadButton.outline(
    onPressed: onPressed,
    enabled: onPressed != null,
    height: SocoTokens.touch,
    padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space4),
    child: DefaultTextStyle.merge(
      style: const TextStyle(
        fontSize: SocoTokens.body,
        fontWeight: FontWeight.w600,
      ),
      child: child,
    ),
  );
}

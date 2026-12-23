import 'package:flutter/material.dart';

import '../../theme/sovo_tokens.dart';
import '../app_icon.dart';
import 'sovo_button.dart';

/// What a screen shows when it has nothing to list yet: an icon, a short
/// title, an explanation and, ideally, the action that fills it.
class SovoEmptyState extends StatelessWidget {
  const SovoEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.message,
    this.actionLabel,
    this.onAction,
  });

  final IconData icon;
  final String title;
  final String? message;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.sovo;
    return Center(
      child: Padding(
        padding: const EdgeInsets.symmetric(
          horizontal: SovoSpace.s8,
          vertical: SovoSpace.s6,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ExcludeSemantics(
              child: Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: c.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: Center(
                  child: AppIcon(icon, size: 28, color: c.onPrimarySoft),
                ),
              ),
            ),
            const SizedBox(height: SovoSpace.s4),
            Text(
              title,
              textAlign: TextAlign.center,
              style: SovoText.title(context),
            ),
            if (message != null) ...[
              const SizedBox(height: SovoSpace.s1 + 2),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: SovoText.secondary(context),
              ),
            ],
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: SovoSpace.s5),
              SovoButton(
                label: actionLabel!,
                onPressed: onAction,
                variant: SovoButtonVariant.secondary,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

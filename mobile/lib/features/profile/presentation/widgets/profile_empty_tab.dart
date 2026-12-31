import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';

/// A profile tab with nothing to list (page 05): what is missing and the
/// one step that fills it.
class ProfileEmptyTab extends StatelessWidget {
  const ProfileEmptyTab({
    super.key,
    required this.icon,
    required this.title,
    this.hint = '',
    required this.action,
    required this.onAction,
  });

  final IconData icon;
  final String title, hint, action;
  final VoidCallback onAction;

  @override
  Widget build(BuildContext context) {
    final colors = context.sovo;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 340),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: SocoTokens.space6,
            vertical: SocoTokens.space8,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DecoratedBox(
                decoration: BoxDecoration(
                  color: colors.primarySoft,
                  shape: BoxShape.circle,
                ),
                child: SizedBox.square(
                  dimension: 64,
                  child: Center(
                    child: AppIcon(
                      icon,
                      size: SocoTokens.iconLg,
                      color: colors.accent,
                    ),
                  ),
                ),
              ),
              const SizedBox(height: SocoTokens.space4),
              Text(
                title,
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: colors.text,
                  fontSize: SocoTokens.section,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (hint.isNotEmpty) ...[
                const SizedBox(height: SocoTokens.space2),
                Text(
                  hint,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: colors.text2,
                    fontSize: SocoTokens.body,
                    height: 1.5,
                  ),
                ),
              ],
              const SizedBox(height: SocoTokens.space5),
              FilledButton(onPressed: onAction, child: Text(action)),
            ],
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../core/theme/dark_mode.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';

class ProfileAppearanceSetting extends StatelessWidget {
  const ProfileAppearanceSetting({super.key, required this.onChanged});

  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            tr(context, 'profile.appearance'),
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: colors.onSurface,
            ),
          ),
          const SizedBox(height: 8),
          ValueListenableBuilder<bool>(
            valueListenable: darkModeNotifier,
            builder: (context, dark, _) => SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  label: _AppearanceLabel(
                    icon: LucideIcons.sun,
                    text: tr(context, 'profile.appearanceLight'),
                  ),
                ),
                ButtonSegment(
                  value: true,
                  label: _AppearanceLabel(
                    icon: LucideIcons.moon,
                    text: tr(context, 'profile.appearanceDark'),
                  ),
                ),
              ],
              selected: {dark},
              showSelectedIcon: false,
              onSelectionChanged: (selection) => onChanged(selection.single),
              style: SegmentedButton.styleFrom(
                minimumSize: const Size(0, 60),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
                selectedBackgroundColor: colors.primary,
                selectedForegroundColor: colors.onPrimary,
                foregroundColor: colors.onSurface,
                side: BorderSide(color: colors.outlineVariant),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _AppearanceLabel extends StatelessWidget {
  const _AppearanceLabel({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    children: [
      AppIcon(icon, size: 18),
      const SizedBox(height: 4),
      Text(text, textAlign: TextAlign.center),
    ],
  );
}

import 'package:flutter/material.dart';

import '../../../core/theme/dark_mode.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/theme/sovo_hues.dart';

/// UP-05 (DS-007): three equal columns on normal phones, a vertical list of
/// 52px rows when the screen is narrower than 360dp or text is scaled 1.3×+,
/// so "Theo hệ thống" is never clipped.
bool appearancePickerStacks(double width, double textScale) =>
    width < 360 || textScale >= 1.3;

class AppearancePicker extends StatelessWidget {
  const AppearancePicker({
    super.key,
    required this.value,
    required this.onChanged,
    required this.ink,
    required this.line,
  });

  final SocoAppearance value;
  final ValueChanged<SocoAppearance> onChanged;
  final Color ink;
  final Color line;

  static const _options = [
    (SocoAppearance.light, LucideIcons.sun, 'profile.appearanceLight'),
    (SocoAppearance.dark, LucideIcons.moon, 'profile.appearanceDark'),
    (SocoAppearance.system, LucideIcons.smartphone, 'profile.appearanceSystem'),
  ];

  @override
  Widget build(BuildContext context) => Builder(
    builder: (context) {
      final stacked = appearancePickerStacks(
        MediaQuery.sizeOf(context).width,
        MediaQuery.textScalerOf(context).scale(10) / 10,
      );
      final dark = Theme.of(context).brightness == Brightness.dark;
      Widget option((SocoAppearance, IconData, String) item) {
        final selected = item.$1 == value;
        final fg = selected
            ? (dark
                  ? Theme.of(context).colorScheme.primary
                  : context.sovo.accent)
            : ink;
        final label = Text(
          tr(context, item.$3),
          textAlign: stacked ? TextAlign.start : TextAlign.center,
          style: TextStyle(
            fontSize: stacked ? 16 : 12,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
            color: fg,
          ),
        );
        final icon = AppIcon(item.$2, size: 18, color: fg);
        return Semantics(
          key: ValueKey('profile-appearance-${item.$1.name}'),
          button: true,
          selected: selected,
          inMutuallyExclusiveGroup: true,
          child: Material(
            color: selected
                ? (dark
                      ? Theme.of(context).colorScheme.primaryContainer
                      : SovoHues.accentWash)
                : (dark
                      ? Theme.of(context).colorScheme.surfaceContainerHigh
                      : SovoHues.swatchLight),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(14),
              side: BorderSide(color: selected ? fg : line),
            ),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              onTap: () => onChanged(item.$1),
              child: ConstrainedBox(
                constraints: BoxConstraints(minHeight: stacked ? 52 : 68),
                child: Padding(
                  padding: stacked
                      ? const EdgeInsets.symmetric(horizontal: 14, vertical: 12)
                      : const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
                  child: stacked
                      ? Row(
                          children: [
                            icon,
                            const SizedBox(width: 10),
                            Expanded(child: label),
                          ],
                        )
                      : Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [icon, const SizedBox(height: 4), label],
                        ),
                ),
              ),
            ),
          ),
        );
      }

      return KeyedSubtree(
        key: const ValueKey('profile-appearance-picker'),
        child: stacked
            ? Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var i = 0; i < _options.length; i++) ...[
                    if (i > 0) const SizedBox(height: 8),
                    option(_options[i]),
                  ],
                ],
              )
            : IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < _options.length; i++) ...[
                      if (i > 0) const SizedBox(width: 6),
                      Expanded(child: option(_options[i])),
                    ],
                  ],
                ),
              ),
      );
    },
  );
}

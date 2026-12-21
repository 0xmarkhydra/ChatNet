import 'package:flutter/material.dart';

import '../../../api.dart';
import '../../../core/theme/soco_accent_palette.dart';
import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';

/// DS-008 / FigCraft DS-17a: Accent palette selector with live preview and
/// five WCAG 2.2 AA options.
class AccentPaletteScreen extends StatelessWidget {
  const AccentPaletteScreen({super.key, required this.api});

  final Api api;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            _Header(title: tr(context, 'settings.accent.title')),
            Expanded(
              child: ValueListenableBuilder<SocoAccentPalette>(
                valueListenable: accentPaletteNotifier,
                builder: (context, selected, _) {
                  final accentText = selected.textFor(theme.brightness);
                  final accentSoft = selected.softFor(theme.brightness);
                  return ListView(
                    key: const ValueKey('accent-palette-list'),
                    padding: const EdgeInsets.all(SocoTokens.space4),
                    children: [
                      _PreviewCard(
                        palette: selected,
                        accentText: accentText,
                        accentSoft: accentSoft,
                        dark: dark,
                      ),
                      const SizedBox(height: SocoTokens.space4),
                      Text(
                        tr(context, 'settings.accent.chooseHeading'),
                        style: TextStyle(
                          fontSize: SocoTokens.caption,
                          fontWeight: FontWeight.w700,
                          color: colors.onSurfaceVariant,
                          letterSpacing: 0.3,
                        ),
                      ),
                      const SizedBox(height: SocoTokens.space2),
                      Container(
                        padding: const EdgeInsets.all(SocoTokens.space3),
                        decoration: BoxDecoration(
                          color: colors.surface,
                          borderRadius: BorderRadius.circular(
                            SocoTokens.radiusLg,
                          ),
                          border: Border.all(color: colors.outlineVariant),
                        ),
                        child: Column(
                          children: [
                            for (final palette in SocoAccentPalette.values) ...[
                              if (palette != SocoAccentPalette.values.first)
                                const SizedBox(height: SocoTokens.space2),
                              _PaletteOptionRow(
                                palette: palette,
                                selected: palette == selected,
                                brightness: theme.brightness,
                                onTap: () => setAccentPalette(api, palette),
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: SocoTokens.space4),
                      OutlinedButton(
                        key: const ValueKey('accent-palette-reset'),
                        style: OutlinedButton.styleFrom(
                          minimumSize: const Size.fromHeight(SocoTokens.touch),
                          foregroundColor: colors.onSurfaceVariant,
                          backgroundColor: colors.surface,
                          side: BorderSide(color: colors.outlineVariant),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusMd,
                            ),
                          ),
                        ),
                        onPressed: selected == SocoAccentPalette.indigo
                            ? null
                            : () => setAccentPalette(
                                api,
                                SocoAccentPalette.indigo,
                              ),
                        child: Text(tr(context, 'settings.accent.reset')),
                      ),
                      const SizedBox(height: SocoTokens.space3),
                      Text(
                        tr(context, 'settings.accent.note'),
                        style: TextStyle(
                          fontSize: SocoTokens.caption,
                          height: 1.4,
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      constraints: const BoxConstraints(minHeight: 52),
      padding: const EdgeInsets.symmetric(
        horizontal: SocoTokens.space2,
        vertical: SocoTokens.space1,
      ),
      decoration: BoxDecoration(
        color: colors.surface,
        border: Border(bottom: BorderSide(color: colors.outlineVariant)),
      ),
      child: Row(
        children: [
          IconButton(
            key: const ValueKey('accent-palette-back'),
            tooltip: tr(context, 'common.back'),
            onPressed: () => Navigator.of(context).maybePop(),
            style: IconButton.styleFrom(
              backgroundColor: Colors.transparent,
              foregroundColor: colors.onSurface,
              minimumSize: const Size.square(SocoTokens.touch),
            ),
            icon: const AppIcon(LucideIcons.chevronLeft, size: 20),
          ),
          const SizedBox(width: SocoTokens.space1),
          Expanded(
            child: Text(
              title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: SocoTokens.subtitle,
                fontWeight: FontWeight.w800,
                color: colors.onSurface,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.palette,
    required this.accentText,
    required this.accentSoft,
    required this.dark,
  });

  final SocoAccentPalette palette;
  final Color accentText;
  final Color accentSoft;
  final bool dark;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final paletteName = tr(context, palette.labelKey);
    return Container(
      key: const ValueKey('accent-palette-preview'),
      padding: const EdgeInsets.all(SocoTokens.space4),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            '${tr(context, 'settings.accent.previewHeading')} · $paletteName (${palette.contrastLabel})',
            style: TextStyle(
              fontSize: SocoTokens.caption,
              fontWeight: FontWeight.w700,
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          Align(
            alignment: AlignmentDirectional.centerStart,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space3,
                vertical: SocoTokens.space2,
              ),
              decoration: BoxDecoration(
                color: dark
                    ? colors.surfaceContainer
                    : theme.scaffoldBackgroundColor,
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              ),
              child: Text(
                tr(context, 'settings.accent.previewIncoming'),
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  color: colors.onSurface,
                ),
              ),
            ),
          ),
          const SizedBox(height: SocoTokens.space2),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space3,
                vertical: SocoTokens.space2,
              ),
              decoration: BoxDecoration(
                color: palette.primary,
                borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
              ),
              child: Text(
                tr(context, 'settings.accent.previewOutgoing'),
                style: const TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w600,
                  color: Colors.white,
                ),
              ),
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          Row(
            children: [
              Expanded(
                flex: 3,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: palette.primary,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(SocoTokens.touch),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                    ),
                  ),
                  onPressed: null,
                  child: Text(tr(context, 'settings.accent.previewButton')),
                ),
              ),
              const SizedBox(width: SocoTokens.space2),
              Expanded(
                flex: 1,
                child: Container(
                  constraints: const BoxConstraints(
                    minHeight: SocoTokens.touch,
                  ),
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(
                    horizontal: SocoTokens.space2,
                  ),
                  decoration: BoxDecoration(
                    color: accentSoft,
                    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
                  ),
                  child: Text(
                    tr(context, 'settings.accent.previewChip'),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: SocoTokens.label,
                      fontWeight: FontWeight.w700,
                      color: accentText,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PaletteOptionRow extends StatelessWidget {
  const _PaletteOptionRow({
    required this.palette,
    required this.selected,
    required this.brightness,
    required this.onTap,
  });

  final SocoAccentPalette palette;
  final bool selected;
  final Brightness brightness;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final dark = brightness == Brightness.dark;
    final accentText = palette.textFor(brightness);
    final softBg = palette.softFor(brightness);
    final fill = selected
        ? softBg
        : (dark ? colors.surfaceContainer : SocoTokens.surfaceInput);
    final border = selected ? accentText : colors.outlineVariant;
    final radius = BorderRadius.circular(SocoTokens.radiusMd);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        key: ValueKey('accent-palette-${palette.name}'),
        color: fill,
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(color: border, width: selected ? 1.5 : 1),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 48),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space3,
                vertical: SocoTokens.space2,
              ),
              child: Row(
                children: [
                  Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: palette.dot,
                      shape: BoxShape.circle,
                      border: selected
                          ? Border.all(color: accentText, width: 2)
                          : null,
                    ),
                    child: selected
                        ? const Center(
                            child: AppIcon(
                              LucideIcons.check,
                              size: 16,
                              color: Colors.white,
                            ),
                          )
                        : null,
                  ),
                  const SizedBox(width: SocoTokens.space3),
                  Expanded(
                    child: Text(
                      tr(context, palette.labelKey),
                      style: TextStyle(
                        fontSize: SocoTokens.label,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w600,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                  const SizedBox(width: SocoTokens.space2),
                  Text(
                    palette.contrastLabel,
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w700,
                      color: accentText,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

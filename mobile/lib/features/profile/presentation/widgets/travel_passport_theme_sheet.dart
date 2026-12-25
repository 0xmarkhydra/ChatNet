import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_dark_theme.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../data/travel_passport_themes.dart';
import '../../../../core/theme/sovo_hues.dart';

Future<void> showTravelPassportThemeSheet(BuildContext context, Api api) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Theme.of(context).brightness == Brightness.dark
          ? SocoDarkColors.canvas
          : Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _TravelPassportThemeSheet(api: api),
    );

class _TravelPassportThemeSheet extends StatefulWidget {
  const _TravelPassportThemeSheet({required this.api});

  final Api api;

  @override
  State<_TravelPassportThemeSheet> createState() =>
      _TravelPassportThemeSheetState();
}

class _TravelPassportThemeSheetState extends State<_TravelPassportThemeSheet> {
  String _region = 'all';

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final ink = dark ? SocoDarkColors.ink : const Color(0xFF0F172A);
    final muted = dark ? SocoDarkColors.muted : SovoHues.slate500;
    final regions = [
      ('all', tr(context, 'travel.regionAll')),
      ('north', tr(context, 'travel.regionNorth')),
      ('central', tr(context, 'travel.regionCentral')),
      ('south', tr(context, 'travel.regionSouth')),
    ];
    final items = kTravelPassportThemes.where((theme) {
      if (_region == 'all') return true;
      return theme.region == 'default' || theme.region == _region;
    }).toList();

    return SizedBox(
      height: MediaQuery.sizeOf(context).height * 0.82,
      child: ValueListenableBuilder<String>(
        valueListenable: passportThemeNotifier,
        builder: (context, selectedId, _) => Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(18, 14, 10, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr(context, 'travel.passportTheme'),
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: ink,
                          ),
                        ),
                        Text(
                          tr(context, 'travel.themeCount'),
                          style: TextStyle(
                            fontSize: SocoTokens.caption,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: tr(context, 'common.close'),
                    onPressed: () => Navigator.pop(context),
                    icon: AppIcon(LucideIcons.x, color: ink),
                  ),
                ],
              ),
            ),
            SizedBox(
              height: 48,
              child: ValueListenableBuilder(
                valueListenable: passportMaterialNotifier,
                builder: (context, selected, _) => ListView(
                  scrollDirection: Axis.horizontal,
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  children: [
                    Center(
                      child: Text(
                        tr(context, 'travel.passportMaterial'),
                        style: TextStyle(
                          fontSize: SocoTokens.label,
                          fontWeight: FontWeight.w600,
                          color: ink,
                        ),
                      ),
                    ),
                    for (final material in PassportMaterial.values)
                      Padding(
                        padding: const EdgeInsets.only(left: 8),
                        child: ChoiceChip(
                          key: ValueKey('passport-material-${material.name}'),
                          label: Text(
                            tr(
                              context,
                              'travel.passportMaterial.${material.name}',
                            ),
                          ),
                          selected: selected == material,
                          onSelected: (_) =>
                              setPassportMaterial(widget.api, material),
                        ),
                      ),
                  ],
                ),
              ),
            ),
            SizedBox(
              height: 48,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final r in regions)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey('passport-theme-region-${r.$1}'),
                        label: Text(r.$2),
                        selected: _region == r.$1,
                        onSelected: (_) => setState(() => _region = r.$1),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Expanded(
              child: GridView.builder(
                key: const ValueKey('passport-theme-grid'),
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 24),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 1.52,
                  crossAxisSpacing: 10,
                  mainAxisSpacing: 10,
                ),
                itemCount: items.length,
                itemBuilder: (context, index) {
                  final theme = items[index];
                  final selected = theme.id == selectedId;
                  return Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(16),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      key: ValueKey('passport-theme-option-${theme.id}'),
                      onTap: () => setPassportTheme(widget.api, theme.id),
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: selected
                                ? theme.accent
                                : SovoHues.white.withValues(alpha: 0.14),
                            width: selected ? 2.2 : 1,
                          ),
                          gradient: theme.assetPath == null
                              ? const LinearGradient(
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                  colors: [
                                    SovoHues.nightPassport,
                                    SovoHues.passportNavy,
                                    SovoHues.passportPlum,
                                  ],
                                )
                              : null,
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (theme.assetPath != null)
                              Image.asset(
                                theme.assetPath!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => const ColoredBox(
                                  color: SovoHues.nightSurface,
                                ),
                              ),
                            DecoratedBox(
                              decoration: BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [
                                    SovoHues.black.withValues(alpha: 0.08),
                                    SovoHues.nightInkACC,
                                  ],
                                ),
                              ),
                            ),
                            Positioned(
                              top: 8,
                              left: 8,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  color: SovoHues.black.withValues(alpha: 0.45),
                                  borderRadius: BorderRadius.circular(
                                    SocoTokens.radiusFull,
                                  ),
                                ),
                                child: Padding(
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 7,
                                    vertical: 2,
                                  ),
                                  child: Text(
                                    theme.code,
                                    style: TextStyle(
                                      color: theme.accent,
                                      fontSize: 9.5,
                                      fontWeight: FontWeight.w700,
                                      letterSpacing: 0.6,
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            if (selected)
                              Positioned(
                                top: 7,
                                right: 7,
                                child: Container(
                                  width: 22,
                                  height: 22,
                                  decoration: BoxDecoration(
                                    color: theme.accent,
                                    shape: BoxShape.circle,
                                  ),
                                  alignment: Alignment.center,
                                  child: const AppIcon(
                                    LucideIcons.check,
                                    size: 13,
                                    color: SovoHues.nightInk,
                                  ),
                                ),
                              ),
                            Positioned(
                              left: 10,
                              right: 10,
                              bottom: 8,
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    theme.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: Colors.white,
                                      fontSize: SocoTokens.label,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  Text(
                                    theme.landmark,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: SovoHues.white.withValues(
                                        alpha: 0.78,
                                      ),
                                      fontSize: 10,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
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

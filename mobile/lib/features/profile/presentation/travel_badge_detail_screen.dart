import 'package:flutter/material.dart';

import '../../../core/theme/soco_tokens.dart';
import '../../../core/theme/sovo_colors.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../core/widgets/sky_app_bar.dart';
import '../../../core/widgets/sky_scene.dart';
import '../../../core/widgets/sovo_card.dart';
import '../../../localization.dart';
import 'travel_badge_models.dart';
import 'widgets/badge_sky_hero.dart';

/// Page 07b (BG-02, LAYERS-01): 5-layer animated/configurable travel badge view.
class TravelBadgeLayeredView extends StatelessWidget {
  const TravelBadgeLayeredView({
    super.key,
    required this.meta,
    required this.layers,
    required this.earned,
    this.size = 132,
  });

  final TravelBadgeMeta meta;
  final TravelBadgeLayers layers;
  final bool earned;
  final double size;

  @override
  Widget build(BuildContext context) {
    final tint = earned ? meta.rarity.color : const Color(0xFF64748B);
    return SizedBox(
      width: size,
      height: size,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (layers.aura && earned)
            Container(
              width: size,
              height: size,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                boxShadow: [
                  BoxShadow(
                    color: tint.withValues(alpha: 0.42),
                    blurRadius: size * 0.24,
                    spreadRadius: size * 0.04,
                  ),
                ],
              ),
            ),
          if (layers.backdrop)
            Container(
              width: size * 0.88,
              height: size * 0.88,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    tint.withValues(alpha: earned ? 0.30 : 0.14),
                    tint.withValues(alpha: earned ? 0.08 : 0.04),
                  ],
                ),
              ),
            ),
          if (layers.frame)
            Container(
              width: size * 0.90,
              height: size * 0.90,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(
                  color: tint.withValues(alpha: earned ? 0.95 : 0.45),
                  width: 1.5 + meta.rarity.level * 0.7,
                ),
              ),
            ),
          if (layers.emblem)
            Opacity(
              opacity: earned ? 1.0 : 0.4,
              child: Image.asset(
                'assets/travel/${meta.art}.png',
                width: size * 0.68,
                height: size * 0.68,
                fit: BoxFit.contain,
              ),
            ),
          if (layers.sparkles && earned) ...[
            Positioned(
              top: size * 0.08,
              right: size * 0.14,
              child: AppIcon(
                LucideIcons.sparkles,
                size: size * 0.16,
                color: tint,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

/// Page 07b (BG-02): Detail screen with 5-layer switches.
class TravelBadgeDetailScreen extends StatefulWidget {
  const TravelBadgeDetailScreen({
    super.key,
    required this.meta,
    required this.earned,
  });

  final TravelBadgeMeta meta;
  final bool earned;

  @override
  State<TravelBadgeDetailScreen> createState() =>
      _TravelBadgeDetailScreenState();
}

class _TravelBadgeDetailScreenState extends State<TravelBadgeDetailScreen> {
  TravelBadgeLayers _layers = const TravelBadgeLayers();

  void _showUnlockModal() {
    final meta = widget.meta;
    showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (dialogContext) => Dialog.fullscreen(
        key: const ValueKey('badge-unlock-modal'),
        backgroundColor: const Color(0xFF141A5C),
        child: Stack(
          fit: StackFit.expand,
          children: [
            const SkyBackdrop(scene: SkyScene.explore, waveHeight: 0),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(SocoTokens.space4),
                child: Column(
                  children: [
                    Expanded(
                      child: Center(
                        child: SingleChildScrollView(
                          child: Column(
                            children: [
                              TravelBadgeLayeredView(
                                meta: meta,
                                layers: const TravelBadgeLayers(),
                                earned: true,
                                size: 184,
                              ),
                              const SizedBox(height: SocoTokens.space5),
                              Text(
                                tr(dialogContext, 'travel.unlockModalTitle'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: 26,
                                  fontWeight: FontWeight.w700,
                                  color: SkyColors.ink,
                                ),
                              ),
                              const SizedBox(height: SocoTokens.space2),
                              Text(
                                _caption(dialogContext),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: SocoTokens.label,
                                  color: SkyColors.inkSoft,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(SocoTokens.touch),
                        backgroundColor: Colors.white,
                        foregroundColor: const Color(0xFF1D4ED8),
                      ),
                      onPressed: () => Navigator.pop(dialogContext),
                      child: Text(tr(dialogContext, 'common.close')),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _caption(BuildContext context) =>
      'Lv.${widget.meta.rarity.level} · ${tr(context, widget.meta.rarity.labelKey)}';

  void _setLayers(TravelBadgeLayers layers) => setState(() => _layers = layers);

  @override
  Widget build(BuildContext context) {
    final meta = widget.meta;
    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'travel.badgeDetails'),
        bodyHeight: 236,
        body: BadgeSkyHero(
          art: TravelBadgeLayeredView(
            meta: meta,
            layers: _layers,
            earned: widget.earned,
            size: 144,
          ),
          title: tr(context, 'travel.${meta.id}'),
          caption: _caption(context),
        ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(SocoTokens.space4),
          children: [
            SovoSectionTitle(tr(context, 'travel.layersTitle')),
            SovoCard(
              child: Column(
                children: [
                  for (final (id, value, change) in [
                    (
                      'backdrop',
                      _layers.backdrop,
                      (bool v) => _setLayers(_layers.copyWith(backdrop: v)),
                    ),
                    (
                      'emblem',
                      _layers.emblem,
                      (bool v) => _setLayers(_layers.copyWith(emblem: v)),
                    ),
                    (
                      'frame',
                      _layers.frame,
                      (bool v) => _setLayers(_layers.copyWith(frame: v)),
                    ),
                    (
                      'aura',
                      _layers.aura,
                      (bool v) => _setLayers(_layers.copyWith(aura: v)),
                    ),
                    (
                      'sparkles',
                      _layers.sparkles,
                      (bool v) => _setLayers(_layers.copyWith(sparkles: v)),
                    ),
                  ])
                    SwitchListTile.adaptive(
                      key: ValueKey('badge-layer-$id'),
                      value: value,
                      onChanged: change,
                      title: Text(tr(context, 'travel.layer.$id')),
                    ),
                ],
              ),
            ),
            if (widget.earned) ...[
              const SizedBox(height: SocoTokens.space4),
              FilledButton.icon(
                key: const ValueKey('badge-preview-unlock'),
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(SocoTokens.touch),
                ),
                onPressed: _showUnlockModal,
                icon: const AppIcon(LucideIcons.sparkles, size: 18),
                label: Text(tr(context, 'travel.previewUnlock')),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

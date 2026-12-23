import 'package:flutter/material.dart';

import '../../../core/theme/soco_tokens.dart';
import '../../../core/widgets/app_icon.dart';
import '../../../localization.dart';
import 'travel_badge_models.dart';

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

/// Page 07b (BG-02): Detail screen with 5-layer switches & XP meter.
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
      barrierColor: const Color(0xCC080D1A),
      builder: (dialogContext) => Dialog(
        backgroundColor: const Color(0xFF121B30),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
          side: BorderSide(color: meta.rarity.color),
        ),
        child: Padding(
          key: const ValueKey('badge-unlock-modal'),
          padding: const EdgeInsets.all(SocoTokens.space5),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TravelBadgeLayeredView(
                meta: meta,
                layers: const TravelBadgeLayers(),
                earned: true,
                size: 144,
              ),
              const SizedBox(height: SocoTokens.space3),
              Text(
                tr(dialogContext, 'travel.unlockModalTitle'),
                textAlign: TextAlign.center,
                style: const TextStyle(
                  fontSize: SocoTokens.section,
                  fontWeight: FontWeight.w800,
                  color: Colors.white,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Lv.${meta.rarity.level} · ${tr(dialogContext, meta.rarity.labelKey)}',
                style: TextStyle(
                  fontSize: SocoTokens.label,
                  fontWeight: FontWeight.w700,
                  color: meta.rarity.color,
                ),
              ),
              const SizedBox(height: SocoTokens.space4),
              FilledButton(
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(SocoTokens.touch),
                ),
                onPressed: () => Navigator.pop(dialogContext),
                child: Text(tr(dialogContext, 'common.close')),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final meta = widget.meta;
    final xpCurrent = widget.earned
        ? meta.xpTarget
        : (meta.xpTarget * 0.4).round();
    final progress = (xpCurrent / meta.xpTarget).clamp(0.0, 1.0);
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: Column(
          children: [
            Container(
              constraints: const BoxConstraints(minHeight: 56),
              padding: const EdgeInsets.symmetric(
                horizontal: SocoTokens.space2,
              ),
              decoration: BoxDecoration(
                color: colors.surface,
                border: Border(
                  bottom: BorderSide(color: colors.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  IconButton(
                    tooltip: tr(context, 'common.back'),
                    onPressed: () => Navigator.of(context).maybePop(),
                    style: IconButton.styleFrom(
                      minimumSize: const Size.square(SocoTokens.touch),
                    ),
                    icon: const AppIcon(LucideIcons.arrowLeft, size: 18),
                  ),
                  const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: Text(
                      tr(context, 'travel.badgeDetails'),
                      style: TextStyle(
                        fontSize: SocoTokens.subtitle,
                        fontWeight: FontWeight.w800,
                        color: colors.onSurface,
                      ),
                    ),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView(
                padding: const EdgeInsets.all(SocoTokens.space4),
                children: [
                  Container(
                    padding: const EdgeInsets.all(SocoTokens.space5),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: BorderRadius.circular(SocoTokens.radiusXl),
                      border: Border.all(
                        color: meta.rarity.color.withValues(alpha: 0.45),
                      ),
                    ),
                    child: Column(
                      children: [
                        TravelBadgeLayeredView(
                          meta: meta,
                          layers: _layers,
                          earned: widget.earned,
                          size: 148,
                        ),
                        const SizedBox(height: SocoTokens.space3),
                        Text(
                          tr(context, 'travel.${meta.id}'),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: meta.rarity.color.withValues(alpha: 0.14),
                            borderRadius: BorderRadius.circular(
                              SocoTokens.radiusFull,
                            ),
                          ),
                          child: Text(
                            'Lv.${meta.rarity.level} · ${tr(context, meta.rarity.labelKey)}',
                            style: TextStyle(
                              fontSize: SocoTokens.caption,
                              fontWeight: FontWeight.w700,
                              color: meta.rarity.color,
                            ),
                          ),
                        ),
                        const SizedBox(height: SocoTokens.space4),
                        Row(
                          children: [
                            Expanded(
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(
                                  SocoTokens.radiusFull,
                                ),
                                child: LinearProgressIndicator(
                                  value: progress,
                                  minHeight: 8,
                                  color: meta.rarity.color,
                                  backgroundColor: colors.outlineVariant,
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              '$xpCurrent/${meta.xpTarget} XP',
                              style: TextStyle(
                                fontSize: SocoTokens.caption,
                                fontWeight: FontWeight.w700,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space4),
                  Text(
                    tr(context, 'travel.layersTitle'),
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w700,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: SocoTokens.space2),
                  Material(
                    color: colors.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                      side: BorderSide(color: colors.outlineVariant),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        SwitchListTile.adaptive(
                          key: const ValueKey('badge-layer-backdrop'),
                          value: _layers.backdrop,
                          onChanged: (v) => setState(
                            () => _layers = _layers.copyWith(backdrop: v),
                          ),
                          title: Text(tr(context, 'travel.layer.backdrop')),
                        ),
                        SwitchListTile.adaptive(
                          key: const ValueKey('badge-layer-emblem'),
                          value: _layers.emblem,
                          onChanged: (v) => setState(
                            () => _layers = _layers.copyWith(emblem: v),
                          ),
                          title: Text(tr(context, 'travel.layer.emblem')),
                        ),
                        SwitchListTile.adaptive(
                          key: const ValueKey('badge-layer-frame'),
                          value: _layers.frame,
                          onChanged: (v) => setState(
                            () => _layers = _layers.copyWith(frame: v),
                          ),
                          title: Text(tr(context, 'travel.layer.frame')),
                        ),
                        SwitchListTile.adaptive(
                          key: const ValueKey('badge-layer-aura'),
                          value: _layers.aura,
                          onChanged: (v) => setState(
                            () => _layers = _layers.copyWith(aura: v),
                          ),
                          title: Text(tr(context, 'travel.layer.aura')),
                        ),
                        SwitchListTile.adaptive(
                          key: const ValueKey('badge-layer-sparkles'),
                          value: _layers.sparkles,
                          onChanged: (v) => setState(
                            () => _layers = _layers.copyWith(sparkles: v),
                          ),
                          title: Text(tr(context, 'travel.layer.sparkles')),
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
          ],
        ),
      ),
    );
  }
}

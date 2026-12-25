import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sky_app_bar.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';
import '../../models/travel_badge_level.dart';
import '../../models/travel_badge_models.dart';
import '../travel_badge_art.dart' as leveled_art;
import '../travel_badge_models.dart' as catalog;
import '../widgets/badge_sky_hero.dart';
import '../widgets/travel_badge_art.dart';
import '../widgets/travel_badge_card.dart';
import '../../../../core/theme/sovo_hues.dart';

/// Unified badge detail (page 07b, BG-02): renders pinnable passport badges,
/// leveled travel badges, and 5-layer catalog previews in one screen.
class TravelBadgeDetailScreen extends StatefulWidget {
  const TravelBadgeDetailScreen({
    super.key,
    required TravelBadge this.badge,
    required String? Function() this.pinnedId,
    required Future<bool> Function(String? id) this.onPin,
  }) : meta = null,
       earned = false,
       level = null,
       artId = null,
       label = null,
       status = null;

  const TravelBadgeDetailScreen.catalog({
    super.key,
    required catalog.TravelBadgeMeta this.meta,
    required this.earned,
  }) : badge = null,
       pinnedId = null,
       onPin = null,
       level = null,
       artId = null,
       label = null,
       status = null;

  const TravelBadgeDetailScreen.leveled({
    super.key,
    required this.artId,
    required this.earned,
    required this.label,
    required this.status,
    this.level,
  }) : badge = null,
       pinnedId = null,
       onPin = null,
       meta = null;

  final TravelBadge? badge;
  final String? Function()? pinnedId;

  /// Pins the badge id, or clears the pin with null; false when it failed.
  final Future<bool> Function(String? id)? onPin;

  final catalog.TravelBadgeMeta? meta;
  final bool earned;
  final TravelBadgeLevel? level;
  final String? artId;
  final String? label;
  final String? status;

  @override
  State<TravelBadgeDetailScreen> createState() =>
      _TravelBadgeDetailScreenState();
}

class _TravelBadgeDetailScreenState extends State<TravelBadgeDetailScreen> {
  static const _fallbackArt = {
    'first_checkin': 'departure',
    'ten_provinces': 'vietnam',
    'all_vietnam': 'global',
    'three_countries': 'world',
    'five_shared_trips': 'departure',
    'east_asia': 'east',
    'ten_countries': 'world',
    'food': 'food',
    'global': 'global',
  };

  bool _saving = false;
  catalog.TravelBadgeLayers _layers = const catalog.TravelBadgeLayers();

  Future<void> _togglePin() async {
    final badge = widget.badge;
    final onPin = widget.onPin;
    if (badge == null || onPin == null) return;
    final pinned = widget.pinnedId?.call() == badge.id;
    setState(() => _saving = true);
    await onPin(pinned ? null : badge.id);
    if (mounted) setState(() => _saving = false);
  }

  void _setLayers(catalog.TravelBadgeLayers layers) =>
      setState(() => _layers = layers);

  String _catalogCaption(BuildContext context, catalog.TravelBadgeMeta meta) =>
      'Lv.${meta.rarity.level} · ${tr(context, meta.rarity.labelKey)}';

  void _showUnlockModal(catalog.TravelBadgeMeta meta) {
    showDialog<void>(
      context: context,
      useSafeArea: false,
      builder: (dialogContext) => Dialog.fullscreen(
        key: const ValueKey('badge-unlock-modal'),
        backgroundColor: SovoHues.skyDusk,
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
                              _TravelBadgeLayeredView(
                                meta: meta,
                                layers: const catalog.TravelBadgeLayers(),
                                earned: true,
                                size: 184,
                              ),
                              const SizedBox(height: SocoTokens.space5),
                              Text(
                                tr(dialogContext, 'travel.unlockModalTitle'),
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontSize: SocoTokens.titleMd,
                                  fontWeight: FontWeight.w700,
                                  color: SkyColors.ink,
                                ),
                              ),
                              const SizedBox(height: SocoTokens.space2),
                              Text(
                                _catalogCaption(dialogContext, meta),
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
                        foregroundColor: SovoHues.blue700,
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

  Future<void> _shareBadge(
    BuildContext button,
    String label,
    String status,
  ) async {
    final box = button.findRenderObject() as RenderBox;
    final origin = box.localToGlobal(Offset.zero) & box.size;
    try {
      await SharePlus.instance.share(
        ShareParams(
          text: '${tr(button, 'travel.passportTitle')} · $label · $status',
          sharePositionOrigin: origin,
        ),
      );
    } catch (_) {
      if (button.mounted) {
        ScaffoldMessenger.of(button).showSnackBar(
          SnackBar(content: Text(tr(button, 'travel.shareFailed'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final badge = widget.badge;
    if (badge != null) return _buildPinnable(context, badge);
    final meta = widget.meta;
    if (meta != null) return _buildCatalog(context, meta);
    return _buildLeveled(context);
  }

  Widget _buildPinnable(BuildContext context, TravelBadge badge) {
    final pinned = widget.pinnedId?.call() == badge.id && badge.unlocked;
    final rarity = tr(context, 'travel.rarity.${badge.rarity.name}');
    final at = badge.unlockedAt;
    final sub = [
      '${TravelBadgeCard.stars(badge.rarity)} $rarity',
      '+${badge.xp} XP',
      if (badge.unlocked && at != null)
        tr(context, 'travel.badges.unlockedOn').replaceAll(
          '{date}',
          MaterialLocalizations.of(context).formatMediumDate(at.toLocal()),
        ),
    ].join(' · ');
    final done = badge.unlocked;
    final ruleKey = badge.rulePending
        ? 'travel.badges.rulePending'
        : 'travel.badge.${badge.id}.rule';
    return Scaffold(
      key: ValueKey('travel-badge-detail-${badge.id}'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'travel.badges.detailTitle'),
        bodyHeight: 236,
        body: BadgeSkyHero(
          art: TravelBadgeArt(badge: badge, size: 144, animate: true),
          title: tr(context, 'travel.badge.${badge.id}'),
          caption: sub,
          captionKey: const ValueKey('travel-badge-detail-sub'),
        ),
      ),
      bottomNavigationBar: SovoBottomBar(
        child: badge.unlocked
            ? SizedBox(
                height: SocoTokens.touch,
                child: pinned
                    ? OutlinedButton(
                        key: const ValueKey('travel-badge-unpin'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: context.sovo.accent,
                        ),
                        onPressed: _saving ? null : _togglePin,
                        child: Text(tr(context, 'travel.badges.unpin')),
                      )
                    : FilledButton(
                        key: const ValueKey('travel-badge-pin'),
                        onPressed: _saving ? null : _togglePin,
                        child: Text(tr(context, 'travel.badges.pin')),
                      ),
              )
            : Text(
                tr(context, 'travel.badges.pinLocked'),
                key: const ValueKey('travel-badge-pin-locked'),
                textAlign: TextAlign.center,
                style: TextStyle(color: context.sovo.text2),
              ),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(SocoTokens.space4),
          children: [
            SovoSectionTitle(tr(context, 'travel.badges.criteria')),
            SovoCard(
              padding: const EdgeInsets.all(SocoTokens.space4),
              child: Column(
                children: [
                  Row(
                    key: const ValueKey('travel-badge-criteria'),
                    children: [
                      SovoCheckMark(selected: done),
                      const SizedBox(width: SocoTokens.space3),
                      Expanded(
                        child: Text(
                          tr(context, ruleKey),
                          style: TextStyle(
                            fontSize: SocoTokens.label,
                            color: context.sovo.text,
                          ),
                        ),
                      ),
                      if (!badge.rulePending)
                        Text(
                          '${badge.current}/${badge.target}',
                          key: const ValueKey('travel-badge-criteria-count'),
                          style: TextStyle(
                            fontSize: SocoTokens.label,
                            fontWeight: FontWeight.w600,
                            color: context.sovo.accent,
                          ),
                        ),
                    ],
                  ),
                  if (!badge.rulePending) ...[
                    const SizedBox(height: SocoTokens.space3),
                    LinearProgressIndicator(
                      value: done ? 1 : badge.progress,
                      minHeight: 6,
                      borderRadius: BorderRadius.circular(
                        SocoTokens.radiusFull,
                      ),
                      backgroundColor: context.sovo.primarySoft,
                      color: context.sovo.primary,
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

  Widget _buildCatalog(BuildContext context, catalog.TravelBadgeMeta meta) {
    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'travel.badgeDetails'),
        bodyHeight: 236,
        body: BadgeSkyHero(
          art: _TravelBadgeLayeredView(
            meta: meta,
            layers: _layers,
            earned: widget.earned,
            size: 144,
          ),
          title: tr(context, 'travel.${meta.id}'),
          caption: _catalogCaption(context, meta),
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
                onPressed: () => _showUnlockModal(meta),
                icon: const AppIcon(LucideIcons.sparkles, size: 18),
                label: Text(tr(context, 'travel.previewUnlock')),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildLeveled(BuildContext context) {
    final leveled = widget.level;
    final artId = widget.artId ?? '';
    final label = widget.label ?? '';
    final status = widget.status ?? '';
    final muted = context.sovo.text2;
    final art = leveled != null
        ? leveled_art.TravelBadgeArt(
            code: leveled.code,
            level: leveled.level,
            size: 144,
          )
        : Image.asset(
            'assets/travel/${_fallbackArt[artId]}.png',
            width: 144,
            height: 144,
            fit: BoxFit.contain,
          );
    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: tr(context, 'travel.badgeDetails'),
        bodyHeight: 236,
        body: BadgeSkyHero(art: art, title: label, caption: status),
      ),
      body: SafeArea(
        top: false,
        child: ListView(
          padding: const EdgeInsets.all(SocoTokens.space4),
          children: [
            if (leveled != null) ...[
              SovoSectionTitle(tr(context, 'travel.badgeCondition')),
              SovoCard(
                padding: const EdgeInsets.all(SocoTokens.space4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      tr(context, 'travel.badgeRule_${leveled.code}'),
                      style: TextStyle(
                        fontSize: SocoTokens.label,
                        color: context.sovo.text,
                      ),
                    ),
                    const SizedBox(height: SocoTokens.space3),
                    if (leveled.level < leveled.goals.length) ...[
                      LinearProgressIndicator(
                        value: leveled.value / leveled.goals[leveled.level],
                        minHeight: 6,
                        borderRadius: BorderRadius.circular(
                          SocoTokens.radiusFull,
                        ),
                        backgroundColor: context.sovo.primarySoft,
                        color: context.sovo.primary,
                        semanticsLabel: tr(
                          context,
                          'travel.badge_${leveled.code}',
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${leveled.value} / ${leveled.goals[leveled.level]}',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: SocoTokens.label,
                          fontWeight: FontWeight.w600,
                          color: context.sovo.accent,
                        ),
                      ),
                    ] else
                      Text(
                        tr(context, 'travel.badgeMaxLevel'),
                        textAlign: TextAlign.center,
                      ),
                    const SizedBox(height: SocoTokens.space3),
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        for (final (index, goal) in leveled.goals.indexed)
                          Expanded(
                            child: Column(
                              children: [
                                Opacity(
                                  opacity: leveled.level > index ? 1 : .45,
                                  child: leveled_art.TravelBadgeArt(
                                    code: leveled.code,
                                    level: index + 1,
                                    size: 56,
                                  ),
                                ),
                                Text(
                                  '$goal',
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                Text(
                                  tr(
                                    context,
                                    'travel.badge${TravelBadgeLevel.names[index]}',
                                  ),
                                  textAlign: TextAlign.center,
                                  style: TextStyle(
                                    fontSize: SocoTokens.caption,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: SocoTokens.space3),
                    Text(
                      tr(context, 'travel.badgeEvidence'),
                      style: TextStyle(
                        fontSize: SocoTokens.caption,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: SocoTokens.space4),
            ],
            if (widget.earned)
              Builder(
                builder: (button) => FilledButton.icon(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size.fromHeight(SocoTokens.touch),
                  ),
                  icon: const AppIcon(LucideIcons.share2, size: 18),
                  label: Text(tr(context, 'travel.share')),
                  onPressed: () => _shareBadge(button, label, status),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// Page 07b (BG-02, LAYERS-01): 5-layer configurable travel badge view.
class _TravelBadgeLayeredView extends StatelessWidget {
  const _TravelBadgeLayeredView({
    required this.meta,
    required this.layers,
    required this.earned,
    this.size = 132,
  });

  final catalog.TravelBadgeMeta meta;
  final catalog.TravelBadgeLayers layers;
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
          if (layers.sparkles && earned)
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
      ),
    );
  }
}

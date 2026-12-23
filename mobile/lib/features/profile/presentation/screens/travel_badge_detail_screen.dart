import 'package:flutter/material.dart';

import '../../../../core/widgets/sky_scene.dart';
import '../../../../core/widgets/sky_app_bar.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';
import '../../models/travel_badge_models.dart';
import '../widgets/badge_sky_hero.dart';
import '../widgets/travel_badge_art.dart';
import '../widgets/travel_badge_card.dart';

/// Badge detail (page 07b, BG-02): the animated badge, how it is earned and
/// the pin action. Only an unlocked badge can be pinned.
class TravelBadgeDetailScreen extends StatefulWidget {
  const TravelBadgeDetailScreen({
    super.key,
    required this.badge,
    required this.pinnedId,
    required this.onPin,
  });

  final TravelBadge badge;
  final String? Function() pinnedId;

  /// Pins the badge id, or clears the pin with null; false when it failed.
  final Future<bool> Function(String? id) onPin;

  @override
  State<TravelBadgeDetailScreen> createState() =>
      _TravelBadgeDetailScreenState();
}

class _TravelBadgeDetailScreenState extends State<TravelBadgeDetailScreen> {
  bool _saving = false;

  Future<void> _togglePin() async {
    final pinned = widget.pinnedId() == widget.badge.id;
    setState(() => _saving = true);
    await widget.onPin(pinned ? null : widget.badge.id);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final badge = widget.badge;
    final pinned = widget.pinnedId() == badge.id && badge.unlocked;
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
}

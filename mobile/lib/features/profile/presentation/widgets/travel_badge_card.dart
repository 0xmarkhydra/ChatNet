import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../localization.dart';
import '../../models/travel_badge_models.dart';
import 'travel_badge_art.dart';

/// Badge grid card (page 07b, COMP-01): unlocked, pinned, in progress,
/// locked and coming soon. Tapping opens the badge detail.
class TravelBadgeCard extends StatelessWidget {
  const TravelBadgeCard({
    super.key,
    required this.badge,
    required this.state,
    required this.onTap,
  });

  final TravelBadge badge;
  final TravelBadgeState state;
  final VoidCallback onTap;

  static const _ink = Color(0xFF111B33);
  static const _muted = Color(0xFF52627E);
  static const _caption = Color(0xFF687894);
  static const _violet = Color(0xFF7B39ED);

  static Color rarityColor(TravelBadgeRarity rarity) => switch (rarity) {
    TravelBadgeRarity.common => const Color(0xFF2563EB),
    TravelBadgeRarity.rare => const Color(0xFF059668),
    TravelBadgeRarity.epic => const Color(0xFFEA580C),
    TravelBadgeRarity.legendary => const Color(0xFFB45309),
  };

  static String stars(TravelBadgeRarity rarity) =>
      List.filled(rarity.index + 1, '★').join(' ');

  @override
  Widget build(BuildContext context) {
    final pinned = state == TravelBadgeState.pinned;
    final lit = badge.unlocked;
    final name = tr(context, 'travel.badge.${badge.id}');
    final line = switch (state) {
      TravelBadgeState.pinned => '★ ${tr(context, 'travel.badges.pinned')}',
      TravelBadgeState.unlocked => stars(badge.rarity),
      TravelBadgeState.comingSoon => tr(context, 'travel.badges.comingSoon'),
      _ =>
        tr(context, 'travel.badges.progress')
            .replaceAll('{current}', '${badge.current}')
            .replaceAll('{target}', '${badge.target}'),
    };
    final lineColor = switch (state) {
      TravelBadgeState.pinned => _violet,
      TravelBadgeState.unlocked => rarityColor(badge.rarity),
      _ => _caption,
    };
    final showBar =
        state == TravelBadgeState.inProgress ||
        state == TravelBadgeState.locked;
    return Semantics(
      button: true,
      label: '$name, $line',
      excludeSemantics: true,
      child: Material(
        key: ValueKey('travel-badge-card-${badge.id}'),
        color: pinned ? const Color(0xFFF4F3FF) : Colors.white,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          side: BorderSide(
            color: pinned ? const Color(0xFF7C3AED) : const Color(0xFFE8ECF5),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: ConstrainedBox(
            constraints: const BoxConstraints(minHeight: 136),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(
                SocoTokens.space2,
                SocoTokens.space3,
                SocoTokens.space2,
                SocoTokens.space3,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TravelBadgeArt(badge: badge, size: 76),
                  const SizedBox(height: SocoTokens.space1),
                  Text(
                    name,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w700,
                      color: lit ? _ink : _muted,
                    ),
                  ),
                  if (showBar) ...[
                    const SizedBox(height: SocoTokens.space1),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(3),
                      child: LinearProgressIndicator(
                        key: ValueKey('travel-badge-progress-${badge.id}'),
                        value: badge.progress,
                        minHeight: 5,
                        backgroundColor: const Color(0xFFFCE7F3),
                        color: const Color(0xFFEE416A),
                      ),
                    ),
                  ],
                  const SizedBox(height: 2),
                  Text(
                    line,
                    textAlign: TextAlign.center,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: lineColor,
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

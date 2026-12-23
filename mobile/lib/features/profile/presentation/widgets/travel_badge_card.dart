import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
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

  static String stars(TravelBadgeRarity rarity) =>
      List.filled(rarity.index + 1, '★').join(' ');

  @override
  Widget build(BuildContext context) {
    final sovo = context.sovo;
    final pinned = state == TravelBadgeState.pinned;
    final lit = badge.unlocked;
    final name = tr(context, 'travel.badge.${badge.id}');
    final line = switch (state) {
      TravelBadgeState.pinned => tr(context, 'travel.badges.pinned'),
      TravelBadgeState.unlocked => tr(
        context,
        'travel.rarity.${badge.rarity.name}',
      ),
      TravelBadgeState.comingSoon => tr(context, 'travel.badges.comingSoon'),
      _ =>
        tr(context, 'travel.badges.progress')
            .replaceAll('{current}', '${badge.current}')
            .replaceAll('{target}', '${badge.target}'),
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
        color: pinned ? sovo.primarySoft : sovo.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
          side: BorderSide(color: pinned ? sovo.primary : sovo.line),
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
                      color: lit ? sovo.text : sovo.text2,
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
                        backgroundColor: sovo.primarySoft,
                        color: sovo.primary,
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
                      fontSize: SocoTokens.caption,
                      fontWeight: FontWeight.w600,
                      color: pinned ? sovo.onPrimarySoft : sovo.text2,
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

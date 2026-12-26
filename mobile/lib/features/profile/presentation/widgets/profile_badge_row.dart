import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../localization.dart';
import '../../models/travel_badge_models.dart';
import 'travel_badge_art.dart';

/// Badges the passport reports as earned, using the approved artwork.
class ProfileBadgeRow extends StatelessWidget {
  const ProfileBadgeRow({super.key, required this.codes, required this.onOpen});
  final Iterable<String> codes;
  final VoidCallback onOpen;

  static const _art = {
    'first_checkin': 'departure',
    'five_shared_trips': 'departure',
    'ten_provinces': 'cross_vietnam',
    'all_vietnam': 'cross_vietnam',
    'east_asia': 'east_asia',
    'three_countries': 'ten_countries',
    'ten_countries': 'ten_countries',
    'food': 'local_food',
    'global': 'global_explorer',
  };

  @override
  Widget build(BuildContext context) {
    final shown = codes.where(_art.containsKey).toList();
    if (shown.isEmpty) return const SizedBox.shrink();
    final colors = context.sovo;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: SocoTokens.space4),
        Row(
          children: [
            Expanded(
              child: Text(
                tr(context, 'profile.unlockedBadges'),
                style: TextStyle(
                  color: colors.text,
                  fontSize: SocoTokens.subtitle,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            TextButton(
              key: const ValueKey('profile-badges-all'),
              onPressed: onOpen,
              style: TextButton.styleFrom(foregroundColor: colors.accent),
              child: Text(tr(context, 'explore.viewAll')),
            ),
          ],
        ),
        const SizedBox(height: SocoTokens.space2),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: SocoTokens.space2,
            children: [
              for (final code in shown)
                InkWell(
                  key: ValueKey('profile-badge-$code'),
                  onTap: onOpen,
                  borderRadius: BorderRadius.circular(SocoTokens.radiusLg),
                  child: SizedBox(
                    width: 80,
                    child: Column(
                      children: [
                        TravelBadgeArt(
                          size: 72,
                          badge: TravelBadge(
                            id: _art[code]!,
                            rarity: TravelBadgeRarity.common,
                            xp: 0,
                            current: 1,
                            target: 1,
                            unlocked: true,
                          ),
                        ),
                        Text(
                          tr(context, 'travel.$code'),
                          maxLines: 2,
                          textAlign: TextAlign.center,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: colors.text,
                            fontSize: SocoTokens.caption,
                            height: 1.25,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: SocoTokens.space2),
      ],
    );
  }
}

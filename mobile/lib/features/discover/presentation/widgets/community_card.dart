import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_hues.dart';
import '../../../../core/utils/locale_number.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../localization.dart';

/// A public community on a photo. [onOpen] is null while it cannot be used.
class CommunityCard extends StatelessWidget {
  const CommunityCard({super.key, required this.group, required this.onOpen});

  final Json group;
  final VoidCallback? onOpen;

  /// The same photo for a community here and on the Explore tab.
  static const _photos = ['tokyo', 'hanoi', 'saigon', 'danang'];

  @override
  Widget build(BuildContext context) {
    final id = (group['id'] as num).toInt();
    final description = group['description']?.toString() ?? '';
    final member = group['membership'] == 'member';
    final pending = group['membership'] == 'pending';
    final count = numberFormatOf(
      UiTranslations.localeOf(context),
    ).format(group['memberCount'] ?? 0);
    const small = TextStyle(
      color: SkyColors.inkSoft,
      fontSize: SocoTokens.caption,
      height: 16 / 12,
      fontWeight: FontWeight.w500,
    );
    return Container(
      constraints: const BoxConstraints(minHeight: 112),
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: SovoHues.nightScrim,
        borderRadius: BorderRadius.circular(20),
        image: DecorationImage(
          image: AssetImage(
            'assets/travel/scenes/${_photos[id.abs() % _photos.length]}.jpg',
          ),
          fit: BoxFit.cover,
        ),
      ),
      child: DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            colors: [
              SovoHues.nightScrimAE6,
              SovoHues.nightScrimAB8,
              SovoHues.nightScrimA59,
            ],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(SocoTokens.space4),
          child: Row(
            spacing: SocoTokens.space3,
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: SocoTokens.space1,
                  children: [
                    Text(
                      group['name'].toString(),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: SkyColors.ink,
                        fontSize: SocoTokens.subtitle,
                        height: 22 / 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      [
                        tr(
                          context,
                          'explore.communityMemberCount',
                        ).replaceAll('{count}', count),
                        for (final key in ['placeName', 'topic'])
                          if ((group[key]?.toString() ?? '').isNotEmpty)
                            group[key].toString(),
                      ].join(' · '),
                      style: small,
                    ),
                    if (description.isNotEmpty)
                      Text(
                        description,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: small,
                      ),
                  ],
                ),
              ),
              TextButton(
                key: ValueKey('community-action-$id'),
                onPressed: onOpen,
                style: TextButton.styleFrom(
                  minimumSize: const Size(0, SocoTokens.touch),
                  padding: const EdgeInsets.symmetric(
                    horizontal: SocoTokens.space4,
                  ),
                  shape: const StadiumBorder(),
                  side: member || pending
                      ? const BorderSide(color: SkyColors.glassLine)
                      : BorderSide.none,
                  backgroundColor: member
                      ? SkyColors.glassStrong
                      : SkyColors.ink,
                  foregroundColor: member ? SkyColors.ink : SovoHues.blue700,
                  disabledBackgroundColor: SkyColors.glassStrong,
                  disabledForegroundColor: SkyColors.ink,
                  textStyle: const TextStyle(
                    fontFamily: 'Be Vietnam Pro',
                    fontSize: SocoTokens.label,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                child: Text(
                  tr(
                    context,
                    member
                        ? 'discover.hubMember'
                        : pending
                        ? 'discover.hubPending'
                        : group['approval'] == true
                        ? 'discover.hubAsk'
                        : 'explore.communityJoin',
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

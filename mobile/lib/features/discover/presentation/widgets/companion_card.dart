import 'package:flutter/material.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/theme/sovo_colors.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../core/widgets/sovo_card.dart';
import '../../../../localization.dart';
import '../../../../widgets.dart';
import 'hub_day.dart';

/// Headline on the companion scene: the destination and dates being searched.
class CompanionHeadline extends StatelessWidget {
  const CompanionHeadline({
    super.key,
    required this.place,
    required this.from,
    required this.to,
  });

  final String place, from, to;

  /// Room for both lines; the bar stops growing its text at 1.3.
  static double height(BuildContext context) {
    final text = MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.3);
    return text.scale(32) + text.scale(28) + 2 * SocoTokens.space2;
  }

  @override
  Widget build(BuildContext context) {
    final days = [
      for (final day in [from, to])
        if (DateTime.tryParse(day) case final value?)
          MaterialLocalizations.of(context).formatShortMonthDay(value),
    ].join(' – ');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: SocoTokens.space1,
      children: [
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            [
              place.isEmpty ? tr(context, 'discover.hubAnyPlace') : place,
              if (days.isNotEmpty) days,
            ].join(', '),
            style: const TextStyle(
              color: SkyColors.ink,
              fontSize: SocoTokens.display,
              height: 32 / 24,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: const ShapeDecoration(
              color: SkyColors.glassStrong,
              shape: StadiumBorder(),
            ),
            child: Row(
              spacing: 6,
              children: [
                const AppIcon(
                  LucideIcons.shieldCheck,
                  size: SocoTokens.iconSm,
                  color: SkyColors.ink,
                ),
                Text(
                  tr(context, 'discover.hubNoExactLocation'),
                  style: const TextStyle(
                    color: SkyColors.ink,
                    fontSize: SocoTokens.caption,
                    height: 16 / 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

/// One person looking for company, with the next step of the request.
class CompanionCard extends StatelessWidget {
  const CompanionCard({
    super.key,
    required this.entry,
    required this.onDetails,
    this.onJoin,
    this.onMessage,
  });

  final Json entry;
  final VoidCallback onDetails;
  final VoidCallback? onJoin, onMessage;

  @override
  Widget build(BuildContext context) {
    final username = entry['username'].toString();
    final displayName = entry['displayName']?.toString().trim() ?? '';
    final name = displayName.isEmpty ? username : displayName;
    final joined = entry['joined']?.toString() ?? '';
    final status = entry['cancelled'] == true
        ? 'discover.hubCancelled'
        : entry['published'] != true
        ? 'discover.hubPrivate'
        : switch (joined) {
            'accepted' => 'discover.hubAccepted',
            'pending' => 'discover.hubPending',
            _ => '',
          };
    final small = TextStyle(
      color: context.sovo.text2,
      fontSize: SocoTokens.caption,
      height: 16 / 12,
      fontWeight: FontWeight.w500,
    );
    return SovoCard(
      padding: const EdgeInsets.all(14),
      child: Column(
        spacing: 10,
        children: [
          Row(
            spacing: SocoTokens.space3,
            children: [
              UserAvatar(
                name: name,
                username: username,
                imageUrl: entry['avatarUrl']?.toString(),
                size: 56,
                showShadow: false,
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 2,
                  children: [
                    Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: context.sovo.text,
                        fontSize: SocoTokens.subtitle,
                        height: 22 / 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      '${entry['placeName']} · ${entry['title']}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: small,
                    ),
                    Text(
                      [
                        '${hubDay(context, entry['startDate'])} – ${hubDay(context, entry['endDate'])}',
                        if (status.isNotEmpty) tr(context, status),
                      ].join(' · '),
                      style: small.copyWith(
                        color: context.sovo.accent,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          Row(
            spacing: 10,
            children: [
              if (onMessage != null)
                Expanded(
                  child: _button(
                    LucideIcons.messageCircle,
                    tr(context, 'chat.message'),
                    onMessage!,
                  ),
                )
              else if (onJoin != null)
                Expanded(
                  child: _button(
                    LucideIcons.hand,
                    tr(context, 'discover.hubAsk'),
                    onJoin!,
                  ),
                ),
              Expanded(
                child: OutlinedButton(
                  key: ValueKey('companion-details-${entry['id']}'),
                  onPressed: onDetails,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: context.sovo.text,
                    minimumSize: const Size(0, SocoTokens.touch),
                    shape: _shape,
                  ),
                  child: Text(tr(context, 'profile.traveldetails')),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static final _shape = RoundedRectangleBorder(
    borderRadius: BorderRadius.circular(SocoTokens.radiusMd),
  );

  Widget _button(IconData icon, String label, VoidCallback onPressed) =>
      FilledButton.icon(
        key: ValueKey('companion-action-${entry['id']}'),
        onPressed: onPressed,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, SocoTokens.touch),
          padding: const EdgeInsets.symmetric(horizontal: SocoTokens.space2),
          shape: _shape,
        ),
        icon: AppIcon(icon),
        label: Text(label, textAlign: TextAlign.center),
      );
}

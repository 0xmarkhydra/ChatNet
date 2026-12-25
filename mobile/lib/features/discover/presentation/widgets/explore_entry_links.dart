import 'package:flutter/material.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_tokens.dart';
import 'package:soco/core/theme/sovo_colors.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/localization.dart';

import '../place_page.dart';
import '../travel_community_screen.dart';

Widget exploreTravelCommunityEntry(
  BuildContext context,
  Api api,
  ValueChanged<Json>? onOpenConversation,
  ValueChanged<int>? onOpenPost,
) => ListTile(
  leading: const AppIcon(LucideIcons.usersRound),
  title: Text(tr(context, 'discover.hubNav')),
  subtitle: Text(tr(context, 'discover.hubHint')),
  trailing: const AppIcon(LucideIcons.chevronRight),
  onTap: () => Navigator.push<void>(
    context,
    MaterialPageRoute(
      builder: (_) => TravelCommunityScreen(
        api: api,
        onOpenConversation: onOpenConversation,
        onOpenPost: onOpenPost,
      ),
    ),
  ),
);

Widget explorePlaceEntry(
  BuildContext context,
  Api api,
  ValueChanged<int>? onOpenPost,
) => ListTile(
  leading: const AppIcon(LucideIcons.mapPin),
  title: Text(tr(context, 'discover.places')),
  subtitle: Text(tr(context, 'discover.placeHint')),
  trailing: const AppIcon(LucideIcons.chevronRight),
  onTap: () => openPlaces(context, api, onOpenPost),
);

Widget exploreCompactSectionTitle(
  BuildContext context,
  String title,
  String action,
  VoidCallback onTap,
) => Padding(
  padding: const EdgeInsets.fromLTRB(4, 8, 4, 2),
  child: Row(
    spacing: 8,
    children: [
      Expanded(
        child: Text(
          title,
          style: TextStyle(
            fontSize: SocoTokens.subtitle,
            fontWeight: FontWeight.w700,
            color: context.sovo.text,
          ),
        ),
      ),
      TextButton(
        style: TextButton.styleFrom(
          minimumSize: const Size(44, 44),
          padding: EdgeInsets.zero,
        ),
        onPressed: onTap,
        child: Text(
          action,
          style: TextStyle(
            fontSize: 13,
            fontWeight: FontWeight.w700,
            color: context.sovo.accent,
          ),
        ),
      ),
    ],
  ),
);

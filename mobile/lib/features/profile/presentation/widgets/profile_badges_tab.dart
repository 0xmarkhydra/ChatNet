import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../models/travel_counts.dart';
import '../travel_badge_gallery.dart';
import 'profile_empty_tab.dart';

/// Badges tab of the user's own profile (page 05).
class ProfileBadgesTab extends StatelessWidget {
  const ProfileBadgesTab({
    super.key,
    required this.counts,
    required this.preview,
    required this.onOpenAll,
    required this.onRetry,
  });

  final AsyncValue<TravelCounts?> counts;
  final bool preview;
  final VoidCallback onOpenAll, onRetry;

  @override
  Widget build(BuildContext context) {
    if (!counts.hasValue && !counts.hasError) {
      return const Padding(
        padding: EdgeInsets.all(SocoTokens.space6),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final summary = counts.value;
    // Unknown totals are not "no badges".
    if (counts.hasError && summary == null ||
        summary != null && summary.badges == null) {
      return ProfileEmptyTab(
        icon: LucideIcons.cloudOff,
        title: tr(context, 'travel.summaryUnavailable'),
        action: tr(context, 'common.retry'),
        onAction: onRetry,
      );
    }
    if (summary == null || summary.badges == 0) {
      return ProfileEmptyTab(
        icon: LucideIcons.award,
        title: tr(context, 'profile.badgesEmpty'),
        hint: tr(context, 'profile.badgesEmptyHint'),
        action: tr(context, 'profile.badgesAll'),
        onAction: onOpenAll,
      );
    }
    return Padding(
      padding: const EdgeInsets.all(SocoTokens.space4),
      child: TravelBadgeGallery(
        earned: summary.earned!,
        levels: summary.levels,
        preview: preview,
      ),
    );
  }
}

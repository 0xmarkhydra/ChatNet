import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../api.dart';
import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../localization.dart';
import '../../data/my_travel_repository.dart';
import 'profile_badge_row.dart';
import 'profile_empty_tab.dart';
import 'profile_trip_ticket.dart';

/// Trips tab of the user's own profile (page 05): the trip that matters now,
/// the unlocked badges, then the other trips.
class ProfileTripsTab extends StatelessWidget {
  const ProfileTripsTab({
    super.key,
    required this.trips,
    required this.badges,
    required this.onOpenTrip,
    required this.onOpenBadges,
    required this.onCreateTrip,
    required this.onRetry,
  });

  final AsyncValue<MyTrips> trips;
  final Set<String> badges;
  final ValueChanged<Json> onOpenTrip;
  final VoidCallback onOpenBadges, onCreateTrip, onRetry;

  /// The current trip, else the next one, else the latest.
  static List<Json> _leadFirst(List<Json> trips) {
    final lead =
        trips.where((trip) => trip['current'] == true).firstOrNull ??
        trips.where((trip) => trip['timeGroup'] == 'current').firstOrNull ??
        // The list runs from the latest start date down.
        trips.where((trip) => trip['timeGroup'] == 'upcoming').lastOrNull ??
        trips.first;
    return [lead, ...trips.where((trip) => !identical(trip, lead))];
  }

  @override
  Widget build(BuildContext context) {
    final page = trips.value;
    if (page == null) {
      return trips.hasError
          ? ProfileEmptyTab(
              icon: LucideIcons.cloudOff,
              title: tr(context, 'profile.tripsFailed'),
              action: tr(context, 'common.retry'),
              onAction: onRetry,
            )
          : const Padding(
              padding: EdgeInsets.all(SocoTokens.space6),
              child: Center(child: CircularProgressIndicator()),
            );
    }
    final row = ProfileBadgeRow(codes: badges, onOpen: onOpenBadges);
    if (page.trips.isEmpty) {
      return ProfileEmptyTab(
        icon: LucideIcons.plane,
        title: tr(context, 'travelHub.noTrip'),
        hint: tr(context, 'profile.tripsEmptyHint'),
        action: tr(context, 'profile.travelCreateTrip'),
        onAction: onCreateTrip,
      );
    }
    final ordered = _leadFirst(page.trips);
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SocoTokens.space4,
        SocoTokens.space2,
        SocoTokens.space4,
        SocoTokens.space4,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (index, trip) in ordered.indexed) ...[
            ProfileTripTicket(
              key: ValueKey('profile-trip-${trip['ownerId']}-${trip['id']}'),
              trip: trip,
              onTap: () => onOpenTrip(trip),
            ),
            if (index == 0) row,
            const SizedBox(height: SocoTokens.space3),
          ],
        ],
      ),
    );
  }
}

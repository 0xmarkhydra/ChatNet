import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/profile/data/my_travel_repository.dart';
import 'package:soco/features/profile/models/travel_counts.dart';
import 'package:soco/features/profile/presentation/widgets/profile_badges_tab.dart';
import 'package:soco/features/profile/presentation/widgets/profile_trip_ticket.dart';
import 'package:soco/features/profile/presentation/widgets/profile_trips_tab.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

String day(int offset) => DateTime.now()
    .toUtc()
    .add(Duration(days: offset))
    .toIso8601String()
    .substring(0, 10);

Json trip(String id, int from, int to, {bool current = false}) => {
  'id': id,
  'ownerId': 1,
  'title': 'Trip $id',
  'destination': 'Đà Lạt',
  'startDate': day(from),
  'endDate': day(to),
  'current': current,
  'timeGroup': from > 0
      ? 'upcoming'
      : to < 0
      ? 'past'
      : 'current',
  'memberCount': 4,
};

Future<void> show(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(320, 1400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildSocoTheme(),
      home: Scaffold(body: SingleChildScrollView(child: child)),
    ),
  );
  await tester.pump();
}

Widget tripsTab(
  AsyncValue<MyTrips> trips, {
  VoidCallback? onCreate,
  VoidCallback? onRetry,
  ValueChanged<Json>? onOpen,
}) => ProfileTripsTab(
  trips: trips,
  badges: const {},
  onOpenTrip: onOpen ?? (_) {},
  onOpenBadges: () {},
  onCreateTrip: onCreate ?? () {},
  onRetry: onRetry ?? () {},
);

void main() {
  testWidgets('the trip under way leads and shows its day and members', (
    tester,
  ) async {
    Json? opened;
    await show(
      tester,
      tripsTab(
        AsyncData((
          trips: [
            trip('later', 20, 22),
            trip('next', 5, 8),
            trip('now', -2, 2, current: true),
            trip('old', -30, -28),
          ],
          hasMore: false,
        )),
        onOpen: (value) => opened = value,
      ),
    );
    final tickets = tester
        .widgetList<ProfileTripTicket>(find.byType(ProfileTripTicket))
        .map((ticket) => ticket.trip['id'])
        .toList();
    expect(tickets, ['now', 'later', 'next', 'old']);
    final context = tester.element(find.byType(ProfileTripsTab));
    expect(
      find.text(
        tr(
          context,
          'profile.tripOngoingDay',
        ).replaceFirst('{day}', '3').replaceFirst('{total}', '5'),
      ),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('profile-trip-progress')), findsOneWidget);
    expect(
      find.text(tr(context, 'feedx.members').replaceFirst('{n}', '4')),
      findsNWidgets(4),
    );
    await tester.tap(find.text('Trip now'));
    expect(opened?['id'], 'now');
    expect(tester.takeException(), isNull);
  });

  testWidgets('without a current trip the nearest one leads', (tester) async {
    await show(
      tester,
      tripsTab(
        AsyncData((
          trips: [trip('later', 20, 22), trip('next', 5, 8)],
          hasMore: false,
        )),
      ),
    );
    expect(
      tester
          .widget<ProfileTripTicket>(find.byType(ProfileTripTicket).first)
          .trip['id'],
      'next',
    );
    expect(find.byKey(const ValueKey('profile-trip-progress')), findsNothing);
  });

  testWidgets('no trips and a failed load are different screens', (
    tester,
  ) async {
    var created = 0, retried = 0;
    await show(
      tester,
      tripsTab(
        const AsyncData((trips: <Json>[], hasMore: false)),
        onCreate: () => created++,
      ),
    );
    var context = tester.element(find.byType(ProfileTripsTab));
    expect(find.text(tr(context, 'travelHub.noTrip')), findsOneWidget);
    await tester.tap(find.byType(FilledButton));
    expect(created, 1);

    await show(
      tester,
      tripsTab(
        AsyncError<MyTrips>('offline', StackTrace.empty),
        onRetry: () => retried++,
      ),
    );
    context = tester.element(find.byType(ProfileTripsTab));
    expect(find.text(tr(context, 'profile.tripsFailed')), findsOneWidget);
    expect(find.text(tr(context, 'travelHub.noTrip')), findsNothing);
    await tester.tap(find.byType(FilledButton));
    expect(retried, 1);
  });

  testWidgets('badges are called empty only when the total is known', (
    tester,
  ) async {
    Future<BuildContext> pump(Json passport) async {
      await show(
        tester,
        ProfileBadgesTab(
          counts: AsyncData(TravelCounts.fromResponse(passport)),
          preview: false,
          onOpenAll: () {},
          onRetry: () {},
        ),
      );
      return tester.element(find.byType(ProfileBadgesTab));
    }

    var context = await pump({'geographyStatus': 'ready', 'badges': []});
    expect(find.text(tr(context, 'profile.badgesEmpty')), findsOneWidget);
    context = await pump({'geographyStatus': 'unavailable'});
    expect(find.text(tr(context, 'profile.badgesEmpty')), findsNothing);
    expect(find.text(tr(context, 'travel.summaryUnavailable')), findsOneWidget);
    context = await pump({
      'geographyStatus': 'ready',
      'badges': ['first_checkin'],
    });
    expect(find.byKey(const ValueKey('badge-first_checkin')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

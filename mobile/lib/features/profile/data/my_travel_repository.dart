import '../../../api.dart';
import '../models/travel_counts.dart';

typedef MyTrips = ({List<Json> trips, bool hasMore});

Future<TravelCounts?> loadTravelPassport(Api api) async {
  final username = api.user['username']?.toString().trim() ?? '';
  if (username.isEmpty) return null;
  if (api.isDemo && api.user['demoPassport'] == null) return null;
  final result = api.isDemo
      ? object(api.user['demoPassport'])
      : object(
          await api.request(
            'GET',
            '/api/feed/travel/passports/${Uri.encodeComponent(username)}',
          ),
        );
  // Do not present a response for a different user as the owner's summary.
  if (result['isOwner'] != true) return null;
  return TravelCounts.fromResponse(result);
}

/// Trips the user owns or has joined, latest start date first.
Future<MyTrips> loadMyTrips(Api api) async {
  if (api.isDemo) {
    final passport = api.user['demoPassport'];
    final current = passport is Json ? passport['currentTrip'] : null;
    return (trips: [if (current is Json) current], hasMore: false);
  }
  final page = object(
    await api.request('GET', '/api/feed/travel/me/trips?limit=20'),
  );
  return (
    trips: objects(page['trips']),
    hasMore: page['nextCursor']?.toString().isNotEmpty ?? false,
  );
}

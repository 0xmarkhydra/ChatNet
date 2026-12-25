import 'passport_book.dart';
import 'travel_badge_level.dart';

/// The owner's passport totals. A field the server does not know is null.
class TravelCounts {
  const TravelCounts({
    required this.partial,
    required this.provinces,
    required this.total,
    required this.countries,
    required this.trips,
    required this.earned,
    required this.levels,
    required this.current,
    required this.book,
  });

  factory TravelCounts.fromResponse(Map<String, dynamic> response) {
    int? count(String field) {
      final value = response[field];
      return value is int && value >= 0 ? value : null;
    }

    final status = response['geographyStatus'];
    final showGeography = status == 'ready' || status == 'partial';
    final provinces = showGeography ? count('provincesVisited') : null;
    final total = count('provincesTotal');
    return TravelCounts(
      partial: status == 'partial',
      provinces: provinces,
      total: provinces != null && total != null && total >= provinces
          ? total
          : null,
      countries: showGeography ? count('countriesCount') : null,
      trips: count('tripsCount'),
      earned: showGeography && response['badges'] is List
          ? (response['badges'] as List).whereType<String>().toSet()
          : null,
      levels: showGeography
          ? TravelBadgeLevel.parse(response['badgeLevels'])
          : const [],
      current: response['currentTrip'] is Map<String, dynamic>
          ? response['currentTrip'] as Map<String, dynamic>
          : null,
      book: PassportBook.fromResponse(response),
    );
  }

  final bool partial;
  final int? provinces;
  final int? total;
  final int? countries;
  final int? trips;
  final Set<String>? earned;
  final List<TravelBadgeLevel> levels;
  int? get badges => earned == null
      ? null
      : earned!.length + levels.where((badge) => badge.level > 0).length;
  final Map<String, dynamic>? current;
  final PassportBook book;

  bool get hasGeography => provinces != null || countries != null;
}

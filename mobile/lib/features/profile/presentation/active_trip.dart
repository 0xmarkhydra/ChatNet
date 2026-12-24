import '../../../api.dart';
import 'journey_data.dart';

/// The signed-in person's trip in progress, as the passport reports it, and
/// where today's plan starts. Drives the Travel Mode banner.
class ActiveTrip {
  const ActiveTrip({
    required this.trip,
    this.todayStageId,
    this.day,
    this.total,
  });

  final Json trip;

  /// First stop planned for today or later, so the trip opens on today.
  final Object? todayStageId;

  /// 1-based day of the trip and its length, when the trip has both dates.
  final int? day;
  final int? total;

  String get title {
    final title = (trip['title'] ?? '').toString().trim();
    return title.isNotEmpty
        ? title
        : (trip['destination'] ?? '').toString().trim();
  }
}

DateTime? _date(Object? value) {
  final text = (value ?? '').toString();
  if (text.length < 10) return null;
  final parsed = DateTime.tryParse(text.substring(0, 10));
  return parsed == null
      ? null
      : DateTime.utc(parsed.year, parsed.month, parsed.day);
}

/// Day [now] falls on within [trip], or null when the trip has no usable dates.
/// Returns (0, total) before the start and (total + 1, total) after the end.
(int, int)? tripDay(Json trip, DateTime now) {
  final start = _date(trip['startDate']);
  final end = _date(trip['endDate']);
  if (start == null || end == null || end.isBefore(start)) return null;
  final today = DateTime.utc(now.year, now.month, now.day);
  final total = end.difference(start).inDays + 1;
  final day = today.difference(start).inDays + 1;
  return (day.clamp(0, total + 1), total);
}

/// Loads the trip in progress, or null when there is none, the passport is
/// not the person's own, or it cannot be loaded. [now] is for tests.
Future<ActiveTrip?> loadActiveTrip(Api api, {DateTime? now}) async {
  final clock = (now ?? DateTime.now()).toUtc();
  final today = clock.toIso8601String().substring(0, 10);
  Json? current;
  List<Json> stages = const [];
  if (api.isDemo) {
    final passport = api.user['demoPassport'];
    if (passport is! Json || passport['isOwner'] != true) return null;
    final trip = passport['currentTrip'];
    if (trip is! Json) return null;
    current = trip;
  } else {
    final data = JourneyData(api);
    await data.fetch('passport');
    final trip = data.passport['currentTrip'];
    if (trip is! Json) return null;
    current = trip;
    final id = trip['id'];
    if (id is String) {
      await data.fetchStages(id);
      stages = data.stages;
    }
  }
  final span = tripDay(current, clock);
  // The passport names the current trip; dates, when present, must agree.
  if (span != null && (span.$1 < 1 || span.$1 > span.$2)) return null;
  return ActiveTrip(
    trip: current,
    todayStageId: upcomingJourneyStages(stages, today).firstOrNull?['id'],
    day: span?.$1,
    total: span?.$2,
  );
}

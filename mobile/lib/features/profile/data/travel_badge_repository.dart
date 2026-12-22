import '../../../api.dart';
import '../models/travel_badge_models.dart';

/// Reads the owner's travel badges from the passport summary and saves the
/// pinned badge. Only the owner's own passport is shown as theirs.
class TravelBadgeRepository {
  const TravelBadgeRepository(this.api);

  final Api api;

  Future<TravelBadgeBoard?> load() async {
    final username = api.user['username']?.toString().trim() ?? '';
    if (username.isEmpty) return null;
    final result = object(
      await api.request(
        'GET',
        '/api/feed/travel/passports/${Uri.encodeComponent(username)}',
      ),
    );
    if (result['isOwner'] != true) return null;
    return TravelBadgeBoard.fromPassport(result);
  }

  /// Pins [badgeId], or clears the pin when it is null.
  Future<void> pin(String? badgeId) => api.request(
    'PUT',
    '/api/feed/travel/me/pinned-badge',
    {'badge': badgeId ?? ''},
  );
}

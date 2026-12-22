/// Demo-mode travel passport for the badges screen. Nothing leaves the
/// device; the shape matches GET /api/feed/travel/passports/{username}.
class TravelBadgeDemo {
  String? pinned = 'east_asia';

  static const _badges = [
    {
      'id': 'departure',
      'rarity': 'common',
      'xp': 100,
      'current': 1,
      'target': 1,
      'unlocked': true,
      'unlockedAt': '2026-03-02T08:00:00Z',
    },
    {
      'id': 'cross_vietnam',
      'rarity': 'rare',
      'xp': 250,
      'current': 10,
      'target': 10,
      'unlocked': true,
      'unlockedAt': '2026-07-14T08:00:00Z',
    },
    {
      'id': 'east_asia',
      'rarity': 'epic',
      'xp': 500,
      'current': 3,
      'target': 3,
      'unlocked': true,
      'unlockedAt': '2026-12-18T08:00:00Z',
    },
    {
      'id': 'ten_countries',
      'rarity': 'epic',
      'xp': 500,
      'current': 7,
      'target': 10,
      'unlocked': false,
    },
    {
      'id': 'local_food',
      'rarity': 'rare',
      'xp': 250,
      'current': 0,
      'target': 0,
      'unlocked': false,
      'rulePending': true,
    },
    {
      'id': 'global_explorer',
      'rarity': 'legendary',
      'xp': 1000,
      'current': 7,
      'target': 25,
      'unlocked': false,
    },
  ];

  /// Answers the two badge routes, or null for any other path.
  Object? handle(
    String method,
    String path,
    Map<String, dynamic> body,
    String owner,
  ) {
    if (method == 'PUT' && path == '/api/feed/travel/me/pinned-badge') {
      final badge = body['badge'];
      pinned = badge is String && badge.isNotEmpty ? badge : null;
      return {'badge': badge};
    }
    const prefix = '/api/feed/travel/passports/';
    if (method != 'GET' || !path.startsWith(prefix)) return null;
    final name = Uri.decodeComponent(path.substring(prefix.length));
    if (name.contains('/')) return null;
    final unlocked = {'departure', 'cross_vietnam', 'east_asia'};
    return {
      'isOwner': name == owner,
      'visibility': 'counts',
      'geographyStatus': 'ready',
      'provincesVisited': 10,
      'provincesTotal': 34,
      'countriesCount': 7,
      'tripsCount': 2,
      'badgeProgress': _badges,
      'level': {'xp': 850, 'level': 1, 'levelAt': 500, 'nextLevelAt': 1200},
      if (unlocked.contains(pinned)) 'pinnedBadge': pinned,
    };
  }
}

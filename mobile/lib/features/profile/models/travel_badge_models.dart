/// Sovo design page 07b: travel badges as the feed service reports them.
/// Progress comes from verified check-ins; the app never decides unlocks.
enum TravelBadgeRarity { common, rare, epic, legendary }

enum TravelBadgeState { unlocked, pinned, inProgress, locked, comingSoon }

class TravelBadge {
  const TravelBadge({
    required this.id,
    required this.rarity,
    required this.xp,
    required this.current,
    required this.target,
    required this.unlocked,
    this.unlockedAt,
    this.rulePending = false,
  });

  /// Ids the app has art and copy for, in the design's order.
  static const knownIds = [
    'departure',
    'cross_vietnam',
    'east_asia',
    'ten_countries',
    'local_food',
    'global_explorer',
  ];

  static const _assets = {
    'departure': 'khoi_hanh',
    'cross_vietnam': 'xuyen_viet',
    'east_asia': 'dong_a',
    'ten_countries': 'muoi_quoc_gia',
    'local_food': 'am_thuc',
    'global_explorer': 'toan_cau',
  };

  final String id;
  final TravelBadgeRarity rarity;
  final int xp;
  final int current;
  final int target;
  final bool unlocked;
  final DateTime? unlockedAt;
  final bool rulePending;

  String get baseAsset => 'assets/travel_badges/${_assets[id]}_base.png';
  String get emblemAsset => 'assets/travel_badges/${_assets[id]}_emblem.png';

  /// 0..1 progress for the bar under a badge that is not unlocked yet.
  double get progress =>
      target <= 0 ? 0 : (current / target).clamp(0, 1).toDouble();

  bool get isRare => rarity != TravelBadgeRarity.common;

  TravelBadgeState stateFor(String? pinnedId) {
    if (rulePending) return TravelBadgeState.comingSoon;
    if (unlocked) {
      return pinnedId == id
          ? TravelBadgeState.pinned
          : TravelBadgeState.unlocked;
    }
    return current > 0 ? TravelBadgeState.inProgress : TravelBadgeState.locked;
  }

  static TravelBadge? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final id = raw['id'];
    if (id is! String || !_assets.containsKey(id)) return null;
    int count(String key) {
      final v = raw[key];
      return v is int && v >= 0 ? v : 0;
    }

    final rarity = TravelBadgeRarity.values.firstWhere(
      (r) => r.name == raw['rarity'],
      orElse: () => TravelBadgeRarity.common,
    );
    final at = raw['unlockedAt'];
    return TravelBadge(
      id: id,
      rarity: rarity,
      xp: count('xp'),
      current: count('current'),
      target: count('target'),
      unlocked: raw['unlocked'] == true && raw['rulePending'] != true,
      unlockedAt: at is String ? DateTime.tryParse(at) : null,
      rulePending: raw['rulePending'] == true,
    );
  }
}

/// Travel level from the XP meter: Lv.1 Đồng 500 … Lv.5 Kim cương 5000.
class TravelLevel {
  const TravelLevel({
    required this.xp,
    required this.level,
    required this.levelAt,
    this.nextLevelAt,
  });

  static const thresholds = [500, 1200, 2000, 3000, 5000];

  final int xp;
  final int level;
  final int levelAt;
  final int? nextLevelAt;

  double get progress {
    final next = nextLevelAt;
    if (next == null) return 1;
    if (next <= levelAt) return 0;
    return ((xp - levelAt) / (next - levelAt)).clamp(0, 1).toDouble();
  }

  static TravelLevel fromJson(Object? raw) {
    int count(String key) {
      final v = raw is Map ? raw[key] : null;
      return v is int && v >= 0 ? v : 0;
    }

    final level = count('level').clamp(0, thresholds.length);
    final next = count('nextLevelAt');
    return TravelLevel(
      xp: count('xp'),
      level: level,
      levelAt: count('levelAt'),
      nextLevelAt: next > 0 ? next : null,
    );
  }
}

class TravelBadgeBoard {
  const TravelBadgeBoard({
    required this.badges,
    required this.level,
    this.pinnedId,
    this.geographyReady = true,
  });

  final List<TravelBadge> badges;
  final TravelLevel level;
  final String? pinnedId;

  /// False when check-ins could not be counted, so zeros are not real.
  final bool geographyReady;

  int get unlockedCount => badges.where((b) => b.unlocked).length;

  TravelBadge? get pinned {
    for (final b in badges) {
      if (b.id == pinnedId && b.unlocked) return b;
    }
    return null;
  }

  TravelBadgeBoard withPinned(String? id) => TravelBadgeBoard(
    badges: badges,
    level: level,
    pinnedId: id,
    geographyReady: geographyReady,
  );

  /// Null when the response has no badge data (not the owner's details).
  static TravelBadgeBoard? fromPassport(Map response) {
    final raw = response['badgeProgress'];
    if (raw is! List) return null;
    final byId = {
      for (final b in raw.map(TravelBadge.fromJson).whereType<TravelBadge>())
        b.id: b,
    };
    final pinned = response['pinnedBadge'];
    final status = response['geographyStatus'];
    return TravelBadgeBoard(
      badges: [for (final id in TravelBadge.knownIds) ?byId[id]],
      level: TravelLevel.fromJson(response['level']),
      pinnedId: pinned is String && pinned.isNotEmpty ? pinned : null,
      geographyReady: status == 'ready' || status == 'partial',
    );
  }
}

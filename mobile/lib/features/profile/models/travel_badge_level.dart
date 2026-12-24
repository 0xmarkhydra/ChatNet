import '../../../core/i18n/travel_badge_messages.dart';

/// Progress of one leveled travel badge. The server owns the conditions.
class TravelBadgeLevel {
  const TravelBadgeLevel({
    required this.code,
    required this.level,
    required this.value,
    required this.goals,
  });

  final String code;

  /// 0 is locked; 1 to 5 run from bronze to diamond.
  final int level;
  final int value;
  final List<int> goals;

  static const names = ['Bronze', 'Silver', 'Gold', 'Platinum', 'Diamond'];

  /// Skips malformed entries and codes this version has no artwork for.
  static List<TravelBadgeLevel> parse(Object? response) => [
    if (response is List)
      for (final item in response)
        if (item
            case {
              'code': final String code,
              'level': final int level,
              'value': final int value,
              'goals': final List goals,
            }
            when travelBadgeMessages['vi']!.containsKey('travel.badge_$code') &&
                level >= 0 &&
                level <= names.length &&
                value >= 0 &&
                goals.length == names.length &&
                goals.every((goal) => goal is int && goal > 0))
          TravelBadgeLevel(
            code: code,
            level: level,
            value: value,
            goals: goals.cast<int>(),
          ),
  ];
}

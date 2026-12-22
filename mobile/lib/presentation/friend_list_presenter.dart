import '../models/json_readers.dart';

enum FriendListFilter { all, online, favorites }

class FriendPreview {
  const FriendPreview({
    required this.name,
    required this.username,
    required this.online,
    required this.favorite,
    required this.blockedByMe,
    required this.blockedByOther,
  });

  final String name;
  final String username;
  final bool online;
  final bool favorite;
  final bool blockedByMe;
  final bool blockedByOther;

  factory FriendPreview.fromJson(JsonMap person) => FriendPreview(
    name:
        (person['nickname']?.toString().isNotEmpty == true
                ? person['nickname']
                : person['displayName'] ?? person['username'] ?? '')
            .toString(),
    username: person['username']?.toString() ?? '',
    online: person['online'] == true,
    favorite: person['favorite'] == true || person['isFavorite'] == true,
    blockedByMe: person['blockedByMe'] == true,
    blockedByOther: person['blockedByOther'] == true,
  );
}

/// A-Z search and badges are presentation-only; the original JsonMap is
/// retained for the existing native friend action sheet.
List<JsonMap> filterFriends(
  Iterable<JsonMap> friends, {
  String query = '',
  FriendListFilter filter = FriendListFilter.all,
}) {
  final needle = query.trim().toLowerCase();
  final result = [
    for (final friend in friends)
      if (_matches(FriendPreview.fromJson(friend), needle, filter)) friend,
  ];
  if (filter == FriendListFilter.all) {
    final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
    int activity(JsonMap person) {
      if (person['blockedByMe'] == true || person['blockedByOther'] == true) {
        return 0;
      }
      if (person['online'] == true) return now + 1;
      final since = person['offlineSince'];
      return since is int && since > 0 && since <= now ? since : 0;
    }

    result.sort((a, b) {
      final order = activity(b).compareTo(activity(a));
      if (order != 0) return order;
      return FriendPreview.fromJson(a).name.toLowerCase().compareTo(
        FriendPreview.fromJson(b).name.toLowerCase(),
      );
    });
  }
  return result;
}

bool _matches(FriendPreview friend, String needle, FriendListFilter filter) {
  if (needle.isNotEmpty &&
      !'${friend.name} ${friend.username}'.toLowerCase().contains(needle)) {
    return false;
  }
  return switch (filter) {
    FriendListFilter.all => true,
    FriendListFilter.online => friend.online,
    FriendListFilter.favorites => friend.favorite,
  };
}

String friendPresenceLabel(
  JsonMap person,
  DateTime now,
  String Function(String) translate,
) {
  if (person['blockedByMe'] == true || person['blockedByOther'] == true) {
    return translate('contacts.offline');
  }
  if (person['online'] == true) return translate('contacts.online');
  final since = person['offlineSince'];
  if (since is! int || since <= 0) return translate('contacts.offline');
  final seconds = now.millisecondsSinceEpoch ~/ 1000 - since;
  if (seconds < 0 || seconds > Duration.secondsPerDay * 7) {
    return translate('contacts.offline');
  }
  final elapsed = Duration(seconds: seconds);
  if (elapsed.inMinutes == 0) return translate('contacts.justNow');
  final (key, count) = elapsed.inHours == 0
      ? ('contacts.minutesAgo', elapsed.inMinutes)
      : elapsed.inDays == 0
      ? ('contacts.hoursAgo', elapsed.inHours)
      : ('contacts.daysAgo', elapsed.inDays);
  return translate(key).replaceAll('{n}', count.toString());
}

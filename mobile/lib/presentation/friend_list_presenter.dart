import '../chat_mentions.dart' show foldMentionText;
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
  final needle = foldMentionText(query.trim());
  final result = [
    for (final friend in friends)
      if (_matches(friend, needle, filter)) friend,
  ];
  // Keep the dedicated online and favorites filters in server order.
  if (filter == FriendListFilter.all) {
    result.sort((a, b) {
      final left = FriendPreview.fromJson(a);
      final right = FriendPreview.fromJson(b);
      if (left.online != right.online) return left.online ? -1 : 1;
      return left.name.toLowerCase().compareTo(right.name.toLowerCase());
    });
  }
  return result;
}

bool _matches(JsonMap person, String needle, FriendListFilter filter) {
  final friend = FriendPreview.fromJson(person);
  if (needle.isNotEmpty) {
    final displayName = person['displayName']?.toString() ?? '';
    final matchesName = foldMentionText('${friend.name} ${friend.username}')
        .contains(needle);
    if (!matchesName &&
        (displayName == friend.name ||
            !foldMentionText(displayName).contains(needle))) {
      return false;
    }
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

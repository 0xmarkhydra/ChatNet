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
  // PWA only sorts the alphabetical tab. Online and favorite tabs preserve server order.
  if (filter == FriendListFilter.all) {
    result.sort(
      (a, b) => FriendPreview.fromJson(a).name.toLowerCase().compareTo(
        FriendPreview.fromJson(b).name.toLowerCase(),
      ),
    );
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

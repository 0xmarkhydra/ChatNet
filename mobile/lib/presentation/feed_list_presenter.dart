import '../models/json_readers.dart';

/// Feed search is a local presentation filter. Server pagination and the
/// saved-post scope remain owned by FeedNotifier/the existing API controller.
List<JsonMap> filterFeedPosts(Iterable<JsonMap> posts, {String query = ''}) {
  final needle = query.trim().toLowerCase();
  if (needle.isEmpty) return List<JsonMap>.of(posts);
  return [
    for (final post in posts)
      if ([
        post['author'],
        post['authorDisplayName'],
        post['content'],
      ].where((part) => part != null).join(' ').toLowerCase().contains(needle))
        post,
  ];
}

/// Repeated quick reposts of one post share a single feed slot, but the
/// original post stays in the feed so readers can still find it. Quotes remain
/// separate posts.
List<JsonMap> collapseQuickReposts(Iterable<JsonMap> items) {
  final seenPosts = <int>{};
  final seenReposts = <int>{};
  return [
    for (final post in items)
      if (post['repostKind'] == 'quick' && post['originalPost'] is Map
          ? seenReposts.add(
              ((post['originalPost'] as Map)['id'] as num).toInt(),
            )
          : seenPosts.add((post['id'] as num).toInt()))
        post,
  ];
}

/// Single-entry view projection. The caller replaces the accepted snapshot
/// instead of mutating it; the returned list is read-only by convention.
class CommunityDirectoryProjection {
  List<JsonMap>? _source;
  String? _query;
  List<JsonMap> _visible = const [];

  List<JsonMap> select(List<JsonMap> rooms, String normalizedQuery) {
    if (identical(_source, rooms) && _query == normalizedQuery) {
      return _visible;
    }
    final visible = normalizedQuery.isEmpty
        ? List<JsonMap>.of(rooms)
        : rooms
              .where(
                (room) => (room['name']?.toString() ?? '')
                    .toLowerCase()
                    .contains(normalizedQuery),
              )
              .toList();
    visible.sort(
      (a, b) =>
          (a['name']?.toString() ?? '').compareTo(b['name']?.toString() ?? ''),
    );
    _source = rooms;
    _query = normalizedQuery;
    _visible = visible;
    return visible;
  }

  void clear() {
    _source = null;
    _query = null;
    _visible = const [];
  }
}

/// Project a single accepted story snapshot into display groups. Preserve
/// within-group chronological order, own-first and unseen-first priority.
/// Parse each timestamp once and evaluate group priority once.
List<List<JsonMap>> groupFeedStories(
  List<JsonMap> stories,
  Set<int> seen,
  Object? username,
) {
  if (stories.isEmpty) return [];
  if (stories.length == 1) {
    return [
      [stories.first],
    ];
  }
  final byAuthor = <String, List<JsonMap>>{};
  final times = <String, int>{};
  int time(JsonMap story) {
    final raw = story['createdAt']?.toString() ?? '';
    return times.putIfAbsent(
      raw,
      () => DateTime.tryParse(raw)?.millisecondsSinceEpoch ?? 0,
    );
  }

  for (final story in stories) {
    (byAuthor[story['author']?.toString() ?? ''] ??= []).add(story);
  }
  final groups =
      <({List<JsonMap> items, bool own, bool unseen, int lastTime})>[];
  for (final group in byAuthor.values) {
    group.sort((a, b) => time(a).compareTo(time(b)));
    groups.add((
      items: group,
      own: group.first['author'] == username,
      unseen: group.any((story) => !seen.contains(story['id'])),
      lastTime: time(group.last),
    ));
  }
  groups.sort((a, b) {
    if (a.own != b.own) return a.own ? -1 : 1;
    if (a.unseen != b.unseen) return a.unseen ? -1 : 1;
    return b.lastTime.compareTo(a.lastTime);
  });
  return [for (final group in groups) group.items];
}

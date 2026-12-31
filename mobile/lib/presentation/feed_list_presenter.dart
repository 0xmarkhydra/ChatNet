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

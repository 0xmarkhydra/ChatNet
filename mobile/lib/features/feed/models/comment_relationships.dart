import '../../../models/json_readers.dart';

/// Index the accepted comment snapshot once per view. Counts are direct
/// children (not descendants), using the same raw-ID equality as the UI.
({Map<Object?, JsonMap> byId, Map<Object?, int> replyCounts})
indexFeedCommentRelationships(Iterable<JsonMap> comments) {
  final byId = <Object?, JsonMap>{};
  final replyCounts = <Object?, int>{};
  for (final comment in comments) {
    byId[comment['id']] = comment;
    final parentId = comment['parentId'];
    replyCounts[parentId] = (replyCounts[parentId] ?? 0) + 1;
  }
  return (byId: byId, replyCounts: replyCounts);
}

/// Flatten an already ordered reply branch depth-first without moving the
/// pending list's front on each step. The ancestor set belongs to the caller;
/// keep visits local to this branch so sibling branches retain their behavior.
List<JsonMap> flattenFeedCommentBranch(
  JsonMap root,
  Set<Object?> ancestors,
  List<JsonMap> Function(Object? id) childrenInOrder,
) {
  final visited = <Object?>{...ancestors, root['id']};
  final result = <JsonMap>[root];
  final pending = childrenInOrder(root['id']).reversed.toList();
  while (pending.isNotEmpty) {
    final next = pending.removeLast();
    if (!visited.add(next['id'])) continue;
    result.add(next);
    pending.addAll(childrenInOrder(next['id']).reversed);
  }
  return result;
}

/// Group the accepted snapshot and sort roots with the legacy wire ordering.
List<List<JsonMap>> groupFeedCommentThreads(
  List<JsonMap> comments, {
  required String sort,
}) {
  int id(JsonMap comment) => (comment['id'] as num?)?.toInt() ?? 0;

  final threads = <int, List<JsonMap>>{};
  final rootsById = <int, int>{};
  final ordered = [...comments]..sort((a, b) => id(a).compareTo(id(b)));
  for (final comment in ordered) {
    final commentId = id(comment);
    final parentId = (comment['parentId'] as num?)?.toInt();
    final rootId = rootsById[parentId] ?? commentId;
    rootsById[commentId] = rootId;
    (threads[rootId] ??= []).add(comment);
  }
  // Cache only timestamps actually compared (engagement can avoid dates).
  Map<String, DateTime?>? dates;
  DateTime? date(JsonMap comment) {
    final raw = comment['createdAt']?.toString() ?? '';
    return (dates ??= {}).putIfAbsent(raw, () => DateTime.tryParse(raw));
  }

  final byEngagement = sort == 'engagement';
  final newestFirst = sort != 'oldest';
  int score(JsonMap root, int size) =>
      ((root['likes'] as num?)?.toInt() ?? 0) +
      ((root['threadReplyCount'] as num?)?.toInt() ?? size - 1);
  return threads.values.toList()..sort((left, right) {
    final a = left.first;
    final b = right.first;
    if (byEngagement) {
      final difference = score(b, right.length) - score(a, left.length);
      if (difference != 0) return difference;
    }
    final aDate = date(a);
    final bDate = date(b);
    final byDate = aDate != null && bDate != null ? aDate.compareTo(bDate) : 0;
    final order = byDate == 0 ? id(a).compareTo(id(b)) : byDate;
    return newestFirst ? -order : order;
  });
}

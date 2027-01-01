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

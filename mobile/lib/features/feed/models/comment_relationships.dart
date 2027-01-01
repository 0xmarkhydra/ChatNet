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

import '../../../api.dart';
import '../models/story_reply_reference.dart';

/// Resolve only active server-authorized references; never cache media on disk.
Future<Map<int, StoryReplyReference>> readStoryReplyReferences(
  Api api,
  List<int> ids,
) async {
  final generation = api.generation;
  final unique = ids.where((id) => id > 0).toSet().toList();
  final result = <int, StoryReplyReference>{};
  for (var offset = 0; offset < unique.length; offset += 50) {
    if (api.generation != generation || api.session == null) return {};
    final batch = unique.skip(offset).take(50).toList();
    final rows = objects(
      await api.request(
        'GET',
        '/api/stories/references?ids=${batch.join(',')}',
      ),
    );
    if (api.generation != generation || api.session == null) return {};
    final now = DateTime.now();
    for (final row in rows) {
      final id = row['id'];
      if (id is int &&
          batch.contains(id) &&
          activeStoryReplyReference(row, now)) {
        result[id] = row;
      }
    }
  }
  return result;
}

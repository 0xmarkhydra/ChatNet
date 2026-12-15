import 'dart:math' as math;

import '../../../api.dart';

String currentPostReaction(Json post) {
  if (post['liked'] != true) return '';
  final emoji = post['myReaction']?.toString() ?? '';
  return emoji.isEmpty ? '👍' : emoji;
}

String togglePostReactionEmoji(Json post) {
  final current = currentPostReaction(post);
  return current.isEmpty ? '❤️' : current;
}

/// Only reaction fields are patched: comments, media and save state stay intact.
Json postReactionFields(Json post) => {
  'liked': post['liked'] == true,
  'myReaction': currentPostReaction(post).isEmpty
      ? null
      : currentPostReaction(post),
  'likes': (post['likes'] as num?)?.toInt() ?? 0,
  'reactions': objects(post['reactions']),
};

Json optimisticPostReaction(Json post, String emoji) {
  final previous = currentPostReaction(post);
  final next = previous == emoji ? '' : emoji;
  final counts = <String, int>{
    for (final reaction in objects(post['reactions']))
      reaction['emoji'].toString(): (reaction['count'] as num?)?.toInt() ?? 0,
  };
  if (previous.isNotEmpty) {
    counts[previous] = math.max(0, (counts[previous] ?? 0) - 1);
  }
  if (next.isNotEmpty) counts[next] = (counts[next] ?? 0) + 1;
  final delta = (next.isEmpty ? 0 : 1) - (previous.isEmpty ? 0 : 1);
  return {
    'liked': next.isNotEmpty,
    'myReaction': next.isEmpty ? null : next,
    'likes': math.max(0, ((post['likes'] as num?)?.toInt() ?? 0) + delta),
    'reactions': [
      for (final entry in counts.entries)
        if (entry.value > 0) {'emoji': entry.key, 'count': entry.value},
    ],
  };
}

bool matchesPostReaction(Json post, Json patch) =>
    currentPostReaction(post) == currentPostReaction(patch) &&
    post['likes'] == patch['likes'];

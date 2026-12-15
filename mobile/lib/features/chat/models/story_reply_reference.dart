typedef StoryReplyReference = Map<String, dynamic>;

int? messageStoryReplyId(Map<String, dynamic> message) {
  final id = message['replyToStoryId'];
  return message['deleted'] != true && id is int && id > 0 ? id : null;
}

DateTime? storyReplyExpiry(StoryReplyReference story) =>
    DateTime.tryParse(story['expiresAt']?.toString() ?? '');

bool activeStoryReplyReference(StoryReplyReference story, DateTime now) {
  final id = story['id'];
  final author = story['author'];
  final attachment = story['attachment'];
  return id is int &&
      id > 0 &&
      author is String &&
      author.isNotEmpty &&
      story['createdAt'] is String &&
      storyReplyExpiry(story)?.isAfter(now) == true &&
      (story['text'] is String ||
          (attachment is Map &&
              ['image', 'video'].contains(attachment['kind'])));
}

StoryReplyReference? findStoryReplyReference(
  Map<int, StoryReplyReference> stories,
  int id,
  String? author,
) {
  final story = stories[id];
  if (story == null ||
      author == null ||
      author.isEmpty ||
      story['id'] != id ||
      !activeStoryReplyReference(story, DateTime.now()) ||
      (story['author'] as String).toLowerCase() != author.toLowerCase()) {
    return null;
  }
  return story;
}

String? storyReplyImageUrl(StoryReplyReference story, Uri base) {
  final attachment = story['attachment'];
  if (attachment is! Map || attachment['kind'] != 'image') return null;
  final value = attachment['url'];
  if (value is! String || value.isEmpty) return null;
  try {
    final uri = base.resolve(value);
    if (uri.userInfo.isNotEmpty || uri.host.isEmpty) return null;
    if (uri.scheme == 'https' ||
        (uri.scheme == 'http' &&
            base.scheme == 'http' &&
            uri.origin == base.origin)) {
      return uri.toString();
    }
  } catch (_) {
    return null;
  }
  return null;
}

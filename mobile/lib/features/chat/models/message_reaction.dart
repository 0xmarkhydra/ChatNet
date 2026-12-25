/// The emoji the viewer has on a message, if any.
String? mineReactionEmoji(List<Map<String, dynamic>> reactions) => reactions
    .where((row) => row['mine'] == true)
    .firstOrNull?['emoji']
    ?.toString();

/// The API toggles a single reaction per viewer, including removing the same emoji.
List<Map<String, dynamic>> optimisticMessageReactions(
  List<Map<String, dynamic>> current,
  String emoji,
) {
  final previous = current.where((row) => row['mine'] == true).firstOrNull;
  final remove = previous?['emoji'] == emoji;
  final next = <Map<String, dynamic>>[];
  var added = false;
  for (final row in current) {
    final mine = row['mine'] == true;
    final selected = !remove && row['emoji'] == emoji;
    final count =
        (row['count'] as num? ?? 0).toInt() -
        (mine ? 1 : 0) +
        (selected ? 1 : 0);
    if (selected) added = true;
    if (count > 0) next.add({...row, 'count': count, 'mine': selected});
  }
  if (!remove && !added) {
    next.add({'emoji': emoji, 'count': 1, 'mine': true});
  }
  return next;
}

/// True when an update only changed a message's reactions, so the open
/// timeline can patch it in place instead of reloading. Media links are
/// re-signed for every delivery, so attachments compare by identity.
bool isReactionOnlyUpdate(
  Map<String, dynamic> before,
  Map<String, dynamic> after,
) {
  if (before['id'] == null || before['id'] != after['id']) return false;
  const ignored = {'reactions', 'attachments'};
  final keys = {...before.keys, ...after.keys}.difference(ignored);
  for (final key in keys) {
    if (!_sameJson(before[key], after[key])) return false;
  }
  List<Object?> media(Map<String, dynamic> message) => [
    for (final item in (message['attachments'] as List? ?? const []))
      if (item is Map) item['storageRef'] ?? item['id'] ?? item['name'],
  ];
  return _sameJson(media(before), media(after));
}

bool _sameJson(Object? a, Object? b) {
  if (a is Map && b is Map) {
    if (a.length != b.length) return false;
    for (final key in a.keys) {
      if (!b.containsKey(key) || !_sameJson(a[key], b[key])) return false;
    }
    return true;
  }
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!_sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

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

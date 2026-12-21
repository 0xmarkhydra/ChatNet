import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/models/message_reaction.dart';

void main() {
  test('adds, switches and removes one reaction without mutating input', () {
    final initial = [
      <String, dynamic>{'emoji': '❤️', 'count': 2, 'mine': false},
    ];
    final added = optimisticMessageReactions(initial, '❤️');
    expect(added, [
      {'emoji': '❤️', 'count': 3, 'mine': true},
    ]);
    final switched = optimisticMessageReactions(added, '👍');
    expect(switched, [
      {'emoji': '❤️', 'count': 2, 'mine': false},
      {'emoji': '👍', 'count': 1, 'mine': true},
    ]);
    expect(optimisticMessageReactions(switched, '👍'), initial);
    expect(initial.single['count'], 2);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/feed/models/post_reaction.dart';

void main() {
  test('optimistic toggle adds, changes and removes the selected reaction', () {
    final post = <String, dynamic>{
      'id': 1,
      'liked': false,
      'likes': 2,
      'reactions': [
        {'emoji': '👍', 'count': 2},
      ],
      'comments': [
        {'id': 10},
      ],
    };
    final add = optimisticPostReaction(post, '❤️');
    expect(add['liked'], isTrue);
    expect(add['likes'], 3);
    expect(add['myReaction'], '❤️');
    expect(add.containsKey('comments'), isFalse);
    final change = optimisticPostReaction({...post, ...add}, '👍');
    expect(change['likes'], 3);
    expect(change['myReaction'], '👍');
    expect(change['reactions'], [
      {'emoji': '👍', 'count': 3},
    ]);
    final remove = optimisticPostReaction({...post, ...change}, '👍');
    expect(remove['liked'], isFalse);
    expect(remove['myReaction'], isNull);
    expect(remove['likes'], 2);
    expect(remove['reactions'], [
      {'emoji': '👍', 'count': 2},
    ]);
    expect(matchesPostReaction({...post, ...add}, add), isTrue);
    expect(matchesPostReaction(post, add), isFalse);
  });

  test('server omission of myReaction clears old reaction on unlike', () {
    final fields = postReactionFields({'liked': false, 'likes': 0});
    expect(fields['myReaction'], isNull);
    expect(fields['liked'], isFalse);
    expect(togglePostReactionEmoji(fields), '❤️');
    expect(togglePostReactionEmoji({'liked': true, 'likes': 1}), '👍');
  });
}

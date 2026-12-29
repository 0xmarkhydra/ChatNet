import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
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

  test('reads the viewer reaction', () {
    expect(mineReactionEmoji([]), isNull);
    expect(
      mineReactionEmoji([
        {'emoji': '❤️', 'count': 2, 'mine': false},
        {'emoji': '😂', 'count': 1, 'mine': true},
      ]),
      '😂',
    );
  });

  test('tells a reaction-only update from an edit', () {
    final before = <String, dynamic>{
      'id': 7,
      'text': 'Chào',
      'reactions': <Map<String, dynamic>>[],
      'attachments': [
        {'storageRef': 'a/1.jpg', 'url': 'https://cdn/a/1.jpg?sig=old'},
      ],
    };
    final reacted = {
      ...before,
      'reactions': [
        {'emoji': '❤️', 'count': 1, 'mine': false},
      ],
      // The same picture, signed again for this delivery.
      'attachments': [
        {'storageRef': 'a/1.jpg', 'url': 'https://cdn/a/1.jpg?sig=new'},
      ],
    };
    expect(isReactionOnlyUpdate(before, reacted), isTrue);
    expect(
      isReactionOnlyUpdate(before, {...reacted, 'text': 'Chào bạn'}),
      isFalse,
    );
    expect(
      isReactionOnlyUpdate(before, {...reacted, 'deleted': true}),
      isFalse,
    );
    expect(
      isReactionOnlyUpdate(before, {
        ...reacted,
        'attachments': [
          {'storageRef': 'a/2.jpg'},
        ],
      }),
      isFalse,
    );
    expect(isReactionOnlyUpdate(before, {...reacted, 'id': 8}), isFalse);
  });

  test('the demo keeps one reaction per viewer like the server', () async {
    final api = DemoApi();
    addTearDown(api.dispose);
    final message = api.message(201, 2, 2, 'linh', 'Tin 201')
      ..['reactions'] = [
        {'emoji': '❤️', 'count': 2, 'mine': false},
      ];
    api.messages[2] = [message];
    final id = message['id'];
    Future<List<Map<String, dynamic>>> react(String emoji) async =>
        ((await api.request('POST', '/api/messages/$id/reactions', {
                  'emoji': emoji,
                }))
                as Map)['reactions']
            .cast<Map<String, dynamic>>();
    expect(await react('❤️'), [
      {'emoji': '❤️', 'count': 3, 'mine': true},
    ]);
    // Switching keeps the two other hearts.
    expect(await react('😂'), [
      {'emoji': '❤️', 'count': 2, 'mine': false},
      {'emoji': '😂', 'count': 1, 'mine': true},
    ]);
    // The same emoji again takes it off; other people's stay.
    expect(await react('😂'), [
      {'emoji': '❤️', 'count': 2, 'mine': false},
    ]);
  });
}

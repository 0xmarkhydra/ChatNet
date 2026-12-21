import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/message_reply_preview.dart';

void main() {
  test('direct chat uses nickname, not username or stale display name', () {
    expect(
      messageAuthorLabel(
        message: {
          'senderId': 2,
          'sender': 'peer',
          'senderDisplayName': 'Original',
        },
        viewer: {'id': 1, 'username': 'me'},
        room: {'type': 'direct', 'otherUserId': 2, 'name': 'Biệt danh'},
        fallback: 'User',
      ),
      'Biệt danh',
    );
    expect(
      messageAuthorLabel(
        message: {'sender': 'peer', 'senderDisplayName': 'Original'},
        viewer: {'id': 1},
        room: {'type': 'direct', 'otherUsername': 'peer', 'name': 'Biệt danh'},
        fallback: 'User',
      ),
      'Biệt danh',
    );
  });

  test(
    'reply attribution distinguishes incoming, outgoing and own replies',
    () {
      String label({
        required bool mine,
        required bool toMe,
        bool toSender = false,
      }) => replyAttribution(
        locale: 'vi',
        mine: mine,
        targetIsMe: toMe,
        targetIsSender: toSender,
        author: 'Báo thủ',
        target: 'Báo thủ',
      );
      expect(label(mine: false, toMe: true), 'Báo thủ đã trả lời bạn');
      expect(label(mine: true, toMe: false), 'Bạn đã trả lời Báo thủ');
      expect(label(mine: true, toMe: true), 'Bạn đã trả lời chính mình');
      expect(
        label(mine: false, toMe: false, toSender: true),
        'Báo thủ đã trả lời chính mình',
      );
    },
  );

  testWidgets('quote is compact and bounded on a narrow screen', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 170,
              child: MessageReplyPreview(
                attribution: 'Báo thủ đã trả lời bạn',
                text: 'Ăn thua gì 🤣',
                mine: false,
              ),
            ),
          ),
        ),
      ),
    );
    expect(find.text('Báo thủ đã trả lời bạn'), findsOneWidget);
    expect(find.text('Ăn thua gì 🤣'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

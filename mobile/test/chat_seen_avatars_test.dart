import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/chat_gesture_harness.dart';

Finder _seen(int id) => find.byKey(ValueKey('chat-seen-$id'));

void main() {
  testWidgets('avatar sits under the newest own message that was read', (
    tester,
  ) async {
    final api = RecordingApi();
    final start = DateTime(2026, 1, 12, 9);
    api.messages[2] = [
      row(api, 201, 1, start, readBy: [1, 2]),
      row(api, 202, 1, start.add(const Duration(minutes: 10)), readBy: [1, 2]),
      row(api, 203, 1, start.add(const Duration(minutes: 11)), readBy: [1]),
    ];
    await openChat(tester, api);
    expect(_seen(201), findsNothing);
    expect(_seen(202), findsOneWidget);
    expect(_seen(203), findsNothing);
    expect(find.text('Đã xem'), findsNothing);
    expect(find.byKey(const ValueKey('chat-delivery-203')), findsOneWidget);
    await closeChat(tester);
  });

  testWidgets('each group reader sits under their own latest message', (
    tester,
  ) async {
    final api = RecordingApi();
    api.rooms.firstWhere((item) => item['id'] == 1)['hasTopics'] = false;
    api.channels[1]!.removeWhere((channel) => channel['id'] != 0);
    final start = DateTime(2026, 1, 12, 9);
    api.messages[1] = [
      row(api, 301, 1, start, room: 1, readBy: [2, 3]),
      row(
        api,
        302,
        1,
        start.add(const Duration(minutes: 10)),
        room: 1,
        readBy: [2],
      ),
    ];
    await openChat(tester, api, room: 1);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(_seen(301), findsOneWidget);
    expect(_seen(302), findsOneWidget);
    expect(find.text('Đã xem'), findsNothing);
    await closeChat(tester);
  });

  testWidgets('an unknown reader keeps the text status', (tester) async {
    final api = RecordingApi();
    api.rooms.firstWhere((item) => item['id'] == 1)['hasTopics'] = false;
    api.channels[1]!.removeWhere((channel) => channel['id'] != 0);
    api.messages[1] = [
      row(api, 301, 1, DateTime(2026, 1, 12, 9), room: 1, readBy: [999]),
    ];
    await openChat(tester, api, room: 1);
    expect(_seen(301), findsNothing);
    expect(find.text('Đã xem'), findsOneWidget);
    await closeChat(tester);
  });
}

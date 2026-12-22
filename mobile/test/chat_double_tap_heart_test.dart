import 'package:flutter_test/flutter_test.dart';

import 'support/chat_gesture_harness.dart';

Future<void> _doubleTap(WidgetTester tester, Finder finder) async {
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 60));
  await tester.tap(finder);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('double tap adds a heart once and never removes it', (
    tester,
  ) async {
    final api = RecordingApi();
    api.messages[2] = [row(api, 201, 2, DateTime(2026, 1, 12, 9))];
    await openChat(tester, api);
    await _doubleTap(tester, find.text('Tin 201'));
    expect(api.reactionPosts, [
      {'emoji': '❤️'},
    ]);
    await _doubleTap(tester, find.text('Tin 201'));
    expect(api.reactionPosts, hasLength(1));
    await closeChat(tester);
  });

  testWidgets('recalled message gets no heart', (tester) async {
    final api = RecordingApi();
    api.messages[2] = [
      row(api, 201, 2, DateTime(2026, 1, 12, 9))..['deleted'] = true,
    ];
    await openChat(tester, api);
    await _doubleTap(tester, find.text('Tin nhắn đã được thu hồi'));
    expect(api.reactionPosts, isEmpty);
    await closeChat(tester);
  });
}

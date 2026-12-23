import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/chat_gesture_harness.dart';

void main() {
  testWidgets('separator only when the gap exceeds 15 minutes', (tester) async {
    final api = RecordingApi();
    final start = DateTime(2026, 1, 12, 9);
    api.messages[2] = [
      row(api, 201, 2, start),
      row(api, 202, 2, start.add(const Duration(minutes: 15))),
      row(api, 203, 2, start.add(const Duration(minutes: 31))),
    ];
    await openChat(tester, api);
    expect(find.byKey(const ValueKey('chat-time-separator-202')), findsNothing);
    final separator = find.byKey(const ValueKey('chat-time-separator-203'));
    expect(separator, findsOneWidget);
    expect(
      find.descendant(of: separator, matching: find.text('09:31')),
      findsOneWidget,
    );
    await closeChat(tester);
  });

  testWidgets('tapping a bubble toggles its time', (tester) async {
    final api = RecordingApi();
    api.messages[2] = [row(api, 201, 2, DateTime(2026, 1, 12, 9, 7))];
    await openChat(tester, api);
    final time = find.byKey(const ValueKey('chat-time-201'));
    expect(time, findsNothing);
    await tester.tap(find.text('Tin 201'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(
      find.descendant(of: time, matching: find.text('09:07')),
      findsOneWidget,
    );
    await tester.tap(find.text('Tin 201'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(time, findsNothing);
    await closeChat(tester);
  });
}

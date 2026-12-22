import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/chat_gesture_harness.dart';

const _preview = ValueKey('composer-reply-preview');

Future<RecordingApi> _open(WidgetTester tester, {bool deleted = false}) async {
  final api = RecordingApi();
  api.messages[2] = [
    row(api, 201, 2, DateTime(2026, 1, 12, 9))..['deleted'] = deleted,
  ];
  await openChat(tester, api);
  return api;
}

Future<void> _drag(WidgetTester tester, Offset offset) async {
  await tester.drag(message(201), offset);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a long right swipe replies, a short one does not', (
    tester,
  ) async {
    await _open(tester);
    await _drag(tester, const Offset(30, 0));
    expect(find.byKey(_preview), findsNothing);
    await _drag(tester, const Offset(90, 0));
    expect(find.byKey(_preview), findsOneWidget);
    await closeChat(tester);
  });

  testWidgets('right swipe replies with a real device touch slop', (
    tester,
  ) async {
    tester.view.gestureSettings = const ui.GestureSettings(
      physicalTouchSlop: 8,
    );
    await _open(tester);
    await tester.timedDrag(
      message(201),
      const Offset(150, 0),
      const Duration(milliseconds: 300),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(_preview), findsOneWidget);
    await closeChat(tester);
  });

  testWidgets('the quote in a reply shows no username', (tester) async {
    final api = RecordingApi();
    api.messages[2] = [
      row(api, 201, 2, DateTime(2026, 1, 12, 9))
        ..['replyToMessageId'] = 200
        ..['replyToSender'] = 'minhanh'
        ..['replyToText'] = 'Câu gốc',
    ];
    await openChat(tester, api);
    expect(
      find.descendant(of: message(201), matching: find.text('Câu gốc')),
      findsOneWidget,
    );
    expect(find.textContaining('minhanh'), findsNothing);
    await closeChat(tester);
  });

  testWidgets('a left swipe does nothing', (tester) async {
    await _open(tester);
    await _drag(tester, const Offset(-90, 0));
    expect(find.byKey(_preview), findsNothing);
    expect(message(201), findsOneWidget);
    await closeChat(tester);
  });

  testWidgets('a swipe from the left edge goes back instead of replying', (
    tester,
  ) async {
    await _open(tester);
    final row = tester.getCenter(message(201));
    await tester.dragFrom(Offset(20, row.dy), const Offset(250, 0));
    await tester.pumpAndSettle();
    expect(message(201), findsNothing);
    expect(find.byKey(_preview), findsNothing);
    await closeChat(tester);
  });

  testWidgets('vertical drag and recalled message never reply', (tester) async {
    await _open(tester);
    await _drag(tester, const Offset(0, -120));
    expect(find.byKey(_preview), findsNothing);
    await closeChat(tester);
    await _open(tester, deleted: true);
    await _drag(tester, const Offset(90, 0));
    expect(find.byKey(_preview), findsNothing);
    await closeChat(tester);
  });
}

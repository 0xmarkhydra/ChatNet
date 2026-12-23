import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/chat_gesture_harness.dart';

void main() {
  testWidgets('reply quote is cut after 3 lines and jumps to the original', (
    tester,
  ) async {
    final api = RecordingApi();
    final start = DateTime(2026, 1, 12, 9);
    final long = List.filled(40, 'dài dòng').join(' ');
    api.messages[2] = [
      for (var i = 0; i < 40; i++)
        row(api, 201 + i, i.isEven ? 1 : 2, start.add(Duration(minutes: i))),
      row(api, 241, 1, start.add(const Duration(minutes: 41)))
        ..['replyToMessageId'] = 201
        ..['replyToText'] = long,
    ];
    await openChat(tester, api);

    final quote = find.byKey(const ValueKey('chat-reply-quote-241'));
    final text = tester.widget<Text>(
      find.descendant(of: quote, matching: find.byType(Text)),
    );
    expect(text.maxLines, 3);
    expect(text.overflow, TextOverflow.ellipsis);
    expect(message(201).hitTestable(), findsNothing);

    await tester.tap(quote);
    // The bubble also listens for a double tap, so a single tap waits for it.
    await tester.pump(kDoubleTapTimeout);
    await tester.pumpAndSettle();

    expect(message(201).hitTestable(), findsOneWidget);
    await closeChat(tester);
  });

  testWidgets('quoting a message without text names an attachment', (
    tester,
  ) async {
    final api = RecordingApi();
    api.messages[2] = [
      row(api, 201, 1, DateTime(2026, 1, 12, 9))
        ..['replyToMessageId'] = 1
        ..['replyToText'] = '',
    ];
    await openChat(tester, api);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-reply-quote-201')),
        matching: find.text('Tin nhắn có tệp đính kèm'),
      ),
      findsOneWidget,
    );
    await closeChat(tester);
  });
}

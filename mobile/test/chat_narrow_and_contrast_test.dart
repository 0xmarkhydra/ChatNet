import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/theme.dart';

import 'support/chat_gesture_harness.dart';
import 'support/light_theme.dart';

const _input = ValueKey('composer-message-input');
const _voice = ValueKey('composer-voice-action');

void main() {
  for (final width in [320.0, 360.0, 390.0]) {
    testWidgets('composer input stays usable at $width px', (tester) async {
      final api = RecordingApi();
      api.messages[2] = [];
      await openChat(tester, api);
      tester.view.physicalSize = Size(width, 700);
      await tester.pumpAndSettle();

      expect(tester.getSize(find.byKey(_input)).width, greaterThan(130));
      expect(
        find.byKey(const ValueKey('composer-quick-media')),
        findsOneWidget,
      );
      expect(find.byKey(_voice), width >= 340 ? findsOneWidget : findsNothing);
      await closeChat(tester);
    });
  }

  testWidgets('a long bubble takes at most 48% of the chat width', (
    tester,
  ) async {
    final api = RecordingApi();
    final long = List.filled(30, 'dài dòng').join(' ');
    final start = DateTime(2026, 1, 12, 9);
    api.messages[2] = [
      row(api, 201, 2, start)..['text'] = long,
      row(api, 202, 1, start.add(const Duration(minutes: 1)))
        ..['text'] = long
        ..['replyToMessageId'] = 201
        ..['replyToText'] = long,
    ];
    await openChat(tester, api);
    // Tall enough that the lazy list builds both messages.
    tester.view.physicalSize = const Size(390, 1600);
    await tester.pumpAndSettle();
    for (final id in [201, 202]) {
      final boxes = find.descendant(
        of: message(id),
        matching: find.byKey(ValueKey('chat-bubble-width-$id')),
      );
      expect(boxes, findsWidgets);
      for (final box in boxes.evaluate()) {
        expect(box.size!.width, lessThanOrEqualTo(390 * .48 + .01));
      }
    }
    await closeChat(tester);
  });

  testWidgets('short quote and wrapped text hug their content', (tester) async {
    final api = RecordingApi();
    final start = DateTime(2026, 1, 12, 9);
    api.messages[2] = [
      row(api, 201, 1, start)
        ..['replyToMessageId'] = 1
        ..['replyToText'] = 'ơ',
      // The second word does not fit beside the first one.
      row(api, 202, 1, start.add(const Duration(minutes: 1)))
        ..['text'] = 'aaaaaaaa bbbbbbbb',
    ];
    await openChat(tester, api);

    final quote = find
        .descendant(
          of: message(201),
          matching: find.byKey(const ValueKey('chat-bubble-width-201')),
        )
        .first;
    expect(tester.getSize(quote).width, lessThan(60));

    final bubble = find.byKey(const ValueKey('chat-bubble-width-202'));
    final paragraph = tester.renderObject<RenderParagraph>(
      find.descendant(of: bubble, matching: find.byType(RichText)),
    );
    // First word only: the trailing space is not part of the line width.
    final word = paragraph.getBoxesForSelection(
      const TextSelection(baseOffset: 0, extentOffset: 8),
    );
    expect(tester.getSize(bubble).width, closeTo(word.single.right + 26, 1));
    await closeChat(tester);
  });

  testWidgets('status and sender name use the muted colour', (tester) async {
    useLightTheme();
    final api = RecordingApi();
    api.rooms.firstWhere((item) => item['id'] == 1)['hasTopics'] = false;
    api.channels[1]!.removeWhere((channel) => channel['id'] != 0);
    final start = DateTime(2026, 1, 12, 9);
    api.messages[1] = [
      row(api, 301, 2, start, room: 1),
      row(api, 302, 1, start.add(const Duration(minutes: 1)), room: 1),
    ];
    await openChat(tester, api, room: 1);
    final status = tester.widget<Text>(
      find.byKey(const ValueKey('chat-delivery-302')),
    );
    expect(status.style!.color, socoMuted);
    final sender = tester.widget<Text>(
      find.descendant(of: message(301), matching: find.text('linh')),
    );
    expect(sender.style!.color, socoMuted);
    await closeChat(tester);
  });
}

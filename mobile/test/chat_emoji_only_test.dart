import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets('emoji-only messages have no bubble, text messages keep it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    const texts = {
      301: '❤️👍',
      302: '🇻🇳 👨‍👩‍👧 👍🏽',
      303: 'Chào 👋',
      304: '123',
      305: '©®™',
    };
    final api = DemoApi()..stories.clear();
    api.messages[2] = [
      for (final entry in texts.entries)
        api.message(entry.key, 2, 2, 'Linh Nguyễn', entry.value),
    ];
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    for (final id in texts.keys) {
      final bubble = tester.widget<Container>(
        find
            .descendant(
              of: find.byKey(ValueKey('chat-bubble-width-$id')),
              matching: find.byType(Container),
            )
            .first,
      );
      expect(bubble.decoration == null, id <= 302, reason: texts[id]);
    }

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/core/theme/sovo_colors.dart';
import 'package:soco/core/widgets/sky_scene.dart';

import 'support/chat_gesture_harness.dart';

void main() {
  testWidgets('the whole conversation follows the dark theme', (tester) async {
    final previous = darkModeNotifier.value;
    FlutterSecureStorage.setMockInitialValues({'soco.theme.dark': '1'});
    addTearDown(() {
      darkModeNotifier.value = previous;
      FlutterSecureStorage.setMockInitialValues({});
    });
    darkModeNotifier.value = true;
    const c = SovoColors.dark;
    final api = RecordingApi();
    final start = DateTime(2026, 1, 12, 9);
    api.messages[2] = [
      row(api, 201, 2, start)
        ..['replyToMessageId'] = 1
        ..['replyToText'] = 'trích',
    ];
    await openChat(tester, api);

    final header = find.byKey(const ValueKey('conversation-header'));
    final pane = tester.widget<ColoredBox>(
      find.ancestor(of: header, matching: find.byType(ColoredBox)).first,
    );
    expect(pane.color, c.bg);

    final title = tester.widget<Text>(
      find.descendant(of: header, matching: find.text('Linh Nguyễn')).first,
    );
    expect(title.style!.color, SkyColors.ink);

    final bubble = tester.widget<Container>(
      find
          .descendant(
            of: find.byKey(const ValueKey('chat-bubble-width-201')).last,
            matching: find.byType(Container),
          )
          .first,
    );
    expect((bubble.decoration! as BoxDecoration).color, c.bubbleIn);

    final composer = tester.widget<Container>(
      find.byKey(const ValueKey('conversation-composer')),
    );
    expect((composer.decoration! as BoxDecoration).color, c.surface);
    final input = tester.widget<TextField>(
      find.byKey(const ValueKey('composer-message-input')),
    );
    expect(input.decoration!.fillColor, c.surface2);

    await tester.tap(find.byKey(const ValueKey('composer-plus-action')));
    await tester.pumpAndSettle();
    final menu = tester.widget<Material>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('composer-menu-panel')),
            matching: find.byType(Material),
          )
          .first,
    );
    expect(menu.color, c.surface);
    await closeChat(tester);
  });
}

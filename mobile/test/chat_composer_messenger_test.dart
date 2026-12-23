import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/sovo_colors.dart';

import 'support/chat_gesture_harness.dart';
import 'support/light_theme.dart';

const _input = ValueKey('composer-message-input');
const _plus = ValueKey('composer-plus-action');
const _media = ValueKey('composer-quick-media');
const _voice = ValueKey('composer-voice-action');
const _file = ValueKey('composer-file-action');
const _send = ValueKey('composer-primary-action');

void main() {
  testWidgets('composer is a filled field on a surface bar', (tester) async {
    useLightTheme();
    final api = RecordingApi();
    await openChat(tester, api);

    final bar = tester.widget<Container>(
      find.byKey(const ValueKey('conversation-composer')),
    );
    final decoration = bar.decoration! as BoxDecoration;
    expect(decoration.color, SovoColors.light.surface);
    expect(decoration.boxShadow, isNull);

    final field = tester.widget<TextField>(find.byKey(_input));
    final border = field.decoration!.focusedBorder! as OutlineInputBorder;
    expect(border.borderSide, BorderSide.none);
    expect(field.decoration!.fillColor, SovoColors.light.surface2);
    expect(tester.getSize(find.byKey(_input)).height, 44);

    final plus = tester.widget<IconButton>(find.byKey(_plus));
    expect(plus.style!.backgroundColor!.resolve({}), Colors.transparent);
    expect(find.byKey(_media), findsOneWidget);
    expect(find.byKey(_voice), findsOneWidget);
    expect(find.byKey(_file), findsNothing);
    await closeChat(tester);
  });

  testWidgets('a draft shows send and gives the photo slot to the text', (
    tester,
  ) async {
    final api = RecordingApi();
    await openChat(tester, api);
    final idle = tester.getSize(find.byKey(_input)).width;
    expect(find.byKey(_send), findsNothing);

    await tester.enterText(find.byKey(_input), 'chào');
    await tester.pumpAndSettle();
    expect(find.byKey(_plus), findsOneWidget);
    expect(find.byKey(_send), findsOneWidget);
    expect(find.byKey(_media), findsNothing);
    expect(find.byKey(_voice), findsNothing);
    expect(tester.getSize(find.byKey(_input)).width, idle);

    await tester.tap(find.byKey(_send));
    await tester.pumpAndSettle();
    expect(find.byKey(_send), findsNothing);
    expect(find.byKey(_voice), findsOneWidget);
    await closeChat(tester);
  });
}

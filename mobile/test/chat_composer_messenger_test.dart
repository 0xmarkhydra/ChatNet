import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'support/chat_gesture_harness.dart';

const _input = ValueKey('composer-message-input');
const _plus = ValueKey('composer-plus-action');
const _media = ValueKey('composer-quick-media');
const _voice = ValueKey('composer-voice-action');
const _file = ValueKey('composer-file-action');
const _expand = ValueKey('composer-expand-actions');

void main() {
  testWidgets('composer is a slim borderless pill on the chat background', (
    tester,
  ) async {
    tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(tester.platformDispatcher.clearPlatformBrightnessTestValue);
    final api = RecordingApi();
    api.preferences['theme'] = 'dark';
    await openChat(tester, api);

    final bar = tester.widget<Container>(
      find.byKey(const ValueKey('conversation-composer')),
    );
    final decoration = bar.decoration! as BoxDecoration;
    expect(decoration.color, const Color(0xFFF0F2F5));
    expect(decoration.border, isNull);
    expect(decoration.boxShadow, isNull);

    final field = tester.widget<TextField>(find.byKey(_input));
    final border = field.decoration!.focusedBorder! as OutlineInputBorder;
    expect(border.borderSide, BorderSide.none);
    expect(field.decoration!.fillColor, Colors.white);
    expect(tester.getSize(find.byKey(_input)).height, 44);

    final plus = tester.widget<IconButton>(find.byKey(_plus));
    expect(plus.style!.backgroundColor!.resolve({}), Colors.transparent);
    expect(find.byKey(_media), findsOneWidget);
    expect(find.byKey(_voice), findsOneWidget);
    expect(find.byKey(_file), findsNothing);
    await closeChat(tester);
  });

  testWidgets('typing folds the actions behind a chevron that reopens them', (
    tester,
  ) async {
    final api = RecordingApi();
    await openChat(tester, api);
    expect(find.byKey(_expand), findsNothing);
    final idle = tester.getSize(find.byKey(_input)).width;

    await tester.enterText(find.byKey(_input), 'chào');
    await tester.pumpAndSettle();
    for (final key in [_plus, _media, _voice]) {
      expect(find.byKey(key), findsNothing);
    }
    expect(tester.getSize(find.byKey(_input)).width, greaterThan(idle + 60));

    await tester.tap(find.byKey(_expand));
    await tester.pumpAndSettle();
    for (final key in [_plus, _media, _voice]) {
      expect(find.byKey(key), findsOneWidget);
    }
    expect(find.byKey(_expand), findsNothing);

    await tester.enterText(find.byKey(_input), 'chào bạn');
    await tester.pumpAndSettle();
    expect(find.byKey(_expand), findsOneWidget);
    expect(find.byKey(_media), findsNothing);
    await closeChat(tester);
  });

  testWidgets('sending folds reopened actions while the keyboard stays', (
    tester,
  ) async {
    final api = RecordingApi();
    await openChat(tester, api);
    await tester.tap(find.byKey(_input));
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.enterText(find.byKey(_input), 'chào');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(_expand));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('composer-primary-action')));
    await tester.pumpAndSettle();
    expect(find.byKey(_expand), findsOneWidget);
    expect(find.byKey(_media), findsNothing);
    await closeChat(tester);
  });
}

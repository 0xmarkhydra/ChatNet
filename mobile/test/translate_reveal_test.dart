import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/widgets/translate_reveal.dart';
import 'package:soco/theme.dart';

final _mask = find.byKey(const ValueKey('translate-reveal-mask'));

Widget _host(Object token, {bool reduceMotion = false}) => MaterialApp(
  theme: buildSocoTheme(),
  home: MediaQuery(
    data: MediaQueryData(disableAnimations: reduceMotion),
    child: Scaffold(
      body: TranslateReveal(revealToken: token, child: Text('$token')),
    ),
  ),
);

Future<void> _openTranslatedChat(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.stories.clear();
  api.preferences['autoTranslate'] = true;
  api.rooms.firstWhere((item) => item['id'] == 3)['unreadCount'] = 0;
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('rail-room-3')));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('first build shows the text without a reveal', (tester) async {
    await tester.pumpWidget(_host('Hẹn gặp bạn ngày mai!'));
    expect(_mask, findsNothing);
    expect(find.text('Hẹn gặp bạn ngày mai!'), findsOneWidget);
  });

  testWidgets('a new token reveals the text, then leaves it plain', (
    tester,
  ) async {
    await tester.pumpWidget(_host('See you tomorrow!'));
    await tester.pumpWidget(_host('Hẹn gặp bạn ngày mai!'));
    await tester.pump(const Duration(milliseconds: 120));
    expect(_mask, findsOneWidget);
    await tester.pump(TranslateReveal.duration);
    expect(_mask, findsNothing);
    expect(find.text('Hẹn gặp bạn ngày mai!'), findsOneWidget);
  });

  testWidgets('reduce motion changes the text at once', (tester) async {
    await tester.pumpWidget(_host('See you tomorrow!', reduceMotion: true));
    await tester.pumpWidget(_host('Hẹn gặp bạn ngày mai!', reduceMotion: true));
    await tester.pump(const Duration(milliseconds: 120));
    expect(_mask, findsNothing);
  });

  testWidgets('switching a chat translation reveals it and ticks', (
    tester,
  ) async {
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await _openTranslatedChat(tester, DemoApi());
    expect(find.text('Hẹn gặp bạn ngày mai!'), findsOneWidget);
    expect(_mask, findsNothing, reason: 'opening a chat stays calm');
    // flutter_test_config turns motion off for every test; this one needs it.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    await tester.pump();

    await tester.tap(find.byKey(const ValueKey('chat-translation-toggle-30')));
    // The bubble waits for a possible double tap before it accepts one tap.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('See you tomorrow!'), findsOneWidget);
    expect(_mask, findsOneWidget);
    expect(haptics, contains('HapticFeedbackType.selectionClick'));

    await tester.pump(TranslateReveal.duration);
    expect(_mask, findsNothing);

    await tester.tap(find.byKey(const ValueKey('chat-translation-toggle-30')));
    // The bubble waits for a possible double tap before it accepts one tap.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('Hẹn gặp bạn ngày mai!'), findsOneWidget);
    expect(_mask, findsOneWidget);
    await tester.pump(TranslateReveal.duration);

    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('with reduce motion the chat switches text without a reveal', (
    tester,
  ) async {
    await _openTranslatedChat(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('chat-translation-toggle-30')));
    // The bubble waits for a possible double tap before it accepts one tap.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 120));
    expect(find.text('See you tomorrow!'), findsOneWidget);
    expect(_mask, findsNothing);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });
}

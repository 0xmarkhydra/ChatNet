import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/chat_rich_media.dart';

void main() {
  testWidgets(
    'CH-06a keeps the voice playback control usable at narrow width',
    (tester) async {
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      const name = 'Bản ghi rất dài về kế hoạch cuối tuần cho cả nhóm.wav';
      await tester.pumpWidget(
        const MaterialApp(
          home: Scaffold(
            body: Align(
              alignment: Alignment.topLeft,
              child: SizedBox(
                width: 190,
                child: ChatAudioAttachment(
                  url: 'https://fixture.invalid/recording.wav?private=fixture',
                  name: name,
                ),
              ),
            ),
          ),
        ),
      );
      final control = find.byKey(const ValueKey('chat-audio-playback'));
      expect(control.hitTestable(), findsOneWidget);
      expect(tester.getSize(control).shortestSide, greaterThanOrEqualTo(48));
      expect(find.text('Phát tin nhắn thoại'), findsOneWidget);
      final filename = tester.widget<Text>(find.text(name));
      expect(filename.maxLines, 2);
      expect(filename.overflow, TextOverflow.ellipsis);
      expect(find.textContaining('private=fixture'), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final url in [
    'http://fixture.invalid/recording.wav',
    'https://user@fixture.invalid/recording.wav',
  ]) {
    testWidgets(
      'CH-06a applying the UI does not bypass the audio URL guard ($url)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChatAudioAttachment(url: url, name: 'Tin nhắn thoại'),
            ),
          ),
        );
        final control = find.byKey(const ValueKey('chat-audio-playback'));
        await tester.tap(control);
        await tester.pumpAndSettle();
        expect(find.text('Phát tin nhắn thoại'), findsOneWidget);
        expect(find.text('Tạm dừng'), findsNothing);
        expect(find.text('Không phát được tin nhắn thoại.'), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('CH-06a a real filename is independent of the voice label', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            UiTranslations(messages: const {}, locale: 'en', child: child!),
        home: const Scaffold(
          body: ChatAudioAttachment(
            url: 'https://fixture.invalid/file.wav',
            name: 'Tin nhắn thoại',
          ),
        ),
      ),
    );
    expect(find.text('Play voice message'), findsOneWidget);
    expect(find.text('Tin nhắn thoại'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  for (final name in [null, '   ']) {
    testWidgets(
      'CH-06a an absent voice filename does not add a second label ($name)',
      (tester) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: ChatAudioAttachment(
                url: 'https://fixture.invalid/file.wav',
                name: name,
              ),
            ),
          ),
        );
        final control = find.byKey(const ValueKey('chat-audio-playback'));
        expect(
          find.descendant(of: control, matching: find.byType(Text)),
          findsOneWidget,
        );
        expect(find.text('Phát tin nhắn thoại'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

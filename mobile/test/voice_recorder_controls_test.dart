import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/soco_voice_recorder_controls.dart';
import 'package:soco/localization.dart';

void main() {
  for (final (locale, title, start, permission) in [
    ('vi', 'Tin nhắn thoại', 'Bắt đầu ghi âm', 'Cần cấp quyền microphone.'),
    (
      'en',
      'Voice message',
      'Start recording',
      'Microphone permission is required.',
    ),
    ('zh', '语音消息', '开始录音', '需要麦克风权限。'),
    ('ja', '音声メッセージ', '録音を開始', 'マイクの権限が必要です。'),
    ('ko', '음성 메시지', '녹음 시작', '마이크 권한이 필요합니다.'),
  ]) {
    testWidgets('voice recorder copy and consent use $locale', (tester) async {
      tester.view.physicalSize = const Size(320, 568);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final events = <String>[];
      void on(String action) => events.add(action);
      await tester.pumpWidget(
        UiTranslations(
          messages: const {},
          locale: locale,
          child: MaterialApp(
            home: Scaffold(
              body: SocoVoiceRecorderControls(
                recording: false,
                busy: false,
                playing: false,
                hasRecording: false,
                seconds: 0,
                failure: VoiceRecorderFailure.permission,
                statusIcon: const Icon(Icons.graphic_eq),
                startIcon: const Icon(Icons.mic),
                stopIcon: const Icon(Icons.stop),
                onStart: () => on('start'),
                onStop: () => on('stop'),
                onPreview: () => on('preview'),
                onAttach: () => on('attach'),
                onRetake: () => on('retake'),
                onCancel: () => on('cancel'),
              ),
            ),
          ),
        ),
      );
      expect(find.text(title), findsOneWidget);
      expect(find.text(permission), findsOneWidget);
      final notice = find.textContaining('2');
      expect(notice, findsOneWidget);
      expect(find.byIcon(Icons.mic).hitTestable(), findsOneWidget);
      expect(events, isEmpty);
      await tester.tap(find.widgetWithText(FilledButton, start));
      expect(events, ['start']);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('preview, attach and retry are distinct explicit actions', (
    tester,
  ) async {
    final events = <String>[];
    void on(String action) => events.add(action);
    Widget tree({bool busy = false, bool recording = false}) => UiTranslations(
      messages: const {},
      locale: 'en',
      child: MaterialApp(
        home: Scaffold(
          body: SocoVoiceRecorderControls(
            recording: recording,
            busy: busy,
            playing: false,
            hasRecording: !recording,
            seconds: 12,
            failure: VoiceRecorderFailure.playback,
            statusIcon: const Icon(Icons.graphic_eq),
            startIcon: const Icon(Icons.mic),
            stopIcon: const Icon(Icons.stop),
            onStart: () => on('start'),
            onStop: () => on('stop'),
            onPreview: () => on('preview'),
            onAttach: () => on('attach'),
            onRetake: () => on('retake'),
            onCancel: () => on('cancel'),
          ),
        ),
      ),
    );

    await tester.pumpWidget(tree());
    expect(
      find.text('Could not play the recording on this device.'),
      findsOneWidget,
    );
    expect(events, isEmpty);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Preview'));
    expect(events, ['preview']);
    await tester.tap(find.widgetWithText(FilledButton, 'Attach recording'));
    expect(events, ['preview', 'attach']);
    await tester.tap(find.widgetWithText(TextButton, 'Record again'));
    expect(events, ['preview', 'attach', 'retake']);

    await tester.pumpWidget(tree(busy: true));
    expect(
      tester
          .widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Attach recording'),
          )
          .onPressed,
      isNull,
    );
    expect(
      tester
          .widget<TextButton>(find.widgetWithText(TextButton, 'Cancel'))
          .onPressed,
      isNull,
    );

    await tester.pumpWidget(tree(recording: true));
    expect(find.text('Attach recording'), findsNothing);
    await tester.tap(find.widgetWithText(FilledButton, 'Stop recording'));
    expect(events, ['preview', 'attach', 'retake', 'stop']);
    expect(tester.takeException(), isNull);
  });
}

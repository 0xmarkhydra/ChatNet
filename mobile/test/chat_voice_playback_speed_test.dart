import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/chat_rich_media.dart';

void main() {
  test('MSG-006 voice speed cycles 1x, 1.5x, 2x and back', () {
    expect(nextVoicePlaybackRate(1), 1.5);
    expect(nextVoicePlaybackRate(1.5), 2);
    expect(nextVoicePlaybackRate(2), 1);
    expect(nextVoicePlaybackRate(3), 1);
    expect(voicePlaybackRateLabel(1), '1×');
    expect(voicePlaybackRateLabel(1.5), '1.5×');
    expect(voicePlaybackRateLabel(2), '2×');
  });

  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('MSG-006 speed and progress labels exist in $locale', (
      tester,
    ) async {
      late BuildContext captured;
      await tester.pumpWidget(
        MaterialApp(
          builder: (_, child) =>
              UiTranslations(messages: const {}, locale: locale, child: child!),
          home: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final key in [
        'chat.voicePlaybackSpeed',
        'chat.voicePlaybackProgress',
      ]) {
        expect(tr(captured, key), isNot(key));
      }
      expect(tr(captured, 'chat.voicePlaybackSpeed'), contains('{rate}'));
    });
  }
}

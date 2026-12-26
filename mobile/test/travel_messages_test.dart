import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/i18n/screen_messages.dart';

Set<String> _variables(String text) =>
    RegExp(r'\{\w+\}').allMatches(text).map((match) => match[0]!).toSet();

void main() {
  test('journey copy exists in all five languages with the same variables', () {
    final keys = {
      for (final messages in screenMessages.values)
        ...messages.keys.where((key) => key.startsWith('profile.travel')),
    };
    expect(keys, isNotEmpty);
    for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
      for (final key in keys) {
        final text = screenMessages[locale]![key];
        expect(text?.trim(), isNotEmpty, reason: '$locale $key');
        expect(
          _variables(text!),
          _variables(screenMessages['vi']![key]!),
          reason: '$locale $key',
        );
      }
      expect(screenMessages[locale]!['common.all'], isNotEmpty);
    }
  });
}

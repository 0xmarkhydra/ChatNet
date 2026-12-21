import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/localization.dart';

void main() {
  const labels = {
    'vi': 'Cài đặt',
    'en': 'Settings',
    'zh': '设置',
    'ja': '設定',
    'ko': '설정',
  };
  for (final label in labels.entries) {
    testWidgets('Common settings is translated in ${label.key}', (
      tester,
    ) async {
      await tester.pumpWidget(
        UiTranslations(
          locale: label.key,
          messages: const {},
          child: Builder(
            builder: (context) => Text(
              tr(context, 'common.settings'),
              textDirection: TextDirection.ltr,
            ),
          ),
        ),
      );
      expect(find.text(label.value), findsOneWidget);
    });
  }
}

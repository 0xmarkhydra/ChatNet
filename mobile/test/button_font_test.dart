import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/theme/sovo_font.dart';
import 'package:soco/features/profile/presentation/journey_widgets.dart';
import 'package:soco/theme.dart';

String? _family(WidgetTester tester, String label) =>
    tester.widget<RichText>(find.byWidgetPredicate(
      (w) => w is RichText && w.text.toPlainText() == label,
    )).text.style?.fontFamily;

void main() {
  for (final (name, theme) in [
    ('light', buildSocoTheme()),
    ('dark', buildSocoDarkTheme()),
  ]) {
    testWidgets('$name theme buttons use the app font', (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          theme: theme,
          home: Scaffold(
            body: Builder(
              builder: (context) => Column(
                children: [
                  FilledButton(onPressed: () {}, child: const Text('Filled')),
                  OutlinedButton(onPressed: () {}, child: const Text('Outlined')),
                  TextButton(onPressed: () {}, child: const Text('Text')),
                  FilledButton(
                    onPressed: () {},
                    style: journeyPillButton(context),
                    child: const Text('Pill'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
      for (final label in ['Filled', 'Outlined', 'Text', 'Pill']) {
        expect(_family(tester, label), kSovoFontFamily, reason: label);
      }
    });
  }
}

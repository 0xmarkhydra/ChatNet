import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/localization.dart';

void main() {
  testWidgets('DM-08 demo community cards use readable OLED roles', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      UiTranslations(
        locale: 'en',
        messages: const {},
        child: MaterialApp(
          theme: buildSocoDarkTheme(),
          home: Scaffold(
            body: ExploreScreen(api: api, query: ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('explore-shortcut-communities')),
    );
    await tester.pumpAndSettle();
    final card = find.byKey(const ValueKey('explore-community-card-8101'));
    final decoration =
        tester.widget<Container>(card).decoration! as BoxDecoration;
    // Even before the photo loads, the title stays readable on the card.
    expect(decoration.image, isNotNull);
    final title = tester.widget<Text>(
      find.descendant(of: card, matching: find.text('Design Studio')),
    );
    final contrast =
        (title.style!.color!.computeLuminance() + .05) /
        (decoration.color!.computeLuminance() + .05);
    expect(contrast, greaterThanOrEqualTo(4.5));
    expect(
      find.descendant(
        of: card,
        matching: find.widgetWithText(OutlinedButton, 'Join'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

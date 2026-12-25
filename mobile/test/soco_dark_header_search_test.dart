import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/presentation/mobile_header_search.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('DS-007 shared search palette and clear, dark: $dark', (
      tester,
    ) async {
      final controller = TextEditingController();
      final focus = FocusNode();
      addTearDown(controller.dispose);
      addTearDown(focus.dispose);
      final changes = <String>[];
      const input = ValueKey('search-test-field');
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
          home: Scaffold(
            body: MobileHeaderSearchField(
              inputKey: input,
              controller: controller,
              focusNode: focus,
              onChanged: changes.add,
            ),
          ),
        ),
      );
      final field = tester.widget<TextField>(find.byKey(input));
      final decoration = field.decoration!;
      expect(
        decoration.fillColor,
        dark ? SocoDarkColors.surfaceSoft : const Color(0xFFF3F6FC),
      );
      expect(
        decoration.hintStyle?.color,
        dark ? SocoDarkColors.muted : const Color(0xFF8393B0),
      );
      expect(
        field.style?.color,
        dark ? SocoDarkColors.ink : const Color(0xFF273C60),
      );
      expect(
        decoration.focusedBorder?.borderSide.color,
        dark ? SocoDarkColors.accentText : const Color(0xFF8BAEFF),
      );
      await tester.enterText(find.byKey(input), 'demo query');
      await tester.pump();
      await tester.tap(find.byType(IconButton));
      await tester.pump();
      expect(controller.text, isEmpty);
      expect(changes, ['demo query', '']);
      expect(focus.hasFocus, isTrue);
      expect(tester.takeException(), isNull);
    });
  }
}

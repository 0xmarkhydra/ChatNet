import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/mobile_page_header.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/mobile_header_search.dart';
import 'package:soco/theme.dart';
import 'package:soco/widgets.dart';

void main() {
  testWidgets('the opened search box matches the box that was tapped', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('header-search-open'));
    final label = tester.widget<MobileHeaderSearchPrompt>(open).label;
    final box =
        tester
                .widget<Container>(
                  find.descendant(of: open, matching: find.byType(Container)),
                )
                .decoration!
            as BoxDecoration;
    final icon = find.descendant(of: open, matching: find.byType(SocoIcon));
    final iconInset = tester.getTopLeft(icon).dx - tester.getTopLeft(open).dx;
    final iconSize = tester.getSize(icon);
    final height = tester.getSize(open).height;

    await tester.tap(open);
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('shell-global-search'));
    final decoration = tester.widget<TextField>(input).decoration!;
    final border = decoration.enabledBorder! as OutlineInputBorder;
    expect(decoration.hintText, label);
    expect(decoration.fillColor, box.color);
    expect(border.borderRadius, box.borderRadius);
    expect(border.borderSide.color, (box.border! as Border).top.color);
    expect(tester.getSize(input).height, height);
    final opened = find.descendant(of: input, matching: find.byType(SocoIcon));
    expect(tester.getSize(opened), iconSize);
    expect(
      tester.getTopLeft(opened).dx - tester.getTopLeft(input).dx,
      closeTo(iconInset, 1),
    );
    expect(tester.takeException(), isNull);
  });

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
      final colors = dark ? SovoColors.dark : SovoColors.light;
      expect(decoration.fillColor, colors.surface);
      expect(
        decoration.hintStyle?.color,
        dark ? SovoDark.text2 : const Color(0xFF64748B),
      );
      expect(field.style?.color, colors.text);
      expect(decoration.focusedBorder?.borderSide.color, colors.accent);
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

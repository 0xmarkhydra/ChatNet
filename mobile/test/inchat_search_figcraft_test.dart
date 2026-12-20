import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/presentation/mobile_header_search.dart';

void main() {
  testWidgets('CH-06b compact dark input preserves search and clear targets', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final controller = TextEditingController(text: 'Tin đã gửi');
    final focus = FocusNode();
    addTearDown(controller.dispose);
    addTearDown(focus.dispose);
    final updates = <String>[];
    final theme = ThemeData.dark(useMaterial3: true);
    const key = ValueKey('inchat-input');
    await tester.pumpWidget(
      MaterialApp(
        theme: theme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Scaffold(
          body: MobileHeaderSearchField(
            inputKey: key,
            inConversation: true,
            controller: controller,
            focusNode: focus,
            onChanged: updates.add,
          ),
        ),
      ),
    );
    final input = find.byKey(key);
    final field = tester.widget<TextField>(input);
    final border = field.decoration!.enabledBorder as OutlineInputBorder;
    expect(border.borderRadius, BorderRadius.circular(12));
    expect(field.decoration!.fillColor, theme.colorScheme.surface);
    expect(field.style!.color, theme.colorScheme.onSurface);
    expect(tester.getSize(input).height, 44);
    final clear = find.descendant(of: input, matching: find.byType(IconButton));
    expect(tester.getSize(clear).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(clear).height, greaterThanOrEqualTo(44));
    await tester.tap(clear);
    await tester.pump();
    expect(controller.text, isEmpty);
    expect(updates, ['']);
    expect(focus.hasFocus, isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('CH-06b default header search keeps the existing style', (
    tester,
  ) async {
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    const key = ValueKey('shared-search-input');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MobileHeaderSearchField(
            inputKey: key,
            controller: controller,
            hintText: 'Search inbox',
            onChanged: (_) {},
          ),
        ),
      ),
    );
    final input = find.byKey(key);
    final field = tester.widget<TextField>(input);
    final border = field.decoration!.enabledBorder as OutlineInputBorder;
    expect(border.borderRadius, BorderRadius.circular(22));
    expect(field.decoration!.fillColor, const Color(0xFFF3F6FC));
    expect(tester.getSize(input).height, 42);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

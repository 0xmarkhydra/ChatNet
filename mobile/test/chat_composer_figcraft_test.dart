import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  for (final width in [390.0, 320.0]) {
    testWidgets('CH-02a composer keeps only + and sends at $width px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 680);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue = FakeAccessibilityFeatures(
        disableAnimations: width == 320,
      );
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      final api = DemoApi();
      // Exercise composer transitions without unrelated repeating story rings.
      api.stories.clear();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pumpAndSettle();

      final input = find.byKey(const ValueKey('composer-message-input'));
      final primary = find.byKey(const ValueKey('composer-primary-action'));
      final media = find.byKey(const ValueKey('composer-quick-media'));
      final field = tester.widget<TextField>(input);
      final scheme = Theme.of(tester.element(input)).colorScheme;
      expect(tester.getSize(input).height, greaterThanOrEqualTo(52));
      expect(tester.getSize(primary).height, greaterThanOrEqualTo(44));
      expect(field.decoration!.fillColor, scheme.surfaceContainerLow);
      final focusBorder = field.decoration!.focusedBorder as OutlineInputBorder;
      expect(focusBorder.borderSide.color, scheme.primary);
      // Only + sits beside the field; media, file, voice and emoji are in
      // the + menu.
      expect(
        find.byKey(const ValueKey('composer-plus-action')),
        findsOneWidget,
      );
      for (final key in [
        'composer-quick-media',
        'composer-file-action',
        'composer-voice-action',
        'composer-emoji-action',
      ]) {
        expect(find.byKey(ValueKey(key)), findsNothing, reason: key);
      }
      expect(field.decoration!.suffixIcon, isNull);
      await tester.tap(find.byKey(const ValueKey('composer-plus-action')));
      await tester.pumpAndSettle();
      final menu = find.byKey(const ValueKey('composer-menu-panel'));
      expect(menu, findsOneWidget);
      for (final label in ['Ảnh / video', 'Tệp', 'Ghi âm', 'Emoji']) {
        expect(
          find.descendant(of: menu, matching: find.text(label)),
          findsOneWidget,
          reason: label,
        );
      }
      await tester.tap(find.byKey(const ValueKey('composer-plus-action')));
      await tester.pumpAndSettle();
      expect(menu, findsNothing);

      const text = 'Tin nhắn thử giao diện';
      await tester.enterText(input, text);
      await tester.pumpAndSettle();
      expect(media, findsNothing);
      final send = tester.widget<IconButton>(primary);
      expect(send.style!.backgroundColor!.resolve({}), scheme.primary);
      expect(send.tooltip, 'Gửi tin nhắn');
      await tester.tap(primary);
      await tester.pumpAndSettle();
      expect(
        api.messages[2]!.where((message) => message['text'] == text),
        hasLength(1),
      );
      expect(field.controller!.text, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }
}

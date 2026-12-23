import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/sovo_colors.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

import 'support/light_theme.dart';

void main() {
  for (final width in [390.0, 320.0]) {
    testWidgets('CH-02a composer keeps actions and sends at $width px', (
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
      useLightTheme();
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
      expect(tester.getSize(input).height, greaterThanOrEqualTo(44));
      expect(primary, findsNothing);
      expect(field.decoration!.fillColor, SovoColors.light.surface2);
      final focusBorder = field.decoration!.focusedBorder as OutlineInputBorder;
      expect(focusBorder.borderSide, BorderSide.none);
      expect(media, width < 340 ? findsNothing : findsOneWidget);
      final voice = find.byKey(const ValueKey('composer-voice-action'));
      expect(voice, findsOneWidget);

      const text = 'Tin nhắn thử giao diện';
      await tester.enterText(input, text);
      await tester.pumpAndSettle();
      expect(media, findsNothing);
      expect(voice, findsNothing);
      expect(tester.getSize(primary).height, greaterThanOrEqualTo(44));
      final send = tester.widget<IconButton>(primary);
      expect(send.style!.backgroundColor!.resolve({}), Colors.transparent);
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

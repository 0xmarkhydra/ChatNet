import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/inbox_stories_strip.dart';
import 'package:soco/core/widgets/sky_scene.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('DM-01 story shortcut colors and tap, dark: $dark', (
      tester,
    ) async {
      final api = DemoApi();
      var opens = 0;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
            home: Scaffold(
              body: InboxStoriesStrip(
                onOpen: () => opens++,
                onOpenChat: (_) {},
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      final shortcut = find.byKey(const ValueKey('inbox-story-add'));
      final icon = tester.widget<Icon>(
        find.descendant(of: shortcut, matching: find.byIcon(LucideIcons.plus)),
      );
      final label = tester.widget<Text>(
        find.descendant(of: shortcut, matching: find.byType(Text)),
      );
      expect(icon.color, SkyColors.ink);
      expect(label.style?.color, SkyColors.ink);
      expect(tester.getSize(shortcut).width, greaterThanOrEqualTo(44));
      await tester.tap(shortcut);
      expect(opens, 1);
      expect(tester.takeException(), isNull);
    });
  }
}

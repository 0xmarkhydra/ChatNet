import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/theme/sovo_tokens.dart';
import 'package:soco/demo.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('DM-02 Contacts rows and action targets, dark: $dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
            home: Scaffold(
              body: ContactsScreen(
                api: api,
                query: '',
                onOpenConversation: (_) {},
                onAddFriend: () {},
                onCreateGroup: () {},
                onScanQr: () {},
              ),
            ),
          ),
        ),
      );
      final friend = find.byKey(const ValueKey('friend-row-2'));
      for (var step = 0; step < 12 && friend.evaluate().isEmpty; step++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(friend, findsOneWidget);
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();
      final surface = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('contacts-compact-friends-surface')),
      );
      final c = dark ? SovoColors.dark : SovoColors.light;
      expect(surface.color, c.bg);
      // The whole page follows the theme, not only the Invitations tab.
      final page = tester.widget<Material>(
        find
            .descendant(
              of: find.byType(ContactsScreen),
              matching: find.byType(Material),
            )
            .first,
      );
      expect(page.color, c.bg);
      final data = api.friends.firstWhere((item) => item['id'] == 2);
      final name = tester.widget<Text>(
        find.descendant(
          of: friend,
          matching: find.text(data['displayName'] as String),
        ),
      );
      final status = tester.widget<Text>(
        find.descendant(
          of: friend,
          matching: find.byWidgetPredicate(
            (widget) => widget is Text && widget.style?.fontSize == 12,
          ),
        ),
      );
      expect(name.style?.color, c.text);
      expect([c.success, c.text3], contains(status.style?.color));
      for (final action in ['chat', 'call']) {
        final button = find.byKey(ValueKey('friend-$action-2'));
        expect(button.hitTestable(), findsOneWidget);
        expect(tester.getSize(button), const Size.square(44));
      }
      expect(tester.takeException(), isNull);
    });
  }
}

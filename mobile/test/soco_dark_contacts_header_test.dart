import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:soco/core/theme/sovo_hues.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('DM-02 Contacts header and search, dark: $dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      var searches = 0;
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
                onSearchRequested: () => searches++,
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
      final header = find.byKey(const ValueKey('contacts-compact-header'));
      expect(
        tester.widget<ColoredBox>(header).color,
        dark ? SovoDark.bg : SovoHues.canvas,
      );
      final search = find.byKey(const ValueKey('contacts-search-open'));
      final card = tester.widget<Container>(
        find.descendant(of: search, matching: find.byType(Container)).first,
      );
      expect(
        (card.decoration! as BoxDecoration).color,
        dark ? SovoDark.surface : Colors.white,
      );
      await tester.tap(search);
      expect(searches, 1);
      expect(tester.takeException(), isNull);
    });
  }
}

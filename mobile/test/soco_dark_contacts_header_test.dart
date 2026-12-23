import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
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
        dark ? SocoDarkColors.canvas : socoCanvas,
      );
      final search = find.byKey(const ValueKey('contacts-search-open'));
      expect(tester.getSize(search), const Size.square(44));
      final icon = tester.widget<AppIcon>(
        find.descendant(of: search, matching: find.byType(AppIcon)),
      );
      expect(icon.color, dark ? SocoDarkColors.accentText : socoBlue);
      await tester.tap(search);
      expect(searches, 1);
      expect(tester.takeException(), isNull);
    });
  }
}

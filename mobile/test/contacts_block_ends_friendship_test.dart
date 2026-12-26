import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/demo.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

// Blocking ends the friendship on the server, so the contact leaves the
// friend list right away and the confirmation says so.
void main() {
  testWidgets('blocking a friend removes them from Contacts', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: buildSocoTheme(),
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
    await tester.pumpAndSettle();
    await tester.tap(friend);
    await tester.pumpAndSettle();
    final block = find.descendant(
      of: find.byKey(const ValueKey('friend-profile-content')),
      matching: find.text('Chặn'),
    );
    await tester.ensureVisible(block);
    await tester.tap(block);
    await tester.pumpAndSettle();
    expect(find.textContaining('không còn là bạn bè'), findsOneWidget);
    await tester.tap(find.widgetWithText(TextButton, 'Chặn'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

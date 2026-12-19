import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens a primary shell destination. Explore is no longer in the bottom
/// navigation; it opens from the compass action in the chat header.
Future<void> openShellTab(WidgetTester tester, String tab) async {
  if (tab == 'discover') {
    await tester.tap(find.byKey(const ValueKey('nav-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('header-explore')));
  } else {
    await tester.tap(find.byKey(ValueKey('nav-$tab')));
  }
  await tester.pumpAndSettle();
}

/// A conversation row in the phone inbox. The stories strip above the inbox
/// can show the same name, so a plain text finder may hit a story instead.
Finder inboxRoom(String name) => find
    .descendant(
      of: find.byKey(const ValueKey('mobile-avatar-rail')),
      matching: find.text(name),
    )
    .first;

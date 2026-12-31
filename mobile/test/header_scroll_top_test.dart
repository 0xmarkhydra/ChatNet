import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

/// Every dock tab hides its header while scrolled, keeps the dock, and
/// offers the feed's back-to-top arrow. (The feed itself is covered by
/// feed_scroll_navigation_figcraft_test.dart.)
void main() {
  Finder key(String name) => find.byKey(ValueKey(name));

  DemoApi seeded() {
    final api = DemoApi();
    for (var i = 0; i < 18; i++) {
      final person = <String, dynamic>{
        'id': 300 + i,
        'username': 'scrollfriend$i',
        'displayName': 'Bạn cuộn $i',
        'online': false,
      };
      api.people.add(person);
      api.friends.add({...person, 'status': 'accepted'});
      api.rooms.add({
        ...api.rooms[1],
        'id': 900 + i,
        'name': 'Cuộn Chat $i',
        'otherUserId': 900 + i,
      });
    }
    return api;
  }

  for (final (tab, scroller) in [
    ('chat', const ValueKey('mobile-avatar-rail')),
    ('contacts', const ValueKey('contacts-friends-scroll')),
    ('discover', const ValueKey('explore-compact-all')),
    ('profile', const PageStorageKey('profile-overview-scroll')),
  ]) {
    testWidgets('$tab hides its header, keeps the dock and goes back to top', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 760);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: seeded()));
      await tester.pumpAndSettle();
      await tester.tap(key('nav-$tab').hitTestable());
      await tester.pumpAndSettle();
      for (var i = 0; i < 6; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      if (tab == 'profile') {
        // The default trips tab is too short to scroll here; posts are not.
        await tester.tap(key('profile-tab-posts').hitTestable());
        await tester.pumpAndSettle();
      }

      final list = find.byKey(scroller);
      expect(list, findsOneWidget, reason: tab);
      final scrollable = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      ScrollPosition position() =>
          tester.state<ScrollableState>(scrollable).position;
      final arrow = key('$tab-back-to-top');
      expect(arrow.hitTestable(), findsNothing);

      await tester.drag(list, const Offset(0, -500));
      await tester.pumpAndSettle();
      expect(position().pixels, greaterThan(0), reason: tab);
      expect(arrow.hitTestable(), findsOneWidget, reason: tab);
      // The dock is still there.
      expect(key('nav-feed').hitTestable(), findsOneWidget, reason: tab);

      // A little way back up keeps the header away (the arrow stays).
      await tester.drag(list, const Offset(0, 40));
      await tester.pumpAndSettle();
      expect(position().pixels, greaterThan(0), reason: tab);
      expect(arrow.hitTestable(), findsOneWidget, reason: tab);

      await tester.tap(arrow);
      await tester.pumpAndSettle();
      expect(position().pixels, position().minScrollExtent, reason: tab);
      expect(arrow.hitTestable(), findsNothing, reason: tab);

      // Let demo timers finish before the tree is torn down.
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  }
}

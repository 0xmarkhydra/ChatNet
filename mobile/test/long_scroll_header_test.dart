import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';

/// Very long pages: the header stays away for the whole read, never flickers
/// back in the middle, returns only at the top, and the back-to-top arrow
/// works from deep down. The dock never leaves.
void main() {
  Finder key(String name) => find.byKey(ValueKey(name));

  DemoApi longApi() {
    final api = DemoApi();
    final post = api.posts.first;
    for (var i = 0; i < 300; i++) {
      final person = <String, dynamic>{
        'id': 5000 + i,
        'username': 'longfriend$i',
        'displayName': 'Bạn dài $i',
        'online': i.isEven,
      };
      api.people.add(person);
      api.friends.add({...person, 'status': 'accepted'});
      api.rooms.add({
        ...api.rooms[1],
        'id': 7000 + i,
        'name': 'Hội thoại dài $i',
        'otherUserId': 7000 + i,
      });
    }
    api.posts.addAll([
      for (var i = 0; i < 200; i++)
        {
          ...post,
          'id': 9000 + i,
          // Every third post is the user's own, so Profile is long too.
          if (i % 3 == 0) 'author': api.user['username'],
          'content': 'Bài rất dài số $i',
          'attachments': [],
        },
    ]);
    return api;
  }

  Finder scrollerFor(String tab) => switch (tab) {
    'chat' => key('mobile-avatar-rail'),
    'contacts' => key('contacts-friends-scroll'),
    'feed' => find.descendant(
      of: find.byType(FeedScreen),
      matching: find.byType(CustomScrollView),
    ),
    'discover' => key('explore-compact-all'),
    _ => find.byKey(const PageStorageKey('profile-overview-scroll')),
  };

  for (final tab in ['chat', 'contacts', 'feed', 'discover', 'profile']) {
    testWidgets('$tab: header stays away on a very long page', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: false);
      addTearDown(
        tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
      );
      // Some decorations (online rings, story halos) animate forever with
      // motion on, so settle by a fixed number of frames instead.
      Future<void> settle([int frames = 120]) async {
        for (var f = 0; f < frames; f++) {
          await tester.pump(const Duration(milliseconds: 16));
        }
      }

      await tester.pumpWidget(SocoApp(api: longApi()));
      await settle();
      await tester.tap(key('nav-$tab').hitTestable());
      await settle(150);
      if (tab == 'profile') {
        // The overview opens Trips by default. The seeded long list is Posts.
        await tester.tap(key('profile-tab-posts').hitTestable());
        await settle(150);
      }

      final list = scrollerFor(tab).first;
      final scrollable = find
          .descendant(of: list, matching: find.byType(Scrollable))
          .first;
      ScrollPosition position() =>
          tester.state<ScrollableState>(scrollable).position;
      final header = key('mobile-header-slot');
      final arrow = key('$tab-back-to-top');
      final dock = key('floating-navigation');
      final dockTop = tester.getTopLeft(dock).dy;
      // Profile and Contacts paint their own headers, not the shell slot.
      bool headerShown() => switch (tab) {
        'profile' => key(
          'profile-settings-open',
        ).hitTestable().evaluate().isNotEmpty,
        'contacts' => key(
          'contacts-search-open',
        ).hitTestable().evaluate().isNotEmpty,
        // The feed's header scrolls with the posts.
        'feed' =>
          header.evaluate().isNotEmpty &&
              tester.getRect(header.first).bottom > 1,
        _ => tester.getSize(header.first).height > 0,
      };
      expect(headerShown(), isTrue, reason: '$tab starts with its header');

      // Fling far down several times, sampling every frame: the header,
      // once gone, must never flicker back while the page is mid-way.
      // The feed's header is part of the page: near the top it is simply
      // on screen, so "mid-page" starts below its height there.
      final nearTop = tab == 'feed' ? 400.0 : 1.0;
      var flickers = 0;
      var hiddenOnce = false;
      Future<void> watch(int frames) async {
        for (var f = 0; f < frames; f++) {
          await tester.pump(const Duration(milliseconds: 16));
          final mid = position().pixels > position().minScrollExtent + nearTop;
          if (!headerShown()) hiddenOnce = true;
          if (hiddenOnce && mid && headerShown()) flickers++;
          expect(tester.takeException(), isNull, reason: '$tab frame $f');
        }
      }

      for (var round = 0; round < 6; round++) {
        await tester.fling(list, const Offset(0, -600), 4000);
        await watch(90);
      }
      await settle();
      final deep = position().pixels;
      final extent = position().maxScrollExtent;
      // ignore: avoid_print
      print('$tab: reached ${deep.round()} of ${extent.round()} px');
      expect(
        extent,
        greaterThanOrEqualTo(200),
        reason: '$tab fixture must support long-scroll checks',
      );
      expect(deep, greaterThan(200), reason: tab);
      expect(headerShown(), isFalse, reason: '$tab header away when deep');
      expect(arrow.hitTestable(), findsOneWidget, reason: tab);
      expect(tester.getTopLeft(dock).dy, closeTo(dockTop, 1), reason: tab);

      // Quick back-and-forth reading in the middle: still no header.
      for (var i = 0; i < 12; i++) {
        await tester.drag(list, Offset(0, i.isEven ? 140 : -100));
        await watch(6);
      }
      await settle();
      if (position().pixels > nearTop) {
        expect(headerShown(), isFalse, reason: '$tab mid-page');
      }
      expect(flickers, 0, reason: '$tab header flickered mid-page');

      // The arrow from deep down: back to the top, header back.
      await tester.tap(arrow);
      await settle();
      expect(position().pixels, position().minScrollExtent, reason: tab);
      expect(headerShown(), isTrue, reason: '$tab header after arrow');
      expect(arrow.hitTestable(), findsNothing, reason: tab);

      // Deep again, then fling all the way up by hand: header returns.
      for (var round = 0; round < 3; round++) {
        await tester.fling(list, const Offset(0, -600), 4000);
        await settle();
      }
      expect(headerShown(), isFalse, reason: tab);
      for (var round = 0; round < 12 && position().pixels > 1; round++) {
        await tester.fling(list, const Offset(0, 800), 6000);
        await settle();
      }
      expect(position().pixels, position().minScrollExtent, reason: tab);
      expect(headerShown(), isTrue, reason: '$tab header after fling up');
      expect(tester.getTopLeft(dock).dy, closeTo(dockTop, 1), reason: tab);

      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  }
}

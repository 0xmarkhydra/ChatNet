import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/mobile_subtab_bar.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/explore_screen.dart';

Finder key(String value) => find.byKey(ValueKey(value));

Future<void> tap(WidgetTester tester, String value) async {
  final target = key(value);
  await tester.ensureVisible(target);
  await tester.tap(target);
  await tester.pumpAndSettle();
}

Future<void> open(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
}

Future<void> settleNav(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

class _ExploreSuggestionsDemoApi extends DemoApi {
  @override
  Future<dynamic> request(
    String method,
    String path, [
    Map<String, dynamic>? body,
  ]) async {
    if (method == 'GET' && path == '/api/users/suggestions') {
      return [
        for (var i = 0; i < 16; i++)
          {
            'id': 500 + i,
            'username': 'fixtureperson$i',
            'displayName': 'Fixture Person $i',
          },
      ];
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets(
    'DM-03 compact Explore suggestions have OLED contrast and still filter',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _ExploreSuggestionsDemoApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSocoDarkTheme(),
          home: Scaffold(
            body: ExploreScreen(api: api, query: ''),
          ),
        ),
      );
      await tester.pumpAndSettle();
      await tester.fling(
        key('explore-compact-all'),
        const Offset(-220, 0),
        1000,
      );
      await settleNav(tester);
      final selected = key('explore-tab-people');
      final pill = tester.widget<AnimatedContainer>(selected);
      expect(
        (pill.decoration! as BoxDecoration).color,
        Theme.of(tester.element(selected)).colorScheme.primary,
      );
      final title = tester.widget<Text>(
        find.descendant(of: selected, matching: find.byType(Text)),
      );
      expect(title.style!.color, Colors.white);
      final contrast =
          1.05 /
          ((pill.decoration! as BoxDecoration).color!.computeLuminance() + .05);
      expect(contrast, greaterThanOrEqualTo(4.5));
      await tap(tester, 'explore-tab-posts');
      final chosen = tester.widget<AnimatedContainer>(key('explore-tab-posts'));
      expect(
        (chosen.decoration! as BoxDecoration).color,
        (pill.decoration! as BoxDecoration).color,
      );
      await tap(tester, 'explore-tab-all');

      final input = key('explore-compact-search');
      expect(
        tester.widget<TextField>(input).decoration!.fillColor,
        SocoDarkColors.surface,
      );
      final people = key('explore-compact-people-card');
      final card =
          tester.widget<Container>(people).decoration! as BoxDecoration;
      expect(card.color, SocoDarkColors.surface);
      expect((card.border! as Border).top.color, SocoDarkColors.line);
      expect(
        tester.widget<Text>(find.text('fixtureperson0')).style!.color,
        SocoDarkColors.ink,
      );
      expect(
        tester.widget<Text>(find.text('Fixture Person 0')).style!.color,
        SocoDarkColors.muted,
      );
      await tester.enterText(input, 'query-not-matching-anyone');
      await tester.pumpAndSettle();
      expect(people, findsNothing);
      await tester.enterText(input, '');
      await tester.pumpAndSettle();
      expect(people, findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('filter pills and badges stay centered with equal heights', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var selected = 0;
    const keys = [
      ValueKey('filter-all'),
      ValueKey('filter-unread'),
      ValueKey('filter-groups'),
      ValueKey('filter-long'),
    ];
    final badge = Container(
      key: const ValueKey('test-badge'),
      constraints: const BoxConstraints(minWidth: 18, minHeight: 18),
      alignment: Alignment.center,
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      child: const Text('1', style: TextStyle(fontSize: 11, height: 1.15)),
    );
    await tester.pumpWidget(
      MaterialApp(
        theme: buildSocoDarkTheme(),
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: StatefulBuilder(
              builder: (context, setState) => MobileSubtabBar(
                key: const ValueKey('test-strip'),
                scrollKey: const ValueKey('test-strip-scroll'),
                labels: const ['All', 'Chưa đọc', 'Nhóm', 'Thư mục rất dài'],
                tabKeys: keys,
                badges: {0: badge},
                selectedIndex: selected,
                onSelected: (index) => setState(() => selected = index),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('test-strip'));
    final all = find.byKey(keys[0]);
    final unread = find.byKey(keys[1]);
    final group = find.byKey(keys[2]);
    expect(tester.getSize(strip).height, 46);
    expect(tester.getSize(all).height, 36);
    expect(tester.getSize(unread).height, 36);
    expect(tester.getSize(group).height, 36);
    expect(tester.getSize(find.byKey(const ValueKey('test-badge'))).height, 18);
    expect(tester.getCenter(all).dy, tester.getCenter(unread).dy);
    expect(tester.getCenter(all).dy, tester.getCenter(strip).dy);
    expect(
      tester.getCenter(find.byKey(const ValueKey('test-badge'))).dy,
      tester.getCenter(all).dy,
    );
    await tester.tap(unread);
    await tester.pumpAndSettle();
    expect(selected, 1);
    await tester.drag(
      find.byKey(const ValueKey('test-strip-scroll')),
      const Offset(-250, 0),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(keys[3]));
    await tester.pumpAndSettle();
    expect(selected, 3);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the arrow folds the filters to the chosen one and back', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(MobileSubtabBar.resetFolding);
    var selected = 1;
    const keys = [
      ValueKey('fold-all'),
      ValueKey('fold-unread'),
      ValueKey('fold-groups'),
    ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Align(
            alignment: Alignment.topCenter,
            child: StatefulBuilder(
              builder: (context, setState) => MobileSubtabBar(
                key: const ValueKey('fold-strip'),
                labels: const ['Tất cả', 'Chưa đọc', 'Nhóm'],
                tabKeys: keys,
                selectedIndex: selected,
                onSelected: (index) => setState(() => selected = index),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final strip = find.byKey(const ValueKey('fold-strip'));
    final arrow = find.byKey(const ValueKey('subtab-fold-toggle'));
    expect(find.byTooltip('Thu gọn bộ lọc'), findsOneWidget);
    expect(tester.getSize(arrow).height, 44);
    for (final key in keys) {
      expect(find.byKey(key), findsOneWidget);
    }

    // Fold: only the chosen filter stays, and the row keeps its height.
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    expect(find.byKey(keys[0]), findsNothing);
    expect(find.byKey(keys[1]), findsOneWidget);
    expect(find.byKey(keys[2]), findsNothing);
    expect(tester.getSize(strip).height, 46);
    expect(find.byTooltip('Mở bộ lọc'), findsOneWidget);

    // Tapping the one chip opens the row again without changing the choice.
    await tester.tap(find.byKey(keys[1]));
    await tester.pumpAndSettle();
    expect(selected, 1);
    for (final key in keys) {
      expect(find.byKey(key), findsOneWidget);
    }

    // Fold, then open with the arrow; choosing still works.
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    await tester.tap(arrow);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(keys[2]));
    await tester.pumpAndSettle();
    expect(selected, 2);
    expect(tester.takeException(), isNull);
  });

  testWidgets('opening the channel picker keeps the chat filters without a '
      'bob', (tester) async {
    addTearDown(MobileSubtabBar.resetFolding);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: false,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    final api = DemoApi();
    api.stories.clear();
    await open(tester, api);
    final slot = key('mobile-filter-slot');
    final row = key('rail-room-2');
    final unread = key('chat-folder-unread');
    expect(tester.getSize(slot).height, 46);
    expect(unread.hitTestable(), findsOneWidget);

    // Open the picker. The page header swaps in the first frame; after that
    // the filter row keeps its height and the rail never slides.
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pump();
    final pickerTop = tester.getTopLeft(row).dy;
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 32));
      expect(tester.getSize(slot).height, 46);
      expect(tester.getTopLeft(row).dy, pickerTop);
    }
    await tester.pumpAndSettle();
    expect(key('mobile-channel-picker'), findsOneWidget);
    expect(tester.getTopLeft(row).dy, pickerTop);
    // The filters wait, faded, under the picker.
    expect(unread.hitTestable(), findsNothing);

    // Closing the picker: the header swaps back, then nothing slides.
    await tester.tap(key('topic-group-back'));
    await tester.pump();
    final listTop = tester.getTopLeft(row).dy;
    for (var frame = 0; frame < 30; frame++) {
      await tester.pump(const Duration(milliseconds: 32));
      expect(tester.getSize(slot).height, 46);
      expect(tester.getTopLeft(row).dy, listTop);
    }
    await tester.pumpAndSettle();
    expect(key('mobile-channel-picker'), findsNothing);
    expect(unread.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('each screen remembers its own folded filters', (tester) async {
    addTearDown(MobileSubtabBar.resetFolding);
    await open(tester, DemoApi());
    await tap(tester, 'nav-feed');
    await settleNav(tester);
    final feedArrow = find.descendant(
      of: key('feed-tabs'),
      matching: find.byKey(const ValueKey('subtab-fold-toggle')),
    );
    await tester.tap(feedArrow);
    await settleNav(tester);
    expect(key('filter-feed.followingTab'), findsNothing);

    // Explore is untouched by the feed's choice.
    await tap(tester, 'nav-discover');
    await settleNav(tester);
    expect(key('explore-tab-people'), findsOneWidget);

    // Back on the feed, its filters are still folded.
    await tap(tester, 'nav-feed');
    await settleNav(tester);
    expect(key('filter-feed.followingTab'), findsNothing);
    await tester.tap(feedArrow);
    await settleNav(tester);
    expect(key('filter-feed.followingTab'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Compact destinations reuse the inbox tab strip', (tester) async {
    await open(tester, DemoApi());
    for (final (nav, bar, tab) in [
      ('nav-contacts', 'contacts-fixed-tabs', 'contacts-tab-2'),
      ('nav-feed', 'feed-tabs', 'filter-feed.followingTab'),
      ('nav-discover', 'explore-fixed-tabs', 'explore-tab-people'),
      // Last: scrolling to its tabs hides the bottom navigation.
      ('nav-profile', 'profile-tabs', 'profile-tab-image'),
    ]) {
      await tap(tester, nav);
      await settleNav(tester);
      final strip = key(bar);
      expect(tester.widget(strip), isA<MobileSubtabBar>(), reason: nav);
      expect(tester.getSize(strip).height, 46, reason: nav);
      expect(tester.getSize(key(tab)).height, 36, reason: nav);
      await tap(tester, tab);
      final selected = tester.widget<MobileSubtabBar>(strip);
      expect(
        selected.tabKeys[selected.selectedIndex],
        ValueKey(tab),
        reason: nav,
      );
      expect(tester.takeException(), isNull);
    }
  });
  testWidgets('chat filter stays at 46px after vertical scroll', (
    tester,
  ) async {
    final api = DemoApi();
    for (var i = 0; i < 20; i++) {
      api.rooms.add({
        ...api.rooms[1],
        'id': 700 + i,
        'name': 'Room $i',
        'otherUserId': 700 + i,
      });
    }
    await open(tester, api);
    final rail = key('mobile-avatar-rail');
    final filters = key('mobile-filter-slot');
    final header = key('mobile-header-slot');
    expect(tester.getSize(filters).height, 46);
    await tester.drag(rail, const Offset(0, -350));
    await tester.pumpAndSettle();
    expect(tester.getSize(header).height, 0);
    expect(tester.getSize(filters).height, 46);
    await tester.tap(key('chat-folder-groups'));
    await tester.pumpAndSettle();
    expect(tester.getSize(filters).height, 46);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'compact Contacts tabs stay usable while the list scrolls and swipes',
    (tester) async {
      final api = DemoApi();
      for (var i = 0; i < 14; i++) {
        final person = <String, dynamic>{
          'id': 200 + i,
          'username': 'testfriend$i',
          'displayName': 'Bạn $i',
          'online': false,
        };
        api.people.add(person);
        api.friends.add({...person, 'status': 'accepted'});
      }
      await open(tester, api);
      await tap(tester, 'nav-contacts');
      await settleNav(tester);
      final seededFriend = key('friend-row-200');
      for (var step = 0; step < 12 && seededFriend.evaluate().isEmpty; step++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      expect(seededFriend, findsOneWidget);

      final friends = key('contacts-tab-0');
      final invites = key('contacts-tab-2');
      final scroll = key('contacts-friends-scroll');
      final more = find.byTooltip('Thêm');
      final friendsRect = tester.getRect(friends);
      final invitesRect = tester.getRect(invites);
      expect(friendsRect.height, 36);
      expect(invitesRect.height, friendsRect.height);
      expect(friends.hitTestable(), findsOneWidget);
      expect(invites.hitTestable(), findsOneWidget);
      expect(tester.getCenter(friends).dy, tester.getCenter(invites).dy);
      expect(key('mobile-header-slot'), findsNothing);
      expect(key('nav-contacts').hitTestable(), findsOneWidget);
      final scroller = find
          .descendant(of: scroll, matching: find.byType(Scrollable))
          .first;

      await tester.drag(scroll, const Offset(0, -430));
      await settleNav(tester);
      expect(
        tester.state<ScrollableState>(scroller).position.pixels,
        greaterThan(0),
      );
      expect(friends.hitTestable(), findsOneWidget);
      expect(invites.hitTestable(), findsOneWidget);
      expect(tester.getTopLeft(friends).dy, lessThan(friendsRect.top));
      expect(tester.getTopLeft(invites).dy, tester.getTopLeft(friends).dy);
      expect(key('nav-contacts').hitTestable(), findsNothing);

      await tester.drag(scroll, const Offset(0, 90));
      await settleNav(tester);
      expect(tester.getRect(friends), friendsRect);
      expect(tester.getRect(invites), invitesRect);

      final moreY = tester.getTopLeft(more).dy;
      final groups = key('contacts-groups-screen');
      await tester.fling(scroll, const Offset(-240, 0), 1000);
      await settleNav(tester);
      expect(groups.hitTestable(), findsOneWidget);
      expect(scroll, findsNothing);
      expect(tester.getTopLeft(more).dy, moreY);

      await tester.fling(groups, const Offset(240, 0), 1000);
      await settleNav(tester);
      expect(scroll.hitTestable(), findsOneWidget);
      expect(tester.getRect(friends), friendsRect);
      expect(tester.getRect(invites), invitesRect);

      await tester.tap(invites);
      await settleNav(tester);
      expect(key('friend-invitation-screen').hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'Explore keeps category tabs fixed and shares the query across categories',
    (tester) async {
      await open(tester, _ExploreSuggestionsDemoApi());
      await tap(tester, 'nav-discover');
      await settleNav(tester);
      final overview = key('explore-compact-all');
      final search = key('explore-compact-search');
      final strip = key('explore-fixed-tabs');
      // IA-001: Khám phá is a bottom tab, so its overview shows the market
      // tile and no back button.
      final back = key('explore-back');
      final market = key('explore-market');
      final people = key('explore-scroll-people');
      final posts = key('explore-scroll-posts');

      expect(overview.hitTestable(), findsOneWidget);
      expect(back, findsNothing);
      expect(market.hitTestable(), findsOneWidget);
      expect(strip.hitTestable(), findsOneWidget);
      expect(find.text('Fixture Person 0'), findsOneWidget);
      await tester.enterText(search, 'query-not-matching-anyone');
      await settleNav(tester);
      expect(find.text('Fixture Person 0'), findsNothing);
      expect(find.text('Không có kết quả phù hợp'), findsOneWidget);

      await tester.fling(overview, const Offset(-220, 0), 1000);
      await settleNav(tester);
      expect(people.hitTestable(), findsOneWidget);
      expect(search, findsOneWidget);
      expect(find.text('Fixture Person 0'), findsNothing);
      expect(
        tester.widget<TextField>(search).controller!.text,
        'query-not-matching-anyone',
      );
      await tap(tester, 'explore-clear');
      await settleNav(tester);
      expect(find.text('Fixture Person 0'), findsOneWidget);
      expect(tester.getSize(strip).height, 46);
      expect(back, findsNothing);
      expect(market.hitTestable(), findsNothing);
      final peopleScroller = find
          .descendant(of: people, matching: find.byType(Scrollable))
          .first;
      await tester.drag(people, const Offset(0, -430));
      await settleNav(tester);
      expect(
        tester.state<ScrollableState>(peopleScroller).position.pixels,
        greaterThan(0),
      );
      expect(tester.getSize(strip).height, 46);
      expect(strip.hitTestable(), findsOneWidget);

      await tester.fling(people, const Offset(-220, 0), 1000);
      await settleNav(tester);
      expect(posts.hitTestable(), findsOneWidget);
      expect(people, findsNothing);
      expect(search, findsOneWidget);
      expect(tester.getSize(strip).height, 46);
      expect(tester.takeException(), isNull);
    },
  );
}

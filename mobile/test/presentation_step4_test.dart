import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/profile_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/models/navigation_models.dart';
import 'package:soco/models/contact_models.dart';
import 'package:soco/presentation/conversation_list_presenter.dart';
import 'package:soco/presentation/feed_list_presenter.dart';
import 'package:soco/presentation/friend_list_presenter.dart';
import 'package:soco/presentation/mobile_shell_state.dart';
import 'package:soco/presentation/soco_bottom_navigation.dart';

void main() {
  test(
    'conversation presenter filters only room names and preserves pin order',
    () {
      final rooms = [
        {
          'id': 1,
          'name': 'Sovo Design Team',
          'type': 'group',
          'unreadCount': 0,
          'lastMessageAt': '2026-11-17T14:00:00Z',
        },
        {
          'id': 2,
          'name': 'Alex Chen',
          'type': 'direct',
          'unreadCount': 4,
          'lastMessageAt': '2026-11-18T11:00:00Z',
        },
        {
          'id': 3,
          'name': 'Nhóm UI',
          'type': 'group',
          'unreadCount': 2,
          'pinnedAt': '2026-11-18T09:00:00Z',
          'lastMessageAt': '2026-11-15T12:00:00Z',
        },
      ];
      final sorted = [...rooms]..sort(compareConversationRows);
      expect(sorted.map((room) => room['id']), [3, 2, 1]);
      expect(
        filterConversations(rooms, query: '  alex  ').map((room) => room['id']),
        [2],
      );
      expect(
        filterConversations(
          rooms,
          filter: ChatListFilter.unread,
        ).map((room) => room['id']),
        [2, 3],
      );
      expect(
        filterConversations(
          rooms,
          filter: ChatListFilter.groups,
        ).map((room) => room['id']),
        [1, 3],
      );
      expect(
        filterConversations(rooms, query: 'tin nhắn'),
        isEmpty,
        reason: 'An inbox search must not search message text',
      );
      expect(
        rooms.first['id'],
        1,
        reason: 'Filtering must not reorder sources',
      );
    },
  );

  test(
    'friends sort online first, then A-Z, and support filters and search',
    () {
      final people = [
        {
          'username': 'binh',
          'displayName': 'Bình',
          'online': false,
          'favorite': true,
        },
        {
          'username': 'anh',
          'displayName': 'Anh',
          'online': true,
          'isFavorite': false,
        },
        {
          'username': 'cuong',
          'displayName': 'Cường',
          'online': true,
          'isFavorite': true,
        },
      ];
      // Online friends come first, each group A–Z (see contacts parity test
      // "friends show online first and sort each group by name").
      expect(filterFriends(people).map((p) => p['username']), [
        'anh',
        'cuong',
        'binh',
      ]);
      expect(
        filterFriends(
          people,
          filter: FriendListFilter.online,
        ).map((p) => p['username']),
        ['anh', 'cuong'],
      );
      expect(
        filterFriends(
          people,
          filter: FriendListFilter.favorites,
        ).map((p) => p['username']),
        ['binh', 'cuong'],
      );
      expect(
        filterFriends(people, query: '  CUONG ').single['username'],
        'cuong',
      );
    },
  );

  test('friend DTO preserves favorite flags used by native list filters', () {
    final person = FriendConnection.fromJson({
      'id': 10,
      'username': 'friend',
      'displayName': 'Bạn thân',
      'online': true,
      'status': 'accepted',
      'favorite': true,
      'isFavorite': false,
    });
    expect(person.favorite, true);
    expect(person.toJson()['favorite'], true);
    expect(person.copyWith(favorite: null).favorite, isNull);
    expect(person.copyWith(favorite: false).favorite, false);
  });

  test('feed presenter matches authors, display names and content', () {
    final posts = [
      {
        'id': 1,
        'author': 'minhanh',
        'authorDisplayName': 'Minh Anh',
        'content': 'Xin chào',
      },
      {'id': 2, 'author': 'alex', 'content': 'Thiết kế Flutter'},
    ];
    expect(filterFeedPosts(posts, query: 'FLUTTER').single['id'], 2);
    expect(filterFeedPosts(posts, query: 'Minh Anh').single['id'], 1);
    expect(filterFeedPosts(posts).length, 2);
  });

  test('Riverpod shell navigation manages chat expansion and badges', () {
    final container = ProviderContainer();
    addTearDown(container.dispose);
    final state = container.read(mobileShellProvider);
    expect(state.tab, SocoTab.chat);
    expect(state.hideBottomNavigation(compact: true), false);

    final notifier = container.read(mobileShellProvider.notifier);
    notifier.setUnreadTotal(140);
    notifier.setConversationOpen(true);
    expect(container.read(mobileShellProvider).unreadTotal, 140);
    expect(
      container.read(mobileShellProvider).hideBottomNavigation(compact: true),
      true,
    );
    expect(
      container.read(mobileShellProvider).hideBottomNavigation(compact: false),
      false,
    );

    notifier.select(SocoTab.feed);
    expect(container.read(mobileShellProvider).conversationOpen, false);
    expect(container.read(mobileShellProvider).tab, SocoTab.feed);
    notifier.openConversation();
    expect(container.read(mobileShellProvider).tab, SocoTab.chat);
    notifier.setConversationOpen(true);
    notifier.resetConversation();
    expect(container.read(mobileShellProvider).conversationOpen, false);
    notifier.setUnreadTotal(-7);
    expect(container.read(mobileShellProvider).unreadTotal, 0);
  });

  testWidgets('contacts filter friends and profile connections open discovery', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();

    final contactsLabel = find.descendant(
      of: find.byKey(const ValueKey('nav-contacts')),
      matching: find.text(uiSourceMessages['nav.contacts']!),
    );
    await tester.tap(contactsLabel);
    await tester.pumpAndSettle();
    // Let DemoApi's latency finish: nothing animates while friends load.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('header-search-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shell-global-search')),
      'linh',
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-3')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();

    // Profile connections initiate discovery. Normal search filters friends.
    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await tester.pumpAndSettle();
    tester.widget<ProfileScreen>(find.byType(ProfileScreen)).onConnect('hoang');
    await tester.pump();
    // The 320ms debounce timer does not itself schedule a Flutter frame.
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
    // Then let the search request's DemoApi latency finish.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    expect(find.text('Kết quả tìm kiếm'), findsOneWidget);
    // Result rows read "@hoangnam · <relationship>".
    expect(find.textContaining('@hoangnam'), findsWidgets);
    expect(find.byKey(const ValueKey('bottom-navigation')), findsOneWidget);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets(
      'floating labels remain tappable at ${width}px with large text',
      (tester) async {
        tester.view.physicalSize = Size(width, 720);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var selected = SocoTab.chat;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              bottomNavigationBar: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
                child: MediaQuery(
                  data: const MediaQueryData(
                    disableAnimations: true,
                    textScaler: TextScaler.linear(2),
                  ),
                  child: UiTranslations(
                    locale: 'en',
                    messages: demoEnglishBundle,
                    child: StatefulBuilder(
                      builder: (context, rebuild) => SocoBottomNavigationBar(
                        compact: true,
                        selected: selected,
                        unreadTotal: 120,
                        onSelected: (tab) => rebuild(() => selected = tab),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final indicator = find.byKey(const ValueKey('nav-selection-indicator'));
        for (final tab in [
          SocoTab.chat,
          SocoTab.contacts,
          SocoTab.feed,
          SocoTab.market,
          SocoTab.profile,
        ]) {
          final label = demoEnglishBundle['nav.${tab.name}']!;
          final text = find.text(label);
          final button = find.byKey(ValueKey('nav-${tab.name}'));
          expect(text, findsOneWidget);
          final target = tester.getSize(button);
          expect(target.width, greaterThanOrEqualTo(50));
          expect(target.height, greaterThanOrEqualTo(44));
          expect(tester.widget<Text>(text).style?.fontSize, 12);
          await tester.tap(text);
          await tester.pump();
          expect(selected, tab);
          expect(
            tester.getCenter(indicator).dx,
            closeTo(tester.getCenter(button).dx, .5),
          );
          expect(
            tester.getTopLeft(text).dy,
            greaterThan(tester.getBottomLeft(indicator).dy),
          );
          expect(
            tester.getTopLeft(text).dx,
            greaterThanOrEqualTo(tester.getTopLeft(button).dx),
          );
          expect(
            tester.getBottomRight(text).dx,
            lessThanOrEqualTo(tester.getBottomRight(button).dx),
          );
          final semantics = tester.getSemantics(button).label;
          expect(
            RegExp(RegExp.escape(label)).allMatches(semantics),
            hasLength(1),
          );
        }
        expect(find.text('99+'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('nav-profile-avatar')),
          findsOneWidget,
        );
      },
    );
  }

  testWidgets(
    'bottom navigation indicator moves smoothly without losing tabs',
    (tester) async {
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: false);
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      SocoTab selected = SocoTab.chat;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            bottomNavigationBar: MediaQuery(
              data: const MediaQueryData(disableAnimations: false),
              child: StatefulBuilder(
                builder: (context, rebuild) => SocoBottomNavigationBar(
                  compact: true,
                  selected: selected,
                  unreadTotal: 120,
                  onSelected: (tab) => rebuild(() => selected = tab),
                ),
              ),
            ),
          ),
        ),
      );
      final indicator = find.byKey(const ValueKey('nav-selection-indicator'));
      expect(indicator, findsOneWidget);
      expect(find.text('99+'), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-contacts')), findsOneWidget);
      final start = tester.getCenter(indicator).dx;

      await tester.tap(find.byKey(const ValueKey('nav-feed')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 120));
      final mid = tester.getCenter(indicator).dx;
      await tester.pumpAndSettle();
      final finish = tester.getCenter(indicator).dx;
      expect(selected, SocoTab.feed);
      // The Sovo droplet leads with a small spring overshoot by design, so
      // only check that it is moving toward the destination mid-way.
      expect(mid, greaterThan(start));
      expect(finish, greaterThan(start));
      final feed = tester.getRect(find.byKey(const ValueKey('nav-feed')));
      final pill = tester.getRect(indicator);
      expect(pill.center.dx, closeTo(feed.center.dx, .5));
      expect(find.byKey(const ValueKey('nav-chat')), findsOneWidget);
    },
  );
}

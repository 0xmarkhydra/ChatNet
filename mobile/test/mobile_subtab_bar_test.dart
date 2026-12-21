import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/mobile_subtab_bar.dart';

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

void main() {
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
    // Filter chips are 34px tall in the Sovo refresh.
    expect(tester.getSize(all).height, 34);
    expect(tester.getSize(unread).height, 34);
    expect(tester.getSize(group).height, 34);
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
    // Sovo chips are wider, so "Nhóm" starts past the 390px edge of the
    // horizontally scrolling strip: scroll it into view, then tap.
    await tap(tester, 'chat-folder-groups');
    expect(tester.getSize(filters).height, 46);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'contacts tabs stay visible and body swipe changes only the subpage',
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
      await tester.tap(key('nav-contacts'));
      for (var i = 0; i < 15; i++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      // Phone contacts: the "Bạn bè / Lời mời" segments sit in a fixed
      // header above the friends list (no separate tab strip any more).
      final segments = key('contacts-tab-0');
      final scroll = key('contacts-friends-scroll');
      final top = tester.getTopLeft(segments).dy;
      final height = tester.getSize(segments).height;
      await tester.drag(scroll, const Offset(0, -430));
      await tester.pumpAndSettle();
      expect(tester.getTopLeft(segments).dy, top);
      expect(tester.getSize(segments).height, height);
      // A body swipe moves to the adjacent subpage only.
      await tester.fling(scroll, const Offset(-240, 0), 1000);
      await tester.pumpAndSettle();
      expect(key('contacts-groups-screen'), findsOneWidget);
      expect(key('nav-contacts'), findsOneWidget);
      await tester.fling(
        key('contacts-groups-screen'),
        const Offset(240, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(scroll, findsOneWidget);
      expect(tester.getTopLeft(segments).dy, top);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('explore swipe keeps tabs fixed across categories', (
    tester,
  ) async {
    await open(tester, DemoApi());
    // Explore opens from the chat header; on mobile "All" is a compact list
    // with its own search field rather than the shell's header search.
    await tap(tester, 'header-explore');
    final strip = key('explore-fixed-tabs');
    final originalHeight = tester.getSize(strip).height;
    expect(originalHeight, 46);
    await tester.drag(key('explore-compact-all'), const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(tester.getSize(strip).height, originalHeight);
    await tester.drag(key('explore-compact-all'), const Offset(0, 280));
    await tester.pumpAndSettle();
    await tester.enterText(key('explore-compact-search'), 'not a person');
    await tester.pumpAndSettle();
    await tester.fling(key('explore-compact-all'), const Offset(-220, 0), 1000);
    await tester.pumpAndSettle();
    expect(key('explore-scroll-people'), findsOneWidget);
    expect(tester.getSize(strip).height, originalHeight);
    await tester.fling(
      key('explore-scroll-people'),
      const Offset(-220, 0),
      1000,
    );
    await tester.pumpAndSettle();
    expect(key('explore-scroll-posts'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

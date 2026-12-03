import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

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
      final strip = key('contacts-fixed-tabs');
      final scroll = key('contacts-friends-scroll');
      final header = key('mobile-header-slot');
      final originalHeight = tester.getSize(strip).height;
      expect(originalHeight, 46);
      await tester.drag(scroll, const Offset(0, -430));
      await tester.pumpAndSettle();
      expect(tester.getSize(header).height, 0);
      expect(tester.getSize(strip).height, originalHeight);
      expect(tester.getTopLeft(strip).dy, 0);
      await tester.fling(scroll, const Offset(-240, 0), 1000);
      await tester.pumpAndSettle();
      expect(key('contacts-groups-screen'), findsOneWidget);
      expect(tester.getSize(strip).height, originalHeight);
      await tester.fling(
        key('contacts-groups-screen'),
        const Offset(240, 0),
        1000,
      );
      await tester.pumpAndSettle();
      expect(scroll, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('explore swipe keeps tabs fixed and clears scoped search', (
    tester,
  ) async {
    await open(tester, DemoApi());
    await tap(tester, 'nav-discover');
    final strip = key('explore-fixed-tabs');
    final originalHeight = tester.getSize(strip).height;
    expect(originalHeight, 46);
    await tester.drag(key('explore-scroll-all'), const Offset(0, -450));
    await tester.pumpAndSettle();
    expect(tester.getSize(strip).height, originalHeight);
    expect(tester.getSize(key('mobile-header-slot')).height, 0);
    await tester.drag(key('explore-scroll-all'), const Offset(0, 280));
    await tester.pumpAndSettle();
    await tap(tester, 'header-search-open');
    await tester.enterText(key('shell-global-search'), 'not a person');
    await tester.pumpAndSettle();
    await tester.fling(key('explore-scroll-all'), const Offset(-220, 0), 1000);
    await tester.pumpAndSettle();
    expect(key('explore-scroll-people'), findsOneWidget);
    expect(key('shell-global-search'), findsNothing);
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

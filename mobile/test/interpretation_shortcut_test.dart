import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';

void main() {
  const shortcutKey = ValueKey('global-interpretation-shortcut');

  Future<void> mountPhone(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
  }

  testWidgets('floating interpreter button drags, snaps to an edge and opens', (
    tester,
  ) async {
    await mountPhone(tester);
    final button = find.byKey(shortcutKey);
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(44));

    // Default spot: right edge, clear of the floating dock.
    final start = tester.getRect(button);
    final dock = tester.getRect(
      find.byKey(const ValueKey('bottom-navigation')),
    );
    expect(start.right, closeTo(390 - 12, 1));
    expect(start.bottom, lessThanOrEqualTo(dock.top));

    // Drag toward the left half and up; on release it settles on the left.
    await tester.drag(button, const Offset(-260, -300));
    await tester.pumpAndSettle();
    final moved = tester.getRect(button);
    expect(moved.left, closeTo(12, 1));
    expect(moved.top, closeTo(start.top - 300, 1));

    // The spot survives a tab switch, and Profile hides the button.
    await tester.tap(find.byKey(const ValueKey('nav-feed')).hitTestable());
    await tester.pumpAndSettle();
    expect(tester.getRect(button).left, closeTo(12, 1));
    await tester.tap(find.byKey(const ValueKey('nav-profile')).hitTestable());
    await tester.pumpAndSettle();
    expect(button, findsNothing);
    await tester.tap(find.byKey(const ValueKey('nav-chat')).hitTestable());
    await tester.pumpAndSettle();

    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ambient-interpretation-screen')),
      findsOneWidget,
    );
    // The interpreter is already open, so the shortcut steps aside.
    expect(button, findsNothing);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('floating interpreter button tucks away while scrolling down', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    final post = api.posts.first;
    api.posts.addAll([
      for (var i = 0; i < 12; i++)
        {...post, 'id': 900 + i, 'content': 'Bài $i', 'attachments': []},
    ]);
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-feed')).hitTestable());
    await tester.pumpAndSettle();
    Offset tuck() => tester
        .widget<AnimatedSlide>(
          find.byKey(const ValueKey('global-interpretation-tuck')),
        )
        .offset;
    expect(tuck(), Offset.zero);

    // Reading down hides the header, the dock and the button together.
    final scroller = find
        .descendant(
          of: find.byType(FeedScreen),
          matching: find.byType(CustomScrollView),
        )
        .first;
    final down = await tester.startGesture(tester.getCenter(scroller));
    await down.moveBy(const Offset(0, -24));
    await tester.pump();
    await down.moveBy(const Offset(0, -160));
    await tester.pump();
    await down.up();
    await tester.pumpAndSettle();
    expect(tuck().dx, greaterThan(1));
    expect(find.byKey(shortcutKey).hitTestable(), findsNothing);

    // Scrolling back up brings it back where it was.
    final up = await tester.startGesture(tester.getCenter(scroller));
    await up.moveBy(const Offset(0, 24));
    await tester.pump();
    await up.moveBy(const Offset(0, 120));
    await tester.pump();
    await up.up();
    await tester.pumpAndSettle();
    expect(tuck(), Offset.zero);
    expect(find.byKey(shortcutKey).hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('the button opens the web-style interpreter over the page', (
    tester,
  ) async {
    await mountPhone(tester);
    final chatList = find.byKey(const ValueKey('rail-room-2'));
    expect(chatList, findsOneWidget);

    await tester.tap(find.byKey(shortcutKey));
    await tester.pumpAndSettle();
    final modal = find.byKey(const ValueKey('ambient-interpretation-screen'));
    expect(
      find.descendant(of: find.byType(Dialog), matching: modal),
      findsOneWidget,
    );
    // Same controls as the web modal: both languages, swap, sound and mic.
    for (final key in [
      'interpretation-language-source',
      'live-language-swap',
      'interpretation-language-target',
      'live-audio',
      'live-microphone',
      'live-close',
    ]) {
      expect(find.byKey(ValueKey(key)), findsOneWidget, reason: key);
    }
    // Full screen on a phone.
    expect(tester.getRect(find.byType(Dialog)).width, 390);

    await tester.tap(find.byKey(const ValueKey('live-close')));
    await tester.pumpAndSettle();
    // Closing returns to the page underneath, and the button comes back.
    expect(modal, findsNothing);
    expect(chatList.hitTestable(), findsOneWidget);
    expect(find.byKey(shortcutKey).hitTestable(), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('other pages keep the interpreter out of the content', (
    tester,
  ) async {
    await mountPhone(tester);
    for (final tab in ['discover', 'travel', 'profile']) {
      await tester.tap(find.byKey(ValueKey('nav-$tab')).hitTestable());
      await tester.pumpAndSettle();
      expect(find.byKey(shortcutKey), findsNothing, reason: tab);
    }

    // The market reaches it from its header instead.
    await tester.tap(find.byKey(const ValueKey('nav-discover')).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chợ').hitTestable().first);
    await tester.pumpAndSettle();
    expect(find.byKey(shortcutKey), findsNothing);
    final header = find.byKey(const ValueKey('header-interpretation'));
    expect(header.hitTestable(), findsOneWidget);
    await tester.tap(header);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ambient-interpretation-screen')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('live-close')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    expect(tester.takeException(), isNull);
  });

  testWidgets('an open conversation has no floating interpreter button', (
    tester,
  ) async {
    await mountPhone(tester);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byKey(shortcutKey), findsNothing);
    await tester.pump(const Duration(seconds: 1));
  });
}

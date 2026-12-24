import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/demo.dart';

Future<void> openProfile(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-profile')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('own profile has PWA sections and preserves account settings', (
    tester,
  ) async {
    final api = DemoApi();
    await openProfile(tester, api);
    expect(find.byKey(const ValueKey('profile-timeline')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-cover')), findsNothing);
    expect(
      find.byKey(const ValueKey('profile-passport-open')).hitTestable(),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('profile-owner-identity-card')),
        matching: find.byKey(const ValueKey('profile-avatar-wrap')),
      ),
      findsOneWidget,
    );
    for (final section in ['posts', 'image', 'video']) {
      expect(find.byKey(ValueKey('profile-tab-$section')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('profile-tab-about')), findsNothing);
    expect(find.byKey(const ValueKey('profile-tab-friends')), findsNothing);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.text('@minhanh'), findsWidgets);
    expect(find.byKey(const ValueKey('profile-friend-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('profile-open-contacts')), findsOneWidget);
  });

  testWidgets('profile timeline and media gallery load own posts', (
    tester,
  ) async {
    final api = DemoApi();
    api.posts.insert(0, {
      'id': 200,
      'author': 'minhanh',
      'content': 'Một ngày mới cùng ChatNet',
      'likes': 0,
      'liked': false,
      'comments': [],
      'attachments': [
        {
          'kind': 'image',
          'url': 'https://example.com/photo.png',
          'name': 'photo.png',
        },
      ],
      'createdAt': DateTime.now().toIso8601String(),
    });
    await openProfile(tester, api);
    expect(find.byKey(const ValueKey('profile-post-200')), findsOneWidget);
    await tester.ensureVisible(find.byKey(const ValueKey('profile-tab-image')));
    await tester.tap(find.byKey(const ValueKey('profile-tab-image')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-media-grid')), findsOneWidget);
  });

  testWidgets('profile friends can navigate into unified contacts', (
    tester,
  ) async {
    final api = DemoApi();
    await openProfile(tester, api);
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('profile-open-contacts'));
    // Centre it: scrolled to the very top, the sticky page header covers it.
    await Scrollable.ensureVisible(tester.element(open), alignment: .5);
    await tester.pumpAndSettle();
    expect(open.hitTestable(), findsOneWidget);
    await tester.tap(open);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('profile-timeline')).hitTestable(),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('nav-chat')), findsOneWidget);
    // Invitations now load independently, so the route can settle before the
    // demo transport's latency timer completes.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(find.byType(ContactsScreen).hitTestable(), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/profile/profile.dart';

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets(
      'profile masthead fits ${width.toInt()}px and retains actions',
      (tester) async {
        tester.view.physicalSize = Size(width, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var edits = 0;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: ProfileMasthead(
                  displayName: 'Minh Anh',
                  username: 'minhanh',
                  bio: 'Một ngày mới',
                  fetchProfileImage: false,
                  coverAction: IconButton(
                    key: const ValueKey('test-cover-action'),
                    onPressed: () => edits++,
                    icon: const Icon(Icons.camera_alt_outlined),
                  ),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        final cover = tester.getRect(
          find.byKey(const ValueKey('profile-cover')),
        );
        final avatar = tester.getRect(
          find.byKey(const ValueKey('profile-avatar-wrap')),
        );
        expect(cover.size, Size(width, 272));
        expect(avatar.size, const Size(104, 104));
        expect(avatar.left - cover.left, 16);
        expect(avatar.top - cover.top, 160);
        // The clipped cover edge is at 222, above the unpainted image bounds.
        expect(avatar.top, lessThan(cover.top + 222));
        expect(avatar.bottom, greaterThan(cover.top + 222));
        expect(
          find.byKey(const ValueKey('profile-owner-identity-card')),
          findsNothing,
        );
        expect(find.text('Một ngày mới'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('test-cover-action')));
        expect(edits, 1);
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('PF-01 owner identity and Edit stay usable at $width px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-profile')));
      await tester.pumpAndSettle();

      final card = find.byKey(const ValueKey('profile-owner-identity-card'));
      expect(find.text('@${api.user['username']}'), findsOneWidget);
      expect(
        find.descendant(
          of: card,
          matching: find.text(api.user['displayName'].toString()),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('profile-cover')), findsOneWidget);
      final cover = tester.getRect(find.byKey(const ValueKey('profile-cover')));
      final avatar = tester.getRect(
        find.byKey(const ValueKey('profile-avatar-wrap')),
      );
      expect(cover.width, width);
      expect(avatar.size, const Size(68, 68));
      expect(
        find.byKey(const ValueKey('profile-passport-open')),
        findsOneWidget,
      );
      final edit = find.byKey(const ValueKey('profile-edit-open'));
      await Scrollable.ensureVisible(tester.element(edit), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(edit.hitTestable());
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('profile-display-name')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('profile-owner-identity-card')),
        findsNothing,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }

  for (final brightness in [Brightness.light, Brightness.dark]) {
    testWidgets(
      'DM-05b profile masthead fits 320px at 160% text in ${brightness.name}',
      (tester) async {
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            theme: brightness == Brightness.dark
                ? ThemeData.dark()
                : ThemeData.light(),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.6)),
              child: child!,
            ),
            home: const Scaffold(
              body: SingleChildScrollView(
                child: ProfileMasthead(
                  displayName: 'Minh Anh',
                  username: 'minhanh',
                  city: 'Tokyo',
                  bio: 'Một ngày mới',
                  friendCount: '64 bạn bè',
                  fetchProfileImage: false,
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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
        final coverBox = find.byKey(const ValueKey('profile-cover'));
        final avatarBox = find.byKey(const ValueKey('profile-avatar-wrap'));
        final coverAction = find.byKey(const ValueKey('test-cover-action'));
        void expectMasthead() {
          final cover = tester.getRect(coverBox);
          final avatar = tester.getRect(avatarBox);
          final clip = tester.widget<ClipPath>(
            find.ancestor(of: coverBox, matching: find.byType(ClipPath)),
          );
          final visibleBottom = clip.clipper!
              .getClip(cover.size)
              .getBounds()
              .bottom;
          // The 272px image is clipped at the 222px wave edge.
          expect(cover.size, Size(width, 272));
          expect(visibleBottom, closeTo(222, .01));
          expect(avatar.size, const Size(104, 104));
          expect(avatar.left - cover.left, closeTo(16, .01));
          expect(avatar.top - cover.top, closeTo(160, .01));
          expect(avatar.top, lessThan(cover.top + visibleBottom));
          expect(avatar.bottom, greaterThan(cover.top + visibleBottom));
          expect(find.text('Một ngày mới'), findsOneWidget);
          expect(coverAction.hitTestable(), findsOneWidget);
          expect(tester.takeException(), isNull);
        }

        expectMasthead();
        await tester.tap(coverAction);
        expect(edits, 1);

        final dispatcher = tester.binding.platformDispatcher;
        dispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(dispatcher.clearTextScaleFactorTestValue);
        await tester.pumpAndSettle();
        expect(MediaQuery.textScalerOf(tester.element(coverBox)).scale(10), 16);
        expectMasthead();
        await tester.tap(coverAction);
        expect(edits, 2);
      },
    );
  }
}

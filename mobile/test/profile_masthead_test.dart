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
        final cover = tester.getRect(
          find.byKey(const ValueKey('profile-cover')),
        );
        final avatar = tester.getRect(
          find.byKey(const ValueKey('profile-avatar-wrap')),
        );
        expect(cover.size, Size(width, 250));
        expect(avatar.size, const Size(180, 180));
        expect(avatar.center.dx, closeTo(cover.center.dx, 0.1));
        expect(avatar.top, lessThan(cover.bottom));
        expect(avatar.bottom, greaterThan(cover.bottom));
        expect(find.text('Một ngày mới'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('test-cover-action')));
        expect(edits, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

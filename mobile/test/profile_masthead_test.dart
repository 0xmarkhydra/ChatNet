import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/profile_cover_wave_clipper.dart';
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
        expect(cover.size, Size(width, ProfileHeroGeometry.own.imageHeight));
        // ChatNet.pen 06a: 104px avatar, left-aligned, set into the cover's
        // circular cutout.
        const geometry = ProfileHeroGeometry.own;
        expect(
          avatar.size,
          const Size.square(ProfileHeroGeometry.avatarSize),
        );
        expect(avatar.left, closeTo(ProfileHeroGeometry.avatarLeft, 0.1));
        expect(avatar.top, closeTo(geometry.avatarTop, 0.1));
        expect(avatar.top, lessThan(cover.bottom));
        expect(find.text('Một ngày mới'), findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('test-cover-action')));
        expect(edits, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

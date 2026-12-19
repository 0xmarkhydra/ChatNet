import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/profile_cover_wave_clipper.dart';
import 'package:soco/core/widgets/soco_profile_avatar_frame.dart';
import 'package:soco/core/widgets/soco_story_ring.dart';
import 'package:soco/demo.dart';
import 'profile_timeline_parity_test.dart' show openProfile;

void main() {
  test(
    'cover cutout is concentric with the 104 px avatar at mobile and desktop widths',
    () {
      for (final geometry in [
        ProfileHeroGeometry.own,
        ProfileHeroGeometry.visitor,
      ]) {
        for (final width in [320.0, 390.0, 412.0, 760.0]) {
          final path = ProfileCoverWaveClipper(
            geometry: geometry,
          ).getClip(Size(width, geometry.imageHeight));
          final center = geometry.avatarCenter;
          expect(
            ProfileHeroGeometry.cutoutRadius -
                ProfileHeroGeometry.avatarSize / 2,
            10,
          );
          for (final angle in [
            math.pi * 1.3,
            math.pi * 1.5,
            math.pi * 1.7,
            math.pi * 1.74,
          ]) {
            final unit = Offset(math.cos(angle), math.sin(angle));
            expect(
              path.contains(
                center + unit * (ProfileHeroGeometry.cutoutRadius - 2),
              ),
              false,
            );
            expect(
              path.contains(
                center + unit * (ProfileHeroGeometry.cutoutRadius + 2),
              ),
              true,
            );
          }
          // Both shoulders are mirrored about the avatar centre, including
          // the visible portion of the left shoulder clipped by the viewport.
          for (final dx in [45.0, 55.0, 65.0]) {
            for (var y = center.dy - 55; y < geometry.coverBottom; y += 2) {
              expect(
                path.contains(Offset(center.dx - dx, y)),
                path.contains(Offset(center.dx + dx, y)),
              );
            }
          }
          // The shoulder must extend beyond the circle before flattening.
          final shoulderX = center.dx + ProfileHeroGeometry.cutoutRadius + 10;
          expect(
            path.contains(Offset(shoulderX, geometry.coverBottom - 2)),
            false,
          );
          expect(
            path.contains(Offset(shoulderX, geometry.coverBottom - 50)),
            true,
          );
          expect(
            path.contains(Offset(width - 2, geometry.coverBottom - 1)),
            true,
          );
          expect(
            path.contains(Offset(width - 2, geometry.coverBottom + 1)),
            false,
          );
        }
      }
    },
  );

  testWidgets(
    'rainbow and shimmer animate, reduced motion freezes, and presence remains separate',
    (tester) async {
      Widget frame(bool reduced, bool active) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: Center(
            child: SocoProfileAvatarFrame(
              hasStory: active,
              online: true,
              child: const ColoredBox(color: Colors.white),
            ),
          ),
        ),
      );
      await tester.pumpWidget(frame(false, true));
      final paint = find.byKey(const ValueKey('soco-story-ring-paint'));
      final first =
          tester.widget<CustomPaint>(paint).painter! as SocoStoryRingPainter;
      final before = first.clock.value;
      await tester.pump(const Duration(milliseconds: 800));
      expect(first.clock.value, greaterThan(before));
      expect(
        SocoStoryRingPainter.colorAt(.4, before * 50),
        isNot(SocoStoryRingPainter.colorAt(.4, first.clock.value * 50)),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('soco-profile-avatar-frame'))),
        const Size(104, 104),
      );
      expect(
        tester.getSize(find.byKey(const ValueKey('profile-presence-dot'))),
        const Size(24, 24),
      );
      await tester.pumpWidget(frame(true, true));
      await tester.pumpAndSettle();
      expect(
        (tester.widget<CustomPaint>(paint).painter! as SocoStoryRingPainter)
            .clock
            .value,
        0,
      );
      await tester.pumpWidget(frame(false, false));
      await tester.pumpAndSettle();
      expect(paint, findsNothing);
      expect(
        find.byKey(const ValueKey('profile-presence-dot')),
        findsOneWidget,
      );
    },
  );

  testWidgets(
    'own avatar is the change-image action and has no camera overlay',
    (tester) async {
      final api = DemoApi();
      await openProfile(tester, api);
      // The overview avatar is display-only; changing it happens in the
      // profile editor, which keeps the camera badge off the hero.
      final hero = find.byKey(const ValueKey('profile-avatar-wrap'));
      expect(hero, findsOneWidget);
      expect(
        find.descendant(
          of: hero,
          matching: find.byIcon(Icons.camera_alt_outlined),
        ),
        findsNothing,
      );
      expect(
        find.descendant(
          of: hero,
          matching: find.byKey(const ValueKey('profile-presence-dot')),
        ),
        findsOneWidget,
      );
      final edit = find.byKey(const ValueKey('profile-edit-open'));
      await tester.ensureVisible(edit);
      await tester.tap(edit);
      await tester.pumpAndSettle();
      final avatar = find.byKey(const ValueKey('profile-avatar-edit'));
      expect(avatar, findsOneWidget);
      expect(tester.widget<GestureDetector>(avatar).onTap, isNotNull);
    },
  );
}

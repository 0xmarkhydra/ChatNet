import 'package:flutter/material.dart';
import '../../theme.dart';
import 'profile_cover_wave_clipper.dart';
import 'soco_story_ring.dart';

/// Pen avatar variant enlarged by 8 px; presence retains its original dimensions.
class SocoProfileAvatarFrame extends StatelessWidget {
  const SocoProfileAvatarFrame({
    super.key,
    required this.hasStory,
    required this.online,
    required this.child,
  });
  final bool hasStory;
  final bool? online;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    const size = ProfileHeroGeometry.avatarSize;
    final photo = SizedBox.square(
      dimension: ProfileHeroGeometry.photoSize,
      child: ClipOval(child: child),
    );
    return SizedBox.square(
      key: const ValueKey('soco-profile-avatar-frame'),
      dimension: size,
      child: Stack(
        fit: StackFit.expand,
        clipBehavior: Clip.none,
        children: [
          if (hasStory)
            SocoStoryRing(size: size, thickness: .058, child: photo)
          else
            Center(child: photo),
          if (online != null)
            Positioned(
              // Sits on the photo's rim (45 degrees) so it hugs the circle.
              left: size / 2 + ProfileHeroGeometry.photoSize / 2 * .7071 - 17,
              top: size / 2 + ProfileHeroGeometry.photoSize / 2 * .7071 - 17,
              child: IgnorePointer(
                child: Container(
                  key: const ValueKey('profile-presence-dot'),
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: online!
                        ? const Color(0xff22c55e)
                        : const Color(0xff94a3b8),
                    border: Border.all(color: Colors.white, width: 3),
                  ),
                  alignment: Alignment.center,
                  child: online!
                      ? null
                      : Container(
                          width: 7,
                          height: 7,
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            color: socoSurfaceMuted,
                          ),
                        ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../../localization.dart';
import '../../../../theme.dart';
import '../../../feed/presentation/widgets/feed_attachment_image.dart';
import '../../../../widgets.dart';
import '../../../../core/widgets/profile_cover_wave_clipper.dart';
import '../../../../core/widgets/soco_profile_avatar_frame.dart';

/// Shared native masthead for own and visitor profiles.
class ProfileMasthead extends StatelessWidget {
  const ProfileMasthead({
    super.key,
    required this.displayName,
    required this.username,
    required this.fetchProfileImage,
    this.coverUrl,
    this.online = false,
    this.avatarUrl,
    this.bio = '',
    this.city = '',
    this.friendCount,
    this.coverAction,
    this.avatarAction,
    this.onAvatarTap,
    this.actions,
  });

  final String displayName;
  final String username;
  final bool fetchProfileImage;
  final String? coverUrl;
  final bool online;
  final String? avatarUrl;
  final String bio;
  final String city;
  final String? friendCount;
  final Widget? coverAction;
  final Widget? avatarAction;

  /// Own profile only: tapping the avatar itself changes the photo, so no
  /// camera badge is drawn over it. Null for visitors (avatar is not a button).
  final VoidCallback? onAvatarTap;
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const geometry = ProfileHeroGeometry.own;
    final frame = SocoProfileAvatarFrame(
      hasStory: false,
      online: online,
      child: UserAvatar(
        name: displayName,
        username: username,
        size: ProfileHeroGeometry.photoSize,
        circular: true,
        showShadow: false,
        imageUrl: avatarUrl,
        fetchProfileImage: fetchProfileImage,
      ),
    );
    return ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            key: const ValueKey('profile-cover-hero'),
            height: geometry.height,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: geometry.imageHeight,
                  child: ClipPath(
                    clipper: const ProfileCoverWaveClipper(geometry: geometry),
                    child: DecoratedBox(
                      key: const ValueKey('profile-cover'),
                      decoration: const BoxDecoration(gradient: socoGradient),
                      child: coverUrl == null || coverUrl!.isEmpty
                          ? null
                          : FeedAttachmentImage(
                              attachment: {'url': coverUrl!},
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) =>
                                  const SizedBox.expand(),
                            ),
                    ),
                  ),
                ),
                Positioned(
                  left: ProfileHeroGeometry.avatarLeft,
                  top: geometry.avatarTop,
                  child: KeyedSubtree(
                    key: const ValueKey('profile-avatar-wrap'),
                    child: Stack(
                      clipBehavior: Clip.none,
                      children: [
                        if (onAvatarTap == null)
                          frame
                        else
                          Tooltip(
                            message: tr(context, 'profile.changeAvatar'),
                            child: Material(
                              type: MaterialType.transparency,
                              shape: const CircleBorder(),
                              child: InkWell(
                                key: const ValueKey('profile-avatar-change'),
                                customBorder: const CircleBorder(),
                                onTap: onAvatarTap,
                                child: frame,
                              ),
                            ),
                          ),
                        if (avatarAction != null)
                          Positioned(
                            right: -4,
                            bottom: -4,
                            child: avatarAction!,
                          ),
                      ],
                    ),
                  ),
                ),
                if (coverAction != null)
                  Positioned(top: 64, right: 16, child: coverAction!),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: const TextStyle(
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                    height: 1.25,
                    color: Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '@$username',
                  style: const TextStyle(color: socoMuted, fontSize: 13),
                ),
                if (friendCount != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    friendCount!,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                if (bio.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    bio,
                    style: const TextStyle(
                      color: Color(0xFF475569),
                      height: 1.4,
                    ),
                  ),
                ],
                if (city.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(city, style: const TextStyle(color: socoMuted)),
                ],
                if (actions != null) ...[const SizedBox(height: 12), actions!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

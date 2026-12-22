import 'package:flutter/material.dart';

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
    this.noteBubble,
    this.actions,
    this.compactOwner = false,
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
  final Widget? noteBubble;
  final Widget? actions;
  final bool compactOwner;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    const geometry = ProfileHeroGeometry.own;
    final inline =
        compactOwner &&
        (coverUrl == null || coverUrl!.isEmpty) &&
        coverAction == null;
    final avatar = KeyedSubtree(
      key: const ValueKey('profile-avatar-wrap'),
      child: Stack(
        clipBehavior: Clip.none,
        children: [
          SocoProfileAvatarFrame(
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
          ),
          if (avatarAction != null)
            Positioned(right: -4, bottom: -4, child: avatarAction!),
        ],
      ),
    );
    return ColoredBox(
      color: inline
          ? Theme.of(context).scaffoldBackgroundColor
          : colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (inline)
            const SizedBox(height: 52)
          else
            SizedBox(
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
                      clipper: const ProfileCoverWaveClipper(
                        geometry: geometry,
                      ),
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
                    child: avatar,
                  ),
                  if (noteBubble != null)
                    Positioned(
                      left: ProfileHeroGeometry.avatarLeft - 4,
                      bottom: (geometry.height - geometry.avatarTop) - 6,
                      child: noteBubble!,
                    ),
                  if (coverAction != null)
                    Positioned(top: 64, right: 16, child: coverAction!),
                ],
              ),
            ),
          Container(
            key: compactOwner
                ? const ValueKey('profile-owner-identity-card')
                : null,
            margin: compactOwner
                ? const EdgeInsets.fromLTRB(16, 4, 16, 8)
                : EdgeInsets.zero,
            padding: compactOwner
                ? const EdgeInsets.all(14)
                : const EdgeInsets.fromLTRB(16, 4, 16, 12),
            decoration: compactOwner
                ? BoxDecoration(
                    color: colors.surface,
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: colors.outlineVariant),
                  )
                : null,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    if (inline) ...[
                      Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (noteBubble != null) ...[
                            noteBubble!,
                            const SizedBox(height: 2),
                          ],
                          SizedBox.square(
                            dimension: 64,
                            child: FittedBox(child: avatar),
                          ),
                        ],
                      ),
                      const SizedBox(width: 12),
                    ],
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            displayName,
                            style: TextStyle(
                              fontSize: compactOwner ? 20 : 24,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                              color: compactOwner
                                  ? colors.onSurface
                                  : const Color(0xFF0F172A),
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '@$username',
                            style: TextStyle(
                              color: compactOwner
                                  ? colors.onSurfaceVariant
                                  : socoMuted,
                              fontSize: compactOwner ? 14 : 13,
                            ),
                          ),
                          if (friendCount != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              friendCount!,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
                if (bio.trim().isNotEmpty) ...[
                  const SizedBox(height: 10),
                  Text(
                    bio,
                    style: TextStyle(
                      color: compactOwner
                          ? colors.onSurfaceVariant
                          : const Color(0xFF475569),
                      height: 1.4,
                    ),
                  ),
                ],
                if (city.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    city,
                    style: TextStyle(
                      color: compactOwner ? colors.onSurfaceVariant : socoMuted,
                    ),
                  ),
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

import 'package:flutter/material.dart';

import '../../../../theme.dart';
import '../../../feed/presentation/widgets/feed_attachment_image.dart';
import '../../../../widgets.dart';
import '../../../../core/widgets/profile_cover_wave_clipper.dart';
import '../../../../core/widgets/soco_profile_avatar_frame.dart';
import '../../../../core/theme/sovo_hues.dart';
import '../../../../core/theme/soco_tokens.dart';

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
    final dark = Theme.of(context).brightness == Brightness.dark;
    final colors = Theme.of(context).colorScheme;
    const geometry = ProfileHeroGeometry.own;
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
      color: compactOwner
          ? Theme.of(context).scaffoldBackgroundColor
          : colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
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
                    clipper: const ProfileCoverWaveClipper(geometry: geometry),
                    child: DecoratedBox(
                      key: const ValueKey('profile-cover'),
                      decoration: BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: dark
                              ? const [
                                  SovoHues.nightPassport,
                                  SovoHues.passportNavy,
                                  SovoHues.passportPlum,
                                ]
                              : const [
                                  SovoHues.passportBlue,
                                  SovoHues.passportRoyal,
                                  SovoHues.passportGrape,
                                ],
                          stops: const [0.0, 0.55, 1.0],
                        ),
                      ),
                      child: coverUrl == null || coverUrl!.isEmpty
                          ? Stack(
                              fit: StackFit.expand,
                              children: [
                                Positioned(
                                  right: -44,
                                  top: -54,
                                  child: Container(
                                    width: 190,
                                    height: 190,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: SovoHues.sky400A2E,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  left: -30,
                                  bottom: -55,
                                  child: Container(
                                    width: 170,
                                    height: 170,
                                    decoration: const BoxDecoration(
                                      shape: BoxShape.circle,
                                      color: SovoHues.violet400A30,
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: -12,
                                  top: -22,
                                  child: Container(
                                    width: 210,
                                    height: 210,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: SovoHues.white.withValues(
                                          alpha: 0.08,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  right: 18,
                                  top: 8,
                                  child: Container(
                                    width: 150,
                                    height: 150,
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: SovoHues.white.withValues(
                                          alpha: 0.05,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            )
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
            padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  displayName,
                  style: TextStyle(
                    fontSize: SocoTokens.display,
                    fontWeight: FontWeight.w700,
                    letterSpacing: -0.3,
                    height: 1.2,
                    color: compactOwner || dark
                        ? colors.onSurface
                        : const Color(0xFF0F172A),
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  city.trim().isNotEmpty
                      ? '@$username · ${city.trim()}'
                      : '@$username',
                  style: TextStyle(
                    color: compactOwner || dark
                        ? colors.onSurfaceVariant
                        : socoMuted,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                if (bio.trim().isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    bio,
                    style: TextStyle(
                      fontSize: 14,
                      color: compactOwner || dark
                          ? colors.onSurface
                          : const Color(0xFF334155),
                      height: 1.4,
                    ),
                  ),
                ],
                if (friendCount != null) ...[
                  const SizedBox(height: 6),
                  Text(
                    friendCount!,
                    style: TextStyle(
                      fontSize: SocoTokens.label,
                      fontWeight: FontWeight.w600,
                      color: colors.onSurfaceVariant,
                    ),
                  ),
                ],
                if (actions != null) ...[const SizedBox(height: 14), actions!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

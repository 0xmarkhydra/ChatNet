import 'package:flutter/material.dart';

import '../../../../theme.dart';
import '../../../feed/presentation/widgets/feed_attachment_image.dart';
import '../../../../widgets.dart';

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
  final Widget? actions;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ColoredBox(
      color: colors.surface,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            height: 322,
            child: Stack(
              alignment: Alignment.topCenter,
              children: [
                Positioned(
                  top: 0,
                  left: 0,
                  right: 0,
                  height: 250,
                  child: DecoratedBox(
                    key: const ValueKey('profile-cover'),
                    decoration: const BoxDecoration(gradient: socoGradient),
                    child: coverUrl == null || coverUrl!.isEmpty
                        ? null
                        : FeedAttachmentImage(
                            attachment: {'url': coverUrl!},
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const SizedBox.expand(),
                          ),
                  ),
                ),
                Positioned(
                  top: 222,
                  left: 0,
                  right: 0,
                  bottom: 0,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: colors.surface,
                      borderRadius: const BorderRadius.vertical(
                        top: Radius.circular(28),
                      ),
                    ),
                  ),
                ),
                Positioned(
                  top: 134,
                  child: Container(
                    key: const ValueKey('profile-avatar-wrap'),
                    width: 180,
                    height: 180,
                    padding: const EdgeInsets.all(5),
                    decoration: BoxDecoration(
                      color: colors.surface,
                      shape: BoxShape.circle,
                    ),
                    child: Stack(
                      children: [
                        UserAvatar(
                          name: displayName,
                          username: username,
                          size: 170,
                          circular: true,
                          online: online,
                          imageUrl: avatarUrl,
                          fetchProfileImage: fetchProfileImage,
                        ),
                        if (avatarAction != null)
                          Positioned(right: 0, bottom: 0, child: avatarAction!),
                      ],
                    ),
                  ),
                ),
                if (coverAction != null)
                  Positioned(top: 170, right: 16, child: coverAction!),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: Column(
              children: [
                Text(
                  displayName,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontSize: 26,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  '@$username',
                  textAlign: TextAlign.center,
                  style: Theme.of(
                    context,
                  ).textTheme.bodyMedium?.copyWith(color: socoMuted),
                ),
                if (friendCount != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    friendCount!,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                ],
                if (bio.trim().isNotEmpty) ...[
                  const SizedBox(height: 12),
                  Text(bio, textAlign: TextAlign.center),
                ],
                if (city.trim().isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    city,
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: socoMuted),
                  ),
                ],
                if (actions != null) ...[const SizedBox(height: 8), actions!],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

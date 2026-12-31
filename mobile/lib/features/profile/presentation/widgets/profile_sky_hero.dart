import 'package:flutter/material.dart';

import '../../../../core/theme/soco_tokens.dart';
import '../../../../core/widgets/app_icon.dart';
import '../../../../core/widgets/mobile_page_header.dart';
import '../../../../core/widgets/sky_scene.dart';
import '../../../../localization.dart';
import '../../../../widgets.dart';

/// Own profile on the travel scene. The passport starts on the scene and
/// continues below its wave edge.
class ProfileSkyHero extends StatelessWidget {
  const ProfileSkyHero({
    super.key,
    required this.displayName,
    required this.username,
    required this.bio,
    required this.details,
    required this.onEdit,
    required this.onCreateStory,
    required this.passport,
    this.note,
    this.coverUrl,
    this.avatarUrl,
    this.fetchProfileImage = true,
  });

  /// Part of the passport that sits on the scene.
  static const _overlap = 108.0;
  static const _ring = 68.0;

  final String displayName, username, bio, details;
  final VoidCallback onEdit, onCreateStory;
  final Widget passport;
  final Widget? note;
  final String? coverUrl, avatarUrl;
  final bool fetchProfileImage;

  @override
  Widget build(BuildContext context) {
    final cover = coverUrl;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Stack(
          clipBehavior: Clip.none,
          children: [
            Positioned.fill(
              top: -skyTopInset(context),
              bottom: -_overlap,
              child: SkyBackdrop(
                key: const ValueKey('profile-cover'),
                scene: SkyScene.profile,
                image: cover == null || cover.isEmpty
                    ? null
                    : Image.network(
                        cover,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => Image.asset(
                          'assets/travel/scenes/danang.jpg',
                          fit: BoxFit.cover,
                        ),
                      ),
              ),
            ),
            MediaQuery.withClampedTextScaling(
              maxScaleFactor: 1.3,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(
                  SocoTokens.space4,
                  MobilePageHeader.height,
                  SocoTokens.space4,
                  SocoTokens.space2,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _identity(),
                    ?note,
                    const SizedBox(height: SocoTokens.space1),
                    Row(
                      spacing: SocoTokens.space2,
                      children: [
                        Expanded(
                          child: _button(
                            const ValueKey('profile-edit-open'),
                            LucideIcons.pencil,
                            tr(context, 'profile.editShort'),
                            onEdit,
                          ),
                        ),
                        Expanded(
                          child: _button(
                            const ValueKey('profile-hero-story'),
                            LucideIcons.circlePlus,
                            tr(context, 'profile.createStoryShort'),
                            onCreateStory,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(
            SocoTokens.space4,
            0,
            SocoTokens.space4,
            SocoTokens.space1,
          ),
          child: ConstrainedBox(
            // Keeps the tabs below the scene while the passport loads.
            constraints: const BoxConstraints(minHeight: _overlap),
            child: passport,
          ),
        ),
      ],
    );
  }

  Widget _identity() => Row(
    key: const ValueKey('profile-owner-identity-card'),
    children: [
      Container(
        key: const ValueKey('profile-avatar-wrap'),
        width: _ring,
        height: _ring,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: SkyColors.coral, width: 2),
        ),
        child: UserAvatar(
          name: displayName,
          username: username,
          size: _ring - 8,
          circular: true,
          showShadow: false,
          imageUrl: avatarUrl,
          fetchProfileImage: fetchProfileImage,
        ),
      ),
      const SizedBox(width: SocoTokens.space3),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              displayName,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: SkyColors.ink,
                fontSize: SocoTokens.page,
                height: 1.25,
                fontWeight: FontWeight.w700,
              ),
            ),
            if (bio.trim().isNotEmpty)
              Text(
                bio.trim(),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SkyColors.inkSoft,
                  fontSize: SocoTokens.label,
                  height: 1.4,
                  fontWeight: FontWeight.w500,
                ),
              ),
            if (details.isNotEmpty)
              Text(
                details,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SkyColors.inkSoft,
                  fontSize: SocoTokens.caption,
                  height: 1.5,
                  fontWeight: FontWeight.w500,
                ),
              ),
          ],
        ),
      ),
    ],
  );

  Widget _button(
    Key key,
    IconData icon,
    String label,
    VoidCallback onPressed,
  ) => TextButton.icon(
    key: key,
    onPressed: onPressed,
    style: TextButton.styleFrom(
      foregroundColor: SkyColors.ink,
      backgroundColor: SkyColors.glassStrong,
      side: const BorderSide(color: SkyColors.glassLine),
      minimumSize: const Size(0, SocoTokens.touch),
      shape: const StadiumBorder(),
      textStyle: const TextStyle(
        fontFamily: 'Be Vietnam Pro',
        fontSize: SocoTokens.body,
        fontWeight: FontWeight.w600,
      ),
    ),
    icon: AppIcon(icon, size: SocoTokens.iconSm, color: SkyColors.ink),
    label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
  );
}

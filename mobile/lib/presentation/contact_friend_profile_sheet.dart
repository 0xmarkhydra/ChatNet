import 'package:flutter/material.dart';

import '../api.dart';
import '../call_surface.dart';
import '../core/theme/soco_tokens.dart';
import '../core/theme/sovo_colors.dart';
import '../core/widgets/app_icon.dart';
import '../core/widgets/sky_app_bar.dart';
import '../core/widgets/sky_scene.dart';
import '../core/widgets/sovo_card.dart';
import '../localization.dart';
import '../widgets.dart';

/// Contact profile: identity and quick actions on the scene, then the private
/// notes, shared information and safety actions.
class ContactFriendProfileSheet extends StatelessWidget {
  const ContactFriendProfileSheet({
    super.key,
    required this.person,
    required this.metadata,
    required this.api,
    required this.onMessage,
    required this.onViewProfile,
    required this.onUpdateMetadata,
    required this.onUnfriend,
    required this.onBlock,
    required this.onReport,
    this.onCallHistory,
  });

  final Json person;
  final Json metadata;
  final Api api;
  final VoidCallback onMessage;
  final VoidCallback onViewProfile;
  final Future<void> Function(String field) onUpdateMetadata;
  final Future<void> Function() onUnfriend;
  final Future<void> Function() onBlock;
  final Future<void> Function() onReport;

  /// PL-02: opens this contact's call history.
  final VoidCallback? onCallHistory;

  Future<void> _call(BuildContext context, {required bool video}) async {
    try {
      final conversation = object(
        await api.request('POST', '/api/conversations/direct', {
          'username': person['username'],
        }),
      );
      if (!context.mounted) return;
      await showCallSurface(
        context,
        api: api,
        conversation: conversation,
        video: video,
      );
    } catch (_) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(tr(context, 'friend.callFailed'))));
    }
  }

  @override
  Widget build(BuildContext context) {
    String t(String key) => tr(context, 'friend.$key');
    final nickname = metadata['nickname']?.toString() ?? '';
    final username = person['username']?.toString() ?? '';
    final name = nickname.isNotEmpty
        ? nickname
        : person['displayName']?.toString() ?? username;
    final blockedByMe = person['blockedByMe'] == true;
    final blocked = blockedByMe || person['blockedByOther'] == true;
    final note = metadata['note']?.toString() ?? '';
    final favorite = metadata['favorite'] == true;
    final danger = Theme.of(context).colorScheme.error;
    final status = person['blockedByOther'] == true
        ? t('blockedByOther')
        : blockedByMe
        ? t('blockedByMe')
        : tr(
            context,
            person['online'] == true ? 'contacts.online' : 'contacts.offline',
          );
    return Scaffold(
      key: const ValueKey('friend-profile-page'),
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        scene: SkyScene.explore,
        title: t('title'),
        backKey: const ValueKey('friend-profile-close'),
        bodyHeight: 252,
        body: SizedBox(
          key: const ValueKey('friend-profile-hero'),
          width: double.infinity,
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                child: UserAvatar(
                  key: const ValueKey('friend-profile-avatar'),
                  name: name,
                  username: username,
                  online: person['online'] == true && !blocked,
                  size: 84,
                  circular: true,
                  fetchProfileImage: !api.isDemo,
                ),
              ),
              const SizedBox(height: SocoTokens.space2),
              Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SkyColors.ink,
                  fontSize: SocoTokens.titleSm,
                  height: 1.25,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                '@$username · $status',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: SkyColors.inkSoft,
                  fontSize: SocoTokens.caption,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: SocoTokens.space3),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  _HeroAction(
                    icon: LucideIcons.messageCircle,
                    label: t('message'),
                    onTap: onMessage,
                  ),
                  _HeroAction(
                    icon: LucideIcons.phone,
                    label: t('call'),
                    onTap: blocked ? null : () => _call(context, video: false),
                  ),
                  _HeroAction(
                    icon: LucideIcons.video,
                    label: t('video'),
                    onTap: blocked ? null : () => _call(context, video: true),
                  ),
                  _HeroAction(
                    icon: favorite ? LucideIcons.pinOff : LucideIcons.pin,
                    label: t(favorite ? 'unpin' : 'pin'),
                    onTap: () => onUpdateMetadata('favorite'),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        key: const ValueKey('friend-profile-content'),
        padding: EdgeInsets.fromLTRB(
          SocoTokens.space4,
          SocoTokens.space2,
          SocoTokens.space4,
          SocoTokens.space6 + MediaQuery.paddingOf(context).bottom,
        ),
        children: [
          SovoCard(
            child: Column(
              children: [
                SovoRow(
                  icon: LucideIcons.tag,
                  title: t('nickname'),
                  subtitle: nickname.isEmpty ? t('nicknameEmpty') : nickname,
                  onTap: () => onUpdateMetadata('nickname'),
                ),
                SovoRow(
                  icon: LucideIcons.stickyNote,
                  color: SovoTileColors.amber,
                  title: t('note'),
                  subtitle: note.isEmpty ? t('noteEmpty') : note,
                  onTap: () => onUpdateMetadata('note'),
                ),
                if (person['mutualGroups'] case final num groups)
                  SovoRow(
                    icon: LucideIcons.users,
                    color: SovoTileColors.violet,
                    title: t('mutualGroups'),
                    value: '$groups',
                  ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: Column(
              children: [
                SovoRow(
                  icon: LucideIcons.user,
                  color: SovoTileColors.sky,
                  title: t('viewProfile'),
                  onTap: onViewProfile,
                ),
                if (onCallHistory case final open?)
                  SovoRow(
                    key: const ValueKey('contact-call-history'),
                    icon: LucideIcons.history,
                    color: SovoTileColors.teal,
                    title: tr(context, 'chat.callHistory'),
                    onTap: open,
                  ),
              ],
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          SovoCard(
            child: Column(
              children: [
                if (person['blockedByOther'] != true)
                  SovoRow(
                    icon: LucideIcons.ban,
                    color: SovoTileColors.red,
                    title: t(blockedByMe ? 'unblock' : 'block'),
                    titleColor: danger,
                    onTap: onBlock,
                  ),
                SovoRow(
                  icon: LucideIcons.flag,
                  color: SovoTileColors.red,
                  title: t('report'),
                  titleColor: danger,
                  onTap: onReport,
                ),
                SovoRow(
                  icon: LucideIcons.userMinus,
                  color: SovoTileColors.red,
                  title: t('unfriend'),
                  titleColor: danger,
                  onTap: onUnfriend,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _HeroAction extends StatelessWidget {
  const _HeroAction({
    required this.icon,
    required this.label,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Opacity(
      opacity: onTap == null ? .5 : 1,
      child: Column(
        children: [
          IconButton(
            tooltip: label,
            onPressed: onTap,
            style: IconButton.styleFrom(
              backgroundColor: SkyColors.glass,
              foregroundColor: SkyColors.ink,
              disabledForegroundColor: SkyColors.ink,
              side: const BorderSide(color: SkyColors.glassLine),
            ),
            icon: AppIcon(icon),
          ),
          const SizedBox(height: SocoTokens.space1),
          ExcludeSemantics(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: SkyColors.ink,
                fontSize: SocoTokens.caption,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

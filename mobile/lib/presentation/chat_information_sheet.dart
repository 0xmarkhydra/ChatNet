import 'package:flutter/material.dart';

import '../api.dart';
import '../core/theme/soco_tokens.dart';
import '../core/theme/sovo_colors.dart';
import '../core/widgets/app_icon.dart';
import '../core/widgets/sky_app_bar.dart';
import '../core/widgets/sky_scene.dart';
import '../core/widgets/sovo_card.dart';
import '../localization.dart';
import '../media_viewer.dart';
import '../theme.dart';
import '../widgets.dart';
import '../features/chat/presentation/conversation_details_screen.dart';
import 'conversation_avatar.dart';
import '../core/theme/sovo_hues.dart';

enum ChatInfoAction {
  viewProfile,
  call,
  video,
  search,
  translation,
  callHistory,
  shared,
  editPhoto,
  notifications,
  manageGroup,
  nickname,
  commonGroups,
  groupBoard,
  wallpaper,
  createChannel,
  clearHistory,
  folder,
  archive,
  renameChannel,
  editChannelTopic,
  channelNotifications,
  deleteChannel,
}

String _infoText(BuildContext context, String key, String fallback) {
  final value = tr(context, key);
  return value == key ? fallback : value;
}

/// The mobile PWA information panel is a right-side overlay, not a bottom sheet.
Future<ChatInfoAction?> showChatInformationSheet(
  BuildContext context, {
  required Api api,
  required Json conversation,
  required int channelId,
  Json? selectedChannel,
  required bool isDemo,
  bool canEditPhoto = false,
  bool canManageChannel = false,
  bool canCreateChannel = false,
}) {
  final barrierLabel = _infoText(
    context,
    'chat.closeConversationInfo',
    'Đóng thông tin hội thoại',
  );
  return showGeneralDialog<ChatInfoAction>(
    context: context,
    barrierDismissible: true,
    barrierLabel: barrierLabel,
    barrierColor: const Color(0x382A3A46),
    transitionDuration: const Duration(milliseconds: 220),
    transitionBuilder: (_, animation, _, child) => SlideTransition(
      position: Tween(
        begin: const Offset(1, 0),
        end: Offset.zero,
      ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
      child: child,
    ),
    pageBuilder: (sheetContext, _, _) {
      final theme = Theme.of(sheetContext);
      final scheme = theme.colorScheme;
      final dark = theme.brightness == Brightness.dark;
      final group = conversation['type'] == 'group';
      final channel = group && channelId != 0;
      final name = channel
          ? (selectedChannel?['name']?.toString() ??
                tr(context, 'ui.chatChannel'))
          : (conversation['name']?.toString() ??
                tr(context, 'callUi.conversation'));
      String label(String key, String fallback) =>
          _infoText(sheetContext, key, fallback);
      final title = channel
          ? label('chat.channelInfo', 'Thông tin kênh')
          : group
          ? label('chat.groupInfo', 'Thông tin nhóm')
          : label('chat.conversationInfo', 'Thông tin hội thoại');
      final secondary = channel
          ? tr(
              context,
              'ui.channelOf',
            ).replaceFirst('{name}', '${conversation['name'] ?? ''}')
          : group
          ? tr(
              context,
              'feedx.members',
            ).replaceFirst('{n}', '${conversation['memberCount'] ?? 0}')
          : conversation['blockedByOther'] == true
          ? label('chat.blockedBy', 'Bạn đã bị chặn')
          : conversation['blockedByMe'] == true
          ? label('chat.blockedUser', 'Đã chặn người dùng')
          : conversation['online'] == true
          ? tr(context, 'ui.activeNow')
          : label('app.privateChat', 'Chat riêng');
      void choose(ChatInfoAction action) => Navigator.pop(sheetContext, action);

      final sovo = sheetContext.sovo;
      Widget option(
        ChatInfoAction action,
        IconData icon,
        String text, {
        bool danger = false,
      }) {
        final color = danger ? scheme.error : sovo.text;
        return InkWell(
          onTap: () => choose(action),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Row(
              children: [
                AppIcon(icon, size: 20, color: danger ? color : sovo.text2),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: color,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                AppIcon(LucideIcons.chevronRight, size: 18, color: sovo.text2),
              ],
            ),
          ),
        );
      }

      Widget section(String heading, List<Widget> rows) => Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (heading.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 8, bottom: 8),
              child: Text(
                heading,
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: sovo.text,
                ),
              ),
            ),
          Material(
            color: sovo.surface,
            clipBehavior: Clip.antiAlias,
            shape: RoundedRectangleBorder(
              side: BorderSide(color: sovo.line),
              borderRadius: BorderRadius.circular(18),
            ),
            child: Column(children: rows),
          ),
        ],
      );

      // Round glass shortcut on the scene.
      Widget shortcut(ChatInfoAction action, IconData icon, String key) =>
          Expanded(
            child: InkWell(
              key: ValueKey('chat-info-shortcut-${action.name}'),
              borderRadius: BorderRadius.circular(12),
              onTap: () => choose(action),
              child: Column(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: BoxDecoration(
                      color: SkyColors.glass,
                      shape: BoxShape.circle,
                      border: Border.all(color: SkyColors.glassLine),
                    ),
                    child: Center(
                      child: AppIcon(icon, size: 20, color: SkyColors.ink),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    tr(sheetContext, key),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: SkyColors.ink,
                    ),
                  ),
                ],
              ),
            ),
          );
      final muted =
          (channel ? selectedChannel : conversation)?['muted'] == true;

      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            // Phones get the full page; wide screens keep the side panel.
            maxWidth: MediaQuery.sizeOf(sheetContext).width <= 760
                ? double.infinity
                : 350,
          ),
          child: SizedBox(
            width: double.infinity,
            height: double.infinity,
            child: Material(
              key: const ValueKey('chat-info-panel'),
              color: sovo.bg,
              elevation: 12,
              child: ListView(
                padding: EdgeInsets.only(
                  bottom: 20 + MediaQuery.paddingOf(sheetContext).bottom,
                ),
                children: [
                  Stack(
                    children: [
                      Positioned.fill(
                        child: SkyBackdrop(
                          scene: group ? SkyScene.explore : SkyScene.chat,
                        ),
                      ),
                      Padding(
                        padding: EdgeInsets.fromLTRB(
                          4,
                          MediaQuery.paddingOf(sheetContext).top + 8,
                          4,
                          52,
                        ),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                IconButton(
                                  key: const ValueKey('chat-info-close'),
                                  tooltip: barrierLabel,
                                  style: skyBarButtonStyle,
                                  onPressed: () => Navigator.pop(sheetContext),
                                  icon: const AppIcon(LucideIcons.chevronLeft),
                                ),
                                Expanded(
                                  child: Text(
                                    title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      color: SkyColors.ink,
                                      fontSize: 18,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            SizedBox.square(
                              key: const ValueKey('chat-info-avatar'),
                              dimension: 80,
                              child: Stack(
                                clipBehavior: Clip.none,
                                alignment: Alignment.center,
                                children: [
                                  if (channel)
                                    UserAvatar(
                                      name: name,
                                      imageUrl: selectedChannel?['avatarUrl']
                                          ?.toString(),
                                      size: 76,
                                      circular: true,
                                      group: true,
                                      fetchProfileImage: false,
                                    )
                                  else
                                    ConversationAvatarView(
                                      room: conversation,
                                      showStoryRing: false,
                                      size: 76,
                                      fetchProfileImage: !isDemo,
                                    ),
                                  if (group && canEditPhoto)
                                    Positioned(
                                      right: -12,
                                      bottom: -12,
                                      child: IconButton(
                                        style: skyBarButtonStyle,
                                        tooltip: channel
                                            ? label(
                                                'chat.changeChannelPhoto',
                                                tr(
                                                  context,
                                                  'ui.changeChannelPhoto',
                                                ),
                                              )
                                            : label(
                                                'chat.changeGroupPhoto',
                                                tr(
                                                  context,
                                                  'ui.changeGroupPhoto',
                                                ),
                                              ),
                                        onPressed: () =>
                                            choose(ChatInfoAction.editPhoto),
                                        // 28 px badge inside the 44 px touch target.
                                        icon: const DecoratedBox(
                                          decoration: BoxDecoration(
                                            color: SkyColors.ink,
                                            shape: BoxShape.circle,
                                          ),
                                          child: SizedBox.square(
                                            dimension: 28,
                                            child: Center(
                                              child: AppIcon(
                                                LucideIcons.camera,
                                                size: 16,
                                                color: SovoHues.blue600,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 16,
                              ),
                              child: Text(
                                name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: SocoTokens.titleSm,
                                  fontWeight: FontWeight.w700,
                                  color: SkyColors.ink,
                                ),
                              ),
                            ),
                            Text(
                              secondary,
                              textAlign: TextAlign.center,
                              style: const TextStyle(
                                fontSize: SocoTokens.label,
                                color: SkyColors.inkSoft,
                              ),
                            ),
                            const SizedBox(height: 12),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 28,
                              ),
                              child: Row(
                                children: [
                                  shortcut(
                                    ChatInfoAction.call,
                                    LucideIcons.phone,
                                    'chat.info.call',
                                  ),
                                  shortcut(
                                    ChatInfoAction.video,
                                    LucideIcons.video,
                                    'chat.info.video',
                                  ),
                                  if (group && !channel)
                                    shortcut(
                                      ChatInfoAction.manageGroup,
                                      LucideIcons.userPlus,
                                      'chat.info.add',
                                    )
                                  else
                                    shortcut(
                                      ChatInfoAction.search,
                                      LucideIcons.search,
                                      'chat.info.search',
                                    ),
                                  shortcut(
                                    channel
                                        ? ChatInfoAction.channelNotifications
                                        : ChatInfoAction.notifications,
                                    muted
                                        ? LucideIcons.bell
                                        : LucideIcons.bellOff,
                                    muted
                                        ? 'chat.info.unmute'
                                        : 'chat.info.mute',
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        section(
                          label('chat.chatSettings', 'Cài đặt trò chuyện'),
                          [
                            if (!group &&
                                conversation['otherUsername']
                                        ?.toString()
                                        .isNotEmpty ==
                                    true)
                              option(
                                ChatInfoAction.viewProfile,
                                LucideIcons.user,
                                tr(context, 'friend.viewProfile'),
                              ),
                            option(
                              ChatInfoAction.search,
                              LucideIcons.search,
                              tr(context, 'ui.searchMessages'),
                            ),
                            option(
                              ChatInfoAction.translation,
                              LucideIcons.languages,
                              label('chat.translationMenu', 'Dịch AI'),
                            ),
                            option(
                              ChatInfoAction.callHistory,
                              LucideIcons.phone,
                              label('chat.callHistory', 'Lịch sử cuộc gọi'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        _SharedMediaPreview(
                          api: api,
                          room: conversation,
                          channelId: channelId,
                          onOpen: () => choose(ChatInfoAction.shared),
                        ),
                        const SizedBox(height: 8),
                        section('', [
                          ListTile(
                            key: const ValueKey('chat-info-details'),
                            minTileHeight: 48,
                            horizontalTitleGap: 12,
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                            ),
                            leading: AppIcon(
                              LucideIcons.slidersHorizontal,
                              size: 20,
                              color: sovo.text2,
                            ),
                            title: Text(
                              tr(context, 'chat.detailsTools'),
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: sovo.text,
                              ),
                            ),
                            trailing: AppIcon(
                              LucideIcons.chevronRight,
                              size: 18,
                              color: sovo.text2,
                            ),
                            onTap: () => Navigator.of(sheetContext).push(
                              MaterialPageRoute<void>(
                                builder: (detailsContext) =>
                                    ConversationDetailsScreen(
                                      conversation: conversation,
                                      onSearch: () {
                                        Navigator.pop(detailsContext);
                                        choose(ChatInfoAction.search);
                                      },
                                      onMute: () {
                                        Navigator.pop(detailsContext);
                                        choose(ChatInfoAction.notifications);
                                      },
                                      onFolder: () {
                                        Navigator.pop(detailsContext);
                                        choose(ChatInfoAction.folder);
                                      },
                                      content: [
                                        DetailsEntry(
                                          tr(
                                            context,
                                            'ui.photosVideosFilesAndLinks',
                                          ),
                                          '',
                                          icon: LucideIcons.images,
                                          onTap: () {
                                            Navigator.pop(detailsContext);
                                            choose(ChatInfoAction.shared);
                                          },
                                        ),
                                      ],
                                      personal: [
                                        DetailsEntry(
                                          tr(context, 'ui.chatWallpaper'),
                                          '',
                                          icon: LucideIcons.palette,
                                          onTap: () {
                                            Navigator.pop(detailsContext);
                                            choose(ChatInfoAction.wallpaper);
                                          },
                                        ),
                                        DetailsEntry(
                                          tr(context, 'security.autoTranslate'),
                                          '',
                                          icon: LucideIcons.languages,
                                          onTap: () {
                                            Navigator.pop(detailsContext);
                                            choose(ChatInfoAction.translation);
                                          },
                                        ),
                                      ],
                                      admin: [
                                        if (group)
                                          DetailsEntry(
                                            tr(
                                              context,
                                              'ui.membersAndInviteLinks',
                                            ),
                                            '',
                                            icon: LucideIcons.users,
                                            onTap: () {
                                              Navigator.pop(detailsContext);
                                              choose(
                                                ChatInfoAction.manageGroup,
                                              );
                                            },
                                          ),
                                      ],
                                    ),
                              ),
                            ),
                          ),
                          option(
                            ChatInfoAction.wallpaper,
                            LucideIcons.palette,
                            label(
                              'chat.wallpaperTitle',
                              tr(context, 'chat.wallpaperTitle'),
                            ),
                          ),
                        ]),
                        const SizedBox(height: 8),
                        if (!group)
                          section(
                            label(
                              'chat.manageConversation',
                              'Quản lý hội thoại',
                            ),
                            [
                              if (conversation['otherUserId'] != null &&
                                  conversation['blockedByMe'] != true &&
                                  conversation['blockedByOther'] != true) ...[
                                option(
                                  ChatInfoAction.nickname,
                                  LucideIcons.pencil,
                                  label('chat.setNickname', 'Đặt tên gợi nhớ'),
                                ),
                                option(
                                  ChatInfoAction.commonGroups,
                                  LucideIcons.users,
                                  label('chat.mutualGroups', 'Nhóm chung'),
                                ),
                              ],
                              option(
                                ChatInfoAction.notifications,
                                conversation['muted'] == true
                                    ? LucideIcons.bell
                                    : LucideIcons.bellOff,
                                conversation['muted'] == true
                                    ? tr(context, 'ui.turnOnChatNotifications')
                                    : tr(
                                        context,
                                        'ui.turnOffChatNotifications',
                                      ),
                              ),
                              option(
                                ChatInfoAction.archive,
                                LucideIcons.archive,
                                tr(context, 'chatx.archive'),
                              ),
                            ],
                          ),
                        if (group && !channel) ...[
                          section(
                            label('chat.groupActivities', 'Hoạt động nhóm'),
                            [
                              option(
                                ChatInfoAction.groupBoard,
                                LucideIcons.clipboardList,
                                label('chat.groupFeed', 'Bảng tin nhóm'),
                              ),
                            ],
                          ),
                          const SizedBox(height: 8),
                          section(label('chat.manageGroup', 'Quản lý nhóm'), [
                            option(
                              ChatInfoAction.manageGroup,
                              LucideIcons.users,
                              label(
                                'chat.membersManagement',
                                'Thành viên và quản lý nhóm',
                              ),
                            ),
                            if (canCreateChannel)
                              option(
                                ChatInfoAction.createChannel,
                                LucideIcons.plus,
                                label('chat.createChannel', 'Tạo kênh'),
                              ),
                            option(
                              ChatInfoAction.notifications,
                              conversation['muted'] == true
                                  ? LucideIcons.bell
                                  : LucideIcons.bellOff,
                              conversation['muted'] == true
                                  ? label(
                                      'chat.groupNoticeOn',
                                      'Bật thông báo nhóm',
                                    )
                                  : label(
                                      'chat.groupNoticeOff',
                                      'Tắt thông báo nhóm',
                                    ),
                            ),
                          ]),
                        ],
                        if (channel)
                          section(
                            label('common.ui.manageChannels', 'Quản lý kênh'),
                            [
                              option(
                                ChatInfoAction.channelNotifications,
                                selectedChannel?['muted'] == true
                                    ? LucideIcons.bell
                                    : LucideIcons.bellOff,
                                selectedChannel?['muted'] == true
                                    ? tr(
                                        context,
                                        'ui.turnOnChannelNotifications',
                                      )
                                    : tr(
                                        context,
                                        'ui.turnOffChannelNotifications',
                                      ),
                              ),
                              if (canManageChannel) ...[
                                option(
                                  ChatInfoAction.renameChannel,
                                  LucideIcons.pencil,
                                  tr(context, 'ui.renameChannel'),
                                ),
                                option(
                                  ChatInfoAction.editChannelTopic,
                                  LucideIcons.text,
                                  tr(context, 'ui.editChannelTopic'),
                                ),
                                option(
                                  ChatInfoAction.deleteChannel,
                                  LucideIcons.trash2,
                                  tr(context, 'ui.deleteChannel2'),
                                  danger: true,
                                ),
                              ],
                            ],
                          ),
                        if (!group) ...[
                          const SizedBox(height: 8),
                          section(
                            label(
                              'chat.privacyHistory',
                              'Quyền riêng tư và lịch sử',
                            ),
                            [
                              option(
                                ChatInfoAction.clearHistory,
                                LucideIcons.trash2,
                                label(
                                  'chat.clearHistory',
                                  'Xóa lịch sử trò chuyện',
                                ),
                                danger: true,
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 16,
                          ),
                          decoration: BoxDecoration(
                            color: dark
                                ? scheme.surfaceContainerHigh
                                : context.sovo.primarySoft,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AppIcon(
                                LucideIcons.shieldCheck,
                                size: 19,
                                color: dark
                                    ? scheme.secondary
                                    : context.sovo.accent,
                              ),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Text(
                                  tr(context, 'ui.youOnlySeeWhatYourAccess'),
                                  style: TextStyle(
                                    color: dark
                                        ? scheme.onSurfaceVariant
                                        : context.sovo.text2,
                                    fontSize: 12,
                                    height: 1.6,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}

class _SharedMediaPreview extends StatefulWidget {
  const _SharedMediaPreview({
    required this.api,
    required this.room,
    required this.channelId,
    required this.onOpen,
  });
  final Api api;
  final Json room;
  final int channelId;
  final VoidCallback onOpen;

  @override
  State<_SharedMediaPreview> createState() => _SharedMediaPreviewState();
}

class _SharedMediaPreviewState extends State<_SharedMediaPreview> {
  /// Empty once disposed, so async callbacks can use it safely.
  String _t(String key) => mounted ? tr(context, key) : '';

  late Future<List<Json>> _items = _load();

  Future<List<Json>> _load() async {
    final result = object(
      await widget.api.request(
        'GET',
        '/api/conversations/${widget.room['id']}/shared?kind=media&limit=24&channelId=${widget.channelId}',
      ),
    );
    return objects(result['items'])
        .expand((message) => objects(message['attachments']))
        .where(
          (item) =>
              (item['kind'] == 'image' || item['kind'] == 'video') &&
              (item['url']?.toString().isNotEmpty ?? false),
        )
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Container(
      key: const ValueKey('chat-info-shared-preview'),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: dark ? scheme.surface : context.sovo.surface,
        border: Border.all(
          color: dark ? scheme.outlineVariant : context.sovo.line,
        ),
        borderRadius: BorderRadius.circular(15),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          FutureBuilder<List<Json>>(
            future: _items,
            builder: (context, snapshot) {
              final items = snapshot.data ?? const <Json>[];
              if (items.isEmpty) {
                return InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: snapshot.hasError
                      ? () {
                          final next = _load();
                          setState(() {
                            _items = next;
                          });
                        }
                      : widget.onOpen,
                  child: Container(
                    key: const ValueKey('chat-info-shared-preview-status'),
                    constraints: const BoxConstraints(minHeight: 70),
                    alignment: Alignment.center,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: dark
                          ? scheme.surfaceContainerHigh
                          : context.sovo.surface2,
                      border: Border.all(
                        color: dark ? scheme.outlineVariant : context.sovo.line,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      snapshot.connectionState != ConnectionState.done
                          ? _t('ui.loadingMedia')
                          : snapshot.hasError
                          ? _t('ui.couldNotLoadThePreviewsTap')
                          : _t('ui.noSharedPhotosOrVideosYet'),
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 12,
                        height: 1.5,
                        color: dark
                            ? scheme.onSurfaceVariant
                            : context.sovo.text2,
                      ),
                    ),
                  ),
                );
              }
              final count = items.length.clamp(0, 4);
              return GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 2,
                  childAspectRatio: 1.45,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                ),
                itemCount: count,
                itemBuilder: (context, i) {
                  final item = items[i];
                  return InkWell(
                    onTap: () => openAttachment(context, item),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          ColoredBox(
                            color: dark
                                ? scheme.surfaceContainerHigh
                                : context.sovo.surface2,
                          ),
                          if (item['kind'] == 'image')
                            Image.network(
                              item['url'].toString(),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => AppIcon(
                                LucideIcons.imageOff,
                                color: dark
                                    ? scheme.onSurfaceVariant
                                    : socoMuted,
                              ),
                            )
                          else
                            Center(
                              child: AppIcon(
                                LucideIcons.film,
                                color: dark
                                    ? scheme.onSurfaceVariant
                                    : socoMuted,
                                size: 24,
                              ),
                            ),
                          if (i == 3 && items.length > 4)
                            ColoredBox(
                              color: const Color(0x9913233D),
                              child: Center(
                                child: Text(
                                  '+${items.length - 4}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 21,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
          const SizedBox(height: 9),
          InkWell(
            onTap: widget.onOpen,
            child: Row(
              children: [
                Container(
                  width: 30,
                  height: 30,
                  decoration: BoxDecoration(
                    color: dark
                        ? scheme.surfaceContainerHigh
                        : context.sovo.primarySoft,
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: AppIcon(
                    LucideIcons.images,
                    size: 18,
                    color: dark ? scheme.secondary : context.sovo.accent,
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _infoText(context, 'chat.sharedMedia', 'File phương tiện'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: dark ? scheme.onSurface : context.sovo.text,
                    ),
                  ),
                ),
                AppIcon(
                  LucideIcons.chevronRight,
                  size: 18,
                  color: dark ? scheme.onSurfaceVariant : context.sovo.text2,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Shared heading and close control for chat information and option sheets.
class ChatSheetHeader extends StatelessWidget {
  const ChatSheetHeader({
    super.key,
    required this.title,
    required this.onClose,
    this.action,
    this.closeKey,
    this.closeLabel,
  });
  final String title;
  final VoidCallback onClose;
  final Widget? action;
  final Key? closeKey;
  final String? closeLabel;
  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(20, 0, 12, 12),
    child: Row(
      children: [
        Expanded(
          child: Text(
            title,
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.w700,
              color: Theme.of(context).brightness == Brightness.dark
                  ? Theme.of(context).colorScheme.onSurface
                  : socoNavy,
            ),
          ),
        ),
        ?action,
        IconButton(
          key: closeKey,
          tooltip: closeLabel ?? tr(context, 'common.close'),
          onPressed: onClose,
          icon: const AppIcon(LucideIcons.x),
        ),
      ],
    ),
  );
}

class ChatSheetChoice<T> {
  const ChatSheetChoice({
    required this.value,
    required this.label,
    this.leading,
  });
  final T value;
  final String label;
  final Widget? leading;
}

/// Shared list layout for conversation actions with list-based choices.
/// Without [confirmLabel] a tap picks the option at once. [onCreate] runs
/// after the sheet closes through the [createLabel] button.
Future<T?> showChatChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<ChatSheetChoice<T>> options,
  T? selected,
  String? confirmLabel,
  String? createLabel,
  VoidCallback? onCreate,
}) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (_) => _ChatChoiceSheet<T>(
    title: title,
    options: options,
    selected: selected,
    confirmLabel: confirmLabel,
    createLabel: createLabel,
    onCreate: onCreate,
  ),
);

class _ChatChoiceSheet<T> extends StatefulWidget {
  const _ChatChoiceSheet({
    required this.title,
    required this.options,
    required this.selected,
    required this.confirmLabel,
    required this.createLabel,
    required this.onCreate,
  });

  final String title;
  final List<ChatSheetChoice<T>> options;
  final T? selected;
  final String? confirmLabel;
  final String? createLabel;
  final VoidCallback? onCreate;

  @override
  State<_ChatChoiceSheet<T>> createState() => _ChatChoiceSheetState<T>();
}

class _ChatChoiceSheetState<T> extends State<_ChatChoiceSheet<T>> {
  late T? selected = widget.selected;

  @override
  Widget build(BuildContext context) {
    final confirm = widget.confirmLabel;
    final create = widget.createLabel;
    return Padding(
      padding: const EdgeInsets.fromLTRB(
        SocoTokens.space4,
        0,
        SocoTokens.space4,
        SocoTokens.space6,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              fontSize: SocoTokens.section,
              fontWeight: FontWeight.w700,
              color: context.sovo.text,
            ),
          ),
          const SizedBox(height: SocoTokens.space3),
          Flexible(
            child: SingleChildScrollView(
              child: SovoCard(
                child: Column(
                  children: [
                    for (final option in widget.options)
                      ListTile(
                        minTileHeight: option.leading == null ? 48 : 56,
                        leading: option.leading,
                        title: Text(option.label),
                        trailing: confirm == null
                            ? const AppIcon(LucideIcons.chevronRight)
                            : SovoCheckMark(selected: selected == option.value),
                        onTap: () => confirm == null
                            ? Navigator.pop(context, option.value)
                            : setState(() => selected = option.value),
                      ),
                  ],
                ),
              ),
            ),
          ),
          if (confirm != null) ...[
            const SizedBox(height: SocoTokens.space3),
            Row(
              children: [
                Expanded(
                  child: FilledButton(
                    key: const ValueKey('chat-choice-confirm'),
                    onPressed: () => Navigator.pop(context, selected),
                    child: Text(confirm),
                  ),
                ),
                if (create != null) ...[
                  const SizedBox(width: SocoTokens.space2),
                  Expanded(
                    child: OutlinedButton.icon(
                      key: const ValueKey('chat-choice-create'),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: context.sovo.accent,
                      ),
                      onPressed: () {
                        Navigator.pop(context);
                        widget.onCreate?.call();
                      },
                      icon: const AppIcon(
                        LucideIcons.plus,
                        size: SocoTokens.iconSm,
                      ),
                      label: Text(create),
                    ),
                  ),
                ],
              ],
            ),
          ],
        ],
      ),
    );
  }
}

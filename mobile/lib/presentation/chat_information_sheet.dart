import 'package:flutter/material.dart';

import '../api.dart';
import '../core/widgets/app_icon.dart';
import '../localization.dart';
import '../media_viewer.dart';
import '../theme.dart';
import '../widgets.dart';
import '../features/chat/presentation/conversation_details_screen.dart';
import 'conversation_avatar.dart';

enum ChatInfoAction {
  viewProfile,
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
      final panelColor = dark ? scheme.surface : Colors.white;
      final group = conversation['type'] == 'group';
      final channel = group && channelId != 0;
      final name = channel
          ? (selectedChannel?['name']?.toString() ?? 'Kênh hội thoại')
          : (conversation['name']?.toString() ?? 'Cuộc trò chuyện');
      String label(String key, String fallback) =>
          _infoText(sheetContext, key, fallback);
      final title = channel
          ? label('chat.channelInfo', 'Thông tin kênh')
          : group
          ? label('chat.groupInfo', 'Thông tin nhóm')
          : label('chat.conversationInfo', 'Thông tin hội thoại');
      final secondary = channel
          ? 'Kênh của nhóm ${conversation['name'] ?? ''}'
          : group
          ? '${conversation['memberCount'] ?? 0} thành viên'
          : conversation['blockedByOther'] == true
          ? label('chat.blockedBy', 'Bạn đã bị chặn')
          : conversation['blockedByMe'] == true
          ? label('chat.blockedUser', 'Đã chặn người dùng')
          : conversation['online'] == true
          ? '● Đang hoạt động'
          : label('app.privateChat', 'Chat riêng');
      void choose(ChatInfoAction action) => Navigator.pop(sheetContext, action);

      Widget option(
        ChatInfoAction action,
        IconData icon,
        String text, {
        bool danger = false,
      }) {
        final color = dark
            ? (danger ? scheme.error : scheme.onSurface)
            : (danger ? const Color(0xFFB54B5C) : const Color(0xFF344B6B));
        return Material(
          color: panelColor,
          borderRadius: BorderRadius.circular(9),
          child: InkWell(
            borderRadius: BorderRadius.circular(9),
            onTap: () => choose(action),
            child: Container(
              constraints: const BoxConstraints(minHeight: 44),
              padding: const EdgeInsets.all(9),
              child: Row(
                children: [
                  AppIcon(icon, size: 18, color: color),
                  const SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      text,
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(width: 9),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: dark
                        ? scheme.onSurfaceVariant
                        : const Color(0xFFA8B3C6),
                  ),
                ],
              ),
            ),
          ),
        );
      }

      Widget section(String heading, List<Widget> rows) => Container(
        padding: const EdgeInsets.all(7),
        decoration: BoxDecoration(
          color: dark ? scheme.surfaceContainerHigh : socoCanvas,
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(9, 5, 9, 6),
              child: Text(
                heading,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: dark
                      ? scheme.onSurfaceVariant
                      : const Color(0xFF536B90),
                ),
              ),
            ),
            for (final row in rows) ...[row, const SizedBox(height: 3)],
          ],
        ),
      );

      return Align(
        alignment: Alignment.centerRight,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 350),
          child: SizedBox(
            width: double.infinity,
            height: double.infinity,
            child: Material(
              key: const ValueKey('chat-info-panel'),
              color: panelColor,
              elevation: 12,
              child: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.fromLTRB(16, 22, 16, 20),
                  children: [
                    SizedBox(
                      height: 36,
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              title,
                              style: TextStyle(
                                color: dark
                                    ? scheme.onSurface
                                    : const Color(0xFF1A2D4B),
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                                height: 1.4,
                              ),
                            ),
                          ),
                          IconButton(
                            key: const ValueKey('chat-info-close'),
                            tooltip: barrierLabel,
                            onPressed: () => Navigator.pop(sheetContext),
                            style: IconButton.styleFrom(
                              fixedSize: const Size.square(30),
                              minimumSize: const Size.square(30),
                              maximumSize: const Size.square(30),
                              padding: EdgeInsets.zero,
                              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                              visualDensity: VisualDensity.standard,
                              backgroundColor: dark
                                  ? scheme.surfaceContainerHigh
                                  : const Color(0xFFF0F4FD),
                              foregroundColor: dark
                                  ? scheme.onSurface
                                  : const Color(0xFF536B90),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(9),
                              ),
                            ),
                            icon: const Icon(Icons.close_rounded, size: 19),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                    Column(
                      children: [
                        SizedBox.square(
                          key: const ValueKey('chat-info-avatar'),
                          dimension: 92,
                          child: Stack(
                            clipBehavior: Clip.none,
                            alignment: Alignment.center,
                            children: [
                              if (channel)
                                UserAvatar(
                                  name: name,
                                  imageUrl: selectedChannel?['avatarUrl']
                                      ?.toString(),
                                  size: 92,
                                  group: true,
                                  fetchProfileImage: false,
                                )
                              else
                                ConversationAvatarView(
                                  room: conversation,
                                  showStoryRing: false,
                                  size: 92,
                                  fetchProfileImage: !isDemo,
                                ),
                              if (group && canEditPhoto)
                                Positioned(
                                  right: -4,
                                  bottom: -4,
                                  child: Material(
                                    color: dark
                                        ? scheme.surfaceContainerHigh
                                        : const Color(0xFFEBF2FF),
                                    shape: CircleBorder(
                                      side: BorderSide(
                                        color: panelColor,
                                        width: 2,
                                      ),
                                    ),
                                    elevation: 2,
                                    child: IconButton(
                                      tooltip: channel
                                          ? label(
                                              'chat.changeChannelPhoto',
                                              'Đổi ảnh kênh',
                                            )
                                          : label(
                                              'chat.changeGroupPhoto',
                                              'Đổi ảnh nhóm',
                                            ),
                                      onPressed: () =>
                                          choose(ChatInfoAction.editPhoto),
                                      icon: Icon(
                                        Icons.camera_alt_outlined,
                                        size: 17,
                                        color: dark
                                            ? scheme.secondary
                                            : const Color(0xFF416FC8),
                                      ),
                                      constraints:
                                          const BoxConstraints.tightFor(
                                            width: 33,
                                            height: 33,
                                          ),
                                      padding: EdgeInsets.zero,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(height: 14),
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w700,
                            color: dark
                                ? scheme.onSurface
                                : const Color(0xFF243654),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Text(
                          secondary,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontSize: 12,
                            color: dark
                                ? (conversation['online'] == true && !group
                                      ? scheme.tertiary
                                      : scheme.onSurfaceVariant)
                                : const Color(0xFF36A47A),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    section(label('chat.chatSettings', 'Cài đặt trò chuyện'), [
                      if (!group &&
                          conversation['otherUsername']
                                  ?.toString()
                                  .isNotEmpty ==
                              true)
                        option(
                          ChatInfoAction.viewProfile,
                          LucideIcons.user,
                          'Xem trang cá nhân',
                        ),
                      option(
                        ChatInfoAction.search,
                        LucideIcons.search,
                        'Tìm tin nhắn',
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
                    ]),
                    const SizedBox(height: 12),
                    _SharedMediaPreview(
                      api: api,
                      room: conversation,
                      channelId: channelId,
                      onOpen: () => choose(ChatInfoAction.shared),
                    ),
                    const SizedBox(height: 24),
                    section(label('chat.chatSettings', 'Cài đặt trò chuyện'), [
                      Material(
                        color: panelColor,
                        borderRadius: BorderRadius.circular(9),
                        child: ListTile(
                          key: const ValueKey('chat-info-details'),
                          dense: true,
                          leading: const AppIcon(
                            LucideIcons.slidersHorizontal,
                            size: 18,
                          ),
                          title: Text(tr(context, 'chat.detailsTools')),
                          trailing: const AppIcon(LucideIcons.chevronRight),
                          onTap: () => Navigator.of(sheetContext).push(
                            MaterialPageRoute<void>(
                              builder: (_) => ConversationDetailsScreen(
                                conversation: conversation,
                                content: const [
                                  DetailsEntry(
                                    'Tin nhắn đã ghim',
                                    '',
                                    icon: LucideIcons.pin,
                                  ),
                                  DetailsEntry(
                                    'Ảnh, Video, File & Link',
                                    '',
                                    icon: LucideIcons.images,
                                  ),
                                  DetailsEntry(
                                    'Tin nhắn đang hẹn giờ',
                                    '',
                                    icon: LucideIcons.clock,
                                  ),
                                  DetailsEntry(
                                    'Trả lời nhanh (/)',
                                    '',
                                    icon: LucideIcons.zap,
                                  ),
                                ],
                                personal: const [
                                  DetailsEntry(
                                    'Hình nền cuộc trò chuyện',
                                    'Mặc định',
                                    icon: Icons.palette_outlined,
                                  ),
                                  DetailsEntry(
                                    'Tự động dịch',
                                    'Anh → Việt',
                                    icon: LucideIcons.languages,
                                  ),
                                  DetailsEntry(
                                    'Mã hóa đầu cuối E2EE (MLS)',
                                    'Pilot',
                                    icon: LucideIcons.lock,
                                  ),
                                ],
                                admin: group
                                    ? const [
                                        DetailsEntry(
                                          'Chủ đề nhóm (Topics)',
                                          '',
                                          icon: LucideIcons.hash,
                                        ),
                                        DetailsEntry(
                                          'Thành viên & Link mời',
                                          '',
                                          icon: LucideIcons.users,
                                        ),
                                      ]
                                    : const [],
                              ),
                            ),
                          ),
                        ),
                      ),
                      option(
                        ChatInfoAction.wallpaper,
                        LucideIcons.palette,
                        label('chat.wallpaperTitle', 'Đổi hình nền hội thoại'),
                      ),
                    ]),
                    const SizedBox(height: 8),
                    if (!group)
                      section(
                        label('chat.manageConversation', 'Quản lý hội thoại'),
                        [
                          if (conversation['otherUserId'] != null &&
                              conversation['blockedByMe'] != true &&
                              conversation['blockedByOther'] != true) ...[
                            option(
                              ChatInfoAction.nickname,
                              Icons.edit_outlined,
                              label('chat.setNickname', 'Đặt tên gợi nhớ'),
                            ),
                            option(
                              ChatInfoAction.commonGroups,
                              Icons.groups_outlined,
                              label('chat.mutualGroups', 'Nhóm chung'),
                            ),
                          ],
                          option(
                            ChatInfoAction.notifications,
                            conversation['muted'] == true
                                ? Icons.notifications_active_outlined
                                : Icons.notifications_off_outlined,
                            conversation['muted'] == true
                                ? 'Bật thông báo hội thoại'
                                : 'Tắt thông báo hội thoại',
                          ),
                        ],
                      ),
                    if (group && !channel) ...[
                      section(label('chat.groupActivities', 'Hoạt động nhóm'), [
                        option(
                          ChatInfoAction.groupBoard,
                          Icons.assignment_outlined,
                          label('chat.groupFeed', 'Bảng tin nhóm'),
                        ),
                      ]),
                      const SizedBox(height: 8),
                      section(label('chat.manageGroup', 'Quản lý nhóm'), [
                        option(
                          ChatInfoAction.manageGroup,
                          Icons.groups_outlined,
                          label(
                            'chat.membersManagement',
                            'Thành viên và quản lý nhóm',
                          ),
                        ),
                        if (canCreateChannel)
                          option(
                            ChatInfoAction.createChannel,
                            Icons.add_rounded,
                            label('chat.createChannel', 'Tạo kênh'),
                          ),
                        option(
                          ChatInfoAction.notifications,
                          conversation['muted'] == true
                              ? Icons.notifications_active_outlined
                              : Icons.notifications_off_outlined,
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
                                ? Icons.notifications_active_outlined
                                : Icons.notifications_off_outlined,
                            selectedChannel?['muted'] == true
                                ? 'Bật thông báo kênh'
                                : 'Tắt thông báo kênh',
                          ),
                          if (canManageChannel) ...[
                            option(
                              ChatInfoAction.renameChannel,
                              Icons.edit_outlined,
                              'Đổi tên kênh',
                            ),
                            option(
                              ChatInfoAction.editChannelTopic,
                              Icons.subject_rounded,
                              'Sửa chủ đề kênh',
                            ),
                            option(
                              ChatInfoAction.deleteChannel,
                              Icons.delete_outline_rounded,
                              'Xóa kênh',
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
                            Icons.delete_outline_rounded,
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
                            : const Color(0xFFEFF3FF),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            Icons.verified_user_outlined,
                            size: 19,
                            color: dark
                                ? scheme.secondary
                                : const Color(0xFF5576CF),
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Nội dung được hiển thị theo quyền truy cập hội thoại của bạn.',
                              style: TextStyle(
                                color: dark
                                    ? scheme.onSurfaceVariant
                                    : const Color(0xFF607499),
                                fontSize: 11,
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
        color: dark ? scheme.surface : const Color(0xFFFAFCFF),
        border: Border.all(
          color: dark ? scheme.outlineVariant : const Color(0xFFE7ECF5),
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
                          : const Color(0xFFF5F8FD),
                      border: Border.all(
                        color: dark
                            ? scheme.outlineVariant
                            : const Color(0xFFD5E0F1),
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      snapshot.connectionState != ConnectionState.done
                          ? 'Đang tải phương tiện...'
                          : snapshot.hasError
                          ? 'Không tải được ảnh xem trước. Nhấn để thử lại.'
                          : 'Chưa có ảnh hoặc video được chia sẻ',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        height: 1.5,
                        color: dark
                            ? scheme.onSurfaceVariant
                            : const Color(0xFF8193AE),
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
                                : const Color(0xFFE6EDF7),
                          ),
                          if (item['kind'] == 'image')
                            Image.network(
                              item['url'].toString(),
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Icon(
                                Icons.broken_image_outlined,
                                color: dark
                                    ? scheme.onSurfaceVariant
                                    : socoMuted,
                              ),
                            )
                          else
                            Center(
                              child: Icon(
                                Icons.movie_outlined,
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
                                    fontWeight: FontWeight.w800,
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
                        : const Color(0xFFE7EEFC),
                    borderRadius: BorderRadius.circular(9),
                  ),
                  child: Icon(
                    Icons.collections_outlined,
                    size: 18,
                    color: dark ? scheme.secondary : const Color(0xFF497BD1),
                  ),
                ),
                const SizedBox(width: 9),
                Expanded(
                  child: Text(
                    _infoText(context, 'chat.sharedMedia', 'File phương tiện'),
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: dark ? scheme.onSurface : const Color(0xFF344766),
                    ),
                  ),
                ),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: dark
                      ? scheme.onSurfaceVariant
                      : const Color(0xFF92A2BD),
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
    this.closeLabel = 'Đóng',
  });
  final String title;
  final VoidCallback onClose;
  final Widget? action;
  final Key? closeKey;
  final String closeLabel;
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
              fontWeight: FontWeight.w800,
              color: Theme.of(context).brightness == Brightness.dark
                  ? Theme.of(context).colorScheme.onSurface
                  : socoNavy,
            ),
          ),
        ),
        ?action,
        IconButton(
          key: closeKey,
          tooltip: closeLabel,
          onPressed: onClose,
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    ),
  );
}

class ChatSheetChoice<T> {
  const ChatSheetChoice({
    required this.value,
    required this.label,
    required this.leading,
  });
  final T value;
  final String label;
  final Widget leading;
}

/// Shared list layout for conversation actions with list-based choices.
Future<T?> showChatChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<ChatSheetChoice<T>> options,
  T? selected,
  bool compactOptions = false,
}) => showModalBottomSheet<T>(
  context: context,
  showDragHandle: true,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (sheetContext) => ConstrainedBox(
    constraints: BoxConstraints(
      maxHeight: MediaQuery.sizeOf(sheetContext).height * .72,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ChatSheetHeader(
          title: title,
          onClose: () => Navigator.pop(sheetContext),
        ),
        Flexible(
          child: ListView(
            shrinkWrap: true,
            padding: compactOptions
                ? const EdgeInsets.fromLTRB(20, 0, 20, 12)
                : const EdgeInsets.only(bottom: 12),
            children: [
              for (final option in options)
                ListTile(
                  minTileHeight: compactOptions ? 48 : null,
                  visualDensity: compactOptions ? VisualDensity.standard : null,
                  contentPadding: compactOptions
                      ? const EdgeInsets.symmetric(horizontal: 10)
                      : null,
                  shape: compactOptions
                      ? RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(10),
                        )
                      : null,
                  leading: option.leading,
                  title: Text(option.label),
                  trailing: selected == option.value
                      ? const Icon(Icons.check_rounded, color: socoBlue)
                      : null,
                  onTap: () => Navigator.pop(sheetContext, option.value),
                ),
            ],
          ),
        ),
      ],
    ),
  ),
);

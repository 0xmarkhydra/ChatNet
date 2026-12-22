import 'package:soco/core/widgets/app_icon.dart';
import 'package:flutter/material.dart';

import 'api.dart';
import 'core/theme/soco_dark_theme.dart';
import 'localization.dart';
import 'presentation/notification_presenter.dart';
import 'presentation/notification_store.dart';
import 'presentation/conversation_avatar.dart';
import 'theme.dart';
import 'presentation/mobile_header_search.dart';
import 'widgets.dart';

Future<void> showNotificationSheet(
  BuildContext context,
  Api api, {
  required NotificationStore store,
  ValueChanged<Json>? onOpenConversation,
  ValueChanged<int>? onOpenPost,
  VoidCallback? onOpenInvitations,
}) {
  return showModalBottomSheet<void>(
    context: context,
    useSafeArea: true,
    isScrollControlled: true,
    showDragHandle: false,
    backgroundColor: Theme.of(context).brightness == Brightness.dark
        ? SocoDarkColors.canvas
        : const Color(0xFFF5F8FF),
    builder: (context) => _NotificationSheet(
      api: api,
      store: store,
      onOpenConversation: onOpenConversation,
      onOpenPost: onOpenPost,
      onOpenInvitations: onOpenInvitations,
    ),
  );
}

class _NotificationSheet extends StatefulWidget {
  const _NotificationSheet({
    required this.api,
    required this.store,
    this.onOpenConversation,
    this.onOpenPost,
    this.onOpenInvitations,
  });

  final Api api;
  final NotificationStore store;
  final ValueChanged<Json>? onOpenConversation;
  final ValueChanged<int>? onOpenPost;
  final VoidCallback? onOpenInvitations;

  @override
  State<_NotificationSheet> createState() => _NotificationSheetState();
}

class _NotificationSheetState extends State<_NotificationSheet> {
  final searchController = TextEditingController();
  final searchFocus = FocusNode();
  bool searchOpen = false;

  void _closeSearch() {
    searchFocus.unfocus();
    setState(() {
      searchOpen = false;
      searchController.clear();
    });
  }

  List<MobileNotification> get notifications =>
      widget.store.localizedItems((key) => tr(context, key));
  bool get loading => widget.store.loading;
  int? busyFriendId;
  int? busyMentionId;
  String filter = 'all';
  String error = '';

  @override
  void initState() {
    super.initState();
    widget.store.addListener(_onStoreChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _load();
    });
  }

  void _onStoreChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    widget.store.removeListener(_onStoreChanged);
    searchFocus.dispose();
    searchController.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (mounted) setState(() => error = '');
    await widget.store.refresh();
  }

  Future<void> _friendAction(
    MobileNotification item, {
    bool decline = false,
  }) async {
    final id = (item.data['id'] as num).toInt();
    if (busyFriendId != null) return;
    setState(() => busyFriendId = id);
    try {
      await widget.api.request(
        decline ? 'DELETE' : 'POST',
        decline
            ? '/api/friends/$id?direction=incoming'
            : '/api/friends/$id/accept',
      );
      if (mounted) {
        widget.store.removeFriend(id);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              decline ? 'Đã từ chối lời mời.' : 'Đã chấp nhận lời mời.',
            ),
          ),
        );
      }
    } catch (cause) {
      if (mounted) setState(() => error = 'Chưa xử lý được lời mời: $cause');
    } finally {
      if (mounted) setState(() => busyFriendId = null);
    }
  }

  Future<void> _manage(int? id, String action) async {
    if (busyMentionId != null) return;
    setState(() {
      busyMentionId = id ?? 0;
      error = '';
    });
    try {
      await widget.store.manageNotification(id, action);
    } catch (_) {
      if (mounted) {
        setState(() => error = tr(context, 'notifications.updateFailed'));
      }
    } finally {
      if (mounted) setState(() => busyMentionId = null);
    }
  }

  Future<void> _open(MobileNotification item) async {
    if (item.kind == 'mention') {
      if (busyMentionId != null) return;
      final id = (item.data['id'] as num).toInt();
      final postId = (item.data['postId'] as num).toInt();
      final conversationId = (item.data['conversationId'] as num?)?.toInt();
      setState(() => busyMentionId = id);
      try {
        final room = conversationId == null
            ? null
            : await widget.store.conversationForNotification(conversationId);
        if (conversationId != null && room == null) {
          throw const ApiError('Conversation unavailable');
        }
        if (!item.serverRead) await widget.store.manageNotification(id, 'read');
        if (!mounted) return;
        if (room != null) {
          _navigate(() => widget.onOpenConversation?.call(room));
        } else {
          _navigate(() => widget.onOpenPost?.call(postId));
        }
      } catch (cause) {
        if (mounted) {
          setState(() => error = 'Không đánh dấu được thông báo: $cause');
        }
      } finally {
        if (mounted) setState(() => busyMentionId = null);
      }
      return;
    }
    if (item.kind == 'friend') {
      _navigate(widget.onOpenInvitations);
      return;
    }
    _navigate(() => widget.onOpenConversation?.call(item.data));
  }

  String _sectionLabel(String isoDay) {
    final day = DateTime.tryParse(isoDay);
    final now = DateTime.now();
    final today =
        day != null &&
        day.year == now.year &&
        day.month == now.month &&
        day.day == now.day;
    return today ? 'HÔM NAY' : 'TRƯỚC ĐÓ';
  }

  /// Show a label only on the first section that carries it.
  String _lastLabel(String isoDay, List<MobileNotification> visible) {
    final keys = groupMobileNotifications(visible).keys.toList();
    final first = keys.firstWhere(
      (key) => _sectionLabel(key) == _sectionLabel(isoDay),
      orElse: () => isoDay,
    );
    return first == isoDay ? _sectionLabel(isoDay) : '';
  }

  void _navigate(VoidCallback? next) {
    Navigator.of(context).pop();
    WidgetsBinding.instance.addPostFrameCallback((_) => next?.call());
  }

  @override
  Widget build(BuildContext context) {
    final dark = Theme.of(context).brightness == Brightness.dark;
    final canvasInk = dark ? SocoDarkColors.ink : const Color(0xFF0F172A);
    final mutedInk = dark ? SocoDarkColors.muted : const Color(0xFF64748B);
    final cardColor = dark ? SocoDarkColors.surface : Colors.white;
    final borderColor = dark ? SocoDarkColors.line : const Color(0xFFE2E8F0);
    final cardBorder = dark ? SocoDarkColors.line : const Color(0xFFEDF1F7);
    final chipLabelUnselected = dark
        ? SocoDarkColors.ink
        : const Color(0xFF334155);
    final accent = dark ? SocoDarkColors.accentText : socoBlue;
    final visible = filterMobileNotifications(
      notifications,
      filter: filter,
      query: searchController.text,
    );
    final unread = filterMobileNotifications(
      notifications,
      filter: 'unread',
    ).length;
    return SizedBox(
      height: MediaQuery.sizeOf(context).height * .96,
      child: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 18, 12, 10),
            child: searchOpen
                ? Row(
                    children: [
                      MobileSearchAction(back: true, onPressed: _closeSearch),
                      Expanded(
                        child: MobileHeaderSearchField(
                          inputKey: const ValueKey(
                            'notification-header-search',
                          ),
                          controller: searchController,
                          focusNode: searchFocus,
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                    ],
                  )
                : Row(
                    children: [
                      IconButton(
                        tooltip: 'Đóng',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: AppIcon(LucideIcons.arrowLeft, color: canvasInk),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          'Thông báo',
                          style: TextStyle(
                            fontSize: 24,
                            fontWeight: FontWeight.w800,
                            color: canvasInk,
                            letterSpacing: -.4,
                          ),
                        ),
                      ),
                      MobileSearchAction(
                        key: const ValueKey('notification-search-open'),
                        onPressed: () {
                          setState(() => searchOpen = true);
                          WidgetsBinding.instance.addPostFrameCallback((_) {
                            if (mounted && searchOpen) {
                              searchFocus.requestFocus();
                            }
                          });
                        },
                      ),
                      TextButton.icon(
                        key: const ValueKey('notification-read-all'),
                        onPressed:
                            busyMentionId != null ||
                                !notifications.any(
                                  (item) =>
                                      item.kind == 'mention' &&
                                      !item.serverRead,
                                )
                            ? null
                            : () => _manage(null, 'read'),
                        style: TextButton.styleFrom(
                          backgroundColor: cardColor,
                          foregroundColor: accent,
                          side: BorderSide(color: borderColor),
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          minimumSize: const Size(0, 44),
                          shape: const StadiumBorder(),
                        ),
                        icon: const Icon(Icons.done_all_rounded, size: 16),
                        label: Text(
                          tr(context, 'home.readAll'),
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
          ),
          SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              children: [
                for (final entry in [
                  ('all', 'Tất cả'),
                  ('unread', unread > 0 ? 'Chưa đọc $unread' : 'Chưa đọc'),
                  ('friends', 'Kết bạn'),
                  ('messages', 'Tin mới'),
                  ('mentions', 'Nhắc đến'),
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      key: ValueKey('notification-filter-${entry.$1}'),
                      label: Text(entry.$2),
                      selected: filter == entry.$1,
                      showCheckmark: false,
                      shape: StadiumBorder(
                        side: BorderSide(color: borderColor),
                      ),
                      selectedColor: socoBlue,
                      backgroundColor: cardColor,
                      labelStyle: TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                        color: filter == entry.$1
                            ? Colors.white
                            : chipLabelUnselected,
                      ),
                      onSelected: (_) {
                        if (filter == entry.$1) return;
                        _closeSearch();
                        setState(() => filter = entry.$1);
                      },
                    ),
                  ),
              ],
            ),
          ),
          if (error.isNotEmpty || widget.store.error.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 17),
              child: Text(
                error.isNotEmpty ? error : widget.store.error,
                style: const TextStyle(color: Colors.red),
              ),
            ),
          Expanded(
            child: loading && notifications.isEmpty
                ? const Center(child: CircularProgressIndicator())
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.fromLTRB(14, 5, 14, 16),
                      children: [
                        if (visible.isEmpty)
                          const Padding(
                            padding: EdgeInsets.only(top: 52),
                            child: EmptyState(
                              icon: Icons.notifications_none_rounded,
                              title: 'Chưa có thông báo phù hợp',
                              description:
                                  'Lời mời, tin nhắn chưa đọc và bài viết gắn thẻ sẽ xuất hiện ở đây.',
                            ),
                          ),
                        for (final section in groupMobileNotifications(
                          visible,
                        ).entries) ...[
                          if (section.key.isNotEmpty &&
                              _sectionLabel(section.key) !=
                                  _lastLabel(section.key, visible))
                            const SizedBox.shrink()
                          else if (section.key.isNotEmpty)
                            Padding(
                              padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                              child: Text(
                                _sectionLabel(section.key),
                                style: TextStyle(
                                  fontSize: 11,
                                  letterSpacing: 1.2,
                                  fontWeight: FontWeight.w800,
                                  color: mutedInk,
                                ),
                              ),
                            ),
                          for (final group in groupRelatedMobileNotifications(
                            section.value,
                          )) ...[
                            if (group.length > 1)
                              Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 4,
                                  horizontal: 4,
                                ),
                                child: Text(
                                  tr(
                                    context,
                                    'notifications.relatedCount',
                                  ).replaceAll('{count}', '${group.length}'),
                                  style: Theme.of(
                                    context,
                                  ).textTheme.labelMedium,
                                ),
                              ),
                            for (final item in group)
                              Card(
                                key: ValueKey('notification-${item.key}'),
                                elevation: 0,
                                color: cardColor,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(20),
                                  side: BorderSide(color: cardBorder),
                                ),
                                margin: const EdgeInsets.only(bottom: 8),
                                child: Column(
                                  children: [
                                    ListTile(
                                      onTap: () => _open(item),
                                      leading: item.kind == 'message'
                                          ? ConversationAvatarView(
                                              room: item.data,
                                              size: 42,
                                              fetchProfileImage:
                                                  !widget.api.isDemo,
                                            )
                                          : UserAvatar(
                                              name: item.title,
                                              username:
                                                  (item.kind == 'friend'
                                                          ? item.data['username']
                                                          : item.data['author'])
                                                      ?.toString(),
                                              size: 42,
                                              fetchProfileImage:
                                                  !widget.api.isDemo,
                                            ),
                                      title: Text(
                                        item.title,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontWeight: FontWeight.w700,
                                          color: canvasInk,
                                        ),
                                      ),
                                      subtitle: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.subtitle,
                                            style: TextStyle(color: mutedInk),
                                          ),
                                          if (item.date.isNotEmpty)
                                            Text(
                                              displayTime(item.date),
                                              style: TextStyle(
                                                fontSize: 11,
                                                color: mutedInk,
                                              ),
                                            ),
                                        ],
                                      ),
                                      trailing: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          if (!item.serverRead)
                                            const Icon(
                                              Icons.circle,
                                              size: 8,
                                              color: socoBlue,
                                            ),
                                          if (item.kind == 'mention')
                                            PopupMenuButton<String>(
                                              key: ValueKey(
                                                'notification-menu-${item.data['id']}',
                                              ),
                                              tooltip: tr(
                                                context,
                                                'notifications.manage',
                                              ),
                                              enabled: busyMentionId == null,
                                              onSelected: (action) => _manage(
                                                (item.data['id'] as num)
                                                    .toInt(),
                                                action,
                                              ),
                                              itemBuilder: (_) => [
                                                PopupMenuItem(
                                                  value: item.serverRead
                                                      ? 'unread'
                                                      : 'read',
                                                  child: Text(
                                                    tr(
                                                      context,
                                                      item.serverRead
                                                          ? 'notifications.markUnread'
                                                          : 'notifications.markSeen',
                                                    ),
                                                  ),
                                                ),
                                                PopupMenuItem(
                                                  value: 'hide',
                                                  child: Text(
                                                    tr(
                                                      context,
                                                      'notifications.hideItem',
                                                    ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                        ],
                                      ),
                                    ),
                                    if (item.kind == 'friend')
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          left: 65,
                                          right: 8,
                                          bottom: 8,
                                        ),
                                        child: Wrap(
                                          spacing: 4,
                                          runSpacing: 4,
                                          children: [
                                            TextButton(
                                              key: ValueKey(
                                                'notification-decline-${item.data['id']}',
                                              ),
                                              onPressed: busyFriendId == null
                                                  ? () => _friendAction(
                                                      item,
                                                      decline: true,
                                                    )
                                                  : null,
                                              child: const Text('Từ chối'),
                                            ),
                                            FilledButton(
                                              key: ValueKey(
                                                'notification-accept-${item.data['id']}',
                                              ),
                                              onPressed: busyFriendId == null
                                                  ? () => _friendAction(item)
                                                  : null,
                                              child: const Text('Chấp nhận'),
                                            ),
                                          ],
                                        ),
                                      ),
                                  ],
                                ),
                              ),
                          ],
                        ],
                      ],
                    ),
                  ),
          ),
        ],
      ),
    );
  }
}

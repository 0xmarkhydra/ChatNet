import 'package:soco/core/widgets/app_icon.dart';
import 'dart:async';

import 'package:flutter/material.dart';

import 'api.dart';
import 'core/theme/soco_tokens.dart';
import 'core/theme/sovo_colors.dart';
import 'core/widgets/sky_app_bar.dart';
import 'core/widgets/sky_scene.dart';
import 'core/widgets/sovo_card.dart';
import 'features/feed/presentation/screens/event_detail_screen.dart';
import 'features/market/market.dart';
import 'features/profile/profile.dart';
import 'features/settings/presentation/security_sessions_screen.dart';
import 'features/travel/travel.dart';
import 'feed_visitor_profile.dart';
import 'localization.dart';
import 'presentation/notification_presenter.dart';
import 'presentation/notification_store.dart';
import 'presentation/conversation_avatar.dart';
import 'presentation/mobile_header_search.dart';
import 'widgets.dart';

part 'features/feed/presentation/screens/moderation_appeal_screen.dart';

Future<void> showNotificationSheet(
  BuildContext context,
  Api api, {
  required NotificationStore store,
  ValueChanged<Json>? onOpenConversation,
  ValueChanged<int>? onOpenPost,
  VoidCallback? onOpenInvitations,
}) {
  return Navigator.of(context).push<void>(
    MaterialPageRoute<void>(
      builder: (context) => _NotificationSheet(
        api: api,
        store: store,
        onOpenConversation: onOpenConversation,
        onOpenPost: onOpenPost,
        onOpenInvitations: onOpenInvitations,
      ),
    ),
  );
}

/// Closes every page above the shell, then lets the shell open [next].
void _leaveTo(NavigatorState navigator, VoidCallback? next) {
  navigator.popUntil((route) => route.isFirst);
  WidgetsBinding.instance.addPostFrameCallback((_) => next?.call());
}

/// How to open what a notice is about; null when the app has no page for it.
/// Takes a row of the notification list (`kind`) or push data (`type`).
/// Throws when the page needs data that cannot be loaded.
Future<VoidCallback?> notificationTarget(
  BuildContext context,
  NotificationStore store,
  Json notice, {
  ValueChanged<Json>? onOpenConversation,
  ValueChanged<int>? onOpenPost,
  VoidCallback? onOpenInvitations,
}) async {
  final api = store.api;
  final generation = api.generation;
  final navigator = Navigator.of(context);
  final kind = (notice['kind'] ?? notice['type'])?.toString() ?? '';
  int id(String key) => (notice[key] as num?)?.toInt() ?? 0;
  void openRoom(Json room) =>
      _leaveTo(navigator, () => onOpenConversation?.call(room));
  void openPost(int post) => _leaveTo(navigator, () => onOpenPost?.call(post));
  VoidCallback page(WidgetBuilder builder) => () {
    if (generation != api.generation || !navigator.mounted) return;
    unawaited(navigator.push<void>(MaterialPageRoute<void>(builder: builder)));
  };

  if (id('safetyAlertId') > 0) {
    return () => unawaited(
      showSafetyAlert(
        navigator.context,
        api,
        alertId: id('safetyAlertId'),
        name:
            (notice['authorDisplayName'] ?? notice['author'])?.toString() ?? '',
      ),
    );
  }
  if (id('conversationId') > 0) {
    final room = await store.conversationForNotification(id('conversationId'));
    if (room == null) throw const ApiError('Conversation unavailable');
    return () => openRoom(room);
  }
  if (kind == 'friend.request') {
    return () => _leaveTo(navigator, onOpenInvitations);
  }
  if (kind == 'security.login') {
    return page((_) => SecuritySessionsScreen(api: api));
  }
  if ((kind == 'moderation_removed' || kind == 'moderation_kept') &&
      id('moderationDecisionId') > 0) {
    return page(
      (_) => ModerationAppealScreen(
        api: api,
        decisionId: id('moderationDecisionId'),
      ),
    );
  }
  if (kind.startsWith('event_') && id('eventId') > 0) {
    return page(
      (_) => EventDetailScreen(
        api: api,
        eventId: id('eventId'),
        onOpenConversation: openRoom,
      ),
    );
  }
  if (kind.startsWith('travel_')) {
    return page(
      (_) => TravelScreen(
        api: api,
        onOpenPost: openPost,
        showInvitations: kind == 'travel_invite',
      ),
    );
  }
  if (kind == 'follow') {
    return page(
      (_) => FeedVisitorProfile(
        api: api,
        username: notice['author'].toString(),
        onOpenConversation: openRoom,
        onOpenPost: (post) => openPost((post['id'] as num).toInt()),
      ),
    );
  }
  if (kind == 'order_status') {
    final order = id('orderId');
    if (order <= 0) return null;
    if (notice['orderStatus'] == 'pending_confirmation') {
      final sales = object(
        await api.request(
          'GET',
          '/api/marketplace/orders/seller?before=${order + 1}&limit=1&status=pending_confirmation',
        ),
      );
      if (objects(sales['orders']).any((row) => row['id'] == order)) {
        return page(
          (context) => Scaffold(
            backgroundColor: context.sovo.bg,
            appBar: SkyAppBar(title: tr(context, 'market.sell')),
            body: MarketScreen(
              api: api,
              initialSection: MarketSection.sell,
              initialSellerOrderId: order,
              onOpenConversation: openRoom,
            ),
          ),
        );
      }
    }
    final result = object(
      await api.request(
        'GET',
        '/api/marketplace/orders?before=${order + 1}&limit=1',
      ),
    );
    if (!objects(result['orders']).any((row) => row['id'] == order)) {
      return null;
    }
    return page(
      (context) => Scaffold(
        backgroundColor: context.sovo.bg,
        appBar: SkyAppBar(title: tr(context, 'market.orders')),
        body: MarketScreen(
          api: api,
          initialSection: MarketSection.orders,
          onOpenConversation: openRoom,
        ),
      ),
    );
  }
  // A removed post can no longer be read, not even by its author.
  if (id('postId') > 0 &&
      ((!isModerationNotice(notice) && !kind.startsWith('moderation_')) ||
          kind == 'moderation_restored')) {
    return () => openPost(id('postId'));
  }
  return null;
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
              tr(context, decline ? 'noti.declined' : 'noti.accepted'),
            ),
          ),
        );
      }
    } catch (_) {
      if (mounted) setState(() => error = tr(context, 'noti.inviteFailed'));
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
      setState(() => busyMentionId = id);
      try {
        final open = await notificationTarget(
          context,
          widget.store,
          item.data,
          onOpenConversation: widget.onOpenConversation,
          onOpenPost: widget.onOpenPost,
          onOpenInvitations: widget.onOpenInvitations,
        );
        if (!item.serverRead) {
          final read = widget.store.manageNotification(id, 'read');
          // A safety alert opens even when it cannot be marked read.
          if (item.data['safetyAlertId'] is num) {
            unawaited(read.catchError((_) {}));
          } else {
            await read;
          }
        }
        if (mounted) open?.call();
      } catch (_) {
        if (mounted) {
          setState(() => error = tr(context, 'noti.readFailed'));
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
    return tr(context, today ? 'noti.today' : 'noti.earlier');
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

  void _navigate(VoidCallback? next) => _leaveTo(Navigator.of(context), next);

  @override
  Widget build(BuildContext context) {
    final canvasInk = context.sovo.text;
    final mutedInk = context.sovo.text2;
    final visible = filterMobileNotifications(
      notifications,
      filter: filter,
      query: searchController.text,
    );
    final unread = filterMobileNotifications(
      notifications,
      filter: 'unread',
    ).length;
    return Scaffold(
      backgroundColor: context.sovo.bg,
      appBar: SkyAppBar(
        title: tr(context, 'noti.title'),
        subtitle: unread == 0
            ? ''
            : tr(context, 'noti.unreadCount').replaceFirst('{n}', '$unread'),
        backTooltip: tr(context, 'common.close'),
        actions: [
          IconButton(
            key: const ValueKey('notification-search-open'),
            tooltip: tr(context, 'common.search'),
            onPressed: () {
              if (searchOpen) return _closeSearch();
              setState(() => searchOpen = true);
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (mounted && searchOpen) searchFocus.requestFocus();
              });
            },
            icon: AppIcon(searchOpen ? LucideIcons.x : LucideIcons.search),
          ),
          IconButton(
            key: const ValueKey('notification-read-all'),
            tooltip: tr(context, 'home.readAll'),
            onPressed:
                busyMentionId != null ||
                    !notifications.any(
                      (item) => item.kind == 'mention' && !item.serverRead,
                    )
                ? null
                : () => _manage(null, 'read'),
            icon: const AppIcon(LucideIcons.checkCheck),
          ),
        ],
      ),
      body: SafeArea(
        top: false,
        child: Column(
          children: [
            if (searchOpen)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: MobileHeaderSearchField(
                  inputKey: const ValueKey('notification-header-search'),
                  controller: searchController,
                  focusNode: searchFocus,
                  onChanged: (_) => setState(() {}),
                ),
              ),
            SizedBox(
              height: 44,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 16),
                children: [
                  for (final entry in [
                    ('all', tr(context, 'noti.all')),
                    (
                      'unread',
                      '${tr(context, 'noti.unread')}${unread > 0 ? ' $unread' : ''}',
                    ),
                    ('friends', tr(context, 'noti.friends')),
                    ('messages', tr(context, 'noti.messages')),
                    ('mentions', tr(context, 'noti.mentions')),
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        key: ValueKey('notification-filter-${entry.$1}'),
                        label: Text(entry.$2),
                        selected: filter == entry.$1,
                        showCheckmark: false,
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
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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
                            Padding(
                              padding: EdgeInsets.only(top: 52),
                              child: EmptyState(
                                icon: LucideIcons.bell,
                                title: tr(context, 'noti.empty'),
                                description: tr(context, 'noti.emptyHint'),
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
                                    fontSize: SocoTokens.subtitle,
                                    fontWeight: FontWeight.w700,
                                    color: canvasInk,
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
                                  color: item.serverRead
                                      ? context.sovo.surface
                                      : context.sovo.primarySoft,
                                  shape: RoundedRectangleBorder(
                                    borderRadius: BorderRadius.circular(
                                      SocoTokens.radiusLg,
                                    ),
                                    side: BorderSide(
                                      color: item.serverRead
                                          ? context.sovo.line
                                          : context.sovo.primarySoft,
                                    ),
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
                                                            : isModerationNotice(
                                                                item.data,
                                                              )
                                                            ? null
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
                                                  fontSize: 12,
                                                  color: mutedInk,
                                                ),
                                              ),
                                          ],
                                        ),
                                        trailing: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (!item.serverRead)
                                              Container(
                                                width: 8,
                                                height: 8,
                                                decoration: BoxDecoration(
                                                  color: context.sovo.primary,
                                                  shape: BoxShape.circle,
                                                ),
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
                                                child: Text(
                                                  tr(context, 'noti.decline'),
                                                ),
                                              ),
                                              FilledButton(
                                                key: ValueKey(
                                                  'notification-accept-${item.data['id']}',
                                                ),
                                                onPressed: busyFriendId == null
                                                    ? () => _friendAction(item)
                                                    : null,
                                                child: Text(
                                                  tr(context, 'noti.accept'),
                                                ),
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
      ),
    );
  }
}

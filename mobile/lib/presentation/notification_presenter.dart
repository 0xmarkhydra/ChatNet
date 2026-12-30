import '../api.dart';

/// A presentation-only projection of the same three sources used by the PWA:
/// incoming invitations, conversations with unread messages, and feed mentions.
class MobileNotification {
  const MobileNotification({
    required this.key,
    required this.kind,
    required this.title,
    required this.subtitle,
    required this.date,
    required this.data,
  });

  final String key;
  final String kind;
  final String title;
  final String subtitle;
  final String date;
  final Json data;

  bool get serverRead => kind == 'mention' && data['readAt'] != null;
}

List<MobileNotification> buildMobileNotifications({
  required Iterable<Json> requests,
  required Iterable<Json> conversations,
  required Iterable<Json> mentions,
  String Function(String)? translate,
}) {
  String label(String key, String fallback) => translate?.call(key) ?? fallback;
  final notifications = <MobileNotification>[
    for (final friend in requests)
      if (friend['direction'] == 'incoming' &&
          (friend['status'] == null || friend['status'] == 'pending') &&
          friend['id'] is num)
        MobileNotification(
          key: 'friend:${friend['id']}',
          kind: 'friend',
          title:
              friend['displayName']?.toString() ??
              friend['username']?.toString() ??
              '',
          subtitle: label(
            'notifications.friendSubtitle',
            'đã gửi cho bạn lời mời kết bạn',
          ),
          date: friend['updatedAt']?.toString() ?? '',
          data: friend,
        ),
    for (final room in conversations)
      if ((room['unreadCount'] as num?)?.toInt() case final int count
          when count > 0)
        MobileNotification(
          key: 'chat:${room['id']}',
          kind: 'message',
          title: room['name']?.toString() ?? 'Cuộc trò chuyện',
          subtitle: label(
            'notifications.messageSubtitle',
            'có {count} tin nhắn chưa đọc',
          ).replaceAll('{count}', '$count'),
          date:
              room['lastMessageAt']?.toString() ??
              room['createdAt']?.toString() ??
              '',
          data: room,
        ),
    for (final mention in mentions)
      if (mention['postId'] is num && mention['id'] is num)
        MobileNotification(
          key: 'mention:${mention['id']}',
          kind: 'mention',
          title: '${mention['kind']}'.startsWith('moderation_')
              ? label('notifications.moderationTitle', 'Kiểm duyệt nội dung')
              : mention['authorDisplayName']?.toString() ??
                    mention['author']?.toString() ??
                    '',
          subtitle: switch (mention['kind']?.toString()) {
            'repost' => label(
              'notifications.repostSubtitle',
              'đã đăng lại bài viết của bạn',
            ),
            'quote' => label(
              'notifications.quoteSubtitle',
              'đã trích dẫn bài viết của bạn',
            ),
            'reaction' => label(
              'notifications.reactionSubtitle',
              'đã bày tỏ cảm xúc về bài viết của bạn',
            ),
            'comment' => label(
              'notifications.commentSubtitle',
              'đã bình luận bài viết của bạn',
            ),
            'reply' => label(
              'notifications.replySubtitle',
              'đã trả lời bình luận của bạn',
            ),
            'group_activity' => label(
              'notifications.groupActivitySubtitle',
              'đã tạo hoạt động trong nhóm',
            ),
            'group_vote' => label(
              'notifications.groupVoteSubtitle',
              'đã tham gia bình chọn trong nhóm',
            ),
            'safety_help' => label('safety.notiHelp', 'cần hỗ trợ ngay'),
            'safety_safe' => label('safety.notiSafe', 'báo đã an toàn'),
            'follow' => label(
              'notifications.followSubtitle',
              'đã bắt đầu theo dõi bạn',
            ),
            'travel_invite' => label(
              'notifications.tripInviteSubtitle',
              'đã mời bạn vào một chuyến đi',
            ),
            'travel_accepted' => label(
              'notifications.tripAcceptedSubtitle',
              'đã tham gia chuyến đi của bạn',
            ),
            'travel_stage_changed' => label(
              'notifications.tripChangedSubtitle',
              'đã cập nhật lịch trình chuyến đi',
            ),
            'order_status' => label(
              'notifications.orderSubtitle',
              'có cập nhật mới về đơn hàng',
            ),
            'moderation_removed' => label(
              'notifications.moderationRemovedSubtitle',
              'Nội dung của bạn đã bị gỡ',
            ),
            'moderation_restored' => label(
              'notifications.moderationRestoredSubtitle',
              'Nội dung của bạn đã được khôi phục',
            ),
            'moderation_kept' => label(
              'notifications.moderationKeptSubtitle',
              'Khiếu nại không được chấp nhận, nội dung vẫn bị gỡ',
            ),
            null || 'mention' => label(
              'notifications.mentionSubtitle',
              'đã gắn thẻ bạn trong một bài viết',
            ),
            final kind when kind.startsWith('event_') => label(
              'notifications.eventSubtitle',
              'có cập nhật mới về sự kiện',
            ),
            _ => label('notifications.updateSubtitle', 'có cập nhật mới'),
          },
          date: mention['createdAt']?.toString() ?? '',
          data: mention,
        ),
  ];
  final unique = {
    for (final item in notifications) item.key: item,
  }.values.toList();
  unique.sort((a, b) => b.date.compareTo(a.date));
  return unique;
}

List<MobileNotification> filterMobileNotifications(
  Iterable<MobileNotification> items, {
  String filter = 'all',
  String query = '',
  Set<String> locallyRead = const {},
}) {
  final term = query.trim().toLowerCase();
  return [
    for (final item in items)
      if ((filter != 'friends' || item.kind == 'friend') &&
          (filter != 'messages' || item.kind == 'message') &&
          (filter != 'mentions' ||
              (item.kind == 'mention' &&
                  (item.data['kind'] == null ||
                      [
                        'mention',
                        'repost',
                        'quote',
                      ].contains(item.data['kind'])))) &&
          (filter != 'unread' ||
              !(item.serverRead || locallyRead.contains(item.key))) &&
          (term.isEmpty ||
              '${item.title} ${item.subtitle}'.toLowerCase().contains(term)))
        item,
  ];
}

/// Date sections preserve every notification's identity and individual actions.
Map<String, List<MobileNotification>> groupMobileNotifications(
  Iterable<MobileNotification> items,
) {
  final result = <String, List<MobileNotification>>{};
  for (final item in items) {
    final date = DateTime.tryParse(item.date)?.toLocal();
    final day = date == null
        ? ''
        : DateTime(date.year, date.month, date.day).toIso8601String();
    result.putIfAbsent(day, () => []).add(item);
  }
  return result;
}

/// Same activity kind and target, within a date section. Preserve individual
/// rows so every notification still has its own read/hide actions.
List<List<MobileNotification>> groupRelatedMobileNotifications(
  Iterable<MobileNotification> items,
) {
  final result = <String, List<MobileNotification>>{};
  for (final item in items) {
    final kind = item.data['kind'];
    final target =
        item.data['conversationId'] ??
        item.data['tripId'] ??
        item.data['orderId'] ??
        item.data['eventId'] ??
        item.data['moderationDecisionId'] ??
        item.data['postId'];
    final key = item.kind == 'mention' && kind != null && kind != 'mention'
        ? '$kind:$target:${item.data['activityId'] ?? 0}'
        : item.key;
    result.putIfAbsent(key, () => []).add(item);
  }
  return result.values.toList();
}

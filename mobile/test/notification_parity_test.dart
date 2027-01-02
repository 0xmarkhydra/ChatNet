import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/api.dart';
import 'package:soco/presentation/notification_store.dart';
import 'package:soco/presentation/notification_presenter.dart';

class _OlderNotificationApi extends DemoApi {
  bool failChats = false;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/conversations?unread=true') {
      if (failChats) throw const ApiError('offline');
      return List.generate(
        105,
        (index) => {
          'id': 1000 + index,
          'name': 'Chat $index',
          'unreadCount': 7,
        },
      );
    }
    return super.request(method, path, body);
  }
}

Future<DemoApi> openUnreadNotifications(
  WidgetTester tester, [
  void Function(DemoApi api)? prepare,
]) async {
  final api = DemoApi();
  prepare?.call(api);
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  final badge = find.descendant(
    of: find.byKey(const ValueKey('header-notification-badge')),
    matching: find.text('3'),
  );
  for (var step = 0; step < 12; step++) {
    if (badge.evaluate().isNotEmpty) break;
    await tester.pump(const Duration(milliseconds: 200));
  }
  expect(badge, findsOneWidget);
  final bell = find.byKey(const ValueKey('header-notifications')).hitTestable();
  expect(bell, findsOneWidget);
  await tester.tap(bell);
  await tester.pumpAndSettle();
  return api;
}

void main() {
  test('related activity groups keep distinct notification ids and dates', () {
    final items = buildMobileNotifications(
      requests: [],
      conversations: [],
      mentions: [
        {
          'id': 1,
          'kind': 'reaction',
          'postId': 10,
          'author': 'An',
          'createdAt': '2026-12-04T10:00:00Z',
        },
        {
          'id': 2,
          'kind': 'reaction',
          'postId': 10,
          'author': 'Binh',
          'createdAt': '2026-12-04T10:00:00Z',
        },
        {
          'id': 3,
          'kind': 'reply',
          'postId': 10,
          'author': 'An',
          'createdAt': '2026-12-04T10:00:00Z',
        },
        {
          'id': 4,
          'kind': 'reaction',
          'postId': 10,
          'author': 'An',
          'createdAt': '2026-12-02T10:00:00Z',
        },
      ],
    );
    final sections = groupMobileNotifications(items).values.toList();
    expect(sections.length, 2);
    final groups = groupRelatedMobileNotifications(sections.first);
    expect(groups.map((g) => g.length).toList(), [2, 1]);
    expect(groups.first.map((item) => item.key).toSet(), {
      'mention:1',
      'mention:2',
    });
  });

  test('every server kind has its own copy and groups by its own target', () {
    Json row(int id, String kind, [Json extra = const {}]) => {
      'id': id,
      'kind': kind,
      'postId': 0,
      'author': 'An',
      'createdAt': '2026-12-04T10:00:00Z',
      ...extra,
    };
    final items = buildMobileNotifications(
      requests: [],
      conversations: [],
      mentions: [
        row(1, 'follow'),
        row(2, 'travel_invite', {'tripId': 'trip-a'}),
        row(3, 'travel_invite', {'tripId': 'trip-b'}),
        row(4, 'travel_accepted', {'tripId': 'trip-a'}),
        row(5, 'travel_stage_changed', {'tripId': 'trip-a'}),
        row(6, 'order_status', {'orderId': 9}),
        row(7, 'event_reminder', {'eventId': 3}),
        row(8, 'moderation_removed', {'author': 'moderation'}),
        row(9, 'something_new'),
      ],
    );
    String subtitle(int id) =>
        items.firstWhere((item) => item.key == 'mention:$id').subtitle;
    expect(subtitle(1), 'đã bắt đầu theo dõi bạn');
    expect(subtitle(2), 'đã mời bạn vào chuyến đi');
    expect(subtitle(6), 'Bạn có thông báo mới');
    expect(subtitle(7), 'Sự kiện sắp bắt đầu');
    expect(subtitle(8), 'Nội dung của bạn đã bị gỡ');
    expect(subtitle(9), 'Bạn có thông báo mới');
    expect(items.where((item) => item.subtitle.contains('gắn thẻ')), isEmpty);
    expect(
      groupRelatedMobileNotifications(items).every((g) => g.length == 1),
      isTrue,
    );
  });

  testWidgets('a notification without a post never opens post 0', (
    tester,
  ) async {
    final api = await openUnreadNotifications(tester, (api) {
      api.postMentions.single.addAll({
        'kind': 'travel_invite',
        'postId': 0,
        'tripId': 'trip-a',
      });
    });
    final row = find.byKey(const ValueKey('notification-mention:60'));
    await tester.scrollUntilVisible(
      row,
      180,
      scrollable: find
          .descendant(
            of: find.byType(RefreshIndicator),
            matching: find.byType(Scrollable),
          )
          .first,
    );
    await tester.pumpAndSettle();
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(api.postMentions.single['readAt'], isNotNull);
    expect(
      find.byKey(const PageStorageKey('post-detail-content')),
      findsNothing,
    );
  });

  test(
    'activity notification management preserves unread invitations and updates server records',
    () async {
      final api = DemoApi();
      api.postMentions.add({
        'id': 61,
        'postId': 11,
        'kind': 'reaction',
        'author': 'An',
        'createdAt': '2026-12-04T10:00:00Z',
      });
      final store = NotificationStore(api);
      await store.refresh();
      expect(
        store.items.any((item) => item.subtitle.contains('bày tỏ cảm xúc')),
        isTrue,
      );
      expect(
        filterMobileNotifications(store.items, filter: 'mentions').length,
        1,
      );
      await store.manageNotification(null, 'read');
      expect(
        store.items
            .where((item) => item.kind == 'mention')
            .every((item) => item.serverRead),
        isTrue,
      );
      expect(store.unread, 2);
      await store.manageNotification(61, 'unread');
      expect(store.unread, 3);
      await store.manageNotification(61, 'hide');
      expect(store.items.any((item) => item.key == 'mention:61'), isFalse);
      expect(store.unread, 2);
      store.dispose();
    },
  );

  test(
    'shared notification store includes old unread chats and retains confirmed data on failure',
    () async {
      final api = _OlderNotificationApi();
      final store = NotificationStore(api);
      await store.refresh();
      expect(store.items.where((item) => item.kind == 'message').length, 105);
      expect(store.unread, 107);
      api.failChats = true;
      await store.refresh();
      expect(store.unread, 107);
      expect(store.error, contains('tin nhắn'));
      store.dispose();
    },
  );

  test(
    'notifications aggregate actual incoming, unread and mention sources',
    () {
      final result = buildMobileNotifications(
        requests: [
          {'id': 4, 'direction': 'outgoing', 'displayName': 'Gửi đi'},
          {
            'id': 5,
            'direction': 'incoming',
            'displayName': 'Thảo',
            'updatedAt': '2026-11-18T12:00:00Z',
          },
        ],
        conversations: [
          {'id': 9, 'unreadCount': 0, 'name': 'Đã đọc'},
          {
            'id': 10,
            'unreadCount': 3,
            'name': 'Tin mới',
            'lastMessageAt': '2026-11-18T14:00:00Z',
          },
        ],
        mentions: [
          {
            'id': 40,
            'postId': 11,
            'author': 'Linh',
            'kind': 'quote',
            'createdAt': '2026-11-18T15:00:00Z',
            'readAt': null,
          },
        ],
      );
      expect(result.map((item) => item.key).toList(), [
        'mention:40',
        'chat:10',
        'friend:5',
      ]);
      expect(result.first.subtitle, 'đã trích dẫn bài viết của bạn');
      expect(filterMobileNotifications(result, filter: 'mentions').length, 1);
      expect(
        filterMobileNotifications(
          result,
          filter: 'unread',
          locallyRead: {'chat:10'},
        ).length,
        2,
      );
      expect(
        filterMobileNotifications(result, query: 'thảo').single.key,
        'friend:5',
      );
    },
  );

  testWidgets('notification sheet loads real data and opens unread chat', (
    tester,
  ) async {
    await openUnreadNotifications(tester);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('notification-filter-unread')),
        matching: find.text('Chưa đọc 3'),
      ),
      findsOneWidget,
    );

    expect(find.byKey(const ValueKey('notification-chat:2')), findsOneWidget);
    expect(find.byKey(const ValueKey('notification-friend:5')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('notification-mention:60')),
      findsOneWidget,
    );

    await tester.tap(find.byKey(const ValueKey('notification-chat:2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-chat:2')), findsNothing);
    expect(find.text('Linh Nguyễn'), findsWidgets);
    // Chat pins and mention-member hydration are intentionally unawaited.
    // Let demo transport delays finish before the widget test disposes.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
  });

  testWidgets('mention marks as read on server and navigates to post detail', (
    tester,
  ) async {
    final api = await openUnreadNotifications(tester);
    final unread = find.byKey(const ValueKey('notification-filter-unread'));
    final filters = find.ancestor(
      of: unread,
      matching: find.byType(Scrollable),
    );
    final mentions = find.byKey(const ValueKey('notification-filter-mentions'));
    await tester.scrollUntilVisible(mentions, 180, scrollable: filters.first);
    await tester.tap(mentions.hitTestable());
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('notification-mention:60')));
    await tester.pumpAndSettle();
    expect(api.postMentions.single['readAt'], isNotNull);
    expect(
      find.byKey(const PageStorageKey('post-detail-content')),
      findsOneWidget,
    );
  });

  testWidgets('friend invitation can be accepted without stale fake toggles', (
    tester,
  ) async {
    final api = await openUnreadNotifications(tester);

    final accept = find.byKey(const ValueKey('notification-accept-5'));
    await tester.ensureVisible(accept);
    await tester.tap(accept);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('notification-friend:5')), findsNothing);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('notification-filter-unread')),
        matching: find.text('Chưa đọc 2'),
      ),
      findsOneWidget,
    );
    expect(
      api.friends.any(
        (friend) => friend['id'] == 5 && friend['status'] == 'accepted',
      ),
      isTrue,
    );
    expect(find.text('Tin nhắn mới'), findsNothing);
  });
}

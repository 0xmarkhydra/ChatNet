import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/core/widgets/sky_app_bar.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/screens/event_detail_screen.dart';
import 'package:soco/features/market/market.dart';
import 'package:soco/features/profile/profile.dart';
import 'package:soco/features/settings/presentation/security_sessions_screen.dart';
import 'package:soco/feed_visitor_profile.dart';
import 'package:soco/localization.dart';
import 'package:soco/notification_sheet.dart';
import 'package:soco/presentation/notification_presenter.dart';
import 'package:soco/presentation/notification_store.dart';

/// Every notice the server sends without a post, with its message key.
const _notices = [
  ({'kind': 'follow'}, 'followSubtitle'),
  ({'kind': 'event_reminder', 'eventId': 7}, 'eventReminderSubtitle'),
  ({'kind': 'event_changed', 'eventId': 7}, 'eventChangedSubtitle'),
  ({'kind': 'event_cancelled', 'eventId': 7}, 'eventCancelledSubtitle'),
  ({'kind': 'event_future', 'eventId': 7}, 'eventSubtitle'),
  ({'kind': 'travel_invite', 'tripId': 't'}, 'travelInviteSubtitle'),
  ({'kind': 'travel_accepted', 'tripId': 't'}, 'travelAcceptedSubtitle'),
  ({'kind': 'travel_stage_changed', 'tripId': 't'}, 'travelStageSubtitle'),
  ({'kind': 'moderation_removed'}, 'moderationRemovedSubtitle'),
  ({'kind': 'moderation_restored'}, 'moderationRestoredSubtitle'),
  ({'kind': 'moderation_kept'}, 'moderationKeptSubtitle'),
  (
    {'kind': 'order_status', 'orderStatus': 'pending_confirmation'},
    'orderPendingSubtitle',
  ),
  (
    {'kind': 'order_status', 'orderStatus': 'confirmed'},
    'orderConfirmedSubtitle',
  ),
  (
    {'kind': 'order_status', 'orderStatus': 'shipping'},
    'orderShippingSubtitle',
  ),
  (
    {'kind': 'order_status', 'orderStatus': 'received'},
    'orderReceivedSubtitle',
  ),
  (
    {'kind': 'order_status', 'orderStatus': 'cancelled'},
    'orderCancelledSubtitle',
  ),
  ({'kind': 'order_status', 'orderStatus': 'later'}, 'genericSubtitle'),
  ({'kind': 'something_new'}, 'genericSubtitle'),
];

Json _notice(Json fields, [int id = 70]) => {
  'id': id,
  'postId': 0,
  'author': 'linh.nguyen',
  'authorDisplayName': 'Linh',
  'createdAt': '2026-12-26T08:00:00Z',
  ...fields,
};

List<MobileNotification> _build(
  List<Json> mentions, [
  String Function(String)? translate,
]) => buildMobileNotifications(
  requests: const [],
  conversations: const [],
  mentions: mentions,
  translate: translate,
);

class _LiveApi extends DemoApi {
  final updates = StreamController<void>.broadcast();
  @override
  Stream<void> events() => updates.stream;
}

/// The buyer's order list, read by id as the real server pages it.
class _OrdersApi extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path.startsWith('/api/marketplace/orders/seller?before=')) {
      return {
        'orders': [
          if (path ==
              '/api/marketplace/orders/seller?before=10&limit=1&status=pending_confirmation')
            {'id': 9},
        ],
      };
    }
    if (path.startsWith('/api/marketplace/orders?')) {
      return {
        'orders': [
          if (path == '/api/marketplace/orders?before=2042&limit=1')
            {'id': 2041},
        ],
      };
    }
    return super.request(method, path, body);
  }
}

class _AppealsApi extends DemoApi {
  bool expired = false;
  bool timeoutAfterSubmit = false;
  final writes = <Json?>[];
  Json decision = {
    'id': 23,
    'targetType': 'post',
    'reason': 'Unverified link',
    'appealDeadline': DateTime.now()
        .toUtc()
        .add(const Duration(days: 3))
        .toIso8601String(),
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    const base = '/api/feed/moderation/decisions/23';
    if (method == 'GET' && path == base) {
      return {
        ...decision,
        if (expired) 'appealDeadline': '2000-01-01T00:00:00Z',
      };
    }
    if (method == 'POST' && path == '$base/appeal') {
      writes.add(body);
      decision = {
        ...decision,
        'appealAt': DateTime.now().toUtc().toIso8601String(),
        'appealState': 'pending',
        'appealReason': body?['reason'],
      };
      if (timeoutAfterSubmit) throw const ApiError('Timeout');
      return decision;
    }
    return super.request(method, path, body);
  }
}

Future<({DemoApi api, List<int> posts})> _tapNotice(
  WidgetTester tester,
  Json fields,
) async {
  final api = _OrdersApi()..postMentions.clear();
  api.postMentions.add(_notice(fields));
  addTearDown(api.dispose);
  final store = NotificationStore(api);
  addTearDown(store.dispose);
  final posts = <int>[];
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => showNotificationSheet(
              context,
              api,
              store: store,
              onOpenPost: posts.add,
            ),
            child: const Text('bell'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('bell'));
  await tester.pumpAndSettle();
  final row = find.byKey(const ValueKey('notification-mention:70'));
  await tester.ensureVisible(row);
  await tester.tap(row);
  await tester.pump(const Duration(seconds: 1));
  await tester.pump(const Duration(seconds: 1));
  expect(api.postMentions.single['readAt'], isNotNull);
  return (api: api, posts: posts);
}

void main() {
  testWidgets('security navigation rejects a changed session', (tester) async {
    final api = DemoApi();
    final store = NotificationStore(api);
    addTearDown(api.dispose);
    addTearDown(store.dispose);
    await tester.pumpWidget(
      const MaterialApp(home: SizedBox(key: ValueKey('home'))),
    );
    final open = await notificationTarget(
      tester.element(find.byKey(const ValueKey('home'))),
      store,
      {'kind': 'security.login'},
    );
    api.generation++;
    open!();
    await tester.pump();
    expect(find.byType(SecuritySessionsScreen), findsNothing);
  });

  for (final timeout in [false, true]) {
    testWidgets('appeal reconciles submission timeout=$timeout', (
      tester,
    ) async {
      final api = _AppealsApi()..timeoutAfterSubmit = timeout;
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(home: ModerationAppealScreen(api: api, decisionId: 23)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Unverified link'), findsOneWidget);
      await tester.enterText(
        find.byKey(const ValueKey('moderation-appeal-reason')),
        'Official ticket link',
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Gửi yêu cầu'));
      await tester.pumpAndSettle();
      expect(api.writes, [
        {'reason': 'Official ticket link'},
      ]);
      expect(find.text('Yêu cầu đang được xem xét'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
    });
  }

  testWidgets('expired appeal cannot be submitted', (tester) async {
    final api = _AppealsApi()..expired = true;
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(home: ModerationAppealScreen(api: api, decisionId: 23)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Đã hết thời hạn yêu cầu xem lại'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    expect(api.writes, isEmpty);
  });

  test('each notice kind has its own copy in all five languages', () {
    for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
      final messages = screenMessages[locale]!;
      for (final (fields, key) in _notices) {
        final expected = messages['notifications.$key'];
        expect(expected, isNotNull, reason: '$locale $key');
        final item = _build([
          _notice(fields),
        ], (key) => messages[key] ?? key).single;
        expect(item.subtitle, expected, reason: '$locale $fields');
      }
    }
  });

  test('fallback copy never calls a notice without a post a tag', () {
    for (final (fields, key) in _notices) {
      expect(
        _build([_notice(fields)]).single.subtitle,
        screenMessages['vi']!['notifications.$key'],
      );
    }
    expect(_build([_notice({})]).single.subtitle, contains('gắn thẻ'));
  });

  test('filters and groups keep notices apart from mentions', () {
    final items = _build([
      _notice({'kind': 'event_reminder', 'eventId': 7}, 1),
      _notice({'kind': 'event_reminder', 'eventId': 8}, 2),
      _notice({'kind': 'something_new'}, 3),
      _notice({'kind': 'mention', 'postId': 11}, 4),
    ]);
    expect(
      filterMobileNotifications(items, filter: 'mentions').single.key,
      'mention:4',
    );
    expect(filterMobileNotifications(items, filter: 'unread').length, 4);
    expect(
      groupRelatedMobileNotifications(items).every((g) => g.length == 1),
      isTrue,
    );
  });

  test(
    'event identity survives a shared trip without merging different events',
    () {
      final items = _build([
        _notice({'kind': 'event_future', 'eventId': 7, 'tripId': 't'}, 1),
        _notice({'kind': 'event_future', 'eventId': 8, 'tripId': 't'}, 2),
        _notice({'kind': 'event_future', 'eventId': 7, 'tripId': 't'}, 3),
      ]);
      final groups = groupRelatedMobileNotifications(items);
      expect(groups.length, 2);
      final related = groups.singleWhere((group) => group.length == 2);
      expect(related.map((item) => item.key).toSet(), {
        'mention:1',
        'mention:3',
      });
      expect(groups.expand((group) => group).length, items.length);
    },
  );

  for (final (fields, page) in <(Json, Type)>[
    ({'kind': 'event_changed', 'eventId': 7}, EventDetailScreen),
    ({'kind': 'travel_invite', 'tripId': 't'}, TravelScreen),
    ({'kind': 'follow'}, FeedVisitorProfile),
    ({'kind': 'security.login'}, SecuritySessionsScreen),
    (
      {'kind': 'order_status', 'orderStatus': 'shipping', 'orderId': 2041},
      MarketScreen,
    ),
  ]) {
    testWidgets('${fields['kind']} opens $page and is read', (tester) async {
      final result = await _tapNotice(tester, fields);
      expect(find.byType(page), findsOneWidget);
      expect(result.posts, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  for (final (kind, title) in [
    ('travel_invite', 'profile.travelInvitations'),
    ('travel_accepted', 'profile.travelJourney'),
    ('travel_stage_changed', 'profile.travelJourney'),
  ]) {
    testWidgets('$kind opens the journey at $title', (tester) async {
      await _tapNotice(tester, {'kind': kind, 'tripId': 't'});
      final journey = tester.element(find.byType(TravelScreen));
      expect(
        tester.widget<SkyAppBar>(find.byType(SkyAppBar).last).title,
        tr(journey, title),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 2));
    });
  }

  testWidgets('a pending sale opens the seller section', (tester) async {
    final result = await _tapNotice(tester, {
      'kind': 'order_status',
      'orderStatus': 'pending_confirmation',
      'orderId': 9,
    });
    expect(result.posts, isEmpty);
    expect(
      tester.widget<MarketScreen>(find.byType(MarketScreen)).initialSection,
      MarketSection.sell,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 2));
  });

  for (final fields in <Json>[
    // The viewer neither bought nor sold this order.
    {
      'kind': 'order_status',
      'orderStatus': 'pending_confirmation',
      'orderId': 10,
    },
    {'kind': 'something_new'},
    {'kind': 'mention'},
    {'kind': 'moderation_removed', 'postId': 11},
  ]) {
    testWidgets('$fields is only marked read', (tester) async {
      final result = await _tapNotice(tester, fields);
      expect(result.posts, isEmpty);
      expect(
        find.byKey(const ValueKey('notification-mention:70')),
        findsOneWidget,
      );
    });
  }

  testWidgets('a restored post opens', (tester) async {
    final result = await _tapNotice(tester, {
      'kind': 'moderation_restored',
      'postId': 11,
    });
    expect(result.posts, [11]);
  });

  testWidgets('push data finds the same targets as the list', (tester) async {
    final api = _OrdersApi();
    addTearDown(api.dispose);
    final store = NotificationStore(api);
    addTearDown(store.dispose);
    final opened = <Object>[];
    await tester.pumpWidget(const MaterialApp(home: SizedBox()));
    Future<VoidCallback?> target(Json data) => notificationTarget(
      tester.element(find.byType(SizedBox)),
      store,
      data,
      onOpenConversation: (room) => opened.add('room ${room['id']}'),
      onOpenPost: (id) => opened.add('post $id'),
      onOpenInvitations: () => opened.add('invitations'),
    );
    await tester.runAsync(() async {
      for (final data in <Json>[
        {'type': 'message', 'conversationId': 2, 'messageId': 5},
        {'type': 'post.comment', 'postId': 11},
        {'type': 'friend.request', 'userId': 3},
      ]) {
        (await target(data))!();
      }
      for (final data in <Json>[
        {'type': 'event_reminder', 'eventId': 7},
        {'type': 'travel_invite', 'tripId': 't', 'tripOwnerId': 2},
        {'type': 'order_status', 'orderId': 2041, 'orderStatus': 'shipping'},
        {'type': 'safety.alert', 'safetyAlertId': 4},
        {'type': 'security.login'},
      ]) {
        expect(await target(data), isNotNull, reason: '$data');
      }
      for (final data in <Json>[
        {'type': 'order_status', 'orderId': 9, 'orderStatus': 'confirmed'},
        {'type': 'push.test'},
        <String, dynamic>{},
      ]) {
        expect(await target(data), isNull, reason: '$data');
      }
      await expectLater(
        target({'type': 'group.member.removed', 'conversationId': 999}),
        throwsA(isA<ApiError>()),
      );
    });
    await tester.pump();
    expect(opened, ['room 2', 'post 11', 'invitations']);
  });

  testWidgets('a realtime event brings a new notice into the bell', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _LiveApi();
    addTearDown(api.updates.close);
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    api.postMentions.add(_notice({'kind': 'event_reminder', 'eventId': 7}));
    api.lastRealtimeEvent = {
      'type': 'feed.notification.updated',
      'conversationId': 0,
    };
    api.updates.add(null);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('header-notifications')).hitTestable(),
    );
    await tester.pumpAndSettle();
    expect(find.text('Sự kiện sắp bắt đầu'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

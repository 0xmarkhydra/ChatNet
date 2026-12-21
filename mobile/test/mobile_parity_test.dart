import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_links.dart';
import 'package:soco/features/feed/presentation/widgets/feed_post_author_line.dart';
import 'package:soco/core/widgets/app_icon.dart';

import 'support/shell_navigation.dart';

Future<void> openMobile(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
}

Future<void> openDirectChat(WidgetTester tester) async {
  await tester.tap(inboxRoom('Linh Nguyễn'));
  await tester.pumpAndSettle();
}

class RealtimeDemoApi extends DemoApi {
  final updates = StreamController<void>.broadcast();
  int readCount = 0;
  int historyCount = 0;
  @override
  Stream<void> events() => updates.stream;
  void emit(Json event) {
    lastRealtimeEvent = event;
    updates.add(null);
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' &&
        (path.endsWith('/read') || path.endsWith('/channel-read'))) {
      readCount++;
    }
    if (method == 'GET' && path.contains('/messages?')) historyCount++;
    return super.request(method, path, body);
  }
}

class RetryDemoApi extends RealtimeDemoApi {
  bool loseResponse = true;
  final attempts = <String>[];
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/conversations/2/messages') {
      attempts.add(body!['clientId'] as String);
      final response = await super.request(method, path, body);
      if (loseResponse) throw const ApiError('Mất kết nối sau khi gửi');
      return response;
    }
    return super.request(method, path, body);
  }
}

/// Like [testWidgets], but lets DemoApi's simulated 160ms latency finish
/// before the test ends, so background refreshes don't leave timers pending.
void testMobile(String description, WidgetTesterCallback callback) {
  testWidgets(description, (tester) async {
    await callback(tester);
    await tester.pump(const Duration(seconds: 1));
  });
}

void main() {
  testMobile('group inbox lists all topics on one ellipsized line', (
    tester,
  ) async {
    final api = DemoApi();
    api.channels[1]!.addAll([
      {'id': 6, 'name': 'Công việc'},
      {'id': 7, 'name': 'Một tên topic rất dài cần được rút gọn'},
    ]);
    await openMobile(tester, api);
    final topic = tester.widget<Text>(
      find.byKey(const ValueKey('rail-topic-1')),
    );
    expect(
      topic.data,
      'Thảo luận chung, Thiết kế UI, Công việc, Một tên topic rất dài cần được rút gọn',
    );
    expect(topic.maxLines, 1);
    expect(topic.overflow, TextOverflow.ellipsis);
    expect(tester.takeException(), isNull);
  });

  testMobile(
    'a new group opens a normal chat until its owner creates a topic',
    (tester) async {
      final api = DemoApi();
      // DemoApi waits on a timer, which never fires in the fake test zone
      // before the first pump, so seed the group with real async.
      final room = object(
        await tester.runAsync(
          () => api.request('POST', '/api/conversations/groups', {
            'name': 'Nhóm mới không topic',
            'usernames': <String>[],
          }),
        ),
      );
      final id = (room['id'] as num).toInt();
      expect(room['hasTopics'], isFalse);
      await openMobile(tester, api);
      await tester.tap(find.byKey(ValueKey('rail-room-$id')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mobile-channel-picker')), findsNothing);
      expect(find.text('Nhóm mới không topic'), findsOneWidget);
      expect(find.text('Thảo luận chung'), findsNothing);
      await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
      await tester.pumpAndSettle();
      // The info sheet's list builds lazily; scroll to the group section.
      final create = find.text('Tạo kênh');
      // The information panel builds its lower sections lazily.
      await tester.scrollUntilVisible(
        create,
        200,
        scrollable: find
            .descendant(
              of: find.byKey(const ValueKey('chat-info-panel')),
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      await tester.tap(create);
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('channel-create-name')),
        'Công việc',
      );
      await tester.pump();
      await tester.tap(find.text('Tạo kênh').last);
      await tester.pumpAndSettle();
      // The new channel list reloads through DemoApi's simulated latency.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpAndSettle();
      expect(
        api.channels[id]!.where((item) => item['id'] != 0).single['name'],
        'Công việc',
      );
      expect(find.text('Công việc'), findsWidgets);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('mobile-channel-picker')),
        findsOneWidget,
      );
      expect(find.text('Thảo luận chung'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testMobile(
    'realtime ignores unrelated events and does not repeat read acknowledgements in hidden chat',
    (tester) async {
      final api = RealtimeDemoApi()..preferences['autoTranslate'] = false;
      await openMobile(tester, api);
      await openDirectChat(tester);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      final reads = api.readCount;
      final history = api.historyCount;
      expect(reads, greaterThan(0));
      api.emit({'type': 'feed.notification.updated', 'conversationId': 0});
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(api.historyCount, history);
      api.emit({
        'type': 'conversation.read',
        'conversationId': 2,
        'readerId': 1,
      });
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(api.readCount, reads);
      tester.view.physicalSize = const Size(1000, 844);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-contacts')));
      await tester.pumpAndSettle();
      final hiddenHistory = api.historyCount;
      final message = api.message(
        999,
        2,
        2,
        'Linh Nguyễn',
        'Tin khi đang ở danh bạ',
      );
      api.messages[2]!.add(message);
      api.emit({'type': 'message', 'conversationId': 2, 'message': message});
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(api.historyCount, hiddenHistory);
      expect(api.readCount, reads);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await api.updates.close();
    },
  );

  testMobile('drafts stay isolated between direct chats and group channels', (
    tester,
  ) async {
    final api = DemoApi()..preferences['autoTranslate'] = false;
    await openMobile(tester, api);
    await openDirectChat(tester);
    Finder composer() => find.byType(TextField).last;
    String text() => tester.widget<TextField>(composer()).controller!.text;
    await tester.enterText(composer(), 'Nháp riêng Linh');
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(inboxRoom('Alex Chen'));
    await tester.pumpAndSettle();
    expect(text(), '');
    await tester.enterText(composer(), 'Nháp riêng Alex');
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thiết kế UI'));
    await tester.pumpAndSettle();
    expect(text(), '');
    await tester.enterText(composer(), 'Nháp kênh UI');
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thảo luận chung'));
    await tester.pumpAndSettle();
    expect(text(), '');
    await tester.enterText(composer(), 'Nháp kênh chung');
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thiết kế UI'));
    await tester.pumpAndSettle();
    expect(text(), 'Nháp kênh UI');
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thảo luận chung'));
    await tester.pumpAndSettle();
    expect(text(), 'Nháp kênh chung');
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testMobile(
    'ambiguous offline send retries with the same client ID without duplicating',
    (tester) async {
      final api = RetryDemoApi()..preferences['autoTranslate'] = false;
      await openMobile(tester, api);
      await openDirectChat(tester);
      final before = api.messages[2]!.length;
      await tester.enterText(
        find.byType(TextField).last,
        'Tin offline thử lại',
      );
      await tester.pump();
      await tester.tap(find.byTooltip('Gửi tin nhắn'));
      await tester.pumpAndSettle();
      // A lost response keeps the row pending until the outbox resends it.
      expect(find.text('Đang gửi'), findsOneWidget);
      expect(api.messages[2]!.length, before + 1);
      api.loseResponse = false;
      api.emit({'type': 'reconnect'});
      await tester.pump();
      for (
        var i = 0;
        i < 12 && find.text('Đang gửi').evaluate().isNotEmpty;
        i++
      ) {
        await tester.pump(const Duration(milliseconds: 250));
      }
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(find.text('Đang gửi'), findsNothing);
      expect(api.attempts.length, 2);
      expect(api.attempts.toSet().length, 1);
      expect(api.messages[2]!.length, before + 1);
      expect(find.text('Tin offline thử lại'), findsOneWidget);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await api.updates.close();
    },
  );

  testMobile('unread total covers chats outside the first conversation page', (
    tester,
  ) async {
    final api = DemoApi();
    for (var i = 10; i < 45; i++) {
      api.rooms.add({
        'id': i,
        'type': 'direct',
        'name': 'Old $i',
        'unreadCount': 3,
        'lastMessageAt': '2025-01-01T00:00:00Z',
      });
    }
    await openMobile(tester, api);
    // The active tab's badge rides on the droplet bubble, not the tab cell.
    expect(find.text('99+'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testMobile('loads older history beyond the initial 200 messages', (
    tester,
  ) async {
    final api = DemoApi()..preferences['autoTranslate'] = false;
    api.messages[2] = List.generate(
      240,
      (i) => api.message(i + 1000, 2, 2, 'Linh Nguyễn', 'Lịch sử $i'),
    );
    await openMobile(tester, api);
    await openDirectChat(tester);
    final list = find.byType(ListView).last;
    for (var i = 0; i < 35; i++) {
      if (api.messageSearchRequests.any(
        (path) => Uri.parse(path).queryParameters['before'] != null,
      )) {
        break;
      }
      await tester.drag(list, const Offset(0, 2200));
      await tester.pumpAndSettle();
    }
    expect(
      api.messageSearchRequests.any(
        (path) => Uri.parse(path).queryParameters['before'] == '1040',
      ),
      isTrue,
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testMobile('expanded inbox badges align at the row center and right edge', (
    tester,
  ) async {
    final api = DemoApi();
    api.rooms[0]['unreadCount'] = 7;
    api.rooms[1]['unreadCount'] = 125;
    api.rooms[2]['unreadCount'] = 0;
    api.rooms[2]['manualUnread'] = true;
    await openMobile(tester, api);
    for (final id in [1, 2, 3]) {
      final row = find.byKey(ValueKey('rail-room-$id'));
      final badge = find.byKey(ValueKey('rail-unread-$id'));
      expect(row, findsOneWidget);
      expect(badge, findsOneWidget);
      final rowRect = tester.getRect(row);
      final badgeRect = tester.getRect(badge);
      expect(badgeRect.center.dy, closeTo(rowRect.center.dy, 1));
      expect(rowRect.right - badgeRect.right, closeTo(10, 1));
      expect(badgeRect.left, greaterThan(rowRect.center.dx));
    }
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rail-unread-3')),
        matching: find.text('•'),
      ),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 200));
  });

  testMobile(
    'collapsed avatar rail keeps unread badges inside compact viewport',
    (tester) async {
      final api = DemoApi();
      api.rooms[1]['unreadCount'] = 125;
      api.rooms[2]['manualUnread'] = true;
      api.rooms[2]['unreadCount'] = 0;
      await openMobile(tester, api);
      await tester.tap(find.text('Sovo Design Team').first);
      await tester.pumpAndSettle();
      final rail = find.byKey(const ValueKey('mobile-avatar-viewport'));
      final seam =
          tester.getTopLeft(rail).dx +
          tester
              .widget<ClipRect>(rail)
              .clipper!
              .getClip(tester.getSize(rail))
              .width;
      for (final id in [2, 3]) {
        final badge = find.byKey(ValueKey('rail-unread-$id'));
        expect(badge, findsOneWidget);
        expect(tester.getRect(badge).right, lessThanOrEqualTo(seam));
        expect(
          tester.getRect(badge).left,
          greaterThanOrEqualTo(tester.getTopLeft(rail).dx),
        );
      }
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('rail-unread-2')),
          matching: find.text('99+'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('rail-unread-3')),
          matching: find.text('•'),
        ),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('rail-unread-1')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testMobile('mobile tabs initialize on first visit and retain their state', (
    tester,
  ) async {
    await openMobile(tester, DemoApi());
    expect(
      find.byKey(const ValueKey('contacts'), skipOffstage: false),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('feed'), skipOffstage: false),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('nav-contacts')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('contacts'), skipOffstage: false),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('feed'), skipOffstage: false),
      findsNothing,
    );

    await tester.tap(find.byKey(const ValueKey('nav-chat')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('contacts'), skipOffstage: false),
      findsOneWidget,
    );
  });

  testMobile('chat searches sender text without leaving the conversation', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    final openSearch = find.text('Tìm tin nhắn');
    await tester.ensureVisible(openSearch);
    await tester.tap(openSearch);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('conversation-message-search')),
      findsOneWidget,
    );
    final searchField = find.byKey(
      const ValueKey('conversation-message-search'),
    );
    expect(tester.getSize(searchField).height, greaterThanOrEqualTo(44));
    expect(
      tester
          .getSize(find.byKey(const ValueKey('conversation-search-date')))
          .height,
      greaterThanOrEqualTo(44),
    );
    expect(
      find.byKey(const ValueKey('conversation-search-sender')),
      findsOneWidget,
    );
    await tester.enterText(searchField, 'Mình vừa cập nhật');
    await tester.pumpAndSettle();
    expect(find.text('1 tin nhắn phù hợp'), findsOneWidget);
    expect(api.messageSearchRequests, isNotEmpty);
    final searchParameters = Uri.parse(
      api.messageSearchRequests.last,
    ).queryParameters;
    expect(searchParameters['search'], 'Mình vừa cập nhật');
    expect(searchParameters['limit'], '40');
    expect(searchParameters['channelId'], '0');
    expect(find.byKey(const ValueKey('bottom-navigation')), findsNothing);

    final closeSearch = find.descendant(
      of: find.byKey(const ValueKey('conversation-header')),
      matching: find.widgetWithIcon(IconButton, Icons.arrow_back_rounded),
    );
    await tester.tap(closeSearch);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('conversation-message-search')),
      findsNothing,
    );
  });

  testMobile('long press can pin and forward a direct message', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();

    final bubble = find.byKey(const ValueKey('chat-message-20'));
    final sheet = find.byKey(const ValueKey('message-actions-sheet'));
    Finder action(String label) =>
        find.descendant(of: sheet, matching: find.text(label));
    await tester.longPress(bubble);
    await tester.pumpAndSettle();
    expect(sheet, findsOneWidget);
    expect(action('Ghim / Bỏ ghim tin nhắn'), findsOneWidget);
    expect(action('Chuyển tiếp'), findsOneWidget);

    await tester.tap(action('Ghim / Bỏ ghim tin nhắn'));
    // DemoApi's pins read can outlast the sheet's closing animation.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    // Pins reload through DemoApi's simulated latency.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(api.pinnedMessageIds.contains(20), isTrue);
    expect(find.byKey(const ValueKey('pinned-message-20')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('conversation-pins-toggle')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('chat-pin-icon-20')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('pinned-message-20')));
    await tester.pumpAndSettle();
    expect(bubble.hitTestable(), findsOneWidget);

    await tester.longPress(bubble);
    await tester.pumpAndSettle();
    await tester.tap(action('Chuyển tiếp'));
    await tester.pumpAndSettle();
    expect(find.text('Tìm cá nhân hoặc nhóm'), findsOneWidget);
    await tester.tap(find.text('Alex Chen').last);
    await tester.pumpAndSettle();
    expect(api.messages[3]!.last['forwarded'], isTrue);
    expect(api.messages[3]!.last['text'], 'Mình vừa cập nhật bảng màu mới.');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

  testMobile(
    'PWA mobile keeps avatar rail and channel picker on one sliding seam',
    (tester) async {
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: false);
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      final api = DemoApi();
      // Keep rail motion enabled without unrelated repeating story ring ticks.
      api.stories.clear();
      await openMobile(tester, api);
      final rail = find.byKey(const ValueKey('mobile-avatar-viewport'));
      final channel = find.byKey(const ValueKey('mobile-channel-viewport'));
      double railVisibleWidth() => tester
          .widget<ClipRect>(rail)
          .clipper!
          .getClip(tester.getSize(rail))
          .width;
      double channelVisibleWidth() =>
          (tester.getSize(channel).width -
                  tester
                      .widget<Transform>(channel)
                      .transform
                      .getTranslation()
                      .x)
              .clamp(0.0, tester.getSize(channel).width)
              .toDouble();
      expect(railVisibleWidth(), closeTo(390, 1));
      final groupRow = find.byKey(const ValueKey('rail-room-1'));
      final expandedRowSize = tester.getSize(groupRow);
      final expandedRowElement = tester.element(groupRow);
      final directRow = find.byKey(const ValueKey('rail-room-2'));
      final directSize = tester.getSize(directRow);

      await tester.tap(find.text('Sovo Design Team').first);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mobile-avatar-rail')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('mobile-channel-picker')),
        findsOneWidget,
      );
      expect(railVisibleWidth(), closeTo(72, 1));
      expect(tester.getSize(channel).width, closeTo(318, 1));
      expect(tester.getSize(rail).width, closeTo(390, 1));
      expect(tester.getSize(groupRow), expandedRowSize);
      expect(tester.element(groupRow), same(expandedRowElement));
      expect(tester.getSize(directRow), directSize);

      expect(find.byKey(const ValueKey('topic-group-back')), findsOneWidget);
      await tester.tapAt(
        tester.getTopLeft(groupRow) + Offset(35, expandedRowSize.height / 2),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      final inFlightRail = railVisibleWidth();
      expect(inFlightRail, greaterThan(72));
      expect(inFlightRail, lessThan(390));
      expect(railVisibleWidth() + channelVisibleWidth(), closeTo(390, 1));
      expect(tester.getSize(groupRow), expandedRowSize);
      await tester.pumpAndSettle();
      expect(railVisibleWidth(), closeTo(390, 1));
      expect(find.byKey(const ValueKey('topic-group-back')), findsNothing);
      expect(find.byKey(const ValueKey('topic-group-menu')), findsNothing);
      expect(find.byKey(const ValueKey('mobile-header-slot')), findsOneWidget);
      expect(find.byKey(const ValueKey('header-search-open')), findsOneWidget);
      expect(find.byKey(const ValueKey('mobile-chat-menu')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('header-search-open')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('shell-global-search')),
        'Linh',
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rail-room-1')), findsNothing);
      expect(find.byKey(const ValueKey('mobile-channel-search')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('header-search-close')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('rail-room-1')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('mobile-channel-picker')),
        findsOneWidget,
      );

      await tester.tap(find.byKey(const ValueKey('mobile-chat-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Thu gọn cột avatar').last);
      await tester.pumpAndSettle();
      expect(railVisibleWidth(), closeTo(72, 1));
      expect(find.byKey(const ValueKey('topic-group-back')), findsOneWidget);
      expect(find.byKey(const ValueKey('header-search-open')), findsNothing);

      await tester.tap(find.text('Thảo luận chung'));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('bottom-navigation')), findsNothing);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      expect(railVisibleWidth(), closeTo(72, 1));
      expect(
        find.byKey(const ValueKey('mobile-channel-picker')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('bottom-navigation')), findsOneWidget);
    },
  );

  testMobile(
    'switching groups retracts the previous picker and reveals the next',
    (tester) async {
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: false);
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      final api = DemoApi()..stories.clear();
      api.rooms.add({...api.rooms.first, 'id': 4, 'name': 'Nhóm Kỹ thuật'});
      api.channels[4] = [
        {'id': 0, 'name': 'Thảo luận chung', 'description': 'Kênh chính'},
        {'id': 9, 'name': 'Kỹ thuật', 'description': 'Thảo luận kỹ thuật'},
      ];
      await openMobile(tester, api);
      await tester.tap(find.text('Sovo Design Team').first);
      await tester.pumpAndSettle();
      final rail = find.byKey(const ValueKey('mobile-avatar-viewport'));
      double seam() => tester
          .widget<ClipRect>(rail)
          .clipper!
          .getClip(tester.getSize(rail))
          .width;
      expect(seam(), closeTo(72, 1));
      final other = find.byKey(const ValueKey('rail-room-4'));
      await tester.tapAt(
        tester.getTopLeft(other) + Offset(35, tester.getSize(other).height / 2),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(seam(), greaterThan(72));
      expect(seam(), lessThan(390));
      await tester.pump(const Duration(milliseconds: 200));
      expect(seam(), greaterThan(350));
      await tester.pumpAndSettle();
      expect(seam(), closeTo(72, 1));
      expect(find.text('Kỹ thuật'), findsOneWidget);
      expect(find.text('Thiết kế UI'), findsNothing);
      // Direct users use the same outgoing slide before chat replaces the picker.
      final direct = find.byKey(const ValueKey('rail-room-2'));
      await tester.tapAt(
        tester.getTopLeft(direct) +
            Offset(35, tester.getSize(direct).height / 2),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 60));
      expect(seam(), greaterThan(72));
      expect(seam(), lessThan(390));
      expect(
        find.byKey(const ValueKey('mobile-channel-picker')),
        findsOneWidget,
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mobile-channel-picker')), findsNothing);
      expect(find.byKey(const ValueKey('chat-more-actions')), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testMobile('group channel keeps its own message content and navigation', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-channel-picker')), findsOneWidget);

    await tester.tap(find.text('Thiết kế UI'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('bottom-navigation')), findsNothing);
    await tester.enterText(find.byType(TextField).last, 'Tin nhắn của kênh UI');
    await tester.pump();
    await tester.tap(find.byTooltip('Gửi tin nhắn'));
    await tester.pumpAndSettle();

    expect(api.messages[1]!.last['channelId'], 5);
    expect(api.messages[1]!.last['text'], 'Tin nhắn của kênh UI');
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('mobile-channel-picker')), findsOneWidget);
    expect(find.byKey(const ValueKey('bottom-navigation')), findsOneWidget);
  });

  testMobile('group composer ports React mention suggestions to Dart', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thảo luận chung'));
    await tester.pumpAndSettle();

    final input = find.byType(TextField).last;
    await tester.enterText(input, 'Xin chào @hoang');
    await tester.pumpAndSettle();
    expect(find.text('Hoàng Nam'), findsWidgets);

    await tester.tap(find.text('Hoàng Nam').last);
    await tester.pumpAndSettle();
    final composer = tester.widget<TextField>(input);
    expect(composer.controller!.text, 'Xin chào @hoangnam ');

    await tester.tap(find.byTooltip('Gửi tin nhắn'));
    await tester.pumpAndSettle();
    expect(api.messages[1]!.last['text'], 'Xin chào @hoangnam');

    expect(find.text('@hoangnam'), findsWidgets);
    await tester.ensureVisible(find.text('@hoangnam').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('@hoangnam').last);
    await tester.pumpAndSettle();
    // The composer hint also reads "Nhắn tin", so look inside the profile.
    final hint = find.descendant(
      of: find.byKey(const ValueKey('conversation-composer')),
      matching: find.text('Nhắn tin'),
    );
    expect(hint, findsOneWidget);
    expect(find.text('Nhắn tin'), findsNWidgets(2));
  });

  testMobile('older groups remain reachable beyond the first PWA page', (
    tester,
  ) async {
    final api = DemoApi();
    for (var index = 0; index < 35; index++) {
      api.rooms.add({
        'id': 1000 + index,
        'type': 'direct',
        'name': 'Người dùng $index',
        'unreadCount': 0,
        'lastMessageAt': '2026-01-15T08:00:00+07:00',
      });
    }
    api.rooms.add({
      'id': 999,
      'type': 'group',
      'name': 'Nhóm thảo luận cũ',
      'memberCount': 4,
      'unreadCount': 0,
      'lastMessageAt': '2025-01-01T10:00:00+07:00',
    });
    api.messages[999] = [];
    await openMobile(tester, api);

    await tester.tap(find.byKey(const ValueKey('header-search-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shell-global-search')),
      'Nhóm thảo luận cũ',
    );
    await tester.pumpAndSettle();
    final oldGroup = find.byKey(const ValueKey('rail-room-999'));
    expect(oldGroup, findsOneWidget);
    await tester.tap(oldGroup);
    await tester.pumpAndSettle();
    expect(find.text('Nhóm thảo luận cũ'), findsWidgets);
    expect(find.text('Thảo luận chung'), findsNothing);
    expect(find.byKey(const ValueKey('mobile-channel-picker')), findsNothing);
  });

  testMobile('muting groups preserves @mention notifications like PWA', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.longPress(find.byKey(const ValueKey('rail-room-1')));
    await tester.pumpAndSettle();
    expect(find.text('Tắt thông báo hội thoại'), findsOneWidget);
    expect(find.text('Tắt theo thời hạn'), findsNothing);
    await tester.tap(find.text('Tắt thông báo hội thoại'));
    await tester.pumpAndSettle();
    expect(find.text('1 giờ'), findsOneWidget);
    expect(find.text('4 giờ'), findsOneWidget);
    expect(find.text('24 giờ'), findsOneWidget);
    expect(find.text('7 ngày'), findsOneWidget);
    expect(api.notificationSettings[1]?['messageNotifications'], isNot(false));
    await tester.tap(find.text('Vô thời hạn'));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
    expect(api.notificationSettings[1]?['messageNotifications'], false);
    expect(api.notificationSettings[1]?['mentionNotifications'], true);
    expect(api.rooms.first['muted'], true);

    await tester.longPress(find.byKey(const ValueKey('rail-room-1')));
    await tester.pumpAndSettle();
    expect(find.text('Bật thông báo hội thoại'), findsOneWidget);
  });

  testMobile('friends plus opens incoming friend invitations', (tester) async {
    final api = DemoApi();
    await openMobile(tester, api);
    // "Thêm bạn" is the wide web app bar action; on phones the contacts "+"
    // starts a chat and invitations are the "Lời mời" segment (next test).
    tester.view.physicalSize = const Size(1280, 900);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-contacts')));
    await tester.pumpAndSettle();
    // Phones open invitations from the "Lời mời" segment; the header's
    // person-plus action starts a chat instead.
    await tester.tap(find.byKey(const ValueKey('contacts-tab-2')));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('friend-invitation-screen')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('invitation-incoming')), findsOneWidget);
    expect(find.text('Chấp nhận'), findsWidgets);
  });

  testMobile(
    'friend invitations have incoming sent and QR subpages like PWA',
    (tester) async {
      final api = DemoApi();
      await openMobile(tester, api);
      await tester.tap(find.byKey(const ValueKey('nav-contacts')));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('contacts-tab-2')));
      await tester.tap(find.byKey(const ValueKey('contacts-tab-2')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('invitation-incoming')), findsOneWidget);
      expect(find.text('Chấp nhận'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('invitation-sent')));
      await tester.pumpAndSettle();
      expect(
        find.text('Những lời mời đang chờ người nhận phản hồi'),
        findsOneWidget,
      );
      await tester.ensureVisible(find.byKey(const ValueKey('invitation-qr')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('invitation-qr')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('invitations-scan-qr')), findsOneWidget);
    },
  );

  testMobile('profile subpage saves bio city and server privacy', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.byKey(const ValueKey('nav-profile')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('profile-settings-open')));
    await tester.pumpAndSettle();
    final privacy = find.byKey(const ValueKey('profile-settings-privacy'));
    await Scrollable.ensureVisible(tester.element(privacy), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(privacy.hitTestable());
    await tester.pumpAndSettle();
    final privacyToggle = find.byKey(
      const ValueKey('privacy-searchableByUsername'),
    );
    await Scrollable.ensureVisible(
      tester.element(privacyToggle),
      alignment: .5,
    );
    await tester.pumpAndSettle();
    expect(api.privacy['searchableByUsername'], true);
    await tester.tap(privacyToggle.hitTestable());
    await tester.pumpAndSettle();
    expect(api.privacy['searchableByUsername'], false);
    // Back from privacy returns to Settings, and back again to the overview.
    final back = find.byKey(const ValueKey('profile-back'));
    await tester.ensureVisible(back);
    await tester.pumpAndSettle();
    await tester.tap(back.hitTestable());
    await tester.pumpAndSettle();
    await tester.ensureVisible(back);
    await tester.tap(back.hitTestable());
    await tester.pumpAndSettle();
    final edit = find.byKey(const ValueKey('profile-edit-open'));
    await Scrollable.ensureVisible(tester.element(edit), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(edit.hitTestable());
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.byKey(const ValueKey('profile-bio')));
    await tester.enterText(
      find.byKey(const ValueKey('profile-bio')),
      'Flutter và PWA đồng bộ',
    );
    final city = find.byKey(const ValueKey('profile-city'));
    await Scrollable.ensureVisible(tester.element(city), alignment: .5);
    await tester.pumpAndSettle();
    await tester.enterText(city, 'Hà Nội');
    await tester.pumpAndSettle();
    final save = find.widgetWithText(FilledButton, 'Lưu hồ sơ');
    await Scrollable.ensureVisible(tester.element(save), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(save.hitTestable());
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.profile['bio'], 'Flutter và PWA đồng bộ');
    expect(api.profile['city'], 'Hà Nội');
  });

  testMobile('feed story opens fullscreen native viewer and returns to feed', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Linh Nguyễn').first);
    await tester.pumpAndSettle();
    // The viewer header shows the author's avatar and name, not a handle.
    expect(find.byKey(const ValueKey('story-author-profile')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('feed-story-viewer-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-composer-open')), findsOneWidget);
  });

  test('shared post URLs use canonical PWA detail route', () {
    final url = postShareUri(42);
    expect(
      url.toString(),
      'https://chat.codelocal.cloud/feed/posts/42?ref=share',
    );
    expect(postIdFromSharedUri(url), 42);
    expect(
      postIdFromSharedUri(
        Uri.parse('https://example.org/feed/posts/42?ref=share'),
      ),
      isNull,
    );
    expect(() => postShareUri(0), throwsArgumentError);
  });

  testMobile(
    'new main Feed post details retain actions and comment composer',
    (tester) async {
      final api = DemoApi();
      await openMobile(tester, api);
      await tester.tap(find.byKey(const ValueKey('nav-feed')));
      await tester.pumpAndSettle();
      // The Sovo redesign replaced the outline entry with the composer row.
      expect(find.byKey(const ValueKey('feed-composer-open')), findsOneWidget);
      final commentAction = find.byKey(const ValueKey('feed-post-comment-1'));
      await tester.scrollUntilVisible(
        commentAction,
        150,
        scrollable: find
            .descendant(
              of: find.byType(CustomScrollView).first,
              matching: find.byType(Scrollable),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: commentAction, matching: find.byType(AppIcon)),
        findsOneWidget,
      );
      await tester.tap(commentAction);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const PageStorageKey('post-detail-content')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('post-detail-like')), findsOneWidget);
      expect(find.byKey(const ValueKey('post-detail-share')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('post-detail-comment-input')),
        findsOneWidget,
      );

      final input = find.byKey(const ValueKey('post-detail-comment-input'));
      // The comment box is a plain Material field after the Sovo redesign.
      expect(tester.widget(input), isA<TextField>());
      await tester.enterText(input, 'Bình luận từ Flutter Dart');
      // The send button enables on the next frame.
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('post-detail-send-comment')));
      await tester.pumpAndSettle();
      expect(
        api.posts.first['comments'].last['content'],
        'Bình luận từ Flutter Dart',
      );

      await tester.tap(find.byKey(const ValueKey('post-comment-sort')));
      await tester.pumpAndSettle();
      expect(find.text('Cũ nhất').last, findsOneWidget);
      await tester.tap(find.text('Cũ nhất').last);
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('close-post-detail')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('feed-composer-open')), findsOneWidget);
    },
  );

  testMobile('post author opens visitor only after post detail closes', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();
    final card = find.byKey(ValueKey('feed-post-${api.posts.first['id']}'));
    final authorLine = find.descendant(
      of: card,
      matching: find.byType(FeedPostAuthorLine),
    );
    final time = tester.widget<FeedPostAuthorLine>(authorLine).time;
    final open = find.descendant(of: authorLine, matching: find.text(time));
    await Scrollable.ensureVisible(tester.element(open), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(open.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('post-detail-author')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const PageStorageKey('post-detail-content')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('visitor-profile-content')),
      findsOneWidget,
    );
    expect(find.text('Nhắn tin'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('feed-composer-open')), findsOneWidget);
  });

  testMobile('comment author opens visitor, then messages the right user', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();
    // Post actions are icon buttons; open the first post's comments.
    final comments = find.byKey(const ValueKey('feed-post-comment-1'));
    await tester.ensureVisible(comments);
    await tester.pumpAndSettle();
    await tester.tap(comments);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Alex Chen').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Alex Chen').last);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const PageStorageKey('post-detail-content')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('visitor-profile-content')),
      findsOneWidget,
    );
    expect(find.text('@alexchen'), findsOneWidget);
    await tester.tap(find.text('Nhắn tin'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('visitor-profile-content')), findsNothing);
    expect(find.text('Alex Chen'), findsWidgets);
    expect(find.byKey(const ValueKey('bottom-navigation')), findsNothing);
    // The demo message endpoint resolves on a 160ms timer. Let that request
    // finish before disposing the Chat widget or fake_async reports a leak.
    await tester.pump(const Duration(milliseconds: 250));
    await tester.pumpAndSettle();
  });

  testMobile('visitor timeline can open full native post details', (
    tester,
  ) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();
    final author = find.byKey(const ValueKey('feed-post-author-1'));
    await tester.ensureVisible(author);
    await tester.pumpAndSettle();
    await tester.tap(author);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('visitor-profile-content')),
      findsOneWidget,
    );
    final visitorPost = find.byKey(const ValueKey('visitor-post-1'));
    await tester.ensureVisible(visitorPost);
    await tester.pumpAndSettle();
    await tester.tap(visitorPost);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const PageStorageKey('post-detail-content')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('close-post-detail')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('visitor-profile-content')),
      findsOneWidget,
    );
  });

  testMobile('contacts includes usable call history', (tester) async {
    final api = DemoApi();
    await openMobile(tester, api);
    await tester.tap(find.byKey(const ValueKey('nav-contacts')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contacts-sections-menu')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contacts-section-3')));
    await tester.pumpAndSettle();
    expect(find.text('Cuộc gọi gần đây'), findsOneWidget);
    expect(find.text('Linh Nguyễn'), findsWidgets);
    await tester.tap(find.text('Linh Nguyễn').last);
    await tester.pumpAndSettle();
    expect(find.text('Thời lượng'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-audio')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-video')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-chat')), findsOneWidget);
  });
}

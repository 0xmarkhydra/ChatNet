import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/api.dart';
import 'package:soco/presentation/channel_list_presenter.dart';
import 'package:soco/presentation/conversation_avatar.dart';
import 'package:soco/widgets.dart';

Future<void> openChatParityDemo(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
}

class _FriendReadApi extends DemoApi {
  int friendReads = 0;
  int requestReads = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/friends') friendReads++;
    if (method == 'GET' && path == '/api/friends/requests') requestReads++;
    return super.request(method, path, body);
  }
}

class _SlowPreferencesApi extends DemoApi {
  final preferencesGate = Completer<void>();
  bool delayPreferences = false;
  int historyStarts = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (delayPreferences && method == 'GET' && path == '/api/preferences') {
      await preferencesGate.future;
    }
    if (delayPreferences &&
        method == 'GET' &&
        RegExp(r'/api/conversations/\d+/messages\?').hasMatch(path)) {
      historyStarts++;
    }
    return super.request(method, path, body);
  }
}

class _WarmHistoryApi extends DemoApi {
  final secondLoad = Completer<void>();
  int historyReads = 0;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/conversations/2/messages?')) {
      historyReads++;
      if (historyReads == 2) await secondLoad.future;
    }
    return super.request(method, path, body);
  }
}

class _DelayedSendApi extends DemoApi {
  final firstAck = Completer<void>();
  final sent = <Json>[];
  bool reject = false;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/conversations/2/messages') {
      sent.add({...body!});
      if (sent.length == 1) await firstAck.future;
      if (reject) throw const ApiError('rejected', 403);
      final result = await super.request(method, path, body);
      if (result is Map) result['readByUserIds'] = [1];
      return result;
    }
    return super.request(method, path, body);
  }
}

class _ChannelRenameRecordingApi extends DemoApi {
  final channelPatches = <Json>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'PATCH' &&
        path.startsWith('/api/conversations/') &&
        path.contains('/channels/')) {
      channelPatches.add({
        'path': path,
        'body': {...?body},
      });
    }
    return super.request(method, path, body);
  }
}

class _ConversationSettingsRecordingApi extends DemoApi {
  final requests = <Json>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/conversations/2/notification-settings' ||
        path == '/api/conversations/2/pin') {
      requests.add({'method': method, 'path': path, 'body': body});
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final shouldSave in [true, false]) {
    testWidgets(
      'compact channel rename sends a PATCH only on save: $shouldSave',
      (tester) async {
        final api = _ChannelRenameRecordingApi();
        addTearDown(api.dispose);
        final channel = api.channels[1]!.singleWhere((item) => item['id'] == 5);
        channel['description'] = 'Nội dung mô tả giữ nguyên';
        await openChatParityDemo(tester, api);
        await tester.tap(find.text('Sovo Design Team').first);
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('mobile-channel-5')));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        final panel = find.byKey(const ValueKey('chat-info-panel'));
        final rename = find.descendant(
          of: panel,
          matching: find.text('Đổi tên kênh'),
        );
        await tester.scrollUntilVisible(
          rename,
          160,
          scrollable: find
              .descendant(of: panel, matching: find.byType(Scrollable))
              .first,
        );
        await Scrollable.ensureVisible(tester.element(rename), alignment: .5);
        await tester.pumpAndSettle();
        await tester.tap(rename.hitTestable());
        await tester.pumpAndSettle();
        final dialog = find.byType(AlertDialog);
        final input = find.descendant(
          of: dialog,
          matching: find.byType(TextField),
        );
        await tester.enterText(input, '  Thiết kế ứng dụng  ');
        await tester.tap(
          find.descendant(
            of: dialog,
            matching: find.text(shouldSave ? 'Lưu' : 'Hủy'),
          ),
        );
        await tester.pumpAndSettle();
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        if (shouldSave) {
          expect(api.channelPatches, [
            {
              'path': '/api/conversations/1/channels/5',
              'body': {
                'name': 'Thiết kế ứng dụng',
                'description': 'Nội dung mô tả giữ nguyên',
              },
            },
          ]);
          expect(
            api.channels[1]!.singleWhere((item) => item['id'] == 5)['name'],
            'Thiết kế ứng dụng',
          );
        } else {
          expect(api.channelPatches, isEmpty);
          expect(
            api.channels[1]!.singleWhere((item) => item['id'] == 5)['name'],
            'Thiết kế UI',
          );
        }
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('direct chat toggles notifications with one PUT per action', (
    tester,
  ) async {
    final api = _ConversationSettingsRecordingApi();
    addTearDown(api.dispose);
    final room = api.rooms.singleWhere((room) => room['id'] == 2);
    room['muted'] = false;
    await openChatParityDemo(tester, api);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    for (final enabled in [false, true]) {
      await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('chat-info-panel'));
      final action = find.descendant(
        of: panel,
        matching: find.text(
          enabled ? 'Bật thông báo hội thoại' : 'Tắt thông báo hội thoại',
        ),
      );
      await tester.scrollUntilVisible(
        action,
        160,
        scrollable: find
            .descendant(of: panel, matching: find.byType(Scrollable))
            .first,
      );
      await Scrollable.ensureVisible(tester.element(action), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(action.hitTestable());
      await tester.pumpAndSettle();
      expect(room['muted'], !enabled);
      expect(api.requests, [
        for (final state in [false, if (enabled) true])
          {
            'method': 'PUT',
            'path': '/api/conversations/2/notification-settings',
            'body': {
              'messageNotifications': state,
              'mentionNotifications': state,
            },
          },
      ]);
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('pin and unpin direct chat persist after reloading inbox', (
    tester,
  ) async {
    final api = _ConversationSettingsRecordingApi();
    addTearDown(api.dispose);
    final room = api.rooms.singleWhere((room) => room['id'] == 2);
    room.remove('pinnedAt');
    await openChatParityDemo(tester, api);
    final row = find.byKey(const ValueKey('rail-room-2'));
    for (final pin in [true, false]) {
      await tester.longPress(row.hitTestable());
      await tester.pumpAndSettle();
      await tester.tap(find.text(pin ? 'Ghim hội thoại' : 'Bỏ ghim hội thoại'));
      await tester.pumpAndSettle();
      expect(room['pinnedAt'] != null, pin);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await openChatParityDemo(tester, api);
      await tester.longPress(row.hitTestable());
      await tester.pumpAndSettle();
      expect(
        find.text(pin ? 'Bỏ ghim hội thoại' : 'Ghim hội thoại'),
        findsOneWidget,
      );
      await tester.tap(find.text('Mở cuộc trò chuyện'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
    }
    expect(api.requests, [
      {'method': 'PUT', 'path': '/api/conversations/2/pin', 'body': null},
      {'method': 'DELETE', 'path': '/api/conversations/2/pin', 'body': null},
    ]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('reopening a direct chat reuses the friend snapshot', (
    tester,
  ) async {
    final api = _FriendReadApi();
    api.preferences['autoTranslate'] = false;
    // Keep unrelated unread-count refreshes out of the cache assertion.
    for (final room in api.rooms) {
      room['unreadCount'] = 0;
    }
    await openChatParityDemo(tester, api);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    final friendReads = api.friendReads;
    final requestReads = api.requestReads;
    expect(friendReads, greaterThan(0));
    expect(requestReads, greaterThan(0));
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    // Await the reopened room's deferred demo pin read before asserting.
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(api.friendReads, friendReads);
    expect(api.requestReads, requestReads);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'outbox renders optimistic bubbles and reconciles without duplicates',
    (tester) async {
      final api = _DelayedSendApi();
      api.preferences['autoTranslate'] = false;
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('composer-message-input'));
      final send = find.byKey(const ValueKey('composer-primary-action'));
      await tester.enterText(input, 'Optimistic one');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(api.sent.length, 1);
      final client = api.sent.first['clientId'];
      final delivery = find.byKey(ValueKey('chat-delivery-$client'));
      expect(
        find.byKey(ValueKey('chat-message-outbox-$client')),
        findsOneWidget,
      );
      expect(tester.widget<Text>(delivery).data, 'Đang gửi');
      expect(find.byKey(const ValueKey('chat-delivery-retry')), findsNothing);
      await tester.enterText(input, 'Optimistic two');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();
      expect(tester.widget<TextField>(input).controller!.text, isEmpty);
      expect(find.text('Optimistic two'), findsOneWidget);
      expect(api.sent.length, 1);
      api.firstAck.complete();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(api.sent.length, 2);
      expect(api.sent.map((row) => row['clientId']).toSet().length, 2);
      expect(find.text('Optimistic one'), findsOneWidget);
      expect(find.text('Optimistic two'), findsOneWidget);
      expect(find.byKey(ValueKey('chat-message-outbox-$client')), findsNothing);
      final second = find.byKey(
        ValueKey('chat-delivery-${api.sent.last['clientId']}'),
      );
      expect(tester.widget<Text>(second).data, 'Đã gửi');
      expect(find.text('Đang gửi'), findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
  testWidgets(
    'failed outgoing bubble retains text and retries original clientId',
    (tester) async {
      final api = _DelayedSendApi()..reject = true;
      api.firstAck.complete();
      api.preferences['autoTranslate'] = false;
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
      await tester.pumpAndSettle();
      final input = find.byKey(const ValueKey('composer-message-input'));
      await tester.enterText(input, 'Retry this');
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('composer-primary-action')));
      await tester.pumpAndSettle();
      final client = api.sent.first['clientId'];
      final bubble = find.byKey(ValueKey('chat-message-outbox-$client'));
      expect(
        find.descendant(of: bubble, matching: find.text('Không gửi được')),
        findsOneWidget,
      );
      api.reject = false;
      final retry = find.descendant(
        of: bubble,
        matching: find.byKey(const ValueKey('chat-delivery-retry')),
      );
      expect(tester.getSize(retry).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(retry).height, greaterThanOrEqualTo(44));
      expect(
        find.descendant(of: retry, matching: find.text('Thử lại')),
        findsOneWidget,
      );
      await tester.tap(retry);
      await tester.pumpAndSettle();
      expect(api.sent.map((row) => row['clientId']).toList(), [client, client]);
      expect(find.text('Retry this'), findsOneWidget);
      expect(bubble, findsNothing);
      await tester.pump(const Duration(milliseconds: 500));
      await tester.pumpAndSettle();
      expect(
        tester.widget<Text>(find.byKey(ValueKey('chat-delivery-$client'))).data,
        'Đã gửi',
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  for (final width in [320.0, 390.0]) {
    testWidgets('compact Chat Back has a 44px touch target at $width', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pumpAndSettle();
      final direct = find.byKey(const ValueKey('rail-room-2')).hitTestable();
      expect(direct, findsOneWidget);
      await tester.tap(direct);
      await tester.pumpAndSettle();

      final header = find.byKey(const ValueKey('conversation-header'));
      final back = find.descendant(
        of: header,
        matching: find.byTooltip('Quay lại'),
      );
      expect(back.hitTestable(), findsOneWidget);
      final bounds = tester.getRect(back);
      expect(bounds.width, greaterThanOrEqualTo(44));
      expect(bounds.height, greaterThanOrEqualTo(44));
      // Tap outside the 38px painted circle, inside the accessible target.
      await tester.tapAt(bounds.center.translate(-20, 0));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-more-actions')), findsNothing);
      expect(direct, findsOneWidget);
    });
  }

  testWidgets('chat keeps a distinct composer and identity opens information', (
    tester,
  ) async {
    final api = DemoApi();
    api.preferences['autoTranslate'] = false;
    api.rooms.firstWhere((room) => room['id'] == 2)['wallpaper'] = 'sand';
    await openChatParityDemo(tester, api);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('conversation-header'));
    final composer = find.byKey(const ValueKey('conversation-composer'));
    expect(tester.widget<Container>(header).decoration, isNull);
    final wallpaper = tester
        .widget<ColoredBox>(
          find.ancestor(of: header, matching: find.byType(ColoredBox)).first,
        )
        .color;
    expect(wallpaper, const Color(0xFFF7ECDA));
    final decoration =
        tester.widget<Container>(composer).decoration as BoxDecoration;
    expect(
      decoration.color,
      Theme.of(tester.element(composer)).colorScheme.surface,
    );
    expect(decoration.color, isNot(wallpaper));
    expect(decoration.border, isNotNull);
    final input = tester.widget<TextField>(
      find.byKey(const ValueKey('composer-message-input')),
    );
    expect(input.decoration!.fillColor, isNot(wallpaper));

    final back = find.byTooltip('Quay lại').hitTestable();
    expect(tester.getSize(back).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(back).height, greaterThanOrEqualTo(44));
    final identity = find.byKey(const ValueKey('chat-more-actions'));
    final avatar = find.descendant(
      of: identity,
      matching: find.byType(ConversationAvatarView),
    );
    expect(avatar, findsOneWidget);
    expect(tester.getRect(back).overlaps(tester.getRect(avatar)), isFalse);
    final name = find
        .descendant(of: identity, matching: find.text('Linh Nguyễn'))
        .hitTestable();
    expect(tester.widget<InkWell>(identity).onTap, isNotNull);
    expect(find.byKey(const ValueKey('composer-plus-action')), findsOneWidget);
    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-info-panel')), findsOneWidget);
    expect(tester.takeException(), isNull);

    // Unmount before letting outstanding DemoApi requests finish.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('channel photo editor removes only the selected channel avatar', (
    tester,
  ) async {
    final api = DemoApi();
    api.rooms.first['avatarUrl'] = 'https://example.invalid/group.png';
    api.channels[1]!.last['avatarUrl'] = 'https://example.invalid/channel.png';
    api.preferences['autoTranslate'] = false;
    await openChatParityDemo(tester, api);
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-channel-5')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Đổi ảnh kênh'));
    await tester.pumpAndSettle();
    expect(find.text('Đổi ảnh kênh'), findsOneWidget);
    await tester.tap(find.text('Gỡ ảnh'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu ảnh'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.channels[1]!.last['avatarUrl'], '');
    expect(api.rooms.first['avatarUrl'], 'https://example.invalid/group.png');
    expect(find.text('Đổi ảnh kênh'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets(
    'recent conversation remains visible during history revalidation',
    (tester) async {
      final api = _WarmHistoryApi();
      api.preferences['autoTranslate'] = false;
      api.rooms.firstWhere((room) => room['id'] == 2)['unreadCount'] = 0;
      for (final message in api.messages[2]!) {
        message.remove('firstUnreadMessageId');
      }
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
      await tester.pumpAndSettle();
      final latestMessage = api.messages[2]!.last['text'].toString();
      expect(find.text(latestMessage), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 220));
      expect(api.historyReads, 2);
      expect(find.text(latestMessage), findsOneWidget);
      api.secondLoad.complete();
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('conversation history starts before slow preferences finish', (
    tester,
  ) async {
    final api = _SlowPreferencesApi();
    api.preferences['autoTranslate'] = false;
    await openChatParityDemo(tester, api);
    api.delayPreferences = true;
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.historyStarts, greaterThan(0));
    api.preferencesGate.complete();
    await tester.pumpAndSettle();
    expect(find.byTooltip('Gửi Like'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  test(
    'PWA channel search includes topic and latest message, not name alone',
    () {
      final entries = channelPreviews([
        {
          'id': 0,
          'name': 'Server general',
          'lastMessage': 'should not duplicate',
        },
        {
          'id': 5,
          'name': 'Thiết kế UI',
          'description': 'Bản vẽ giao diện',
          'lastMessage': 'Đã sửa màu nền',
          'lastMessageAt': '2026-11-17T10:05:00+07:00',
          'unreadCount': 102,
          'muted': true,
        },
      ]);
      expect(entries.length, 2);
      expect(entries.first.id, 0);
      expect(entries.first.lastMessage, 'should not duplicate');
      expect(entries.last.name, 'Thiết kế UI');
      expect(entries.last.unreadCount, 102);
      expect(entries.last.muted, isTrue);
      expect(
        channelPreviews([
          {
            'id': 5,
            'name': 'Thiết kế UI',
            'description': 'Bản vẽ giao diện',
            'lastMessage': 'Đã sửa màu nền',
          },
        ], query: 'bản vẽ').single.id,
        5,
      );
      expect(
        channelPreviews([
          {
            'id': 5,
            'name': 'Thiết kế UI',
            'description': 'Bản vẽ giao diện',
            'lastMessage': 'Đã sửa màu nền',
          },
        ], query: 'MÀU NỀN').single.id,
        5,
      );
      expect(channelPreviews([], query: 'không có'), isEmpty);
      expect(entries.last.initials, 'BD');
      expect(
        channelPreviewTime('2026-11-17T10:05:00', now: DateTime(2026, 11, 18)),
        'Th 3',
      );
      expect(channelPreviewTime('not a timestamp'), '');
    },
  );

  testWidgets('inbox uses compact avatar rows and group participant cluster', (
    tester,
  ) async {
    final api = DemoApi();
    api.rooms.first['avatarMembers'] = ['linhnguyen', 'alexchen', 'hoangnam'];
    await openChatParityDemo(tester, api);
    final groupRow = find.byKey(const ValueKey('rail-room-1'));
    expect(groupRow, findsOneWidget);
    // Topic-enabled rows use the reviewed FigCraft height with a topic line.
    expect(tester.getSize(groupRow).height, closeTo(73, 1));
    final cluster = find.descendant(
      of: groupRow,
      matching: find.byType(ConversationAvatarView),
    );
    expect(cluster, findsOneWidget);
    expect(
      find.descendant(of: cluster, matching: find.byType(UserAvatar)),
      findsNWidgets(3),
    );
    expect(find.text('Sovo Design Team'), findsOneWidget);
    // Allow pending demo requests to finish independently of dock animations.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'direct chat shows sender avatar at end of each received cluster',
    (tester) async {
      final api = DemoApi();
      api.preferences['autoTranslate'] = false;
      api.rooms.firstWhere((room) => room['id'] == 2)['otherUsername'] =
          'linhnguyen';
      final now = DateTime.now().toUtc();
      api.messages[2] = [
        api.message(20, 2, 2, 'Linh Nguyễn', 'First')
          ..['createdAt'] = now
              .subtract(const Duration(minutes: 3))
              .toIso8601String(),
        api.message(21, 2, 2, 'Linh Nguyễn', 'Second')
          ..['createdAt'] = now
              .subtract(const Duration(minutes: 2))
              .toIso8601String(),
        api.message(22, 2, 1, 'Minh Anh', 'Own')
          ..['createdAt'] = now
              .subtract(const Duration(minutes: 1))
              .toIso8601String(),
        api.message(23, 2, 2, 'Linh Nguyễn', 'Third')
          ..['createdAt'] = now.toIso8601String(),
      ];
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pumpAndSettle();
      Finder bubble(int id) => find.byKey(ValueKey('chat-message-$id'));
      Finder avatar(int id) =>
          find.descendant(of: bubble(id), matching: find.byType(UserAvatar));
      expect(avatar(20), findsNothing);
      expect(avatar(21), findsOneWidget);
      expect(avatar(22), findsNothing);
      expect(avatar(23), findsOneWidget);
      final timeLabel = RegExp(r'\b\d{1,2}:\d{2}\b');
      for (final id in [20, 21, 22, 23]) {
        expect(
          find.descendant(
            of: bubble(id),
            matching: find.textContaining(timeLabel),
          ),
          findsNothing,
        );
      }
      expect(
        find.descendant(of: bubble(22), matching: find.text('Đã xem')),
        findsOneWidget,
      );
      final portrait = tester.widget<UserAvatar>(avatar(23));
      expect(portrait.circular, isTrue);
      expect(portrait.size, 28);
      expect(
        portrait.username,
        api.rooms.firstWhere((room) => room['id'] == 2)['otherUsername'],
      );
      expect(
        tester.getTopLeft(find.text('First')).dx,
        tester.getTopLeft(find.text('Second')).dx,
      );
      expect(
        tester.getTopRight(avatar(23)).dx,
        lessThan(tester.getTopLeft(find.text('Third')).dx),
      );
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('group messages show sender portrait, own messages do not', (
    tester,
  ) async {
    await openChatParityDemo(tester, DemoApi());
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thảo luận chung'));
    await tester.pumpAndSettle();

    final received = find.byKey(const ValueKey('chat-message-10'));
    final own = find.byKey(const ValueKey('chat-message-12'));
    expect(received, findsOneWidget);
    expect(own, findsOneWidget);
    expect(
      find.descendant(of: received, matching: find.byType(UserAvatar)),
      findsOneWidget,
    );
    expect(
      find.descendant(of: own, matching: find.byType(UserAvatar)),
      findsNothing,
    );
    // The visible timeline can render before its read acknowledgement and channel refresh finish.
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
  });

  testWidgets(
    'topic picker has its own header, owner action and back navigation',
    (tester) async {
      await openChatParityDemo(tester, DemoApi());
      await tester.tap(find.byKey(const ValueKey('rail-room-1')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('topic-group-back')), findsOneWidget);
      expect(find.byKey(const ValueKey('topic-group-menu')), findsOneWidget);
      expect(find.byKey(const ValueKey('channel-search-open')), findsOneWidget);
      expect(find.byKey(const ValueKey('topic-create-action')), findsOneWidget);
      expect(find.byKey(const ValueKey('shell-global-search')), findsNothing);
      expect(find.byKey(const ValueKey('bottom-navigation')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('topic-group-back')));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('mobile-channel-picker')), findsNothing);
      expect(find.byKey(const ValueKey('shell-global-search')), findsNothing);
      expect(find.byKey(const ValueKey('header-search-open')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('direct conversation opens information panel, not group menu', (
    tester,
  ) async {
    await openChatParityDemo(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-more-actions')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Thông tin hội thoại'), findsOneWidget);
    expect(find.text('File phương tiện'), findsOneWidget);
    final panel = find.byKey(const ValueKey('chat-info-panel'));
    final scrollable = find
        .descendant(of: panel, matching: find.byType(Scrollable))
        .first;
    await tester.scrollUntilVisible(
      find.text('Tắt thông báo hội thoại'),
      200,
      scrollable: scrollable,
    );
    final notice = find.text('Tắt thông báo hội thoại');
    await Scrollable.ensureVisible(tester.element(notice), alignment: .5);
    await tester.pumpAndSettle();
    expect(notice.hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Xóa lịch sử trò chuyện'),
      200,
      scrollable: scrollable,
    );
    final clear = find.text('Xóa lịch sử trò chuyện');
    await Scrollable.ensureVisible(tester.element(clear), alignment: .5);
    await tester.pumpAndSettle();
    expect(clear.hitTestable(), findsOneWidget);
    final position = tester.state<ScrollableState>(scrollable).position;
    position.jumpTo(position.minScrollExtent);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-info-close')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-info-close')), findsNothing);
  });

  testWidgets('main group shows group actions in information panel', (
    tester,
  ) async {
    await openChatParityDemo(tester, DemoApi());
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thảo luận chung'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('chat-open-channel-picker')),
      findsNothing,
    );
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.text('Thông tin nhóm'), findsOneWidget);
    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey('chat-info-panel')),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final label in [
      'Thành viên và quản lý nhóm',
      'Tạo kênh',
      'Tắt thông báo nhóm',
    ]) {
      await tester.scrollUntilVisible(
        find.text(label),
        160,
        scrollable: scrollable,
      );
      await Scrollable.ensureVisible(
        tester.element(find.text(label)),
        alignment: 0.5,
      );
      await tester.pumpAndSettle();
      expect(find.text(label).hitTestable(), findsOneWidget);
    }
  });

  testWidgets('inbox pen opens chat choices directly, folders stay in menu', (
    tester,
  ) async {
    await openChatParityDemo(tester, DemoApi());
    final pen = find.byKey(const ValueKey('quick-create'));
    expect(tester.widget<IconButton>(pen).tooltip, 'Nhắn tin');
    await tester.tap(pen);
    await tester.pumpAndSettle();
    expect(find.text('Chat riêng'), findsOneWidget);
    expect(find.text('Tạo nhóm'), findsOneWidget);
    expect(find.text('Tạo thư mục'), findsNothing);
    Navigator.of(tester.element(find.text('Chat riêng'))).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('mobile-chat-menu')));
    await tester.pumpAndSettle();
    expect(find.text('Tạo thư mục'), findsOneWidget);
    expect(find.text('Quản lý thư mục'), findsOneWidget);
    expect(find.text('Tạo mới'), findsNothing);
  });

  testWidgets(
    'compact composer keeps draft, Like and Send stable with keyboard open',
    (tester) async {
      final api = DemoApi();
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
      await tester.pumpAndSettle();
      final action = find.byKey(const ValueKey('composer-primary-action'));
      final input = find.byKey(const ValueKey('composer-message-input'));
      final media = find.byKey(const ValueKey('composer-quick-media'));
      final voice = find.byKey(const ValueKey('composer-voice-action'));
      final emoji = find.byKey(const ValueKey('composer-emoji-action'));
      expect(media, findsNothing);
      expect(voice, findsNothing);
      expect(emoji, findsNothing);
      expect(find.byTooltip('Gửi Like'), findsOneWidget);
      final idleWidth = tester.getSize(input).width;
      final initialSize = tester.getSize(action);
      final initialX = tester.getTopLeft(action).dx;
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(tester.getSize(input).width, idleWidth);
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      expect(media, findsNothing);
      expect(voice, findsNothing);
      expect(tester.getSize(input).width, idleWidth);
      expect(emoji, findsNothing);
      await tester.enterText(input, 'Bản nháp');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Gửi tin nhắn'), findsOneWidget);
      expect(tester.getSize(action), initialSize);
      expect(tester.getTopLeft(action).dx, initialX);
      final toggle = find.byKey(const ValueKey('composer-plus-action'));
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.text('Ghi âm').hitTestable(), findsOneWidget);
      expect(tester.getSize(input).width, idleWidth);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(tester.widget<TextField>(input).controller?.text, 'Bản nháp');
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('composer-menu-panel')), findsNothing);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.getSize(input).width, idleWidth);
      expect(tester.widget<TextField>(input).controller?.text, 'Bản nháp');
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('Bản nháp'), findsOneWidget);
      expect(tester.widget<TextField>(input).controller?.text, isEmpty);
      tester.widget<TextField>(input).focusNode!.unfocus();
      await tester.pumpAndSettle();
      expect(tester.getSize(input).width, idleWidth);
      await tester.tap(action);
      await tester.pumpAndSettle();
      expect(find.text('👍'), findsOneWidget);
      // Complete the demo refresh scheduled by the successful Like send.
      for (var step = 0; step < 3; step++) {
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    },
  );

  testWidgets('plus menu opens existing emoji picker', (tester) async {
    await openChatParityDemo(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('composer-message-input'));
    await tester.tap(find.byKey(const ValueKey('composer-plus-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Emoji'));
    await tester.pumpAndSettle();
    expect(find.text('Sticker'), findsOneWidget);
    expect(find.text('GIF'), findsOneWidget);
    expect(find.text('Tệp tin'), findsNothing);
    await tester.tap(find.text('😀').last);
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(input).controller?.text, contains('😀'));
    expect(tester.takeException(), isNull);
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('compact tools at $width with large text and keyboard', (
      tester,
    ) async {
      await openChatParityDemo(tester, DemoApi());
      await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
      await tester.pumpAndSettle();
      tester.view.physicalSize = Size(width, 844);
      tester.platformDispatcher.textScaleFactorTestValue = 1.5;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final input = find.byKey(const ValueKey('composer-message-input'));
      await tester.enterText(input, 'Nháp');
      tester.view.viewInsets = const FakeViewPadding(bottom: 280);
      await tester.pumpAndSettle();
      expect(tester.getSize(input).width, greaterThan(width - 140));
      expect(find.byKey(const ValueKey('composer-file-action')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('composer-plus-action')));
      await tester.pumpAndSettle();
      for (final label in [
        'Ảnh / video',
        'Tệp',
        'Ghi âm',
        'Emoji',
        'Tin nhắn nhanh',
      ]) {
        final tool = find.text(label);
        await tester.ensureVisible(tool);
        await tester.pumpAndSettle();
        expect(tool.hitTestable(), findsOneWidget);
      }
      expect(tester.widget<TextField>(input).controller?.text, 'Nháp');
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'channel picker shows topic, preview, unread, and searches both',
    (tester) async {
      final api = DemoApi();
      api.channels[1]![0].addAll({
        'lastMessage': 'Thông báo chung',
        'lastMessageSender': 'Linh Nguyễn',
        'lastMessageSenderId': 2,
        'unreadCount': 3,
      });
      api.channels[1]![1].addAll({
        'description': 'Bản vẽ giao diện',
        'lastMessage': 'Đã sửa màu nền',
        'lastMessageSender': 'Minh Anh',
        'lastMessageSenderId': 1,
        'unreadCount': 104,
        'muted': true,
      });
      await openChatParityDemo(tester, api);
      await tester.tap(find.text('Sovo Design Team').first);
      await tester.pumpAndSettle();

      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('topic-preview-5')))
            .textSpan!
            .toPlainText(),
        'Bạn: Đã sửa màu nền',
      );
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('topic-preview-0')))
            .textSpan!
            .toPlainText(),
        'Linh Nguyễn: Thông báo chung',
      );
      expect(find.text('104'), findsOneWidget);
      expect(find.byKey(const ValueKey('mobile-channel-5')), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('channel-search-open')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('mobile-channel-search')),
        'màu nền',
      );
      await tester.pumpAndSettle();
      expect(find.text('Thiết kế UI'), findsOneWidget);
      expect(find.text('Thảo luận chung'), findsNothing);

      await tester.enterText(
        find.byKey(const ValueKey('mobile-channel-search')),
        'không tồn tại',
      );
      await tester.pumpAndSettle();
      expect(find.text('Không tìm thấy topic phù hợp.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('channel-search-close')));
      await tester.pumpAndSettle();
      expect(find.text('Thảo luận chung'), findsOneWidget);

      await tester.tap(find.byKey(const ValueKey('mobile-channel-5')));
      await tester.pumpAndSettle();
      expect(find.text('Thiết kế UI'), findsWidgets);
      expect(find.text('Bản vẽ giao diện'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('chat-open-channel-picker')),
        findsNothing,
      );
      await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(find.text('Thông tin kênh'), findsOneWidget);
      expect(find.text('Quản lý kênh'), findsOneWidget);
      expect(find.text('Đổi tên kênh'), findsOneWidget);
      expect(find.text('File phương tiện'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('chat-info-close')));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('mobile-channel-picker')),
        findsOneWidget,
      );
    },
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/sovo_colors.dart';
import 'package:soco/demo.dart';
import 'package:soco/api.dart';
import 'package:soco/presentation/channel_list_presenter.dart';
import 'package:soco/presentation/conversation_avatar.dart';
import 'package:soco/widgets.dart';

import 'support/shell_navigation.dart';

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
    // The shell's notification badge also polls friend requests on its own
    // schedule; only count the reads the conversation screen (and its
    // part files) makes.
    if (method == 'GET' &&
        path == '/api/friends/requests' &&
        StackTrace.current.toString().contains('chat_screen')) {
      requestReads++;
    }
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
  int? failRead;
  int historyReads = 0;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/conversations/2/messages?')) {
      historyReads++;
      if (historyReads == 2) await secondLoad.future;
      if (historyReads == failRead) throw const ApiError('offline', 503);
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

void main() {
  Future<void> openHistory(WidgetTester tester, _WarmHistoryApi api) async {
    await openChatParityDemo(tester, api);
    await tester.tap(find.byKey(const ValueKey('nav-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();
  }

  const retryKey = ValueKey('chat-history-retry');

  testWidgets('failed history retries once and keeps the draft', (
    tester,
  ) async {
    final api = _WarmHistoryApi()..failRead = 1;
    api.preferences['autoTranslate'] = false;
    await openHistory(tester, api);
    expect(find.text('Bắt đầu trò chuyện'), findsNothing);
    expect(find.text('Không tải được tin nhắn'), findsOneWidget);
    final input = find.byKey(const ValueKey('composer-message-input'));
    await tester.enterText(input, 'Draft');
    final retry = find.byKey(retryKey);
    await tester.tap(retry);
    await tester.tap(retry);
    await tester.pump();
    expect(api.historyReads, 2);
    expect(retry, findsNothing);
    expect(find.text('Bắt đầu trò chuyện'), findsNothing);
    api.secondLoad.complete();
    await tester.pumpAndSettle();
    expect(find.text(api.messages[2]!.last['text'].toString()), findsOneWidget);
    expect(tester.widget<TextField>(input).controller!.text, 'Draft');
    expect(retry, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('successful empty history invites the first message', (
    tester,
  ) async {
    final api = _WarmHistoryApi();
    api.preferences['autoTranslate'] = false;
    api.messages[2]!.clear();
    await openHistory(tester, api);
    expect(api.historyReads, 1);
    expect(find.text('Bắt đầu trò chuyện'), findsOneWidget);
    expect(find.byKey(retryKey), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('failed revalidation keeps cached messages visible', (
    tester,
  ) async {
    final api = _WarmHistoryApi()..failRead = 2;
    api.preferences['autoTranslate'] = false;
    api.rooms.firstWhere((room) => room['id'] == 2)['unreadCount'] = 0;
    for (final message in api.messages[2]!) {
      message.remove('firstUnreadMessageId');
    }
    await openHistory(tester, api);
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    api.secondLoad.complete();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();
    expect(api.historyReads, 2);
    expect(find.text(api.messages[2]!.last['text'].toString()), findsOneWidget);
    expect(find.byKey(retryKey), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

  testWidgets('reopening a direct chat reuses the friend snapshot', (
    tester,
  ) async {
    final api = _FriendReadApi();
    api.preferences['autoTranslate'] = false;
    await openChatParityDemo(tester, api);
    await tester.tap(inboxRoom('Linh Nguyễn'));
    await tester.pumpAndSettle();
    final friendReads = api.friendReads;
    final requestReads = api.requestReads;
    expect(friendReads, greaterThan(0));
    expect(requestReads, greaterThan(0));
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    await tester.tap(inboxRoom('Linh Nguyễn'));
    await tester.pumpAndSettle();
    expect(api.friendReads, friendReads);
    expect(api.requestReads, requestReads);
    expect(tester.takeException(), isNull);
    // Let the demo API's delayed pin refresh finish before teardown.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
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

  testWidgets(
    'outbox renders optimistic bubbles and reconciles without duplicates',
    (tester) async {
      final api = _DelayedSendApi();
      api.preferences['autoTranslate'] = false;
      api.stories.clear();
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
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
      api.stories.clear();
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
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

  testWidgets(
    'conversation chrome shares wallpaper and identity opens settings',
    (tester) async {
      final api = DemoApi();
      api.preferences['autoTranslate'] = false;
      api.rooms.firstWhere((room) => room['id'] == 2)['wallpaper'] = 'sand';
      await openChatParityDemo(tester, api);
      await tester.tap(inboxRoom('Linh Nguyễn'));
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('conversation-header'));
      final composer = find.byKey(const ValueKey('conversation-composer'));
      expect(tester.widget<Container>(header).decoration, isNull);
      Color background(Finder finder) => tester
          .widget<ColoredBox>(
            find.ancestor(of: finder, matching: find.byType(ColoredBox)).first,
          )
          .color;
      expect(background(header), const Color(0xFFF7ECDA));
      // The FigCraft composer sits on its own light bar above the wallpaper.
      final bar =
          tester.widget<Container>(composer).decoration as BoxDecoration;
      expect(bar.color, Colors.white);
      expect(bar.color, isNot(background(header)));
      final back = find.byTooltip('Quay lại');
      expect(
        tester.getTopLeft(back).dx - tester.getTopLeft(header).dx,
        lessThanOrEqualTo(4),
      );
      // The back button keeps the 44 px touch target (38 px painted circle).
      expect(tester.getSize(back).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(back).height, greaterThanOrEqualTo(44));
      final identity = find.byKey(const ValueKey('chat-more-actions'));
      final avatar = find.descendant(
        of: identity,
        matching: find.byType(ConversationAvatarView),
      );
      // 44px back target, then the avatar right after it.
      expect(
        tester.getTopLeft(avatar).dx - tester.getTopLeft(header).dx,
        lessThanOrEqualTo(50),
      );
      expect(
        tester.getTopLeft(avatar).dx,
        greaterThanOrEqualTo(tester.getTopRight(back).dx),
      );
      expect(tester.widget(identity), isA<InkWell>());
      expect(
        find.descendant(of: identity, matching: find.text('Linh Nguyễn')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('composer-plus-action')),
        findsOneWidget,
      );
      await tester.tap(
        find.descendant(of: identity, matching: find.text('Linh Nguyễn')),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-info-panel')), findsOneWidget);
      expect(tester.takeException(), isNull);
      // The info panel loads shared media through the delayed demo API.
      await tester.pump(const Duration(seconds: 1));
    },
  );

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
      await tester.tap(inboxRoom('Linh Nguyễn'));
      await tester.pumpAndSettle();
      final latestMessage = api.messages[2]!.last['text'].toString();
      expect(find.text(latestMessage), findsOneWidget);
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      await tester.tap(inboxRoom('Linh Nguyễn'));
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
    await tester.tap(inboxRoom('Linh Nguyễn'));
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
    // FigCraft CH-01a reserves 73 logical pixels for a room with topics.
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
    await tester.tap(inboxRoom('Linh Nguyễn'));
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
    // ensureVisible jumps without a frame; lay out before hit testing.
    await tester.pump();
    expect(find.text('Tắt thông báo hội thoại').hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Xóa lịch sử trò chuyện'),
      200,
      scrollable: scrollable,
    );
    // ensureVisible jumps without a frame; lay out before hit testing.
    await tester.pump();
    expect(find.text('Xóa lịch sử trò chuyện').hitTestable(), findsOneWidget);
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
    'composer expands with keyboard or draft and retains the send slot',
    (tester) async {
      final api = DemoApi();
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pumpAndSettle();
      final action = find.byKey(const ValueKey('composer-primary-action'));
      final input = find.byKey(const ValueKey('composer-message-input'));
      final media = find.byKey(const ValueKey('composer-quick-media'));
      final voice = find.byKey(const ValueKey('composer-voice-action'));
      final emoji = find.byKey(const ValueKey('composer-emoji-action'));
      expect(media, findsOneWidget);
      expect(voice, findsOneWidget);
      expect(emoji, findsOneWidget);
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
      expect(tester.getSize(input).width, greaterThan(idleWidth + 60));
      expect(emoji, findsOneWidget);
      await tester.enterText(input, 'Bản nháp');
      await tester.pumpAndSettle();
      expect(find.byTooltip('Gửi tin nhắn'), findsOneWidget);
      expect(tester.getSize(action), initialSize);
      expect(tester.getTopLeft(action).dx, initialX);
      final toggle = find.byKey(const ValueKey('composer-plus-action'));
      expect(find.byTooltip('Hiện công cụ'), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(media, findsOneWidget);
      expect(voice, findsOneWidget);
      expect(tester.getSize(input).width, idleWidth);
      expect(tester.widget<TextField>(input).focusNode!.hasFocus, isTrue);
      expect(tester.widget<TextField>(input).controller?.text, 'Bản nháp');
      expect(find.byTooltip('Thêm ảnh, file, emoji'), findsOneWidget);
      await tester.tap(input);
      await tester.pumpAndSettle();
      expect(media, findsNothing);
      expect(voice, findsNothing);
      expect(find.byTooltip('Hiện công cụ'), findsOneWidget);
      tester.view.resetViewInsets();
      await tester.pumpAndSettle();
      expect(tester.getSize(input).width, greaterThan(idleWidth + 60));
      expect(media, findsNothing);
      expect(voice, findsNothing);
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
      expect(tester.takeException(), isNull);
      // Let the demo API's delayed background refresh finish before teardown.
      await tester.pump(const Duration(seconds: 1));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    },
  );

  testWidgets('plus menu opens existing emoji picker', (tester) async {
    await openChatParityDemo(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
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
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('composer exposes PWA separate file, media and emoji actions', (
    tester,
  ) async {
    final api = DemoApi();
    await openChatParityDemo(tester, api);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('composer-quick-media')), findsOneWidget);
    expect(find.byKey(const ValueKey('composer-file-action')), findsOneWidget);
    await tester.tap(find.byTooltip('Thêm ảnh, file, emoji'));
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('composer-menu-panel'));
    for (final label in ['Tin nhắn nhanh', 'Tệp', 'Ảnh / video', 'Emoji']) {
      expect(
        find.descendant(of: menu, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('compact tools at $width with large text and keyboard', (
      tester,
    ) async {
      await openChatParityDemo(tester, DemoApi());
      await tester.tap(inboxRoom('Linh Nguyễn'));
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
      final plus = find.byKey(const ValueKey('composer-plus-action'));
      // While typing, the FigCraft composer first reveals its tools, then
      // the same button opens the full menu.
      expect(find.byTooltip('Hiện công cụ'), findsOneWidget);
      await tester.tap(plus);
      await tester.pumpAndSettle();
      await tester.tap(plus);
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

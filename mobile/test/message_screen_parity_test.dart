import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/api.dart';
import 'package:soco/presentation/channel_list_presenter.dart';
import 'package:soco/presentation/conversation_avatar.dart';
import 'package:soco/widgets.dart';
import 'support/light_theme.dart';

Future<void> openChatParityDemo(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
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

  testWidgets(
    'chat keeps the wallpaper below the scene and identity opens information',
    (tester) async {
      useLightTheme();
      final api = DemoApi();
      api.preferences['autoTranslate'] = false;
      api.rooms.firstWhere((room) => room['id'] == 2)['wallpaper'] = 'sand';
      await openChatParityDemo(tester, api);
      await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
      await tester.pumpAndSettle();
      final header = find.byKey(const ValueKey('conversation-header'));
      final composer = find.byKey(const ValueKey('conversation-composer'));
      final wallpaper = tester
          .widget<ColoredBox>(
            find.ancestor(of: header, matching: find.byType(ColoredBox)).first,
          )
          .color;
      expect(wallpaper, const Color(0xFFF7ECDA));
      final decoration =
          tester.widget<Container>(composer).decoration as BoxDecoration;
      expect(decoration.color, Colors.white);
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
      expect(
        find.byKey(const ValueKey('composer-voice-action')),
        findsOneWidget,
      );
      await tester.tap(name);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-info-panel')), findsOneWidget);
      expect(tester.takeException(), isNull);

      // Unmount before letting outstanding DemoApi requests finish.
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 350));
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
    expect(find.byKey(const ValueKey('composer-voice-action')), findsOneWidget);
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

  testWidgets('direct chat keeps the portrait in the header only', (
    tester,
  ) async {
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
    expect(avatar(21), findsNothing);
    expect(avatar(22), findsNothing);
    expect(avatar(23), findsNothing);
    final timeLabel = RegExp(r'\b\d{1,2}:\d{2}\b');
    // Only the last bubble of a cluster shows its time.
    for (final id in [21, 22, 23]) {
      expect(find.byKey(ValueKey('chat-sent-at-$id')), findsOneWidget);
    }
    for (final id in [20]) {
      expect(
        find.descendant(
          of: bubble(id),
          matching: find.textContaining(timeLabel),
        ),
        findsNothing,
      );
    }
    expect(find.byKey(const ValueKey('chat-seen-22')), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('First')).dx,
      tester.getTopLeft(find.text('Second')).dx,
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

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
    final notification = find.text('Tắt thông báo hội thoại');
    await Scrollable.ensureVisible(tester.element(notification), alignment: .5);
    await tester.pumpAndSettle();
    expect(notification.hitTestable(), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Xóa lịch sử trò chuyện'),
      200,
      scrollable: scrollable,
    );
    final clearHistory = find.text('Xóa lịch sử trò chuyện');
    await Scrollable.ensureVisible(tester.element(clearHistory), alignment: .5);
    await tester.pumpAndSettle();
    expect(clearHistory.hitTestable(), findsOneWidget);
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
    expect(find.text('Cài đặt nhóm'), findsOneWidget);
    final scrollable = find
        .descendant(
          of: find.byKey(const ValueKey('chat-info-panel')),
          matching: find.byType(Scrollable),
        )
        .first;
    for (final label in [
      'Xem thành viên',
      'Chủ đề thảo luận',
      'Thông báo và âm thanh',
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

    Future<void> choose(String key) async {
      if (find.byKey(const ValueKey('chat-info-panel')).evaluate().isEmpty) {
        await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
      }
      final row = find.byKey(ValueKey(key));
      final list = tester.state<ScrollableState>(scrollable).position;
      list.jumpTo(0);
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(row, 160, scrollable: scrollable);
      await Scrollable.ensureVisible(tester.element(row), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(row);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    }

    await choose('group-settings-leave');
    expect(find.byKey(const ValueKey('group-confirm-sheet')), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-more-actions')), findsOneWidget);

    await choose('group-settings-topics');
    expect(find.byKey(const ValueKey('mobile-channel-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('topic-create-action')), findsOneWidget);
    final topic = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith(
            'mobile-channel-',
          ) &&
          widget.key != const ValueKey('mobile-channel-0') &&
          widget.key != const ValueKey('mobile-channel-picker'),
    );
    await tester.tap(topic.first);
    await tester.pump(const Duration(seconds: 1));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('topic-create-action')), findsNothing);
    expect(find.byKey(const ValueKey('chat-more-actions')), findsOneWidget);
  });

  testWidgets('composer swaps voice for send while there is a draft', (
    tester,
  ) async {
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
    expect(action, findsNothing);
    final idleWidth = tester.getSize(input).width;
    final slot = tester.getRect(voice);
    await tester.tap(input);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    await tester.pumpAndSettle();
    expect(tester.getSize(input).width, idleWidth);
    await tester.enterText(input, 'Bản nháp');
    await tester.pumpAndSettle();
    expect(find.byTooltip('Gửi tin nhắn'), findsOneWidget);
    expect(tester.getSize(action), slot.size);
    expect(tester.getTopLeft(action).dx, slot.left);
    expect(media, findsNothing);
    expect(voice, findsNothing);
    expect(emoji, findsOneWidget);
    tester.view.resetViewInsets();
    await tester.pumpAndSettle();
    await tester.tap(action);
    await tester.pumpAndSettle();
    expect(find.text('Bản nháp'), findsOneWidget);
    expect(tester.widget<TextField>(input).controller?.text, isEmpty);
    expect(voice, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('composer-plus-action')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('composer-menu-like')));
    await tester.pumpAndSettle();
    expect(find.text('👍'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

  testWidgets('emoji button inside composer opens existing emoji picker', (
    tester,
  ) async {
    await openChatParityDemo(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();
    final input = find.byKey(const ValueKey('composer-message-input'));
    final emoji = find.byKey(const ValueKey('composer-emoji-action'));
    expect(find.descendant(of: input, matching: emoji), findsOneWidget);
    await tester.tap(emoji);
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

  testWidgets('compact emoji tabs stay visible with larger text', (
    tester,
  ) async {
    await openChatParityDemo(tester, DemoApi());
    tester.view.physicalSize = const Size(320, 844);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(
      find.byKey(const ValueKey('composer-emoji-action')).hitTestable(),
    );
    await tester.pumpAndSettle();

    final sheet = find.byType(BottomSheet);
    expect(sheet, findsOneWidget);
    final sheetBounds = tester.getRect(sheet);
    final tabs = <Rect>[];
    for (final label in ['Emoji', 'Sticker', 'GIF']) {
      final tab = find.descendant(
        of: sheet,
        matching: find.widgetWithText(ChoiceChip, label),
      );
      expect(tab.hitTestable(), findsOneWidget);
      expect(tester.widget<ChoiceChip>(tab).selected, label == 'Emoji');
      final bounds = tester.getRect(tab);
      expect(bounds.left, greaterThanOrEqualTo(sheetBounds.left));
      expect(bounds.right, lessThanOrEqualTo(sheetBounds.right));
      expect(tabs.any((other) => other.overlaps(bounds)), isFalse);
      tabs.add(bounds);
    }
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 350));
  });

  testWidgets('composer exposes PWA separate file, media and emoji actions', (
    tester,
  ) async {
    final api = DemoApi();
    await openChatParityDemo(tester, api);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('composer-quick-media')), findsOneWidget);
    expect(find.byKey(const ValueKey('composer-file-action')), findsNothing);
    await tester.tap(find.byTooltip('Tùy chọn khác'));
    await tester.pumpAndSettle();
    final menu = find.byKey(const ValueKey('composer-menu-panel'));
    for (final label in ['Tin nhanh', 'Tệp', 'Ảnh', 'Emoji', 'Gửi Like']) {
      expect(
        find.descendant(of: menu, matching: find.text(label)),
        findsOneWidget,
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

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

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/models/navigation_models.dart';
import 'package:soco/presentation/conversation_list_presenter.dart';
import 'package:soco/presentation/mobile_channel_picker.dart';

import 'message_screen_parity_test.dart' show openChatParityDemo;

class _InboxApi extends DemoApi {
  final updates = StreamController<void>.broadcast();
  final reads = <String>[];
  bool fail = false;
  bool empty = false;
  Completer<void>? gate;
  String name = 'Original room';

  @override
  Stream<void> events() => updates.stream;

  void update() {
    lastRealtimeEvent = {'type': 'conversation.updated', 'conversationId': 901};
    updates.add(null);
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' &&
        const {
          '/api/friends/requests',
          '/api/conversations?unread=true',
          '/api/feed/mentions',
        }.contains(path)) {
      return <Json>[];
    }
    if (method == 'GET' && path.startsWith('/api/conversations?type=group')) {
      return <Json>[];
    }
    if (method == 'GET' && path == '/api/conversations?limit=25') {
      reads.add(path);
      if (gate != null) await gate!.future;
      if (fail) throw const ApiError('Synthetic inbox failure', 503);
      if (empty) return <Json>[];
      return [
        {
          'id': 901,
          'type': 'group',
          'name': name,
          'memberCount': 4,
          'unreadCount': 0,
          'lastMessage': 'Fixture message',
          'lastMessageAt': '2026-11-25T10:00:00Z',
          'createdAt': '2026-11-25T10:00:00Z',
        },
      ];
    }
    return super.request(method, path, body);
  }
}

class _ChatChangesApi extends DemoApi {
  final updates = StreamController<void>.broadcast();
  int channelReads = 0;

  @override
  Stream<void> events() => updates.stream;

  void updateChannels() {
    lastRealtimeEvent = {'type': 'conversation.updated', 'conversationId': 1};
    updates.add(null);
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/conversations/1/channels') {
      channelReads++;
    }
    if (method == 'DELETE' && path == '/api/conversations/2/history') {
      return {'clearedThroughMessageId': 101, 'historyHidden': true};
    }
    return super.request(method, path, body);
  }
}

class _InboxPaginationApi extends DemoApi {
  final pageRequests = <String>[];
  final nextPage = Completer<List<Json>>();

  Json room(int index) => {
    'id': 100 + index,
    'type': 'group',
    'name': 'Room $index',
    'memberCount': 3,
    'unreadCount': 0,
    'lastMessage': 'Message $index',
    'lastMessageAt': DateTime.utc(
      2026,
      11,
      25,
      10,
      59 - index,
    ).toIso8601String(),
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/conversations?limit=25') {
      return List.generate(25, room);
    }
    if (method == 'GET' &&
        path.startsWith('/api/conversations?limit=25&offset=')) {
      pageRequests.add(path);
      return nextPage.future;
    }
    return super.request(method, path, body);
  }
}

Future<void> _refresh(WidgetTester tester, _InboxApi api) async {
  api.update();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

void main() {
  test('inbox sorts pins first and filters unread and group rooms by name', () {
    final rooms = <Json>[
      {
        'id': 1,
        'name': 'Direct',
        'type': 'direct',
        'lastMessageAt': '2026-01-03',
      },
      {
        'id': 2,
        'name': 'Group',
        'type': 'group',
        'manualUnread': true,
        'lastMessageAt': '2026-01-02',
      },
      {
        'id': 3,
        'name': 'Pinned group',
        'type': 'group',
        'pinnedAt': '2026-01-01',
        'unreadCount': 2,
        'lastMessageAt': '2026-01-01',
      },
    ]..sort(compareConversationRows);
    expect(rooms.map((room) => room['id']), [3, 1, 2]);
    expect(
      filterConversations(
        rooms,
        filter: ChatListFilter.unread,
      ).map((room) => room['id']),
      [3, 2],
    );
    expect(
      filterConversations(
        rooms,
        query: ' GROUP ',
        filter: ChatListFilter.groups,
      ).map((room) => room['id']),
      [3, 2],
    );
    expect(filterConversations(rooms, query: 'message'), isEmpty);
  });

  testWidgets('inbox pagination skips overlap and stops after a short page', (
    tester,
  ) async {
    final api = _InboxPaginationApi();
    await openChatParityDemo(tester, api);
    final rail = find.byKey(const ValueKey('mobile-avatar-rail'));
    expect(rail, findsOneWidget);
    for (var i = 0; i < 12 && api.pageRequests.isEmpty; i++) {
      await tester.drag(rail, const Offset(0, -900));
      await tester.pump(const Duration(milliseconds: 250));
    }
    expect(api.pageRequests, ['/api/conversations?limit=25&offset=25']);
    await tester.drag(rail, const Offset(0, 300));
    await tester.pump(const Duration(milliseconds: 250));
    await tester.drag(rail, const Offset(0, -900));
    await tester.pump(const Duration(milliseconds: 250));
    expect(api.pageRequests, hasLength(1));

    api.nextPage.complete([api.room(24), api.room(25), api.room(26)]);
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('rail-room-124')),
      400,
      scrollable: find.descendant(of: rail, matching: find.byType(Scrollable)),
    );
    expect(find.byKey(const ValueKey('rail-room-124')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.byKey(const ValueKey('rail-room-126')),
      400,
      scrollable: find.descendant(of: rail, matching: find.byType(Scrollable)),
    );
    expect(find.byKey(const ValueKey('rail-room-125')), findsOneWidget);
    expect(find.byKey(const ValueKey('rail-room-126')), findsOneWidget);
    await tester.drag(rail, const Offset(0, -900));
    await tester.pumpAndSettle();
    expect(api.pageRequests, hasLength(1));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    api.dispose();
  });

  testWidgets('channel list refreshes on conversation update', (tester) async {
    final api = _ChatChangesApi();
    await openChatParityDemo(tester, api);
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    final channel = api.channels[1]!.singleWhere((item) => item['id'] == 5);
    channel['name'] = 'Kênh vừa đổi';
    final reads = api.channelReads;
    api.updateChannels();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    expect(api.channelReads, greaterThan(reads));
    final picker = tester.widget<MobileChannelPicker>(
      find.byType(MobileChannelPicker),
    );
    expect(
      picker.channels.single['name'],
      'Kênh vừa đổi',
      reason: 'reads=$reads/${api.channelReads}',
    );
    await tester.pumpWidget(const SizedBox.shrink());
    await api.updates.close();
    api.dispose();
  });

  testWidgets('clearing history keeps messages newer than server cutoff', (
    tester,
  ) async {
    final api = _ChatChangesApi();
    api.preferences['autoTranslate'] = false;
    api.messages[2] = [
      api.message(101, 2, 2, 'Linh Nguyễn', 'Tin trước mốc'),
      api.message(102, 2, 2, 'Linh Nguyễn', 'Tin sau mốc'),
    ];
    await openChatParityDemo(tester, api);
    await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Tin sau mốc'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    final panel = find.byKey(const ValueKey('chat-info-panel'));
    final clear = find.text('Xóa lịch sử trò chuyện');
    await tester.scrollUntilVisible(
      clear,
      200,
      scrollable: find
          .descendant(of: panel, matching: find.byType(Scrollable))
          .first,
    );
    await Scrollable.ensureVisible(tester.element(clear), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(clear.hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xóa lịch sử'));
    await tester.pumpAndSettle();
    expect(find.text('Tin trước mốc'), findsNothing);
    expect(find.text('Tin sau mốc'), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await api.updates.close();
    api.dispose();
  });

  testWidgets('initial inbox loading, failure and empty retry', (tester) async {
    final api = _InboxApi()
      ..gate = Completer<void>()
      ..fail = true;
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));
    expect(api.reads, hasLength(1));
    expect(find.text('Không tải được hội thoại'), findsNothing);
    expect(find.text('Không có hội thoại'), findsNothing);

    api.gate!.complete();
    api.gate = null;
    await tester.pumpAndSettle();
    expect(find.text('Không tải được hội thoại'), findsOneWidget);
    expect(find.text('Thử lại'), findsOneWidget);

    api
      ..fail = false
      ..empty = true;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(api.reads, hasLength(2));
    expect(find.text('Không có hội thoại'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await api.updates.close();
  });

  testWidgets('conversation updates refresh the visible inbox', (tester) async {
    final api = _InboxApi();
    await openChatParityDemo(tester, api);
    expect(find.text('Original room'), findsOneWidget);
    expect(api.reads, hasLength(1));

    api.name = 'Updated room';
    await _refresh(tester, api);
    expect(api.reads, hasLength(2));
    expect(find.text('Updated room'), findsOneWidget);
    expect(find.text('Original room'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await api.updates.close();
  });

  testWidgets('failed refresh retains the last confirmed inbox', (
    tester,
  ) async {
    final api = _InboxApi();
    await openChatParityDemo(tester, api);
    expect(find.text('Original room'), findsOneWidget);

    api.fail = true;
    await _refresh(tester, api);
    expect(api.reads, hasLength(2));
    expect(find.text('Original room'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await api.updates.close();
  });
}

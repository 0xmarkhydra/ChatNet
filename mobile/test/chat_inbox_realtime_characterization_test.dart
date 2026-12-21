import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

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

Future<void> _refresh(WidgetTester tester, _InboxApi api) async {
  api.update();
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pumpAndSettle();
}

void main() {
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

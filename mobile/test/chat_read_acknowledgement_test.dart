import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

import 'support/shell_navigation.dart';

/// SOCCO-135: opening a chat acknowledges what was read, once per newest
/// message, and the unread badge only clears after the server confirms.
class _ReadApi extends DemoApi {
  _ReadApi({this.failReads = false});
  bool failReads;
  final reads = <String>[];
  final readBodies = <Json?>[];
  final updates = StreamController<void>.broadcast();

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
      reads.add(path);
      readBodies.add(body);
      if (failReads) throw const ApiError('Mất kết nối');
    }
    return super.request(method, path, body);
  }
}

Future<void> _open(WidgetTester tester, _ReadApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.preferences['autoTranslate'] = false;
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester, _ReadApi api) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  await api.updates.close();
}

int _unread(_ReadApi api, int id) =>
    (api.rooms.firstWhere((room) => room['id'] == id)['unreadCount'] as num)
        .toInt();

void main() {
  testWidgets('opening a direct chat acknowledges it once', (tester) async {
    final api = _ReadApi();
    await _open(tester, api);
    expect(_unread(api, 2), 2);
    final badge = find.descendant(
      of: find.byKey(const ValueKey('rail-room-2')),
      matching: find.text('2'),
    );
    expect(badge, findsWidgets);

    await tester.tap(inboxRoom('Linh Nguyễn'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(api.reads, ['/api/conversations/2/read']);
    expect(api.readBodies.single, isEmpty);

    // Staying in the chat with nothing new sends no second acknowledgement.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(api.reads, hasLength(1));
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    expect(badge, findsNothing);
    await _close(tester, api);
  });

  testWidgets('a new message in the open chat is acknowledged again', (
    tester,
  ) async {
    final api = _ReadApi();
    await _open(tester, api);
    await tester.tap(inboxRoom('Linh Nguyễn'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final before = api.reads.length;

    final message = api.message(901, 2, 2, 'Linh Nguyễn', 'Tin mới nhất');
    api.messages[2]!.add(message);
    api.emit({'type': 'message', 'conversationId': 2, 'message': message});
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();

    expect(find.text('Tin mới nhất'), findsOneWidget);
    expect(api.reads.length, before + 1);
    expect(api.reads.last, '/api/conversations/2/read');
    await _close(tester, api);
  });

  testWidgets('a failed acknowledgement keeps the unread state', (
    tester,
  ) async {
    final api = _ReadApi(failReads: true);
    await _open(tester, api);
    await tester.tap(inboxRoom('Linh Nguyễn'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    expect(api.reads, isNotEmpty);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byTooltip('Quay lại'));
    await tester.pumpAndSettle();
    // The badge stays until a later acknowledgement succeeds.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('rail-room-2')),
        matching: find.text('2'),
      ),
      findsWidgets,
    );
    await _close(tester, api);
  });

  testWidgets('a group channel uses channel-read with its channel id', (
    tester,
  ) async {
    final api = _ReadApi();
    api.rooms[0]['unreadCount'] = 3;
    await _open(tester, api);
    await tester.tap(inboxRoom('Sovo Design Team'));
    await tester.pumpAndSettle();
    // A group with topics opens its channel picker first.
    expect(find.byKey(const ValueKey('mobile-channel-picker')), findsOneWidget);
    expect(api.reads, isEmpty);
    await tester.tap(find.text('Thảo luận chung'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();

    final index = api.reads.indexOf('/api/conversations/1/channel-read');
    expect(index, isNonNegative, reason: '${api.reads}');
    expect(api.readBodies[index], containsPair('channelId', isA<int>()));
    await _close(tester, api);
  });
}

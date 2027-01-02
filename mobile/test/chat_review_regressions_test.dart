import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/features/chat/presentation/widgets/seen_avatars.dart';
import 'package:soco/data/chat_local_state.dart';
import 'package:soco/features/chat/presentation/widgets/swipe_to_reply.dart';

import 'support/chat_gesture_harness.dart';

class _LateMemberApi extends RecordingApi {
  int memberLoads = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final result = await super.request(method, path, body);
    if (method == 'GET' && path == '/api/conversations/1/members') {
      memberLoads++;
      if (memberLoads == 1) {
        return (result as List)
            .where((item) => item['id'] != 3 && item['id'] != 4)
            .toList();
      }
    }
    return result;
  }
}

class _DuplicateMemberApi extends RecordingApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final result = await super.request(method, path, body);
    if (method == 'GET' && path == '/api/conversations/1/members') {
      final members = (result as List).cast<Json>();
      final reader = members.firstWhere((item) => item['id'] == 3);
      return [
        ...members.where((item) => item['id'] != 3),
        {...reader, 'displayName': 'First reader', 'username': 'firstreader'},
        {...reader, 'displayName': 'Later reader', 'username': 'laterreader'},
      ];
    }
    return result;
  }
}

void main() {
  testWidgets('duplicate member IDs preserve the first reader profile', (
    tester,
  ) async {
    final api = _DuplicateMemberApi();
    api.rooms.firstWhere((item) => item['id'] == 1)['hasTopics'] = false;
    api.channels[1]!.removeWhere((channel) => channel['id'] != 0);
    api.messages[1] = [
      row(api, 302, 1, DateTime(2026, 1, 12, 9), room: 1, readBy: [3]),
    ];
    await openChat(tester, api, room: 1);
    final avatars = tester.widget<SeenAvatars>(
      find.byKey(const ValueKey('chat-seen-302')),
    );
    expect(avatars.readers, [(name: 'First reader', username: 'firstreader')]);
    await closeChat(tester);
  });

  testWidgets('typing captures the current draft before leaving chat', (
    tester,
  ) async {
    final api = RecordingApi();
    addTearDown(api.dispose);
    await openChat(tester, api);
    final input = find.byKey(const ValueKey('composer-message-input'));
    await tester.enterText(input, 'Xin chào bạn');
    await tester.pump();
    expect(ChatLocalState.shared(api).drafts['2:0']?['text'], 'Xin chào bạn');
    await closeChat(tester);
  });
  testWidgets('a reader who joined after member load gets an avatar', (
    tester,
  ) async {
    final api = _LateMemberApi();
    api.rooms.firstWhere((item) => item['id'] == 1)['hasTopics'] = false;
    api.channels[1]!.removeWhere((channel) => channel['id'] != 0);
    api.messages[1] = [
      row(api, 301, 1, DateTime(2026, 1, 12, 9), room: 1, readBy: [3]),
    ];
    await openChat(tester, api, room: 1);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-seen-301')), findsOneWidget);
    expect(api.memberLoads, 2);
    await closeChat(tester);
  });

  testWidgets('unknown readers share one member refresh', (tester) async {
    final api = _LateMemberApi();
    api.rooms.firstWhere((item) => item['id'] == 1)['hasTopics'] = false;
    api.channels[1]!.removeWhere((channel) => channel['id'] != 0);
    api.messages[1] = [
      row(api, 301, 1, DateTime(2026, 1, 12, 9), room: 1, readBy: [3, 4]),
    ];
    await openChat(tester, api, room: 1);
    await tester.pumpAndSettle();
    expect(api.memberLoads, 2);
    await closeChat(tester);
  });

  testWidgets('search results keep text status instead of seen avatars', (
    tester,
  ) async {
    final api = RecordingApi();
    final start = DateTime(2026, 1, 12, 9);
    api.messages[2] = [
      row(api, 201, 1, start, readBy: [2]),
      row(api, 202, 1, start.add(const Duration(minutes: 10)), readBy: [2]),
    ];
    await openChat(tester, api);
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Tìm tin nhắn'));
    await tester.tap(find.text('Tìm tin nhắn'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('conversation-message-search')),
      'Tin 201',
    );
    await tester.pumpAndSettle();
    expect(message(201), findsOneWidget);
    expect(message(202), findsNothing);
    expect(find.byKey(const ValueKey('chat-seen-201')), findsNothing);
    expect(find.text('Đã xem'), findsOneWidget);
    await closeChat(tester);
  });

  testWidgets('switching conversation hides a tapped time', (tester) async {
    final api = RecordingApi();
    api.messages[2] = [
      row(api, 201, 2, DateTime(2026, 1, 12, 9, 7)),
      row(api, 202, 2, DateTime(2026, 1, 12, 9, 8)),
    ];
    await openChat(tester, api);
    await tester.tap(find.text('Tin 201'));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.byKey(const ValueKey('chat-time-201')), findsOneWidget);
    for (final room in [3, 2]) {
      await tester.tap(find.byTooltip('Quay lại'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(ValueKey('rail-room-$room')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
    }
    expect(message(201), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-time-201')), findsNothing);
    await closeChat(tester);
  });

  testWidgets('disabling reply mid swipe resets the bubble', (tester) async {
    Widget host(VoidCallback? onReply) => MaterialApp(
      home: Center(
        child: SwipeToReply(
          label: 'reply',
          onReply: onReply,
          child: const SizedBox(width: 200, height: 50, child: Text('bubble')),
        ),
      ),
    );
    await tester.pumpWidget(host(() {}));
    final origin = tester.getTopLeft(find.text('bubble'));
    final gesture = await tester.startGesture(
      tester.getCenter(find.text('bubble')),
    );
    await gesture.moveBy(const Offset(40, 0));
    await gesture.moveBy(const Offset(40, 0));
    await tester.pump();
    expect(tester.getTopLeft(find.text('bubble')).dx, greaterThan(origin.dx));
    await tester.pumpWidget(host(null));
    await gesture.up();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.text('bubble')), origin);
  });
}

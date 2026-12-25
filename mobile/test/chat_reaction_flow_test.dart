import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';

import 'support/chat_gesture_harness.dart';

/// Holds reaction requests until the test lets each one through.
class _SlowReactionApi extends DemoApi {
  final reactionPosts = <Json>[];
  final gates = <Completer<void>>[];
  final _updates = StreamController<void>.broadcast();
  bool fail = false;

  @override
  Stream<void> events() => _updates.stream;

  void emit(Json event) {
    lastRealtimeEvent = event;
    _updates.add(null);
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path.endsWith('/reactions')) {
      reactionPosts.add({...?body});
      final gate = Completer<void>();
      gates.add(gate);
      await gate.future;
      if (fail) throw const ApiError('offline');
    }
    return super.request(method, path, body);
  }
}

Finder _badge(String emoji) => find.byKey(ValueKey('chat-reaction-201-$emoji'));

Future<void> _pick(WidgetTester tester, String emoji) async {
  await tester.longPress(find.text('Tin 201'));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('message-context-reaction-$emoji')));
  await tester.pumpAndSettle();
}

Future<void> _release(WidgetTester tester, _SlowReactionApi api, int i) async {
  api.gates[i].complete();
  // The demo answers after a short delay that schedules no frame.
  for (var step = 0; step < 4; step++) {
    await tester.pump(const Duration(milliseconds: 300));
  }
  await tester.pumpAndSettle();
}

BoxDecoration _decoration(WidgetTester tester, String emoji) =>
    tester.widget<Container>(_badge(emoji)).decoration! as BoxDecoration;

void main() {
  testWidgets('changing the reaction while the first is on its way is kept', (
    tester,
  ) async {
    final api = _SlowReactionApi();
    api.messages[2] = [row(api, 201, 2, DateTime(2026, 1, 12, 9))];
    await openChat(tester, api);

    await _pick(tester, '❤️');
    expect(_badge('❤️'), findsOneWidget);
    // Change of mind before the server answers.
    await _pick(tester, '😂');
    expect(_badge('❤️'), findsNothing);
    expect(_badge('😂'), findsOneWidget);
    expect(api.reactionPosts, [
      {'emoji': '❤️'},
    ]);

    // The first answer comes back; the app follows up with the latest wish.
    await _release(tester, api, 0);
    expect(api.reactionPosts, [
      {'emoji': '❤️'},
      {'emoji': '😂'},
    ]);
    expect(_badge('😂'), findsOneWidget);
    await _release(tester, api, 1);
    expect(api.reactionPosts, hasLength(2));
    expect(_badge('😂'), findsOneWidget);
    expect(_badge('❤️'), findsNothing);
    // The viewer's own reaction stands out.
    final mine = _decoration(tester, '😂');
    expect(
      (mine.border! as Border).top.color,
      Theme.of(tester.element(_badge('😂'))).colorScheme.primary,
    );
    await closeChat(tester);
  });

  testWidgets('a quick tap to undo is not lost', (tester) async {
    final api = _SlowReactionApi();
    api.messages[2] = [row(api, 201, 2, DateTime(2026, 1, 12, 9))];
    await openChat(tester, api);

    await _pick(tester, '❤️');
    await _pick(tester, '❤️');
    expect(_badge('❤️'), findsNothing);
    await _release(tester, api, 0);
    // Sending the same emoji again takes the heart off.
    expect(api.reactionPosts, [
      {'emoji': '❤️'},
      {'emoji': '❤️'},
    ]);
    await _release(tester, api, 1);
    expect(_badge('❤️'), findsNothing);
    expect(api.reactionPosts, hasLength(2));
    await closeChat(tester);
  });

  testWidgets('taps that cancel out cost no extra request', (tester) async {
    final api = _SlowReactionApi();
    api.messages[2] = [row(api, 201, 2, DateTime(2026, 1, 12, 9))];
    await openChat(tester, api);

    await _pick(tester, '❤️');
    await _pick(tester, '😂');
    await _pick(tester, '❤️');
    await _release(tester, api, 0);
    // The server already holds the heart the reader ended on.
    expect(api.reactionPosts, [
      {'emoji': '❤️'},
    ]);
    expect(_badge('❤️'), findsOneWidget);
    await closeChat(tester);
  });

  testWidgets('a late answer keeps a reaction someone else just added', (
    tester,
  ) async {
    final api = _SlowReactionApi();
    api.messages[2] = [row(api, 201, 2, DateTime(2026, 1, 12, 9))];
    await openChat(tester, api);
    final before = {...api.messages[2]!.first};

    await _pick(tester, '❤️');
    // The server saved the heart, then someone else's laugh, and both
    // arrive over realtime before the answer to the heart.
    api.emit({
      'type': 'message.updated',
      'conversationId': 2,
      'message': {
        ...before,
        'reactions': [
          {'emoji': '❤️', 'count': 1, 'mine': true},
          {'emoji': '😂', 'count': 1, 'mine': false},
        ],
      },
    });
    await tester.pump();
    await _release(tester, api, 0);
    expect(_badge('❤️'), findsOneWidget);
    expect(_badge('😂'), findsOneWidget);
    expect(api.reactionPosts, hasLength(1));
    await closeChat(tester);
  });

  testWidgets('an update from before the reaction does not hide it', (
    tester,
  ) async {
    final api = _SlowReactionApi();
    api.messages[2] = [row(api, 201, 2, DateTime(2026, 1, 12, 9))];
    await openChat(tester, api);
    final before = {...api.messages[2]!.first};

    await _pick(tester, '❤️');
    api.emit({
      'type': 'message.updated',
      'conversationId': 2,
      'message': {
        ...before,
        'reactions': [
          {'emoji': '😂', 'count': 1, 'mine': false},
        ],
      },
    });
    await tester.pump();
    await _release(tester, api, 0);
    expect(_badge('❤️'), findsOneWidget);
    await closeChat(tester);
  });

  testWidgets('a failed reaction rolls back with a plain message', (
    tester,
  ) async {
    final api = _SlowReactionApi()..fail = true;
    api.messages[2] = [row(api, 201, 2, DateTime(2026, 1, 12, 9))];
    await openChat(tester, api);

    await _pick(tester, '👍');
    expect(_badge('👍'), findsOneWidget);
    await _release(tester, api, 0);
    expect(_badge('👍'), findsNothing);
    expect(find.text('Không cập nhật được cảm xúc.'), findsOneWidget);
    expect(find.textContaining('ApiError'), findsNothing);
    await closeChat(tester);
  });
}

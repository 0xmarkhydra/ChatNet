import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';

import 'mobile_parity_test.dart'
    show RealtimeDemoApi, openDirectChat, openMobile;

class _Api extends RealtimeDemoApi {
  _Api({int? history}) {
    preferences['autoTranslate'] = false;
    if (history != null) {
      rooms.singleWhere((room) => room['id'] == 2)['unreadCount'] = 0;
      messages[2] = List.generate(
        history,
        (i) => message(1000 + i, 2, 2, 'Linh Nguyễn', 'History ${1000 + i}'),
      );
    }
  }

  int? pinsFailure;
  String? pinnedAt;
  bool holdOlder = false;
  final olderReads = <String>[];
  final olderResponse = Completer<List<Json>>();
  Completer<Json>? reaction;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (holdOlder &&
        method == 'GET' &&
        uri.path == '/api/conversations/2/messages' &&
        uri.queryParameters['limit'] == '80' &&
        uri.queryParameters.containsKey('before')) {
      olderReads.add(path);
      if (olderReads.length == 1) return olderResponse.future;
    }
    if (method == 'POST' && path.endsWith('/reactions') && reaction != null) {
      return reaction!.future;
    }
    final isPins = method == 'GET' && uri.path == '/api/conversations/2/pins';
    if (isPins && pinsFailure != null) {
      throw ApiError('Synthetic pin failure', pinsFailure);
    }
    final result = await super.request(method, path, body);
    // The server returns fresh JSON, never the client's own objects.
    if (isPins) {
      return [
        for (final pin in result as List<Json>)
          {
            ...pin,
            'message': {...pin['message'] as Json},
            'pinnedAt': pinnedAt ?? pin['pinnedAt'],
          },
      ];
    }
    if (method == 'PATCH' && path.startsWith('/api/messages/')) {
      return {...result as Json};
    }
    return result;
  }
}

final _panel = find.byKey(const ValueKey('conversation-pinned-panel'));
Finder _inPanel(String text) =>
    find.descendant(of: _panel, matching: find.text(text));
Finder _action(String action) =>
    find.byKey(ValueKey('message-context-$action'));

Future<void> _open(WidgetTester tester, _Api api) async {
  addTearDown(api.dispose);
  tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures(disableAnimations: true);
  addTearDown(
    tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
  );
  await openMobile(tester, api);
  await openDirectChat(tester);
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> _settle(WidgetTester tester) async {
  await tester.pump(const Duration(milliseconds: 200));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(seconds: 1));
}

Future<void> _menu(WidgetTester tester, int id) async {
  await tester.longPress(find.byKey(ValueKey('chat-message-$id')));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String action) async {
  await tester.ensureVisible(_action(action));
  await tester.pumpAndSettle();
  await tester.tap(_action(action));
  await _settle(tester);
}

Future<void> _jump(WidgetTester tester, int id) async {
  await tester.tap(_panel);
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('pinned-sheet-message-$id')));
  await _settle(tester);
}

void main() {
  testWidgets('jumps to a pin outside the loaded window', (tester) async {
    final api = _Api(history: 250)..pinnedMessageIds.add(1010);
    await _open(tester, api);
    expect(find.byKey(const ValueKey('chat-message-1010')), findsNothing);

    await _jump(tester, 1010);

    expect(
      find.byKey(const ValueKey('chat-message-1010')).hitTestable(),
      findsOneWidget,
    );
    expect(find.text('Tin nhắn chưa đọc'), findsNothing);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('discards an older page that lands after a jump', (tester) async {
    final api = _Api(history: 400)..pinnedMessageIds.add(1010);
    api.messages[2]!.removeWhere((row) => row['id'] == 1009);
    await _open(tester, api);
    api.holdOlder = true;
    final timeline = find.byKey(const ValueKey('timeline-2-0-latest'));
    for (var i = 0; i < 35 && api.olderReads.isEmpty; i++) {
      await tester.drag(timeline, const Offset(0, 2200));
      await tester.pump(const Duration(milliseconds: 160));
    }
    expect(api.olderReads, hasLength(1));

    await _jump(tester, 1010);
    api.olderResponse.complete([
      api.message(1009, 2, 2, 'Linh Nguyễn', 'Stale row'),
    ]);
    await _settle(tester);

    expect(find.text('History 1008', skipOffstage: false), findsOneWidget);
    expect(find.text('Stale row', skipOffstage: false), findsNothing);
    expect(find.text('Đang tải…', skipOffstage: false), findsNothing);
    expect(tester.takeException(), isNull);
    await _close(tester);
  });

  testWidgets('shows a reaction at once and rolls it back on failure', (
    tester,
  ) async {
    final api = _Api()..reaction = Completer<Json>();
    await _open(tester, api);
    final badge = find.byKey(const ValueKey('chat-reaction-badge-20'));
    await _menu(tester, 20);
    await tester.tap(_action('reaction-👍'));
    await tester.pumpAndSettle();
    expect(badge, findsOneWidget);

    api.reaction!.completeError(const ApiError('Synthetic', 500));
    await tester.pumpAndSettle();
    expect(badge, findsNothing);
    await _close(tester);
  });

  testWidgets('marks pins in the timeline and labels them for readers', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    final api = _Api()..pinnedMessageIds.add(20);
    api.messages[2]!.first['reactions'] = [
      {'emoji': '👍', 'count': 1},
    ];
    await _open(tester, api);

    expect(find.byKey(const ValueKey('pin-event-20')), findsOneWidget);
    expect(find.bySemanticsLabel('Tin nhắn đã ghim'), findsWidgets);
    expect(
      tester.getSemantics(find.text('👍')),
      isSemantics(label: '👍 1', isButton: true),
    );
    await _close(tester);
    semantics.dispose();
  });

  testWidgets('does not stack pin markers older than the loaded history', (
    tester,
  ) async {
    final api = _Api(history: 250)
      ..pinnedMessageIds.add(1249)
      ..pinnedAt = '2020-01-01T00:00:00Z';
    await _open(tester, api);

    expect(_panel, findsOneWidget);

    // Build the oldest loaded row, keeping the next page pending.
    api.holdOlder = true;
    final timeline = find.byKey(const ValueKey('timeline-2-0-latest'));
    final oldest = find.text('History 1050', skipOffstage: false);
    for (var i = 0; i < 35 && oldest.evaluate().isEmpty; i++) {
      await tester.drag(timeline, const Offset(0, 2200));
      await tester.pump(const Duration(milliseconds: 160));
    }
    expect(oldest, findsOneWidget);
    expect(
      find.byKey(const ValueKey('pin-event-1249'), skipOffstage: false),
      findsNothing,
    );
    await _close(tester);
  });

  testWidgets('a blocked chat hides react, pin, reply and participants', (
    tester,
  ) async {
    final api = _Api();
    api.rooms.singleWhere((room) => room['id'] == 2)['blockedByMe'] = true;
    api.messages[2]!.first['reactions'] = [
      {'emoji': '👍', 'count': 1},
    ];
    await _open(tester, api);

    await tester.tap(find.text('👍'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-reaction-sheet')), findsNothing);

    await _menu(tester, 20);
    expect(_action('reaction-👍'), findsNothing);
    expect(_action('more-reactions'), findsNothing);
    expect(_action('reply'), findsNothing);
    expect(_action('copy'), findsOneWidget);
    await _choose(tester, 'more');
    expect(_action('pin'), findsNothing);
    expect(_action('forward'), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    await _close(tester);
  });

  testWidgets('editing updates the pinned text, locally and from events', (
    tester,
  ) async {
    final api = _Api();
    api.messages[2]!.first['senderId'] = api.user['id'];
    api.pinnedMessageIds.add(20);
    await _open(tester, api);

    await _menu(tester, 20);
    await _choose(tester, 'more');
    await _choose(tester, 'edit');
    await tester.enterText(find.byType(EditableText).last, 'Edited here');
    await tester.tap(find.text('Lưu'));
    await _settle(tester);
    expect(_inPanel('Edited here'), findsOneWidget);

    api.messages[2]!.first['text'] = 'Edited elsewhere';
    api.emit({
      'type': 'message.updated',
      'conversationId': 2,
      'message': {...api.messages[2]!.first},
    });
    await tester.pump();
    await _settle(tester);
    expect(_inPanel('Edited elsewhere'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('keeps pins on transient errors and clears them on 403', (
    tester,
  ) async {
    final api = _Api()..pinnedMessageIds.add(20);
    await _open(tester, api);
    Future<void> update() async {
      api.emit({'type': 'pins.updated', 'conversationId': 2});
      await tester.pump();
      await _settle(tester);
    }

    api.pinsFailure = 500;
    await update();
    expect(_panel, findsOneWidget);

    api.pinsFailure = 403;
    await update();
    expect(_panel, findsNothing);
    await _close(tester);
  });

  testWidgets('keeps a confirmed unpin when the follow-up read fails', (
    tester,
  ) async {
    final api = _Api()..pinnedMessageIds.add(20);
    await _open(tester, api);
    api.pinsFailure = 500;

    await _menu(tester, 20);
    await _choose(tester, 'more');
    await _choose(tester, 'pin');

    expect(_panel, findsNothing);
    expect(find.byKey(const ValueKey('chat-pin-icon-20')), findsNothing);
    expect(find.text('Đã bỏ ghim tin nhắn.'), findsOneWidget);
    await _close(tester);
  });
}

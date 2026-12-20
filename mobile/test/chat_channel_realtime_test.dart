import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

import 'support/shell_navigation.dart';

/// SOCCO-171: an open channel list follows realtime updates for its group
/// and ignores updates for other conversations.
class _ChannelEventsApi extends DemoApi {
  final updates = StreamController<void>.broadcast();
  int channelReads = 0;

  @override
  Stream<void> events() => updates.stream;

  void emit(Json event) {
    lastRealtimeEvent = event;
    updates.add(null);
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/conversations/1/channels')) {
      channelReads++;
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('the open channel picker picks up a channel made elsewhere', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _ChannelEventsApi()..preferences['autoTranslate'] = false;
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(inboxRoom('Sovo Design Team'));
    await tester.pumpAndSettle();
    final picker = find.byKey(const ValueKey('mobile-channel-picker'));
    expect(picker, findsOneWidget);
    expect(find.text('Kênh từ máy khác'), findsNothing);

    // An update for another conversation does not reload this list.
    final before = api.channelReads;
    api.emit({'type': 'conversation.updated', 'conversationId': 3});
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(api.channelReads, before);

    // Another admin adds a channel; the server announces the group update.
    api.channels[1]!.add({'id': 42, 'name': 'Kênh từ máy khác'});
    api.emit({'type': 'conversation.updated', 'conversationId': 1});
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(api.channelReads, greaterThan(before));
    expect(
      find.descendant(of: picker, matching: find.text('Kênh từ máy khác')),
      findsOneWidget,
    );

    // A removed channel leaves the list the same way.
    api.channels[1]!.removeWhere((channel) => channel['id'] == 42);
    api.emit({'type': 'conversation.updated', 'conversationId': 1});
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(find.text('Kênh từ máy khác'), findsNothing);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    await api.updates.close();
  });
}

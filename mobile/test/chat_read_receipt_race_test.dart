import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

import 'support/shell_navigation.dart';

class _ReadRaceApi extends DemoApi {
  Completer<List<Json>>? delayedHistory;
  Completer<void>? delayedRead;
  Completer<Json>? nextPreferences;
  final historyRequests = <String>[];
  final readRequests = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' &&
        path == '/api/preferences' &&
        nextPreferences != null) {
      final response = nextPreferences!;
      nextPreferences = null;
      return response.future;
    }
    final parts = Uri.parse(path).pathSegments;
    if (parts.length == 4 && parts[0] == 'api' && parts[1] == 'conversations') {
      if (method == 'GET' && parts[3] == 'messages') {
        historyRequests.add(path);
        if (parts[2] == '2' && delayedHistory != null) {
          return delayedHistory!.future;
        }
      }
      if (method == 'POST' && parts[3] == 'read') {
        readRequests.add(path);
        if (parts[2] == '2' && delayedRead != null) await delayedRead!.future;
      }
    }
    return super.request(method, path, body);
  }
}

Future<void> _open(WidgetTester tester, _ReadRaceApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.preferences['autoTranslate'] = false;
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
}

Future<void> _waitFor(WidgetTester tester, bool Function() condition) async {
  for (var i = 0; i < 30 && !condition(); i++) {
    await tester.pump(const Duration(milliseconds: 50));
  }
  expect(condition(), isTrue);
}

Future<void> _switchToAlex(WidgetTester tester) async {
  await tester.tap(find.byTooltip('Quay lại'));
  await tester.pumpAndSettle();
  await tester.tap(inboxRoom('Alex Chen'));
  await tester.pump();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pumpAndSettle();
  // Let the shell's delayed timers finish after unmount.
  await tester.pump(const Duration(seconds: 2));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('late preferences do not change the current chat', (
    tester,
  ) async {
    final api = _ReadRaceApi();
    await _open(tester, api);
    final preferences = Completer<Json>();
    api.nextPreferences = preferences;
    await tester.tap(inboxRoom('Linh Nguyễn'));
    await _waitFor(tester, () => api.nextPreferences == null);
    await _waitFor(
      tester,
      () => find.byTooltip('Quay lại').evaluate().isNotEmpty,
    );
    await _switchToAlex(tester);
    await _waitFor(
      tester,
      () => api.readRequests.contains('/api/conversations/3/read'),
    );
    final historyRequests = List<String>.of(api.historyRequests);
    preferences.complete({
      'targetLanguage': 'ja',
      'autoTranslate': false,
      'appLocale': 'ja',
    });
    await tester.pumpAndSettle();
    expect(api.historyRequests, historyRequests);
    expect(api.readRequests, ['/api/conversations/3/read']);
    expect(find.byKey(const ValueKey('chat-message-30')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-message-20')), findsNothing);
    expect(find.byTooltip('Quay lại'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('late history does not acknowledge the previous chat', (
    tester,
  ) async {
    final api = _ReadRaceApi()..delayedHistory = Completer<List<Json>>();
    await _open(tester, api);
    await tester.tap(inboxRoom('Linh Nguyễn'));
    await _waitFor(
      tester,
      () => api.historyRequests.any(
        (path) => path.startsWith('/api/conversations/2/messages'),
      ),
    );
    expect(api.readRequests, isEmpty);
    await _waitFor(
      tester,
      () => find.byTooltip('Quay lại').evaluate().isNotEmpty,
    );

    await _switchToAlex(tester);
    await _waitFor(
      tester,
      () => api.readRequests.contains('/api/conversations/3/read'),
    );
    api.delayedHistory!.complete(api.messages[2]!);
    await tester.pumpAndSettle();

    expect(api.readRequests, ['/api/conversations/3/read']);
    expect(find.byKey(const ValueKey('chat-message-30')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-message-20')), findsNothing);
    await _close(tester);
  });

  testWidgets('late acknowledgement keeps the current chat visible', (
    tester,
  ) async {
    final api = _ReadRaceApi()..delayedRead = Completer<void>();
    await _open(tester, api);
    await tester.tap(inboxRoom('Linh Nguyễn'));
    await _waitFor(
      tester,
      () => api.readRequests.contains('/api/conversations/2/read'),
    );

    await _switchToAlex(tester);
    await _waitFor(
      tester,
      () => api.readRequests.contains('/api/conversations/3/read'),
    );
    api.delayedRead!.complete();
    await tester.pumpAndSettle();

    expect(api.readRequests, [
      '/api/conversations/2/read',
      '/api/conversations/3/read',
    ]);
    expect(find.byKey(const ValueKey('chat-message-30')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-message-20')), findsNothing);
    await _close(tester);
  });
}

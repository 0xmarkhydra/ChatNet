import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

enum _FirstFailure { permissionDenied, timeoutBeforeCommit, timeoutAfterCommit }

/// Synthetic server: either reject, time out before commit, or commit and lose the ACK.
class _ResendApi extends DemoApi {
  final sendAttempts = <String>[];
  final updates = StreamController<void>.broadcast();

  @override
  Stream<void> events() => updates.stream;

  void reconnect() {
    lastRealtimeEvent = {'type': 'reconnect'};
    updates.add(null);
  }

  bool failFirst = true;
  final _FirstFailure failure;

  _ResendApi({this.failure = _FirstFailure.permissionDenied}) {
    preferences['autoTranslate'] = false;
    stories.clear();
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/conversations/2/messages') {
      final clientId = body!['clientId'] as String;
      sendAttempts.add(clientId);
      final first = failFirst && sendAttempts.length == 1;
      if (first && failure == _FirstFailure.permissionDenied) {
        throw const ApiError('Tài khoản không có quyền gửi.', 403);
      }
      if (first && failure == _FirstFailure.timeoutBeforeCommit) {
        throw const ApiError(
          'Fixture timeout',
          null,
          null,
          ApiErrorKind.timeout,
        );
      }
      final result = await super.request(method, path, body);
      if (result is Map) result['readByUserIds'] = [1];
      if (first && failure == _FirstFailure.timeoutAfterCommit) {
        throw const ApiError(
          'Fixture lost ACK',
          null,
          null,
          ApiErrorKind.timeout,
        );
      }
      return result;
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final (failure, name) in [
    (_FirstFailure.permissionDenied, 'explicit retry after HTTP 403'),
    (_FirstFailure.timeoutBeforeCommit, 'timeout before message commit'),
    (_FirstFailure.timeoutAfterCommit, 'lost ACK after message commit'),
  ]) {
    testWidgets('$name keeps clientId and exactly one server row', (
      tester,
    ) async {
      final api = _ResendApi(failure: failure);
      addTearDown(api.dispose);
      addTearDown(api.updates.close);
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pumpAndSettle();

      final input = find.byKey(const ValueKey('composer-message-input'));
      final send = find.byKey(const ValueKey('composer-primary-action'));
      await tester.enterText(input, 'Tin cần gửi lại');
      await tester.pump();
      await tester.tap(send);
      await tester.pumpAndSettle();

      // Permanent rejection is failed; transient loss stays queued for reconnect.
      final clientId = api.sendAttempts.first;
      final persisted = api.messages[2]!
          .where((row) => row['clientId'] == clientId)
          .toList();
      expect(
        persisted.length,
        failure == _FirstFailure.timeoutAfterCommit ? 1 : 0,
      );
      final originalId = persisted.firstOrNull?['id'];
      final bubble = find.byKey(ValueKey('chat-message-outbox-$clientId'));
      expect(bubble, findsOneWidget);
      final retry = find.descendant(
        of: bubble,
        matching: find.byKey(const ValueKey('chat-delivery-retry')),
      );
      expect(api.sendAttempts, [clientId]);
      if (failure == _FirstFailure.permissionDenied) {
        expect(
          find.descendant(of: bubble, matching: find.text('Không gửi được')),
          findsOneWidget,
        );
        expect(retry, findsOneWidget);
        await tester.tap(retry);
      } else {
        expect(
          find.descendant(of: bubble, matching: find.text('Đang gửi')),
          findsOneWidget,
        );
        expect(retry, findsNothing);
        // A transient timeout must not spin; reconnect makes the queued row
        // eligible again, with the exact same client ID.
        await tester.pump(const Duration(milliseconds: 300));
        expect(api.sendAttempts, [clientId]);
        api.reconnect();
      }
      await tester.pumpAndSettle();
      // Reconnect dispatches an asynchronous drain and also schedules history
      // reconciliation; advance fake time until the outbox receives its ACK.
      for (var step = 0; step < 10 && bubble.evaluate().isNotEmpty; step++) {
        await tester.pump(const Duration(milliseconds: 200));
        await tester.pumpAndSettle();
      }

      expect(api.sendAttempts, [clientId, clientId]);
      expect(api.sendAttempts.toSet().length, 1);
      final saved = api.messages[2]!
          .where((row) => row['clientId'] == clientId)
          .single;
      if (originalId != null) expect(saved['id'], originalId);
      expect(saved['text'], 'Tin cần gửi lại');
      expect(find.text('Tin cần gửi lại'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(ValueKey('chat-delivery-$clientId')))
            .data,
        'Đã gửi',
      );
      expect(
        find.byKey(ValueKey('chat-message-outbox-$clientId')),
        findsNothing,
      );
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('không gửi lại nếu bản tin cũ đã được xác nhận bởi server', (
    tester,
  ) async {
    final api = _ResendApi()..failFirst = false;
    addTearDown(api.dispose);
    addTearDown(api.updates.close);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();

    final input = find.byKey(const ValueKey('composer-message-input'));
    final send = find.byKey(const ValueKey('composer-primary-action'));
    await tester.enterText(input, 'Tin gửi thành công');
    await tester.pump();
    await tester.tap(send);
    await tester.pumpAndSettle();

    final clientId = api.sendAttempts.first;
    expect(api.sendAttempts, hasLength(1));
    expect(
      tester.widget<Text>(find.byKey(ValueKey('chat-delivery-$clientId'))).data,
      'Đã gửi',
    );
    expect(find.byKey(ValueKey('chat-message-outbox-$clientId')), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}

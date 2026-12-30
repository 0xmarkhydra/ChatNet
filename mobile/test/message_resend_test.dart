import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

/// API gửi tin nhắn: lỗi 403 lần đầu, thành công khi thử lại.
class _ResendApi extends DemoApi {
  final sendAttempts = <String>[];
  bool failFirst = true;

  _ResendApi() {
    preferences['autoTranslate'] = false;
    stories.clear();
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/conversations/2/messages') {
      final clientId = body!['clientId'] as String;
      sendAttempts.add(clientId);
      if (failFirst && sendAttempts.length == 1) {
        throw const ApiError('Tài khoản không có quyền gửi.', 403);
      }
      final result = await super.request(method, path, body);
      if (result is Map) result['readByUserIds'] = [1];
      return result;
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets(
    'gửi lại tin nhắn sau lỗi mạng dùng cùng clientId, không trùng',
    (tester) async {
      final api = _ResendApi();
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

      // Bubble outbox hiện trạng thái lỗi.
      final clientId = api.sendAttempts.first;
      final bubble = find.byKey(ValueKey('chat-message-outbox-$clientId'));
      expect(bubble, findsOneWidget);
      expect(
        find.descendant(of: bubble, matching: find.text('Không gửi được')),
        findsOneWidget,
      );

      // Thử lại: cùng clientId, không tạo bản nháp mới.
      final retry = find.descendant(
        of: bubble,
        matching: find.byKey(const ValueKey('chat-delivery-retry')),
      );
      expect(retry, findsOneWidget);
      await tester.tap(retry);
      await tester.pumpAndSettle();

      expect(api.sendAttempts, [clientId, clientId]);
      expect(api.sendAttempts.toSet().length, 1);
      expect(find.text('Tin cần gửi lại'), findsOneWidget);
      expect(
        tester.widget<Text>(find.byKey(ValueKey('chat-delivery-$clientId')))
            .data,
        'Đã gửi',
      );
      expect(find.byKey(ValueKey('chat-message-outbox-$clientId')),
          findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'không gửi lại nếu bản tin cũ đã được xác nhận bởi server',
    (tester) async {
      final api = _ResendApi()..failFirst = false;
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
        tester.widget<Text>(find.byKey(ValueKey('chat-delivery-$clientId')))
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
    },
  );
}

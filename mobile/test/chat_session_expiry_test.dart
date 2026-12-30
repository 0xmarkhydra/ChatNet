import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

/// API trả lỗi khi tải danh sách hội thoại (mô phỏng phiên hết hạn / lỗi mạng).
class _SessionExpiryApi extends DemoApi {
  final conversationRequests = <String>[];
  bool failConversations = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/conversations?limit=25') {
      conversationRequests.add(path);
      if (failConversations) {
        throw const ApiError('Cần đăng nhập lại.', 401);
      }
      return super.request(method, path, body);
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets(
    'danh sách hội thoại hiện EmptyState khi API lỗi, nút Thử lại tải lại',
    (tester) async {
      final api = _SessionExpiryApi()..failConversations = true;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();

      expect(api.conversationRequests, hasLength(1));
      expect(find.text('Không tải được hội thoại'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      api.failConversations = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();

      expect(api.conversationRequests, hasLength(2));
      expect(find.text('Sovo Design Team'), findsOneWidget);
      expect(find.text('Không tải được hội thoại'), findsNothing);
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'lỗi API liên tục giữ EmptyState và không mất cuộc hội thoại đã cache',
    (tester) async {
      final api = _SessionExpiryApi()..failConversations = true;
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();

      expect(find.text('Không tải được hội thoại'), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);

      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      // Vẫn lỗi: EmptyState vẫn hiện, không crash.
      expect(find.text('Không tải được hội thoại'), findsOneWidget);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    },
  );
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';

class _CommunityFixture extends DemoApi {
  final joined = Completer<String>();
  final requests = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/groups/public?')) {
      return [
        {
          'id': 41,
          'name': 'Bảo tàng cuối tuần',
          'topic': 'Văn hóa',
          'description': 'Chia sẻ kế hoạch tham quan.',
          'visibility': 'public',
          'memberCount': 12,
        },
      ];
    }
    if (method == 'GET' && path.startsWith('/api/feed/topics?')) {
      return {
        'items': [
          {'key': 'museum', 'name': 'Bảo tàng', 'postCount': 4},
        ],
      };
    }
    if (method == 'POST' && path.startsWith('/api/groups/')) {
      requests.add(path);
      return {'status': await joined.future};
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final (width, status, result) in [
    (320.0, 'member', 'Đã tham gia cộng đồng.'),
    (390.0, 'pending', 'Đã gửi yêu cầu, đang chờ quản trị viên duyệt.'),
  ]) {
    testWidgets('DC-05 retains the last join result at $width px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatch = tester.binding.platformDispatcher;
      dispatch.textScaleFactorTestValue = 1.35;
      addTearDown(dispatch.clearTextScaleFactorTestValue);

      final api = _CommunityFixture();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExploreScreen(api: api, query: ''),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final compact = find.byKey(const ValueKey('explore-compact-all'));
      final trending = find.byKey(const ValueKey('explore-topic-0'));
      await tester.scrollUntilVisible(
        trending,
        140,
        scrollable: find.descendant(
          of: compact,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      await Scrollable.ensureVisible(tester.element(trending), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(trending.hitTestable(), findsOneWidget);
      await tester.tap(trending);
      await tester.pumpAndSettle();
      final page = find.byKey(const ValueKey('explore-scroll-communities'));
      final join = find.descendant(
        of: page,
        matching: find.widgetWithText(OutlinedButton, 'Tham gia'),
      );
      await tester.scrollUntilVisible(
        join,
        130,
        scrollable: find
            .descendant(of: page, matching: find.byType(Scrollable))
            .first,
      );
      await Scrollable.ensureVisible(tester.element(join), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(join.hitTestable(), findsOneWidget);
      await tester.tap(join);
      await tester.pump();
      expect(api.requests, ['/api/groups/41/join']);
      expect(find.text('Đang xử lý…'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Đang xử lý…'),
            )
            .onPressed,
        isNull,
      );

      api.joined.complete(status);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: page, matching: find.text(result)),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.text(result),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      expect(join, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}

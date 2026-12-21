import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets(
    'CH-02a empty conversation stays usable after shortening the viewport',
    (tester) async {
      tester.view.physicalSize = const Size(320, 740);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = DemoApi()..stories.clear();
      api.messages[2] = [];
      api.rooms.firstWhere((r) => r['id'] == 2)['unreadCount'] = 0;
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')).hitTestable());
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final title = find.text('Bắt đầu trò chuyện');
      expect(title, findsOneWidget);
      expect(tester.takeException(), isNull);

      final reported = <String>[];
      final handler = FlutterError.onError;
      FlutterError.onError = (details) {
        reported.add(details.toString());
        handler?.call(details);
      };
      try {
        tester.view.physicalSize = const Size(320, 440);
        await tester.pumpAndSettle();
      } finally {
        FlutterError.onError = handler;
      }
      expect(tester.takeException(), isNull, reason: reported.join('\n'));
      final composer = find.byKey(const ValueKey('composer-message-input'));
      expect(composer.hitTestable(), findsOneWidget);
      expect(tester.widget<TextField>(composer).enabled, isTrue);
      expect(api.messages[2], isEmpty);

      final hint = find.text('Gửi tin nhắn đầu tiên ngay bây giờ.');
      for (final target in [title, hint]) {
        expect(target, findsOneWidget);
        await tester.ensureVisible(target);
        await tester.pumpAndSettle();
        final center = tester.getCenter(target);
        expect(
          center.dy,
          greaterThan(
            tester
                .getBottomLeft(
                  find.byKey(const ValueKey('conversation-header')),
                )
                .dy,
          ),
        );
        expect(center.dy, lessThan(tester.getTopLeft(composer).dy));
      }
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _PinApi extends DemoApi {
  final mutations = <(String, String)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if ((method == 'DELETE' || method == 'PUT') &&
        path.startsWith('/api/messages/') &&
        path.endsWith('/pin')) {
      mutations.add((method, path));
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets(
    'CH-02d pinned panel expands, scrolls, and unpins real messages',
    (tester) async {
      tester.view.physicalSize = const Size(320, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _PinApi();
      final prototype = api.messages[2]!.first;
      for (var i = 0; i < 9; i++) {
        api.messages[2]!.add({
          ...prototype,
          'id': 70 + i,
          'text': i == 8 ? 'Ghim của kênh khác' : 'Ghim thử ${i + 1}',
          'channelId': i == 8 ? 7 : 0,
        });
        api.pinnedMessageIds.add(70 + i);
      }
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      // DemoApi's independent pins read can outlast the route animation.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final panel = find.byKey(const ValueKey('conversation-pinned-panel'));
      final toggle = find.byKey(const ValueKey('conversation-pins-toggle'));
      Finder inPanel(String label) =>
          find.descendant(of: panel, matching: find.text(label));
      expect(inPanel('Xem tất cả 8 tin đã ghim'), findsOneWidget);
      expect(inPanel('Ghim thử 1'), findsOneWidget);
      expect(inPanel('Ghim thử 8'), findsNothing);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(inPanel('Ghim của kênh khác'), findsNothing);
      expect(tester.getSize(panel).height, lessThanOrEqualTo(520 * .36));
      final last = inPanel('Ghim thử 8');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      final row = find.ancestor(of: last, matching: find.byType(ListTile));
      final unpin = find.descendant(
        of: row,
        matching: find.byTooltip('Bỏ ghim'),
      );
      expect(unpin.hitTestable(), findsOneWidget);
      expect(tester.getSize(unpin).height, greaterThanOrEqualTo(44));
      await tester.tap(unpin);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(api.mutations, [('DELETE', '/api/messages/77/pin')]);
      expect(api.pinnedMessageIds.contains(77), isFalse);
      expect(api.pinnedMessageIds.contains(78), isTrue);
      expect(last, findsNothing);

      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(inPanel('Xem tất cả 7 tin đã ghim'), findsOneWidget);
      expect(inPanel('Ghim thử 2'), findsNothing);
      expect(
        find.byKey(const ValueKey('composer-message-input')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    },
  );
}

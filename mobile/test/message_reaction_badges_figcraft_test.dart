import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _MessageBadgeApi extends DemoApi {
  final reads = <Uri>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    final uri = Uri.parse(path);
    if (method == 'GET' && uri.path == '/api/messages/301/reactions') {
      reads.add(uri);
      return Future.value({
        'items': [
          {
            'username': 'badgefixture',
            'displayName': 'Người tham gia thử',
            'emoji': uri.queryParameters['emoji'],
          },
        ],
        'hasMore': false,
      });
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets(
    'CH-04b narrow badges stay on screen and open the real emoji filter',
    (tester) async {
      tester.view.physicalSize = const Size(320, 824);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = _MessageBadgeApi()..stories.clear();
      const emoji = ['❤️', '👍', '😂', '😮', '😢', '😡'];
      api.messages[2] = [
        api.message(301, 2, 2, 'Linh Nguyễn', 'Tin có cảm xúc')
          ..['reactions'] = [
            for (var i = 0; i < emoji.length; i++)
              {'emoji': emoji[i], 'count': i + 1},
          ],
      ];
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final message = find.byKey(const ValueKey('chat-message-301'));
      final pill = find.descendant(
        of: message,
        matching: find.byKey(const ValueKey('chat-reaction-badge-301')),
      );
      Finder badge(String label) => find.descendant(
        of: pill,
        matching: find.widgetWithText(InkWell, label),
      );
      for (var i = 0; i < emoji.length; i++) {
        final tile = badge(i == 0 ? emoji[i] : '${emoji[i]} ${i + 1}');
        expect(tile, findsOneWidget);
        expect(tester.getSize(tile).width, greaterThanOrEqualTo(44));
        expect(tester.getSize(tile).height, greaterThanOrEqualTo(44));
      }
      expect(
        tester.getTopLeft(badge('😡 6')).dy,
        greaterThan(tester.getTopLeft(badge('❤️')).dy),
      );
      expect(tester.getRect(pill).right, lessThanOrEqualTo(320));
      final target = badge('😂 3');
      await Scrollable.ensureVisible(tester.element(target), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(target.hitTestable());
      // The bubble waits for a possible double tap before it accepts one tap.
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();
      expect(api.reads.single.path, '/api/messages/301/reactions');
      expect(api.reads.single.queryParameters['emoji'], '😂');
      expect(find.text('Người tham gia thử'), findsOneWidget);
      expect(
        tester
            .widget<Text>(find.byKey(const ValueKey('chat-reaction-total')))
            .data,
        '21',
      );
      final filter = find.widgetWithText(ChoiceChip, '😂 3');
      await tester.scrollUntilVisible(
        filter,
        70,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('chat-reaction-sheet')),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.right,
          ),
        ),
      );
      expect(tester.widget<ChoiceChip>(filter).selected, isTrue);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('chat-reaction-sheet')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));
      expect(tester.takeException(), isNull);
    },
  );
}

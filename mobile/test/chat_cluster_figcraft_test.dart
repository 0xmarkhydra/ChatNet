import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/widgets.dart';

Finder _message(int id) => find.byKey(ValueKey('chat-message-$id'));

Finder _avatar(int id) =>
    find.descendant(of: _message(id), matching: find.byType(UserAvatar));

Finder _bubble(int id) => find.descendant(
  of: _message(id),
  matching: find.byWidgetPredicate(
    (widget) =>
        widget is Container &&
        widget.decoration is BoxDecoration &&
        (widget.decoration as BoxDecoration).borderRadius is BorderRadius,
  ),
);

BorderRadius _corners(WidgetTester tester, int id) =>
    (tester.widget<Container>(_bubble(id)).decoration as BoxDecoration)
            .borderRadius!
        as BorderRadius;

Json _row(DemoApi api, int id, int sender, DateTime local) => api.message(
  id,
  2,
  sender,
  sender == 1 ? 'Minh Anh' : 'Linh Nguyễn',
  'Tin $id',
)..['createdAt'] = local.toUtc().toIso8601String();

Future<void> _open(WidgetTester tester, DemoApi api, double width) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.stories.clear();
  api.preferences['autoTranslate'] = false;
  api.rooms.firstWhere((room) => room['id'] == 2)['unreadCount'] = 0;
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('rail-room-2')));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  const small = Radius.circular(6);
  const large = Radius.circular(18);

  testWidgets(
    'CH-02b: five minutes joins but five minutes and a second splits',
    (tester) async {
      final api = DemoApi();
      final start = DateTime(2026, 1, 12, 9);
      api.messages[2] = [
        _row(api, 201, 2, start),
        _row(api, 202, 2, start.add(const Duration(minutes: 5))),
        _row(api, 203, 2, start.add(const Duration(minutes: 6))),
        _row(api, 204, 2, start.add(const Duration(minutes: 11, seconds: 1))),
      ];
      await _open(tester, api, 390);
      expect(
        _corners(tester, 201),
        const BorderRadius.only(
          topLeft: large,
          topRight: large,
          bottomLeft: small,
          bottomRight: large,
        ),
      );
      expect(
        _corners(tester, 202),
        const BorderRadius.only(
          topLeft: small,
          topRight: large,
          bottomLeft: small,
          bottomRight: large,
        ),
      );
      expect(
        _corners(tester, 203),
        const BorderRadius.only(
          topLeft: small,
          topRight: large,
          bottomLeft: large,
          bottomRight: large,
        ),
      );
      expect(_corners(tester, 204), const BorderRadius.all(large));
      for (final pair in [(201, 202), (202, 203)]) {
        expect(
          tester.getTopLeft(_bubble(pair.$2)).dy -
              tester.getBottomLeft(_bubble(pair.$1)).dy,
          closeTo(3, .01),
        );
      }
      expect(
        tester.getTopLeft(_bubble(204)).dy -
            tester.getBottomLeft(_bubble(203)).dy,
        closeTo(12, .01),
      );
      expect(_avatar(201), findsNothing);
      expect(_avatar(202), findsNothing);
      expect(_avatar(203), findsOneWidget);
      expect(_avatar(204), findsOneWidget);
      await _close(tester);
    },
  );

  testWidgets('CH-02b: sender and local day boundaries split narrow bubbles', (
    tester,
  ) async {
    final api = DemoApi();
    api.messages[2] = [
      _row(api, 211, 2, DateTime(2026, 1, 12, 23, 58)),
      _row(api, 212, 2, DateTime(2026, 1, 13, 0, 1)),
      _row(api, 213, 1, DateTime(2026, 1, 13, 0, 2)),
      _row(api, 214, 1, DateTime(2026, 1, 13, 0, 3)),
    ];
    await _open(tester, api, 320);
    final divider = find.byKey(
      const ValueKey('conversation-day-divider-13/01/2026'),
    );
    expect(_message(211), findsOneWidget);
    expect(_message(212), findsOneWidget);
    expect(divider, findsOneWidget);
    expect(
      tester.getTopLeft(divider).dy,
      greaterThanOrEqualTo(tester.getBottomLeft(_bubble(211)).dy),
    );
    expect(
      tester.getBottomLeft(divider).dy,
      lessThanOrEqualTo(tester.getTopLeft(_bubble(212)).dy),
    );
    for (final id in [211, 212]) {
      expect(_corners(tester, id), const BorderRadius.all(large));
      expect(_avatar(id), findsOneWidget);
    }
    expect(
      _corners(tester, 213),
      const BorderRadius.only(
        topLeft: large,
        topRight: large,
        bottomLeft: large,
        bottomRight: small,
      ),
    );
    expect(
      _corners(tester, 214),
      const BorderRadius.only(
        topLeft: large,
        topRight: small,
        bottomLeft: large,
        bottomRight: large,
      ),
    );
    expect(_avatar(213), findsNothing);
    expect(_avatar(214), findsNothing);
    expect(find.byKey(const ValueKey('chat-delivery-213')), findsNothing);
    expect(find.byKey(const ValueKey('chat-delivery-214')), findsOneWidget);
    await _close(tester);
  });
}

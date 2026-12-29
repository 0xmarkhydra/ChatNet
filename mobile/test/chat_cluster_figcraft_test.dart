import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/widgets.dart';

Finder _message(int id) => find.byKey(ValueKey('chat-message-$id'));

Finder _dayDivider(WidgetTester tester, int messageId, DateTime date) {
  final locale = MaterialLocalizations.of(tester.element(_message(messageId)));
  return find.byKey(ValueKey('conversation-day-divider-${locale.formatCompactDate(date)}'));
}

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

Future<void> _open(
  WidgetTester tester,
  DemoApi api,
  double width, {
  int roomId = 2,
}) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.stories.clear();
  api.preferences['autoTranslate'] = false;
  api.rooms.firstWhere((room) => room['id'] == roomId)['unreadCount'] = 0;
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('rail-room-$roomId')));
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
  const loneIncoming = BorderRadius.only(
    topLeft: large,
    topRight: large,
    bottomLeft: small,
    bottomRight: large,
  );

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
      expect(_corners(tester, 204), loneIncoming);
      for (final pair in [(201, 202), (202, 203)]) {
        expect(
          tester.getTopLeft(_bubble(pair.$2)).dy -
              tester.getBottomLeft(_bubble(pair.$1)).dy,
          closeTo(3, .01),
        );
      }
      // The last bubble of a cluster carries its time underneath.
      expect(
        tester.getTopLeft(_bubble(204)).dy -
            tester
                .getBottomLeft(find.byKey(const ValueKey('chat-sent-at-203')))
                .dy,
        closeTo(12, .01),
      );
      expect(_avatar(201), findsNothing);
      expect(_avatar(202), findsNothing);
      // A direct chat names the other person in the header only.
      expect(_avatar(203), findsNothing);
      expect(_avatar(204), findsNothing);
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
    final divider = _dayDivider(tester, 212, DateTime(2026, 1, 13));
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
      expect(_corners(tester, id), loneIncoming);
      expect(_avatar(id), findsNothing);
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
    expect(find.byKey(const ValueKey('chat-delivery-214')), findsNothing);
    expect(find.byKey(const ValueKey('chat-seen-214')), findsOneWidget);
    await _close(tester);
  });
  for (final width in [320.0, 390.0]) {
    testWidgets(
      'CH-02c group sender label and avatar follow cluster boundaries at $width',
      (tester) async {
        final api = DemoApi();
        api.rooms.firstWhere((room) => room['id'] == 1)['hasTopics'] = false;
        api.channels[1]!.removeWhere((channel) => channel['id'] != 0);
        Json groupRow(int id, int sender, DateTime time) =>
            api.message(id, 1, sender, switch (sender) {
                1 => 'Minh Anh',
                2 => 'linh',
                _ => 'Alex Chen',
              }, 'Tin nhóm $id')
              ..['createdAt'] = time.toUtc().toIso8601String()
              ..['senderDisplayName'] = sender == 2 ? 'Linh Nguyễn' : null;
        api.messages[1] = [
          groupRow(301, 2, DateTime(2026, 1, 12, 23, 44)),
          groupRow(302, 2, DateTime(2026, 1, 12, 23, 45)),
          groupRow(303, 2, DateTime(2026, 1, 12, 23, 47)),
          groupRow(304, 3, DateTime(2026, 1, 12, 23, 48)),
          groupRow(305, 3, DateTime(2026, 1, 12, 23, 58)),
          groupRow(306, 3, DateTime(2026, 1, 13, 0, 1)),
          groupRow(307, 1, DateTime(2026, 1, 13, 0, 2)),
        ];
        api.groupActivities[1] = [
          {'id': 401, 'kind': 'poll', 'body': 'Lịch họp nhóm'},
        ];
        api.groupActivityEvents[1] = [
          {
            'id': 402,
            'activityId': 401,
            'kind': 'created',
            'actorName': 'Minh Anh',
            'createdAt': DateTime(
              2026,
              1,
              12,
              23,
              46,
            ).toUtc().toIso8601String(),
          },
        ];
        await _open(tester, api, width, roomId: 1);
        // The activity snapshot is requested after mounting the group timeline.
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        final activity = find.byKey(const ValueKey('group-event-402'));
        expect(activity, findsOneWidget);
        Finder sender(int id, String name) =>
            find.descendant(of: _message(id), matching: find.text(name));

        expect(sender(301, 'Linh Nguyễn'), findsOneWidget);
        expect(_avatar(301), findsNothing);
        expect(sender(302, 'Linh Nguyễn'), findsNothing);
        expect(_avatar(302), findsOneWidget);
        expect(tester.widget<UserAvatar>(_avatar(302)).name, 'Linh Nguyễn');
        expect(_corners(tester, 301).bottomLeft, small);
        expect(_corners(tester, 302).topLeft, small);
        expect(
          tester.getTopLeft(_bubble(302)).dy -
              tester.getBottomLeft(_bubble(301)).dy,
          closeTo(3, .01),
        );

        expect(
          tester.getTopLeft(activity).dy,
          greaterThanOrEqualTo(tester.getBottomLeft(_bubble(302)).dy),
        );
        expect(
          tester.getBottomLeft(activity).dy,
          lessThanOrEqualTo(tester.getTopLeft(_bubble(303)).dy),
        );
        expect(
          _dayDivider(tester, 306, DateTime(2026, 1, 13)),
          findsOneWidget,
        );
        for (final (id, name) in [
          (303, 'Linh Nguyễn'),
          (304, 'Alex Chen'),
          (305, 'Alex Chen'),
          (306, 'Alex Chen'),
        ]) {
          expect(sender(id, name), findsOneWidget);
          expect(_avatar(id), findsOneWidget);
          expect(tester.widget<UserAvatar>(_avatar(id)).name, name);
          expect(_corners(tester, id), loneIncoming);
        }
        expect(sender(307, 'Minh Anh'), findsNothing);
        expect(_avatar(307), findsNothing);
        await _close(tester);
      },
    );
  }
}

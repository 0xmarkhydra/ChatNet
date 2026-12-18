import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/widgets.dart';

Finder _key(String value) => find.byKey(ValueKey(value));

class _MissedCallApi extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final result = await super.request(method, path, body);
    if (method != 'GET' || Uri.parse(path).path != '/api/calls/history') {
      return result;
    }
    final calls = objects(result);
    return [
      ...calls,
      {
        ...calls.single,
        'id': 'missed-fixture',
        'createdBy': 2,
        'mediaType': 'video',
        'joined': false,
        'startedAt': null,
      },
    ];
  }
}

Future<void> _tapVisible(WidgetTester tester, Finder finder) async {
  await Scrollable.ensureVisible(tester.element(finder), alignment: .5);
  await tester.pumpAndSettle();
  expect(finder.hitTestable(), findsOneWidget);
  await tester.tap(finder);
  await tester.pumpAndSettle();
}

Future<void> _openHistory(
  WidgetTester tester,
  DemoApi api,
  double width,
) async {
  tester.view.physicalSize = Size(width, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.stories.clear();
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(_key('nav-contacts'));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  await tester.tap(
    find.byWidgetPredicate(
      (widget) => widget is PopupMenuButton<int> && widget.tooltip == 'Thêm',
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Cuộc gọi'));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void _expectRow(WidgetTester tester, Finder row) {
  expect(tester.getSize(row).height, greaterThanOrEqualTo(64));
  final avatar = find.descendant(of: row, matching: find.byType(UserAvatar));
  expect(tester.getSize(avatar), const Size.square(42));
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 400));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('CL-07 matches call row dimensions and opens existing details', (
    tester,
  ) async {
    await _openHistory(tester, DemoApi(), 390);
    final row = _key('call-history-row-demo-call-1');
    _expectRow(tester, row);
    expect(
      find.descendant(of: row, matching: find.textContaining('Đã gọi')),
      findsOneWidget,
    );
    await _tapVisible(tester, row);
    expect(_key('call-details-dialog'), findsOneWidget);
    expect(find.text('Thời lượng'), findsOneWidget);
    expect(_key('call-details-facts'), findsOneWidget);
    for (final action in ['audio', 'video', 'chat', 'close']) {
      expect(
        tester.getSize(_key('call-details-$action')),
        const Size.square(44),
      );
    }
    expect(
      tester.widget<IconButton>(_key('call-details-audio')).onPressed,
      isNotNull,
    );
    await _tapVisible(tester, _key('call-details-close'));
    expect(_key('call-details-dialog'), findsNothing);
    await _close(tester);
  });

  testWidgets(
    'CL-07 fits narrow rows and preserves missed filter and call block',
    (tester) async {
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.4;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = _MissedCallApi();
      final room = api.rooms.firstWhere((room) => room['id'] == 2);
      room['name'] = 'Một tên liên hệ rất dài để xem bố cục cuộc gọi hẹp';
      room['blockedByMe'] = true;
      await _openHistory(tester, api, 320);
      final filter = find.widgetWithText(ChoiceChip, 'Gọi nhỡ');
      await _tapVisible(tester, filter);
      final row = _key('call-history-row-missed-fixture');
      _expectRow(tester, row);
      expect(_key('call-history-row-demo-call-1'), findsNothing);
      final name = find.descendant(
        of: row,
        matching: find.text(room['name'] as String),
      );
      expect(tester.widget<Text>(name).overflow, TextOverflow.ellipsis);
      expect(
        find.descendant(
          of: row,
          matching: find.textContaining('Video · Gọi nhỡ'),
        ),
        findsOneWidget,
      );
      await _tapVisible(tester, row);
      expect(_key('call-details-dialog'), findsOneWidget);
      for (final kind in ['audio', 'video']) {
        expect(
          tester.widget<IconButton>(_key('call-details-$kind')).onPressed,
          isNull,
        );
      }
      tester.view.physicalSize = const Size(320, 420);
      dispatcher.textScaleFactorTestValue = 1.7;
      await tester.pumpAndSettle();
      final chat = _key('call-details-chat');
      await Scrollable.ensureVisible(tester.element(chat), alignment: .8);
      await tester.pumpAndSettle();
      expect(chat.hitTestable(), findsOneWidget);
      expect(tester.getSize(chat), const Size.square(44));
      expect(tester.takeException(), isNull);
      await _tapVisible(tester, _key('call-details-close'));
      expect(_key('call-details-dialog'), findsNothing);
      await _close(tester);
    },
  );
}

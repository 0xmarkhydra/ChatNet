import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/core/widgets/sovo_card.dart';
import 'package:soco/demo.dart';

class _InboxChoicesApi extends DemoApi {
  final writes = <(String, Json)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'PUT' &&
        (path.endsWith('/notification-settings') ||
            path.endsWith('/category'))) {
      writes.add((path, {...?body}));
      if (body?['muteMinutes'] != null) {
        return {...?body, 'messageNotifications': false};
      }
    }
    return super.request(method, path, body);
  }
}

Finder _insideSheet(Finder finder) =>
    find.descendant(of: find.byType(BottomSheet), matching: finder);

Future<void> _open(WidgetTester tester, DemoApi api, double width) async {
  tester.view.physicalSize = Size(width, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.stories.clear();
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, int id, String label) async {
  final room = find.byKey(ValueKey('rail-room-$id'));
  await Scrollable.ensureVisible(tester.element(room), alignment: .3);
  await tester.pumpAndSettle();
  await tester.longPress(room.hitTestable());
  await tester.pumpAndSettle();
  final action = find.descendant(
    of: find.byKey(const ValueKey('chat-peek-dialog')),
    matching: find.text(label),
  );
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action.hitTestable());
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 400));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('CH-01f timed mute keeps options and preserves group mentions', (
    tester,
  ) async {
    final api = _InboxChoicesApi();
    api.notificationSettings[1] = {
      'messageNotifications': true,
      'mentionNotifications': false,
    };
    await _open(tester, api, 390);
    Future<void> showMute() => _choose(tester, 1, 'Tắt thông báo');
    await showMute();
    for (final label in [
      'Trong 1 giờ',
      'Trong 4 giờ',
      'Trong 24 giờ',
      'Trong 7 ngày',
      'Đến khi bật lại',
    ]) {
      final tile = _insideSheet(find.widgetWithText(ListTile, label));
      expect(tile, findsOneWidget);
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
    }
    expect(_insideSheet(find.byType(SovoCheckMark)), findsNWidgets(5));
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty);
    await showMute();
    await tester.tap(_insideSheet(find.text('Trong 4 giờ')).hitTestable());
    await tester.pumpAndSettle();
    expect(api.writes, isEmpty, reason: 'a choice is not saved before confirm');
    await tester.tap(find.byKey(const ValueKey('chat-choice-confirm')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.writes, hasLength(1));
    expect(api.writes.single.$1, '/api/conversations/1/notification-settings');
    expect(api.writes.single.$2, {
      'messageNotifications': true,
      'mentionNotifications': false,
      'muteMinutes': 240,
    });
    expect(find.text('Đã tắt thông báo hội thoại.'), findsOneWidget);
    await _close(tester);
  });

  testWidgets('CH-01f narrow folder picker uses real choices and one write', (
    tester,
  ) async {
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    final api = _InboxChoicesApi();
    await _open(tester, api, 320);
    await _choose(tester, 2, 'Chuyển vào thư mục');
    for (final name in ['Không thuộc thư mục', 'Công việc', 'Gia đình']) {
      final tile = _insideSheet(find.widgetWithText(ListTile, name));
      expect(tile, findsOneWidget);
      expect(tester.getSize(tile).height, greaterThanOrEqualTo(48));
    }
    expect(_insideSheet(find.text('Du lịch')), findsNothing);
    expect(api.writes, isEmpty);
    await tester.ensureVisible(_insideSheet(find.text('Gia đình')));
    await tester.tap(_insideSheet(find.text('Gia đình')).hitTestable());
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-choice-confirm')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.writes, hasLength(1));
    expect(api.writes.single.$1, '/api/conversations/2/category');
    expect(api.writes.single.$2, {'categoryId': 2});
    expect(api.rooms.firstWhere((room) => room['id'] == 2)['categoryId'], 2);
    await _close(tester);
  });
}

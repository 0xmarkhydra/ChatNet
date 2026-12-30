import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _MuteApi extends DemoApi {
  final requests = <(String, String, Json?)>[];
  bool reject = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path.endsWith('/notification-settings')) {
      requests.add((method, path, body == null ? null : {...body}));
      if (reject) return Future.error(const ApiError('x', 500));
    }
    return super.request(method, path, body);
  }
}

Future<void> _openMuteAction(WidgetTester tester, String label) async {
  final room = find.byKey(const ValueKey('rail-room-2'));
  await Scrollable.ensureVisible(tester.element(room), alignment: .3);
  await tester.pumpAndSettle();
  await tester.longPress(room.hitTestable());
  await tester.pumpAndSettle();
  final action = find.text(label);
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('direct chat mute and unmute each send one PUT without GET', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MuteApi()..stories.clear();
    expect(api.rooms.firstWhere((room) => room['id'] == 2)['type'], 'direct');
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();

    await _openMuteAction(tester, 'Tắt thông báo');
    await tester.tap(find.text('Đến khi bật lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-choice-confirm')));
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(1));
    expect(api.requests.single.$1, 'PUT');
    expect(
      api.requests.single.$2,
      '/api/conversations/2/notification-settings',
    );
    expect(api.requests.single.$3, {
      'messageNotifications': false,
      'mentionNotifications': false,
    });

    await _openMuteAction(tester, 'Bật thông báo');
    expect(api.requests, hasLength(2));
    expect(api.requests.last.$1, 'PUT');
    expect(api.requests.last.$2, '/api/conversations/2/notification-settings');
    expect(api.requests.last.$3, {
      'messageNotifications': true,
      'mentionNotifications': true,
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a rejected mute leaves the direct chat unmuted', (tester) async {
    tester.view.physicalSize = const Size(390, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MuteApi()
      ..stories.clear()
      ..reject = true;
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();

    await _openMuteAction(tester, 'Tắt thông báo');
    await tester.tap(find.text('Đến khi bật lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-choice-confirm')));
    await tester.pumpAndSettle();
    expect(api.requests, hasLength(1));
    expect(
      find.textContaining('Không cập nhật được thông báo'),
      findsOneWidget,
    );
    final room = find.byKey(const ValueKey('rail-room-2'));
    await tester.longPress(room.hitTestable());
    await tester.pumpAndSettle();
    expect(find.text('Tắt thông báo'), findsOneWidget);
    expect(find.text('Bật thông báo'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });
}

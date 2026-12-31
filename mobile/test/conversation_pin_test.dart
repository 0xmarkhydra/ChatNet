import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _PinApi extends DemoApi {
  final requests = <(String, String)>[];
  bool reject = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path == '/api/conversations/2/pin') {
      requests.add((method, path));
      if (reject) return Future.error(const ApiError('x', 500));
    }
    return super.request(method, path, body);
  }

  bool get pinned =>
      rooms.firstWhere((room) => room['id'] == 2)['pinnedAt'] != null;
}

Future<void> _open(WidgetTester tester, _PinApi api) async {
  tester.view.physicalSize = const Size(390, 700);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.stories.clear();
  api.rooms.firstWhere((room) => room['id'] == 2).remove('pinnedAt');
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
}

Future<void> _openMenu(WidgetTester tester) async {
  final room = find.byKey(const ValueKey('rail-room-2'));
  await Scrollable.ensureVisible(tester.element(room), alignment: .3);
  await tester.pumpAndSettle();
  await tester.longPress(room.hitTestable());
  await tester.pumpAndSettle();
}

Future<void> _choose(WidgetTester tester, String label) async {
  await _openMenu(tester);
  final action = find.text(label);
  await tester.ensureVisible(action);
  await tester.pumpAndSettle();
  await tester.tap(action.hitTestable());
  // The inbox reload answers after a short delay without scheduling a frame.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> _close(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 400));
  expect(tester.takeException(), isNull);
}

void main() {
  testWidgets('pinning and unpinning a chat each send one request', (
    tester,
  ) async {
    final api = _PinApi();
    await _open(tester, api);

    await _choose(tester, 'Ghim lên đầu');
    expect(api.requests, [('PUT', '/api/conversations/2/pin')]);
    expect(api.pinned, isTrue);
    expect(find.text('Đã ghim cuộc trò chuyện.'), findsOneWidget);

    await _choose(tester, 'Bỏ ghim');
    expect(api.requests, hasLength(2));
    expect(api.requests.last, ('DELETE', '/api/conversations/2/pin'));
    expect(api.pinned, isFalse);
    await _close(tester);
  });

  testWidgets('a rejected pin says so and leaves the chat unpinned', (
    tester,
  ) async {
    final api = _PinApi()..reject = true;
    await _open(tester, api);

    await _choose(tester, 'Ghim lên đầu');
    expect(api.requests, hasLength(1));
    expect(
      find.text('Không cập nhật được ghim cuộc trò chuyện.'),
      findsOneWidget,
    );
    expect(find.text('Đã ghim cuộc trò chuyện.'), findsNothing);
    await _openMenu(tester);
    expect(find.text('Ghim lên đầu'), findsOneWidget);
    expect(find.text('Bỏ ghim'), findsNothing);
    await _close(tester);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class RecordingApi extends DemoApi {
  final reactionPosts = <Json>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path.endsWith('/reactions')) {
      reactionPosts.add({...?body});
    }
    return super.request(method, path, body);
  }
}

Finder message(int id) => find.byKey(ValueKey('chat-message-$id'));

Json row(
  DemoApi api,
  int id,
  int sender,
  DateTime local, {
  int room = 2,
  List<int> readBy = const [],
}) =>
    api.message(id, room, sender, sender == 1 ? 'Minh Anh' : 'linh', 'Tin $id')
      ..['createdAt'] = local.toUtc().toIso8601String()
      ..['readByUserIds'] = readBy;

Future<void> openChat(WidgetTester tester, DemoApi api, {int room = 2}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  api.stories.clear();
  api.preferences['autoTranslate'] = false;
  api.rooms.firstWhere((item) => item['id'] == room)['unreadCount'] = 0;
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(ValueKey('rail-room-$room')));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

Future<void> closeChat(WidgetTester tester) async {
  expect(tester.takeException(), isNull);
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 400));
}

import 'dart:async';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/presentation/conversation_photo_editor.dart';

/// SOCCO-137: the group and channel photo editor only closes after the
/// server confirms, and never writes when the user may not change the photo.
class _PhotoApi extends Api {
  _PhotoApi({this.canUpdate = true, this.putResult, this.onPermission});
  final bool canUpdate;
  final Json? putResult;
  final void Function()? onPermission;
  final calls = <String>[];
  Json? putBody;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add('$method $path');
    if (method == 'GET') {
      onPermission?.call();
      return {'canUpdateAvatar': canUpdate};
    }
    if (method == 'PUT') {
      putBody = body;
      return putResult;
    }
    throw StateError('unexpected $method $path');
  }

  @override
  Future<Json> upload(
    String scope,
    String name,
    String contentType,
    Uint8List bytes,
  ) => throw StateError('removal must not upload');
}

Future<Completer<Json?>> _open(
  WidgetTester tester,
  _PhotoApi api, {
  int channelId = 0,
}) async {
  final done = Completer<Json?>();
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () async => done.complete(
              await showConversationPhotoEditor(
                context,
                api: api,
                groupId: 12,
                channelId: channelId,
                name: 'Nhóm đọc sách',
                avatarUrl: 'https://cdn.example.invalid/group.png',
              ),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return done;
}

Future<void> _removeAndSave(WidgetTester tester) async {
  await tester.tap(find.text('Gỡ ảnh'));
  await tester.pump();
  expect(find.text('Ảnh sẽ được gỡ sau khi bạn nhấn Lưu.'), findsOneWidget);
  await tester.tap(find.text('Lưu ảnh'));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('removing a group photo closes only after the server confirms', (
    tester,
  ) async {
    final api = _PhotoApi(
      putResult: {'conversationId': 12, 'avatarSet': false, 'avatarUrl': ''},
    );
    final done = await _open(tester, api);
    expect(find.text('Lưu ảnh'), findsOneWidget);
    // Nothing chosen yet: saving is disabled.
    final save = tester.widget<FilledButton>(find.byType(FilledButton));
    expect(save.onPressed, isNull);

    await _removeAndSave(tester);

    expect(api.calls, [
      'GET /api/conversations/12/avatar',
      'PUT /api/conversations/12/avatar',
    ]);
    expect(api.putBody, {'attachment': null});
    expect(await done.future, containsPair('avatarSet', false));
    expect(find.byType(AlertDialog), findsNothing);
  });

  testWidgets('channel photos use the channel path', (tester) async {
    final api = _PhotoApi(
      putResult: {'conversationId': 12, 'channelId': 4, 'avatarSet': false},
    );
    final done = await _open(tester, api, channelId: 4);
    expect(find.text('Đổi ảnh kênh'), findsOneWidget);
    await _removeAndSave(tester);
    expect(api.calls.last, 'PUT /api/conversations/12/channels/4/avatar');
    expect(await done.future, isNotNull);
  });

  testWidgets('a member without permission gets an error and no write', (
    tester,
  ) async {
    final api = _PhotoApi(canUpdate: false);
    await _open(tester, api);
    await _removeAndSave(tester);
    expect(api.calls, ['GET /api/conversations/12/avatar']);
    expect(find.textContaining('Không có quyền đổi ảnh nhóm.'), findsOneWidget);
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('a reply for another group is rejected and the dialog stays', (
    tester,
  ) async {
    final api = _PhotoApi(
      putResult: {'conversationId': 99, 'avatarSet': false},
    );
    await _open(tester, api);
    await _removeAndSave(tester);
    expect(
      find.textContaining('Phản hồi lưu ảnh không hợp lệ.'),
      findsOneWidget,
    );
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('switching account mid-save stops before writing', (
    tester,
  ) async {
    late _PhotoApi api;
    api = _PhotoApi(onPermission: () => api.generation++);
    await _open(tester, api);
    await _removeAndSave(tester);
    expect(api.calls, ['GET /api/conversations/12/avatar']);
    expect(find.textContaining('Phiên đăng nhập đã thay đổi.'), findsOneWidget);
  });

  testWidgets('undo brings back the current photo without saving', (
    tester,
  ) async {
    final api = _PhotoApi();
    final done = await _open(tester, api);
    await tester.tap(find.text('Gỡ ảnh'));
    await tester.pump();
    await tester.tap(find.text('Hoàn tác'));
    await tester.pump();
    expect(find.text('Gỡ ảnh'), findsOneWidget);
    await tester.tap(find.text('Hủy'));
    await tester.pumpAndSettle();
    expect(await done.future, isNull);
    expect(api.calls, isEmpty);
  });
}

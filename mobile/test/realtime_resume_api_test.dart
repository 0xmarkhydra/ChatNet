import 'dart:convert';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/api.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('reconnects after the applied frame and delivers resync', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final requests = <Uri>[];
    final api = Api(
      eventClientFactory: () => MockClient.streaming((request, _) async {
        requests.add(request.url);
        final frame = requests.length == 1
            ? 'id: 123-1\nevent: update\ndata: {"type":"friend.updated"}\n\n'
            : 'id: 124-0\nevent: resync\ndata: {"scope":"all"}\n\n';
        return http.StreamedResponse(Stream.value(utf8.encode(frame)), 200);
      }),
    );
    addTearDown(api.dispose);
    final claims = base64Url.encode(utf8.encode('{"sid":"fixture"}'));
    await api.authenticate({
      'token': 'fixture.$claims.token',
      'refreshToken': 'fixture-refresh',
      'user': {'id': 1},
    });
    final events = await api
        .events()
        .map((_) => api.lastRealtimeEvent)
        .take(4)
        .toList();
    expect(events.map((event) => event['type']), [
      'reconnect',
      'friend.updated',
      'reconnect',
      'reconnect',
    ]);
    expect(events.last['scope'], 'all');
    expect(requests.first.queryParameters, isEmpty);
    expect(requests.last.queryParameters['after'], '123-1');
  });
}

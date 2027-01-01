import 'dart:async';
import 'dart:convert';
import 'dart:developer';
import 'dart:io';

import '../mobile/lib/core/api/entity_store.dart';

// Run with dart --enable-vm-service=0 scripts/measure-contact-store.dart.
Future<void> main() async {
  final service = (await Service.getInfo()).serverUri;
  if (service == null) throw StateError('Enable the Dart VM service');
  final socket = await WebSocket.connect(
    service.replace(scheme: 'ws', path: '${service.path}ws').toString(),
  );
  final pending = <int, Completer<Map<String, dynamic>>>{};
  var sequence = 0;
  socket.listen((message) {
    final response = jsonDecode(message as String) as Map<String, dynamic>;
    final completer = pending.remove(response['id']);
    if (completer == null) return;
    if (response['error'] != null) {
      completer.completeError(StateError('${response['error']}'));
    } else {
      completer.complete(response['result'] as Map<String, dynamic>);
    }
  });
  Future<Map<String, dynamic>> call(
    String method, [
    Map<String, dynamic>? params,
  ]) {
    final id = ++sequence;
    final completer = Completer<Map<String, dynamic>>();
    pending[id] = completer;
    socket.add(
      jsonEncode({
        'jsonrpc': '2.0',
        'id': id,
        'method': method,
        if (params != null) 'params': params,
      }),
    );
    return completer.future;
  }

  try {
    final vm = await call('getVM');
    final isolate =
        (vm['isolates'] as List).firstWhere(
              (item) => item['name'] == 'main',
            )['id']
            as String;
    Future<int> heap() async {
      await call('getAllocationProfile', {'isolateId': isolate, 'gc': true});
      final usage = await call('getMemoryUsage', {'isolateId': isolate});
      return usage['heapUsage'] as int;
    }

    const count = 100, copies = 300;
    final ids = List<int>.generate(count, (index) => index + 1);
    final users = {
      for (final id in ids)
        '$id': {
          'id': id,
          'version': 1,
          'username': 'user$id',
          'displayName': 'User $id',
        },
    };
    final contacts = {
      for (final id in ids)
        '$id': {
          'id': id,
          'version': 1,
          'nickname': '',
          'note': '',
          'favorite': false,
        },
    };
    final snapshot = jsonEncode({
      'schema': 'chatnet.entities.v1',
      'object': {'user': users, 'contact': contacts},
      'has': {'contact:all': ids},
      'meta': {
        'revisions': {'contact:all': 1},
      },
    });
    final retained = <EntityStore>[];
    // Warm up parsing and store code before measuring retained heap.
    for (var i = 0; i < 10; i++) {
      final store = EntityStore();
      store.applyResponse(jsonDecode(snapshot));
      store.dispose();
    }
    final before = await heap();
    for (var i = 0; i < copies; i++) {
      final store = EntityStore()..applyResponse(jsonDecode(snapshot));
      retained.add(store);
    }
    final after = await heap();
    stdout.writeln(
      jsonEncode({
        'contacts': count,
        'copies': retained.length,
        'approximateStoreHeapBytesPerCopy': ((after - before) / copies).round(),
      }),
    );
  } finally {
    await socket.close();
  }
}

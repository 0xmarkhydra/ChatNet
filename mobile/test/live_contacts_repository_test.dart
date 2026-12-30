import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/core/api/entity_store.dart';
import 'package:soco/features/contacts/data/live_contacts_repository.dart';

class _ContactsApi extends Api {
  final responses = <FutureOr<Json> Function()>[];
  final paths = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    paths.add(path);
    return responses.removeAt(0)();
  }
}

Json _page(
  int revision,
  List<int> ids, {
  String? cursor,
  bool append = false,
}) => {
  'schema': 'chatnet.entities.v1',
  'object': {
    'user': {
      for (final id in ids)
        '$id': {
          'id': id,
          'version': 1,
          'username': 'user$id',
          'displayName': 'User $id',
        },
    },
    'contact': {
      for (final id in ids)
        '$id': {
          'id': id,
          'version': revision + 1,
          'nickname': '',
          'favorite': false,
        },
    },
  },
  if (append)
    'changes': {
      'contact:all': {'append': ids},
    }
  else
    'has': {'contact:all': ids},
  'meta': {
    'revisions': {'contact:all': revision},
    'hasMore': cursor != null,
    'nextCursor': cursor,
  },
};

void main() {
  test('one request per snapshot and unchanged refresh', () async {
    final api = _ContactsApi()
      ..responses.addAll([
        () => _page(1, [1, 2]),
        () => _page(1, [], append: true),
      ]);
    final live = LiveContactsRepository(api, EntityStore());
    expect(await live.sync(), isTrue);
    expect(await live.sync(), isTrue);
    expect(api.paths, hasLength(2));
    expect(api.paths.last, contains('since=1'));
    expect(live.project().friends, hasLength(2));
  });

  test('loads pages, applies authorized changes and resyncs gaps', () async {
    final api = _ContactsApi()
      ..responses.addAll([
        () => _page(4, [2], cursor: 'next'),
        () => _page(4, [1], append: true),
        () => {
          ..._page(7, [2]),
          'removed': {
            'contact': [
              {'id': 1, 'version': 8},
            ],
          },
        },
      ]);
    final store = EntityStore();
    final live = LiveContactsRepository(api, store);
    expect(await live.sync(), isTrue);
    expect(api.paths, hasLength(2));
    expect(live.project().friends.map((friend) => friend.id), [2, 1]);
    expect(api.paths.last, contains('cursor=next'));
    final change = _page(5, [1], append: true);
    (change['object']['contact']['1'] as Json)['nickname'] = 'Alias';
    expect(
      live.receive({
        'type': 'contacts.changed',
        'revision': 5,
        'entities': change,
      }),
      isTrue,
    );
    expect(live.project().metadata[1]?['nickname'], 'Alias');
    expect(api.paths, hasLength(2));
    expect(
      live.receive({
        'type': 'contacts.changed',
        'revision': 6,
        'entities': change,
      }),
      isFalse,
    );
    expect(live.receive({'type': 'contacts.resync', 'revision': 7}), isFalse);
    expect(await live.sync(), isTrue);
    expect(api.paths, hasLength(3));
    expect(api.paths.last, contains('since=5'));
    expect(live.project().friends.map((friend) => friend.id), [2]);
    // A delta with a list replacement removes revoked contacts.
    expect(store.get('contact', 1), isNull);
  });

  test(
    'drops responses after session changes and falls back on unavailable pilot',
    () async {
      final completion = Completer<Json>();
      final api = _ContactsApi()..responses.add(() => completion.future);
      final store = EntityStore();
      final live = LiveContactsRepository(api, store);
      final pending = live.sync();
      api.generation++;
      store.dispose();
      completion.complete(_page(1, [1]));
      expect(await pending, isFalse);
      expect(store.getList('contact:all'), isNull);

      final unavailable = _ContactsApi()
        ..responses.add(() => throw const ApiError('Not found', 404));
      expect(
        await LiveContactsRepository(unavailable, EntityStore()).sync(),
        isFalse,
      );
    },
  );
}

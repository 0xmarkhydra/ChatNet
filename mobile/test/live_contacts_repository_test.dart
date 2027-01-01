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

  test('reconciles a newer revision observed during a catch-up read', () async {
    final first = Completer<Json>();
    final catchUp = Completer<Json>();
    final api = _ContactsApi()
      ..responses.addAll([
        () => _page(1, [1]),
        () => first.future,
        () => catchUp.future,
        () => _page(7, [1, 2, 3]),
      ]);
    final store = EntityStore();
    addTearDown(api.dispose);
    addTearDown(store.dispose);
    final live = LiveContactsRepository(api, store);
    expect(await live.sync(), isTrue);
    final pending = live.sync();
    expect(live.receive({'type': 'contacts.resync', 'revision': 4}), isFalse);
    first.complete(_page(3, [1, 2]));
    await Future<void>.delayed(Duration.zero);
    expect(api.paths.last, contains('since=3'));
    expect(live.receive({'type': 'contacts.resync', 'revision': 7}), isFalse);
    final joined = live.sync();
    catchUp.complete(_page(5, [1, 2]));
    expect(await pending, isTrue);
    expect(await joined, isTrue);
    expect(store.getRevision('contact:all'), 7);
    expect(live.project().friends.map((f) => f.id), [1, 2, 3]);
    expect(api.paths, hasLength(4));
    expect(api.paths.last, contains('since=5'));
  });

  test(
    'a stagnant catch-up does not loop without another observed revision',
    () async {
      final first = Completer<Json>();
      final api = _ContactsApi()
        ..responses.addAll([
          () => _page(1, [1]),
          () => first.future,
          () => _page(2, [1, 2]),
        ]);
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store);
      expect(await live.sync(), isTrue);
      final pending = live.sync();
      expect(live.receive({'type': 'contacts.resync', 'revision': 5}), isFalse);
      first.complete(_page(2, [1, 2]));
      expect(await pending, isTrue);
      expect(api.paths, hasLength(3));
      expect(store.getRevision('contact:all'), 2);
    },
  );

  test(
    'does not read again if a contiguous event already reconciles the gap',
    () async {
      final first = Completer<Json>();
      final catchUp = Completer<Json>();
      final api = _ContactsApi()
        ..responses.addAll([
          () => _page(1, [1]),
          () => first.future,
          () => catchUp.future,
        ]);
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store);
      expect(await live.sync(), isTrue);
      final pending = live.sync();
      expect(live.receive({'type': 'contacts.resync', 'revision': 4}), isFalse);
      first.complete(_page(3, [1, 2]));
      await Future<void>.delayed(Duration.zero);
      expect(api.paths.last, contains('since=3'));
      expect(
        live.receive({
          'type': 'contacts.changed',
          'revision': 4,
          'entities': _page(4, [3], append: true),
        }),
        isTrue,
      );
      expect(
        live.receive({
          'type': 'contacts.changed',
          'revision': 5,
          'entities': _page(5, [4], append: true),
        }),
        isTrue,
      );
      catchUp.complete(_page(4, [1, 2, 3]));
      expect(await pending, isTrue);
      expect(store.getRevision('contact:all'), 5);
      expect(live.project().friends.map((f) => f.id), [1, 2, 3, 4]);
      expect(api.paths, hasLength(3));
    },
  );

  test('session change during catch-up stops additional reads', () async {
    final first = Completer<Json>();
    final catchUp = Completer<Json>();
    final api = _ContactsApi()
      ..responses.addAll([
        () => _page(1, [1]),
        () => first.future,
        () => catchUp.future,
      ]);
    final store = EntityStore();
    addTearDown(api.dispose);
    addTearDown(store.dispose);
    final live = LiveContactsRepository(api, store);
    expect(await live.sync(), isTrue);
    final pending = live.sync();
    expect(live.receive({'type': 'contacts.resync', 'revision': 4}), isFalse);
    first.complete(_page(3, [1, 2]));
    await Future<void>.delayed(Duration.zero);
    expect(api.paths.last, contains('since=3'));
    expect(live.receive({'type': 'contacts.resync', 'revision': 7}), isFalse);
    api.generation++;
    store.dispose();
    catchUp.complete(_page(5, [1, 2, 3]));
    expect(await pending, isFalse);
    expect(store.getList('contact:all'), isNull);
    expect(api.paths, hasLength(3));
  });

  test(
    'stops a paginated snapshot when its session is no longer current',
    () async {
      final first = Completer<Json>();
      final api = _ContactsApi()
        ..responses.addAll([
          () => first.future,
          () => _page(4, [2], append: true),
        ]);
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store);
      final pending = live.sync();
      expect(api.paths, hasLength(1));
      api.generation++;
      store.dispose();
      first.complete(_page(4, [1], cursor: 'next'));
      expect(await pending, isFalse);
      expect(api.paths, hasLength(1));
      expect(store.getList('contact:all'), isNull);
    },
  );

  test(
    'stops further pages when a session ends during a continuation read',
    () async {
      final second = Completer<Json>();
      final api = _ContactsApi()
        ..responses.addAll([
          () => _page(4, [1], cursor: 'next'),
          () => second.future,
          () => _page(4, [3], append: true),
        ]);
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store);
      final pending = live.sync();
      await Future<void>.delayed(Duration.zero);
      expect(api.paths, hasLength(2));
      expect(api.paths.last, contains('cursor=next'));
      api.generation++;
      store.dispose();
      second.complete(_page(4, [2], cursor: 'last', append: true));
      expect(await pending, isFalse);
      expect(api.paths, hasLength(2));
      expect(store.getList('contact:all'), isNull);
    },
  );
  test(
    'expires normalized presence locally without rereading contacts',
    () async {
      var now = DateTime.utc(2026, 12, 31);
      final page = _page(1, [1]);
      (page['object']['contact']['1'] as Json)['nickname'] = 'Alias';
      page['state'] = {
        'presence:1': {
          'online': true,
          'offlineSince': 42,
          'expiresAt': now.add(const Duration(seconds: 4)).toIso8601String(),
        },
      };
      final api = _ContactsApi()..responses.add(() => page);
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store, now: () => now);
      expect(await live.sync(), isTrue);
      expect(live.project().friends.single.online, isTrue);
      expect(live.nextPresenceExpiry, now.millisecondsSinceEpoch + 4000);
      now = now.add(const Duration(milliseconds: 3999));
      expect(live.project().friends.single.online, isTrue);
      now = now.add(const Duration(milliseconds: 1));
      expect(live.project().friends.single.online, isFalse);
      expect(live.project().friends.single.offlineSince, isNull);
      expect(live.project().metadata[1]?['nickname'], 'Alias');
      expect(store.getRevision('contact:all'), 1);
      expect(live.nextPresenceExpiry, isNull);
      expect(api.paths, hasLength(1));
    },
  );

  test(
    'bounds missing and excessive presence expiry and ignores invalid timestamps',
    () async {
      var now = DateTime.utc(2026, 12, 31);
      final api = _ContactsApi()..responses.add(() => _page(1, [1, 2, 3]));
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store, now: () => now);
      expect(await live.sync(), isTrue);
      final delta = _page(2, [], append: true);
      delta['state'] = {
        'presence:1': {
          'online': true,
          'expiresAt': now.add(const Duration(hours: 1)).toIso8601String(),
        },
        'presence:2': {'online': true},
        'presence:3': {'online': true, 'expiresAt': 'invalid'},
      };
      expect(
        live.receive({
          'type': 'contacts.changed',
          'revision': 2,
          'entities': delta,
        }),
        isTrue,
      );
      expect(live.project().friends.map((f) => f.online), [true, true, false]);
      expect(live.nextPresenceExpiry, now.millisecondsSinceEpoch + 60000);
      now = now.add(const Duration(minutes: 1));
      expect(live.project().friends.map((f) => f.online), [
        false,
        false,
        false,
      ]);
      expect(live.nextPresenceExpiry, isNull);
      expect(api.paths, hasLength(1));
    },
  );

  test(
    'renews the deadline and purges expired presence without a request',
    () async {
      var now = DateTime.utc(2026, 12, 31);
      final api = _ContactsApi()..responses.add(() => _page(1, [1, 2]));
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store, now: () => now);
      expect(await live.sync(), isTrue);
      live.renewPresence({1: (online: true, offlineSince: null)});
      expect(live.timeUntilPresenceExpiry, const Duration(minutes: 1));
      now = now.add(const Duration(seconds: 30));
      live.renewPresence({2: (online: false, offlineSince: 42)});
      expect(live.timeUntilPresenceExpiry, const Duration(seconds: 30));
      now = now.add(const Duration(seconds: 30));
      live.expirePresence();
      expect(live.presenceFor(1).online, isFalse);
      expect(live.presenceFor(2).offlineSince, 42);
      expect(live.timeUntilPresenceExpiry, const Duration(seconds: 30));
      live.renewPresence({2: (online: false, offlineSince: 42)});
      expect(live.timeUntilPresenceExpiry, const Duration(minutes: 1));
      now = now.add(const Duration(minutes: 1));
      live.expirePresence();
      expect(live.presenceFor(2).offlineSince, isNull);
      expect(live.timeUntilPresenceExpiry, isNull);
      expect(store.getRevision('contact:all'), 1);
      expect(api.paths, hasLength(1));
      api.generation++;
      live.renewPresence({1: (online: true, offlineSince: null)});
      expect(live.timeUntilPresenceExpiry, isNull);
    },
  );

  for (final scenario in <String, List<Json>>{
    'append instead of the head': [
      _page(2, [2], append: true),
    ],
    'both operations on the head': [
      {
        ..._page(2, [2]),
        'changes': {
          'contact:all': {
            'append': [2],
          },
        },
      },
    ],
    'replacement on a continuation': [
      _page(2, [2], cursor: 'next'),
      _page(2, [3]),
    ],
    'both operations on a continuation': [
      _page(2, [2], cursor: 'next'),
      {
        ..._page(2, [3]),
        'changes': {
          'contact:all': {
            'append': [3],
          },
        },
      },
    ],
    'multiple changes on a continuation': [
      _page(2, [2], cursor: 'next'),
      {
        ..._page(2, [3], append: true),
        'changes': {
          'contact:all': {
            'append': [3],
            'remove': [2],
          },
        },
      },
    ],
  }.entries) {
    test('rejects ${scenario.key} without a partial snapshot', () async {
      final api = _ContactsApi()
        ..responses.addAll(
          scenario.value.map(
            (p) =>
                () => p,
          ),
        );
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store);
      await expectLater(live.sync(), throwsFormatException);
      expect(store.getList('contact:all'), isNull);
      expect(store.get('contact', 2), isNull);
      expect(api.paths, hasLength(scenario.value.length));
    });
  }

  test(
    'retains accepted snapshot after an expired delta and malformed continuation',
    () async {
      final api = _ContactsApi()
        ..responses.addAll([
          () => _page(1, [1]),
          () => throw const ApiError('Expired', 400),
          () => _page(2, [2], cursor: 'next'),
          () => _page(2, [3]),
        ]);
      final store = EntityStore();
      addTearDown(api.dispose);
      addTearDown(store.dispose);
      final live = LiveContactsRepository(api, store);
      expect(await live.sync(), isTrue);
      final accepted = store.getList('contact:all');
      await expectLater(live.sync(), throwsFormatException);
      expect(store.getList('contact:all'), same(accepted));
      expect(store.getRevision('contact:all'), 1);
      expect(store.get('contact', 2), isNull);
      expect(api.paths, hasLength(4));
    },
  );
}

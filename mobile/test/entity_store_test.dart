import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/api/entity_store.dart';

void main() {
  test('reads the shared entity contract fixture', () {
    final fixture = jsonDecode(
      File('../testdata/entity-envelope.json').readAsStringSync(),
    ) as Map<String, dynamic>;
    final store = EntityStore();
    for (final step in fixture['steps'] as List<dynamic>) {
      final payload = step['payload'] as Map<String, dynamic>;
      if (step['action'] == 'apply') {
        store.applyResponse(payload);
      } else {
        expect(['reject', 'error', 'resync'], contains(step['action']));
        expect(() => store.applyResponse(payload), throwsFormatException);
      }
      if (step.containsKey('list')) {
        expect(store.getList('users:friends'), step['list']);
      }
      final rows = (step['rows'] as Map<String, dynamic>?) ?? {};
      for (final entry in rows.entries) {
        expect(
          store.get('users', int.parse(entry.key))?['version'],
          entry.value,
        );
      }
      final objects = (step['objects'] as Map<String, dynamic>?) ?? {};
      for (final group in objects.entries) {
        final rows = group.value as Map<String, dynamic>;
        for (final entry in rows.entries) {
          expect(
            store.get(group.key, int.parse(entry.key))?['version'],
            entry.value,
          );
        }
      }
      final lists = (step['lists'] as Map<String, dynamic>?) ?? {};
      for (final entry in lists.entries) {
        expect(store.getList(entry.key), entry.value);
      }
      final revisions = (step['revisions'] as Map<String, dynamic>?) ?? {};
      for (final entry in revisions.entries) {
        expect(store.getRevision(entry.key), entry.value);
      }
    }
    expect(store.get('users', 2), isNull);
  });

  test('drops stale list generations and revisions atomically', () {
    final store = EntityStore();
    const key = 'users:friends';
    final old = store.beginList(key), current = store.beginList(key);
    final snapshot = {
      'object': {
        'users': {
          '1': {'id': 1, 'version': 1},
        },
      },
      'has': {
        key: [1],
      },
      'meta': {
        'revisions': {key: 2},
      },
    };
    expect(store.applyListResponse(key, old, snapshot), isFalse);
    expect(store.applyListResponse(key, current, snapshot), isTrue);
    store.applyResponse({
      'changes': {
        key: {
          'remove': [1],
        },
      },
      'meta': {
        'revisions': {key: 1},
      },
    });
    expect(store.getList(key), [1]);
    expect(
      () => store.applyResponse({
        ...snapshot,
        'meta': {
          'revisions': {key: -1},
        },
      }),
      throwsFormatException,
    );
    expect(store.getList(key), [1]);
    expect(
      () => store.applyResponse({...snapshot, 'schema': 'chatnet.entities.v2'}),
      throwsFormatException,
    );
  });
  test('late validation rolls back all staged writes and notifications', () {
    final store = EntityStore();
    const key = 'users:friends';
    var notifications = 0;
    store.watch(() => notifications++);
    store.applyResponse({
      'object': {
        'users': {
          '1': {'id': 1, 'version': 1},
          '2': {'id': 2, 'version': 1},
        },
      },
      'has': {
        key: [1, 2],
      },
      'meta': {
        'revisions': {key: 1},
      },
    });
    final list = store.getList(key);
    final first = store.get('users', 1);
    final second = store.get('users', 2);
    expect(
      () => store.applyResponse({
        'object': {
          'users': {
            '1': {'id': 1, 'version': 2},
          },
        },
        'removed': {
          'users': [
            {'id': 2, 'version': 3},
          ],
        },
        'has': {
          key: [1, 99],
        },
        'meta': {
          'revisions': {key: 2},
        },
      }),
      throwsFormatException,
    );
    expect(store.get('users', 1), same(first));
    expect(store.get('users', 2), same(second));
    expect(store.getList(key), same(list));
    expect(store.getRevision(key), 1);
    expect(notifications, 1);
    store.applyResponse({
      'object': {
        'users': {
          '1': {'id': 1, 'version': 2},
          '2': {'id': 2, 'version': 2},
        },
      },
      'has': {
        key: [2, 1],
      },
      'meta': {
        'revisions': {key: 2},
      },
    });
    expect(store.getMany('users', [1, 2]).map((row) => row?['version']), [
      2,
      2,
    ]);
    expect(store.getList(key), [2, 1]);
    expect(store.getRevision(key), 2);
    expect(notifications, 2);
  });

  test('valid no-op responses keep identities and notify listeners', () {
    final store = EntityStore();
    const key = 'users:friends';
    store.applyResponse({
      'object': {
        'users': {
          '1': {'id': 1, 'version': 2},
        },
      },
      'has': {
        key: [1],
      },
      'meta': {
        'revisions': {key: 2},
      },
    });
    var notifications = 0;
    store.watch(() => notifications++);
    final row = store.get('users', 1);
    final list = store.getList(key);
    store.applyResponse({'object': <String, dynamic>{}});
    store.applyResponse({
      'object': {
        'users': {
          '1': {'id': 1, 'version': 1},
        },
      },
    });
    expect(store.get('users', 1), same(row));
    expect(store.getList(key), same(list));
    expect(store.getRevision(key), 2);
    expect(notifications, 2);
  });

  test('snapshot preserves order and rejects missing objects', () {
    final rows = [
      {'id': 2},
      {'id': 1},
    ];
    expect(readSnapshot(rows, 'users', 'friends'), rows);
    final snapshot = {
      'has': {
        'users:friends': [2, 1],
      },
      'object': {
        'users': {'1': rows.last, '2': rows.first},
      },
    };
    expect(readSnapshot(snapshot, 'users', 'friends'), rows);
    expect(
      () => readSnapshot({...snapshot, 'object': {}}, 'users', 'friends'),
      throwsFormatException,
    );
  });

  test(
    'atomic updates, separate membership, tombstones and session isolation',
    () {
      final store = EntityStore();
      var commits = 0;
      store.watch(() => commits++);
      const key = 'users:friends';
      final users = {
        '1': {'id': 1, 'version': 1},
        '2': {'id': 2, 'version': 1},
      };
      final object = {'users': users};
      store.applyResponse({
        'object': object,
        'has': {
          key: [1],
          'users:other': [1],
        },
      });
      store.applyResponse({
        'changes': {
          key: {
            'append': [1, 2],
          },
        },
      });
      expect(store.getList(key), [1, 2]);
      store.applyResponse({
        'changes': {
          key: {
            'remove': [1],
          },
        },
      });
      expect(store.get('users', 1), users['1']);
      expect(
        () => store.applyResponse({
          'has': {
            key: [99],
          },
          'removed': {
            'users': [
              {'id': 2, 'version': 2},
            ],
          },
        }),
        throwsFormatException,
      );
      expect(commits, 3);
      expect(store.getList(key), [2]);
      store.applyResponse({
        'removed': {
          'users': [
            {'id': 1, 'version': 2},
          ],
        },
      });
      store.applyResponse({'object': object});
      expect(store.getList('users:other'), isEmpty);
      expect(store.getMany('users', [1, 2]), [null, users['2']]);
      store.dispose();
      expect(
        () => store.applyResponse({'object': object}),
        throwsFormatException,
      );
    },
  );

  test('no retry on ambiguous remote failure or disposed session', () async {
    final store = EntityStore();
    var calls = 0;
    final client = EntityClient(store, (action, input) async {
      calls++;
      if (action == EntityAction.remove) throw StateError('timeout');
      expect(input['id'], 1);
      return {
        'object': {
          'users': {
            '1': {'id': 1, 'version': 2},
          },
        },
      };
    });
    await client.update(1, {'name': 'An'});
    await expectLater(client.remove(1), throwsStateError);
    expect(store.get('users', 1)?['version'], 2);
    store.dispose();
    await expectLater(client.remove(1), throwsFormatException);
    expect(calls, 2);
  });

  test(
    'rejects an in-flight response after the session store is disposed',
    () async {
      final previous = EntityStore(), next = EntityStore();
      previous.applyResponse({
        'object': {
          'users': {
            '1': {'id': 1, 'version': 1},
          },
        },
      });
      var notifications = 0, calls = 0;
      previous.watch(() => notifications++);
      final response = Completer<Object?>();
      final client = EntityClient(previous, (action, input) {
        calls++;
        return response.future;
      });
      final pending = client.get(1);

      previous.dispose();
      next.applyResponse({
        'object': {
          'users': {
            '1': {'id': 1, 'version': 7},
          },
        },
      });
      response.complete({
        'object': {
          'users': {
            '1': {'id': 1, 'version': 2},
          },
        },
      });
      await expectLater(pending, throwsFormatException);
      expect(previous.get('users', 1), isNull);
      expect(next.get('users', 1)?['version'], 7);
      expect(notifications, 0);
      expect(calls, 1);
    },
  );

  test(
    'keeps memberships stable during object-only updates with tombstones',
    () {
      final store = EntityStore();
      const key = 'users:friends';
      store.applyResponse({
        'object': {
          'users': {
            '1': {'id': 1, 'version': 1},
            '2': {'id': 2, 'version': 1},
          },
        },
        'has': {
          key: [1, 2],
        },
      });
      store.applyResponse({
        'removed': {
          'users': [
            {'id': 2, 'version': 2},
          ],
        },
      });
      final list = store.getList(key);
      var notifications = 0;
      store.watch(() => notifications++);
      store.applyResponse({
        'object': {
          'users': {
            '1': {'id': 1, 'version': 2},
            '2': {'id': 2, 'version': 1},
            '3': {'id': 3, 'version': 1},
          },
        },
      });
      expect(identical(store.getList(key), list), isTrue);
      expect(store.getList(key), [1]);
      expect(store.get('users', 2), isNull);
      expect(store.get('users', 3)?['version'], 1);
      expect(notifications, 1);
      store.applyResponse({
        'changes': {
          key: {
            'append': [3],
          },
        },
      });
      expect(store.getList(key), [1, 3]);
      expect(notifications, 2);
    },
  );

  test('keeps unaffected list identities and filters removed IDs in order', () {
    final store = EntityStore();
    final object = {
      'users': {
        for (final id in [1, 2, 3, 4, 5]) '$id': {'id': id, 'version': 1},
      },
    };
    store.applyResponse({
      'object': object,
      'has': {
        'users:all': [1, 2, 3, 4, 5],
        'users:other': [2, 4],
        'users:removed': [1, 3, 5],
      },
    });
    final unaffected = store.getList('users:other');
    final all = store.getList('users:all');
    store.applyResponse({
      'object': {
        'users': {
          '2': {'id': 2, 'version': 2},
        },
      },
    });
    expect(store.getList('users:all'), same(all));
    expect(store.getList('users:other'), same(unaffected));
    store.applyResponse({
      'removed': {
        'users': [
          for (final id in [1, 3, 5]) {'id': id, 'version': 2},
        ],
      },
    });
    expect(store.getList('users:all'), [2, 4]);
    expect(store.getList('users:other'), same(unaffected));
    expect(store.getList('users:removed'), isEmpty);
    store.applyResponse({
      'has': {
        'users:restored': [1, 2, 3, 4, 5],
      },
    });
    expect(store.getList('users:restored'), [2, 4]);
    expect(
      () => store.applyResponse({
        'has': {
          'users:all': [1, 2, 99],
        },
        'object': {
          'users': {
            '4': {'id': 4, 'version': 2},
          },
        },
      }),
      throwsFormatException,
    );
    expect(store.getList('users:all'), [2, 4]);
    expect(store.get('users', 4)?['version'], 1);
  });

  test('preserves rows through empty contact deltas and commits real writes atomically', () {
    final store = EntityStore();
    const key = 'contact:all';
    final object = {
      'user': {
        '1': {'id': 1, 'version': 1},
      },
      'contact': {
        '1': {'id': 1, 'version': 1, 'nickname': 'An'},
      },
    };
    store.applyResponse({
      'object': object,
      'has': {
        key: [1],
      },
      'meta': {
        'revisions': {key: 1},
      },
    });
    final user = store.get('user', 1), contact = store.get('contact', 1);
    var notifications = 0;
    store.watch(() => notifications++);
    final delta = {
      'changes': {
        key: {'append': <int>[]},
      },
      'meta': {
        'revisions': {key: 1},
      },
    };
    store.applyResponse({
      ...delta,
      'object': {'user': <String, dynamic>{}, 'contact': <String, dynamic>{}},
    });
    store.applyResponse({...delta, 'object': object});
    expect(store.get('user', 1), same(user));
    expect(store.get('contact', 1), same(contact));
    expect(store.getList(key), [1]);
    expect(store.getRevision(key), 1);
    expect(notifications, 2);
    expect(
      () => store.applyResponse({
        ...delta,
        'object': {
          'user': {
            '1': {'id': 1, 'version': 2},
          },
          'contact': {
            '1': {'id': 2, 'version': 2},
          },
        },
        'meta': {
          'revisions': {key: 2},
        },
      }),
      throwsFormatException,
    );
    expect(store.get('user', 1), same(user));
    expect(store.get('contact', 1), same(contact));
    expect(store.getRevision(key), 1);
    expect(notifications, 2);
    store.applyResponse({
      ...delta,
      'object': {
        'user': <String, dynamic>{},
        'contact': {
          '1': {'id': 1, 'version': 2, 'nickname': 'Binh'},
        },
      },
      'meta': {
        'revisions': {key: 2},
      },
    });
    expect(store.get('user', 1), same(user));
    expect(store.get('contact', 1)?['nickname'], 'Binh');
    expect(store.getRevision(key), 2);
    expect(notifications, 3);
  });

  test('empty and stale operations retain memberships; real tombstones still apply', () {
    final store = EntityStore();
    const key = 'contact:all', other = 'contact:recent';
    store.applyResponse({
      'object': {
        'contact': {
          '1': {'id': 1, 'version': 2},
          '2': {'id': 2, 'version': 2},
        },
      },
      'has': {
        key: [1, 2],
        other: [2],
      },
      'meta': {
        'revisions': {key: 5},
      },
    });
    final initial = store.getList(key), otherInitial = store.getList(other);
    var notifications = 0;
    store.watch(() => notifications++);
    final ops = ['append', 'prepend', 'remove'];
    for (var i = 0; i < ops.length; i++) {
      store.applyResponse({
        'changes': {
          key: {ops[i]: <int>[]},
        },
        'meta': {
          'revisions': {key: 6 + i},
        },
      });
      expect(store.getList(key), same(initial));
      expect(store.getList(other), same(otherInitial));
      expect(store.getRevision(key), 6 + i);
    }
    store.applyResponse({
      'has': {
        key: [999],
      },
      'object': {
        'contact': {
          '1': {'id': 1, 'version': 3},
        },
      },
      'removed': {
        'contact': [
          {'id': 2, 'version': 1},
        ],
      },
      'meta': {
        'revisions': {key: 4},
      },
    });
    expect(store.get('contact', 1)?['version'], 3);
    expect(store.getList(key), same(initial));
    expect(store.getList(other), same(otherInitial));
    expect(store.getRevision(key), 8);
    expect(
      () => store.applyResponse({
        'changes': {
          key: {
            'append': [2, 2],
          },
        },
        'meta': {
          'revisions': {key: 4},
        },
      }),
      throwsFormatException,
    );
    expect(notifications, 4);
    store.applyResponse({
      'changes': {
        key: {'remove': <int>[]},
      },
      'removed': {
        'contact': [
          {'id': 2, 'version': 3},
        ],
      },
      'meta': {
        'revisions': {key: 9},
      },
    });
    expect(store.getList(key), [1]);
    expect(store.getList(other), isEmpty);
    expect(store.get('contact', 2), isNull);
    expect(store.getRevision(key), 9);
    expect(notifications, 5);
  });
}

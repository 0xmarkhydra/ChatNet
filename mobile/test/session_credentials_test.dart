import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/storage/session_credentials.dart';

void main() {
  const key = SessionCredentialStore.credentialKey;
  const scope = 'soco.chat.1.sid-A1';

  test(
    'writes cannot pass a revocation and errors do not jam the queue',
    () async {
      final data = <String, String>{};
      final oldWrite = Completer<void>();
      final started = Completer<void>();
      final store = SessionCredentialStore(
        read: (key) async => data[key],
        write: (key, value) async {
          data[key] = value;
        },
        delete: (key) async {
          data.remove(key);
        },
      );
      final refresh = store.serial(() async {
        started.complete();
        await oldWrite.future;
        await store.write(key, 'refresh-A1');
      });
      await started.future;
      final revoke = store.serial(
        () => store.invalidate(scope, (raw) => raw == 'refresh-A1'),
      );
      final bad = store.serial<void>(() async {
        throw StateError('fixture');
      });
      final failed = expectLater(bad, throwsStateError);
      final signIn = store.serial(() => store.write(key, 'sign-in-B'));
      oldWrite.complete();
      await Future.wait([refresh, revoke, failed, signIn]);
      expect(data[key], 'sign-in-B');
      expect(await store.isRevoked(scope), isTrue);
      expect(await store.isRevoked('soco.chat.1.sid-A2'), isFalse);
    },
  );

  test(
    'failed deletion leaves a durable marker without touching drafts',
    () async {
      final data = <String, String>{key: 'old', scope: 'pending text'};
      final store = SessionCredentialStore(
        read: (key) async => data[key],
        write: (key, value) async {
          data[key] = value;
        },
        delete: (key) async {
          throw StateError('fixture delete failure');
        },
      );
      await store.serial(() => store.invalidate(scope, (raw) => raw == 'old'));
      final afterRestart = SessionCredentialStore(
        read: (key) async => data[key],
        write: (key, value) async {
          data[key] = value;
        },
        delete: (key) async {
          data.remove(key);
        },
      );
      expect(await afterRestart.isRevoked(scope), isTrue);
      expect(data[scope], 'pending text');
    },
  );

  test('a delayed old revocation never erases another session', () async {
    final data = <String, String>{key: 'new B', scope: 'pending A1'};
    var deletes = 0;
    final store = SessionCredentialStore(
      read: (key) async => data[key],
      write: (key, value) async {
        data[key] = value;
      },
      delete: (key) async {
        deletes++;
        data.remove(key);
      },
    );
    await store.serial(() => store.invalidate(scope, (raw) => raw == 'old A1'));
    expect(await store.isRevoked(scope), isTrue);
    expect(deletes, 0);
    expect(data[key], 'new B');
    expect(data[scope], 'pending A1');
  });

  test('overwrites the old credential if marker and deletion fail', () async {
    final data = <String, String>{key: 'old'};
    final store = SessionCredentialStore(
      read: (key) async => data[key],
      write: (k, value) async {
        if (k != key) throw StateError('fixture marker failure');
        data[k] = value;
      },
      delete: (key) async {
        throw StateError('fixture delete failure');
      },
    );
    await store.serial(() => store.invalidate(scope, (raw) => raw == 'old'));
    expect(data[key], '{"revoked":true}');
  });
}

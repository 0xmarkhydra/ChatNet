import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chatnet_repositories.dart';

class _SearchApi extends Api {
  final paths = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    expect(method, 'GET');
    expect(body, isNull);
    paths.add(path);
    return <Json>[];
  }
}

void main() {
  late _SearchApi api;
  late ContactsRepository contacts;

  setUp(() {
    api = _SearchApi();
    contacts = ContactsRepository(api);
    addTearDown(api.dispose);
  });

  test(
    'sends an exact email search with reserved characters encoded',
    () async {
      await contacts.search('  friend+tag@example.test  ');

      expect(api.paths, ['/api/users/search?q=friend%2Btag%40example.test']);
      expect(
        Uri.parse(api.paths.single).queryParameters['q'],
        'friend+tag@example.test',
      );
    },
  );

  test('removes a leading at sign from a handle', () async {
    await contacts.search('  @example-handle  ');

    expect(api.paths, ['/api/users/search?q=example-handle']);
  });

  test('does not send an empty search', () async {
    expect(await contacts.search('  '), isEmpty);
    expect(await contacts.search(' @ '), isEmpty);

    expect(api.paths, isEmpty);
  });
}

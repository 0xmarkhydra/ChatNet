import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';

void main() {
  test('demo saved records use the current shared state and serial', () async {
    final api = DemoApi();
    addTearDown(api.dispose);
    final firstSerial = api.serial;
    final note = object(
      await api.request('POST', '/api/conversations/0/messages', {
        'text': 'fixture note',
      }),
    );
    expect(note['id'], firstSerial + 1);
    expect(note['senderId'], api.user['id']);
    expect(api.messages[0]!.single, same(note));

    // Other demo routes share the same counter and current session getter.
    api.serial += 10;
    final nextSerial = api.serial + 1;
    api.session = {
      'user': {...api.user, 'id': 7},
    };
    final original = api.messages[1]!.firstWhere((row) => row['id'] == 13);
    final saved = object(
      await api.request('POST', '/api/conversations/saved/source/13'),
    );
    expect(saved['id'], nextSerial);
    expect(saved['senderId'], 7);
    expect(saved['savedSourceId'], original['id']);
    expect(saved['attachments'], original['attachments']);
    expect(api.serial, nextSerial);
    expect(api.messages[0]!.last, same(saved));
    expect(
      await api.request(
        'GET',
        '/api/conversations/saved/messages/${saved['id']}/source',
      ),
      {'conversationId': 1, 'messageId': 13},
    );
    expect(
      objects(
        await api.request('GET', '/api/conversations/0/messages?kind=file'),
      ).map((row) => row['id']),
      [nextSerial],
    );
  });

  test(
    'demo conversation records mutate shared rooms, not another instance',
    () async {
      final api = DemoApi();
      final other = DemoApi();
      addTearDown(api.dispose);
      addTearDown(other.dispose);
      const archive = '/api/conversations/1/archive';
      const nickname = '/api/conversations/1/members/2/nickname';
      const settings = '/api/conversations/1/translation-settings';

      await api.request('PUT', archive);
      expect(api.rooms.first['archived'], isTrue);
      expect(other.rooms.first['archived'], isNot(true));

      await api.request('PUT', nickname, {'nickname': 'fixture name'});
      expect(
        api.groupMembers[1]!.firstWhere((row) => row['id'] == 2)['nickname'],
        'fixture name',
      );
      expect(
        other.groupMembers[1]!.firstWhere((row) => row['id'] == 2)['nickname'],
        isNot('fixture name'),
      );

      const selected = {'mode': 'on', 'targetLanguage': 'ja'};
      await api.request('PUT', settings, selected);
      expect(await api.request('GET', settings), selected);
      expect(await other.request('GET', settings), {
        'mode': 'account',
        'targetLanguage': null,
      });

      await api.request('DELETE', archive);
      expect(api.rooms.first['archived'], isFalse);
    },
  );
}

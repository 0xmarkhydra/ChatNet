import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chatnet_repositories.dart';

/// SOCCO-145/147: pin, read state and mute go through the chat repository.
class _SettingsApi extends Api {
  _SettingsApi({this.mentions = true, this.reply});
  final Object? mentions;
  final Json Function(Json body)? reply;
  final calls = <String>[];
  final bodies = <Json?>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add('$method $path');
    bodies.add(body);
    if (method == 'GET') return {'mentionNotifications': mentions};
    if (path.endsWith('/notification-settings')) {
      return reply?.call(body!) ??
          {
            'messageNotifications': body!['messageNotifications'],
            'mentionNotifications': body['mentionNotifications'],
          };
    }
    return {'ok': true};
  }
}

void main() {
  channelMuteTests();
  test('pinning uses PUT and unpinning uses DELETE', () async {
    final api = _SettingsApi();
    await ChatRepository(api).setPinned(4, true);
    await ChatRepository(api).setPinned(4, false);
    expect(api.calls, [
      'PUT /api/conversations/4/pin',
      'DELETE /api/conversations/4/pin',
    ]);
  });

  test('marking unread sends the read-state flag', () async {
    final api = _SettingsApi();
    await ChatRepository(api).setReadState(9, unread: true);
    expect(api.calls.single, 'PUT /api/conversations/9/read-state');
    expect(api.bodies.single, {'unread': true});
  });

  test('muting a direct chat turns off messages and mentions', () async {
    final api = _SettingsApi();
    final muted = await ChatRepository(
      api,
    ).setNotifications(2, group: false, mute: true);
    expect(muted, isTrue);
    expect(api.calls, ['PUT /api/conversations/2/notification-settings']);
    expect(api.bodies.single, {
      'messageNotifications': false,
      'mentionNotifications': false,
    });
  });

  test('muting a group keeps the member @mention setting', () async {
    final api = _SettingsApi(mentions: true);
    final muted = await ChatRepository(
      api,
    ).setNotifications(1, group: true, mute: true);
    expect(muted, isTrue);
    expect(api.calls.first, 'GET /api/conversations/1/notification-settings');
    expect(api.bodies.last, {
      'messageNotifications': false,
      'mentionNotifications': true,
    });
  });

  test('a group with an unreadable mention setting is not changed', () async {
    final api = _SettingsApi(mentions: 'yes');
    await expectLater(
      ChatRepository(api).setNotifications(1, group: true, mute: true),
      throwsA(isA<ApiError>()),
    );
    expect(api.calls, ['GET /api/conversations/1/notification-settings']);
  });

  test('a timed mute needs the server to confirm it', () async {
    final supported = _SettingsApi(
      reply: (body) => {
        'messageNotifications': false,
        'mentionNotifications': true,
      },
    );
    expect(
      await ChatRepository(
        supported,
      ).setNotifications(2, group: false, mute: true, muteMinutes: 60),
      isTrue,
    );
    expect(supported.bodies.single, containsPair('muteMinutes', 60));

    final unsupported = _SettingsApi();
    await expectLater(
      ChatRepository(
        unsupported,
      ).setNotifications(2, group: false, mute: true, muteMinutes: 60),
      throwsA(isA<ApiError>()),
    );
  });

  test('a reply without the setting is rejected', () async {
    final api = _SettingsApi(reply: (_) => {'ok': true});
    await expectLater(
      ChatRepository(api).setNotifications(2, group: false, mute: false),
      throwsA(isA<ApiError>()),
    );
  });
}

class _ChannelApi extends Api {
  _ChannelApi(this.current);
  final Object? current;
  final calls = <String>[];
  Json? putBody;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add('$method $path');
    if (method == 'PUT') putBody = body;
    return {'muted': current};
  }
}

void channelMuteTests() {
  test('a channel mute flips the value the server holds now', () async {
    final api = _ChannelApi(false);
    expect(await ChatRepository(api).toggleChannelMute(1, 6), isTrue);
    expect(api.calls, [
      'GET /api/conversations/1/channels/6/notifications',
      'PUT /api/conversations/1/channels/6/notifications',
    ]);
    expect(api.putBody, {'muted': true});
    expect(
      await ChatRepository(_ChannelApi(true)).toggleChannelMute(1, 6),
      isFalse,
    );
  });

  test('an unreadable channel state is not toggled', () async {
    final api = _ChannelApi(null);
    await expectLater(
      ChatRepository(api).toggleChannelMute(1, 6),
      throwsA(isA<ApiError>()),
    );
    expect(api.calls, hasLength(1));
  });
}

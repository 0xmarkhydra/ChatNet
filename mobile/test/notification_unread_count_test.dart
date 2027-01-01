import 'package:flutter_test/flutter_test.dart';
import 'package:soco/presentation/notification_presenter.dart';

void main() {
  test('unread counter excludes ineligible rows and starts from zero', () {
    expect(
      countUnreadMobileNotifications(
        requests: [],
        conversations: [],
        mentions: [],
      ),
      0,
    );
    expect(
      countUnreadMobileNotifications(
        requests: [
          {'id': 1, 'direction': 'outgoing'},
          {'id': 2, 'direction': 'incoming', 'status': 'accepted'},
          {'id': '3', 'direction': 'incoming'},
        ],
        conversations: [
          {'id': 1, 'unreadCount': 0},
          {'id': 2, 'unreadCount': -1},
          {'id': 3, 'manualUnread': true},
        ],
        mentions: [
          {'id': 1, 'postId': 'not numeric'},
          {'id': 2, 'postId': 10, 'readAt': 'read'},
        ],
      ),
      0,
    );
  });

  test('duplicate keys remain independent across source namespaces', () {
    final requests = <Map<String, dynamic>>[
      {'id': 1, 'direction': 'incoming'},
      {'id': 1, 'direction': 'incoming', 'status': 'pending'},
    ];
    final chats = <Map<String, dynamic>>[
      {'id': 1, 'unreadCount': 7},
      {'id': 1, 'unreadCount': 2},
      {'id': 1, 'unreadCount': 0},
    ];
    final mentions = <Map<String, dynamic>>[
      {'id': 1, 'postId': 10},
      {'id': 1, 'postId': 10, 'kind': 'reaction'},
    ];
    final items = buildMobileNotifications(
      requests: requests,
      conversations: chats,
      mentions: mentions,
    );
    expect(items.map((p) => p.key).toSet(), {
      'friend:1',
      'chat:1',
      'mention:1',
    });
    expect(
      countUnreadMobileNotifications(
        requests: requests,
        conversations: chats,
        mentions: mentions,
      ),
      3,
    );
  });

  test('last eligible mention determines read state without mutation', () {
    final first = Map<String, dynamic>.unmodifiable({'id': 1, 'postId': 10});
    final read = Map<String, dynamic>.unmodifiable({
      'id': 1,
      'postId': 10,
      'readAt': 'read',
    });
    final invalid = Map<String, dynamic>.unmodifiable({
      'id': 1,
      'postId': null,
      'readAt': 'read',
    });
    int count(Iterable<Map<String, dynamic>> rows) =>
        countUnreadMobileNotifications(
          requests: [],
          conversations: [],
          mentions: rows,
        );
    expect(count([first, read]), 0);
    expect(count([read, first]), 1);
    expect(count([first, invalid]), 1);
    expect(first.containsKey('readAt'), isFalse);
    expect(read['readAt'], 'read');
  });

  test('30,000 rows preserve exact count against the presentation list', () {
    final requests = List.generate(
      10000,
      (i) => <String, dynamic>{'id': i ~/ 2, 'direction': 'incoming'},
    );
    final chats = List.generate(
      10000,
      (i) => <String, dynamic>{'id': i ~/ 2, 'unreadCount': 1},
    );
    final mentions = List.generate(
      10000,
      (i) => <String, dynamic>{
        'id': i ~/ 2,
        'postId': 1,
        if ((i ~/ 2).isOdd && i.isOdd) 'readAt': 'read',
      },
    );
    final items = buildMobileNotifications(
      requests: requests,
      conversations: chats,
      mentions: mentions,
    );
    final direct = countUnreadMobileNotifications(
      requests: requests,
      conversations: chats,
      mentions: mentions,
    );
    expect(direct, 12500);
    expect(direct, items.where((p) => !p.serverRead).length);
    expect(items.length, 15000);
    expect(mentions.length, 10000);
  });
}

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/presentation/channel_list_presenter.dart';

void main() {
  test('fallback main channel has no invented unread or message data', () {
    final main = channelPreviews([]).single;
    expect(main.id, 0);
    expect(main.name, 'Thảo luận chung');
    expect(main.lastMessage, isEmpty);
    expect(main.unreadCount, 0);
    expect(channelPreviews([], query: 'missing'), isEmpty);
  });

  test(
    'explicit general preview takes precedence and input remains immutable',
    () {
      final general = Map<String, dynamic>.unmodifiable({
        'id': 42,
        'name': 'General override',
        'lastMessage': 'Latest',
        'lastMessageSender': 'Sender',
        'lastMessageSenderId': 8,
        'unreadCount': 3,
        'muted': true,
        'avatarUrl': 'fixture',
      });
      final input = List<Map<String, dynamic>>.unmodifiable([
        Map<String, dynamic>.unmodifiable({
          'id': 0,
          'name': 'Old general',
          'unreadCount': 99,
        }),
        Map<String, dynamic>.unmodifiable({
          'id': 3,
          'name': 'Other',
          'unreadCount': 1,
        }),
        Map<String, dynamic>.unmodifiable({'id': 0, 'name': 'Duplicate'}),
      ]);
      final entries = channelPreviews(input, generalChannel: general);
      expect(entries.map((p) => p.id), [0, 3]);
      expect(entries.first.name, 'General override');
      expect(entries.first.lastMessage, 'Latest');
      expect(entries.first.lastMessageSender, 'Sender');
      expect(entries.first.lastMessageSenderId, 8);
      expect(entries.first.unreadCount, 3);
      expect(entries.first.muted, isTrue);
      expect(entries.first.avatarUrl, 'fixture');
      expect(general['id'], 42);
      expect(input.first['unreadCount'], 99);
    },
  );

  test(
    'deduplication keeps first channel even when a later duplicate matches',
    () {
      final input = <Map<String, dynamic>>[
        {'id': 4, 'name': 'First'},
        {'id': 4, 'name': 'Ánh', 'lastMessage': 'second'},
        {'id': 8, 'name': 'Bình', 'description': 'Ánh'},
      ];
      expect(channelPreviews(input).map((p) => p.id), [0, 4, 8]);
      expect(channelPreviews(input, query: '  ÁNH ').map((p) => p.id), [8]);
      expect(channelPreviews(input, query: 'second'), isEmpty);
    },
  );

  test(
    'large lazy iterable is enumerated once and retains all unique channels',
    () {
      var enumerated = 0;
      Iterable<Map<String, dynamic>> rows() sync* {
        for (var i = 0; i < 10000; i++) {
          enumerated++;
          yield {'id': i % 5000, 'name': 'Channel $i', 'unreadCount': i};
        }
      }

      final entries = channelPreviews(rows());
      expect(enumerated, 10000);
      expect(entries.length, 5000);
      for (var i = 0; i < entries.length; i++) {
        expect(entries[i].id, i);
        expect(entries[i].name, 'Channel $i');
        expect(entries[i].unreadCount, i);
      }
    },
  );
}

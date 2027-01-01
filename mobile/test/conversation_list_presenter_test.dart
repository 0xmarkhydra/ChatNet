import 'package:flutter_test/flutter_test.dart';
import 'package:soco/models/navigation_models.dart';
import 'package:soco/presentation/conversation_list_presenter.dart';

void main() {
  test('inbox search filters room name only and respects manual unread', () {
    final unread = <String, dynamic>{
      'name': 'Nhóm Ánh',
      'type': 'group',
      'manualUnread': true,
      'unreadCount': 0,
    };
    final counted = <String, dynamic>{
      'name': 'Bình',
      'unreadCount': 2,
      'lastMessage': 'Nhóm Ánh',
    };
    final read = <String, dynamic>{'name': 'Cường', 'unreadCount': 0};
    final input = List<Map<String, dynamic>>.unmodifiable([
      unread,
      counted,
      read,
    ]);
    expect(filterConversations(input, query: '  NHÓM ÁNH  '), [same(unread)]);
    expect(filterConversations(input, filter: ChatListFilter.unread), [
      same(unread),
      same(counted),
    ]);
    expect(filterConversations(input, filter: ChatListFilter.groups), [
      same(unread),
    ]);
    expect(
      filterConversations(input, query: 'BÌNH', filter: ChatListFilter.groups),
      isEmpty,
    );
    expect(input.length, 3);
  });

  test('inbox pin precedence and equivalent activity keys are preserved', () {
    final pinned = <String, dynamic>{
      'pinnedAt': 'x',
      'lastMessageAt': '2026-01-01',
    };
    final fresh = <String, dynamic>{'lastMessageAt': '2026-12-31'};
    final old = <String, dynamic>{
      'pinnedAt': '',
      'lastMessageAt': '2026-03-01',
    };
    final extra = <String, dynamic>{
      'lastMessageAt': '2026-12-31',
      'unreadCount': 9,
    };
    expect(compareConversationRows(pinned, fresh), lessThan(0));
    expect(compareConversationRows(fresh, pinned), greaterThan(0));
    expect(compareConversationRows(fresh, old), lessThan(0));
    expect(compareConversationRows(fresh, extra), 0);
    final sorted = [old, fresh, pinned]..sort(compareConversationRows);
    expect(sorted, [same(pinned), same(fresh), same(old)]);
  });

  test('inbox labels handle local date, weekday, year and locale fallback', () {
    final now = DateTime(2026, 12, 31, 12);
    String preview(DateTime date, String locale) => conversationPreviewTime(
      date.toIso8601String(),
      now: now,
      locale: locale,
    );
    expect(preview(DateTime(2026, 12, 31, 1, 5), 'vi'), '01:05');
    expect(preview(DateTime(2026, 12, 30), 'en-US'), 'Wed');
    expect(preview(DateTime(2026, 12, 30), 'vi_VN'), 'Th 4');
    expect(preview(DateTime(2026, 12, 24), 'en'), '24 Dec');
    expect(preview(DateTime(2025, 12, 31), 'en'), '31 Dec 2025');
    expect(preview(DateTime(2026, 12, 24), 'unknown'), '24 thg 12');
    expect(conversationPreviewTime('not-a-date', now: now), '');
    expect(conversationPreviewTime(null, now: now), '');
  });

  test('10,000 inbox rows retain unique identities and pinned order', () {
    final rows = List<Map<String, dynamic>>.unmodifiable(
      List.generate(
        10000,
        (i) => Map<String, dynamic>.unmodifiable({
          'id': i + 1,
          if (i % 10 == 0) 'pinnedAt': 'pin',
          'lastMessageAt': DateTime(
            2026,
            1,
            1,
          ).add(Duration(seconds: i)).toIso8601String(),
        }),
      ),
    );
    final sorted = [...rows]..sort(compareConversationRows);
    final expected = [
      ...rows.reversed.where((row) => row.containsKey('pinnedAt')),
      ...rows.reversed.where((row) => !row.containsKey('pinnedAt')),
    ];
    expect(sorted.length, 10000);
    for (var i = 0; i < sorted.length; i++) {
      expect(sorted[i], same(expected[i]));
    }
    expect(rows.first['id'], 1);
  });
}

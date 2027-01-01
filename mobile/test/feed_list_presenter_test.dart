import 'package:flutter_test/flutter_test.dart';
import 'package:soco/presentation/feed_list_presenter.dart';

void main() {
  test('directory projection preserves old filter, order and row identity', () {
    final rows = List.generate(
      1000,
      (i) => <String, dynamic>{
        'id': i,
        'name': i % 19 == 0
            ? null
            : i % 23 == 0
            ? 97
            : i % 3 == 0
            ? 'Group ${i % 7}'
            : 'Cộng đồng ${i % 11}',
      },
    );
    final original = [...rows];
    final projection = CommunityDirectoryProjection();
    for (final query in ['', 'group', 'cộng', '97', 'missing', '']) {
      final expected =
          rows
              .where(
                (room) => (room['name']?.toString() ?? '')
                    .toLowerCase()
                    .contains(query),
              )
              .toList()
            ..sort(
              (a, b) => (a['name']?.toString() ?? '').compareTo(
                b['name']?.toString() ?? '',
              ),
            );
      final actual = projection.select(rows, query);
      expect(actual, expected.map(same).toList());
      expect(projection.select(rows, query), same(actual));
    }
    expect(rows, original.map(same).toList());
  });

  test('directory projection invalidates on new snapshot, query and clear', () {
    final first = <String, dynamic>{'id': 1, 'name': 'Alpha'};
    final second = <String, dynamic>{'id': 2, 'name': 'Beta'};
    final source = [first, second];
    final projection = CommunityDirectoryProjection();
    final all = projection.select(source, '');
    expect(projection.select(source, 'alpha'), [same(first)]);
    expect(projection.select(source, ''), isNot(same(all)));
    final updated = <String, dynamic>{'id': 1, 'name': 'Gamma'};
    final next = [updated, second];
    final visible = projection.select(next, '');
    expect(visible, [same(second), same(updated)]);
    expect(projection.select(next, ''), same(visible));
    projection.clear();
    final rebuilt = projection.select(next, '');
    expect(rebuilt, isNot(same(visible)));
    expect(rebuilt, [same(second), same(updated)]);
    expect(projection.select([], ''), isEmpty);
  });

  test('empty feed returns empty and a single original stays unchanged', () {
    final row = <String, dynamic>{'id': 1};
    expect(collapseQuickReposts([]), isEmpty);
    expect(collapseQuickReposts([row]).single, same(row));
  });

  test(
    'original, quick repost, and quotes use distinct deduplication keys',
    () {
      final original = <String, dynamic>{'id': 7};
      final first = <String, dynamic>{
        'id': 8,
        'repostKind': 'quick',
        'originalPost': {'id': 7},
      };
      final repeated = <String, dynamic>{
        'id': 9,
        'repostKind': 'quick',
        'originalPost': {'id': 7},
      };
      final quote = <String, dynamic>{
        'id': 10,
        'repostKind': 'quote',
        'originalPost': {'id': 7},
      };
      final anotherQuote = <String, dynamic>{
        'id': 11,
        'repostKind': 'quote',
        'originalPost': {'id': 7},
      };
      final input = List<Map<String, dynamic>>.unmodifiable([
        first,
        original,
        repeated,
        quote,
        anotherQuote,
        original,
        quote,
      ]);
      expect(collapseQuickReposts(input), [
        same(first),
        same(original),
        same(quote),
        same(anotherQuote),
      ]);
      expect(input.length, 7);
    },
  );

  test(
    'quick repost without an original map retains its own post identity',
    () {
      final first = <String, dynamic>{'id': 7, 'repostKind': 'quick'};
      final repeated = <String, dynamic>{'id': 7, 'repostKind': 'quick'};
      final original = <String, dynamic>{'id': 8};
      final quick = <String, dynamic>{
        'id': 9,
        'repostKind': 'quick',
        'originalPost': {'id': 7},
      };
      expect(collapseQuickReposts([first, repeated, original, quick]), [
        same(first),
        same(original),
        same(quick),
      ]);
    },
  );

  test('overlapping pages preserve first references and all distinct IDs', () {
    final originals = List.generate(
      5000,
      (i) => <String, dynamic>{'id': i + 1},
    );
    final quick = List.generate(
      5000,
      (i) => <String, dynamic>{
        'id': 5001 + i,
        'repostKind': 'quick',
        'originalPost': {'id': i % 100 + 1},
      },
    );
    final page = List<Map<String, dynamic>>.unmodifiable([
      ...originals,
      ...quick,
    ]);
    final merged = [...page, ...page.skip(4500)];
    final collapsed = collapseQuickReposts(merged);
    expect(collapsed.length, 5100);
    for (var i = 0; i < 5000; i++) {
      expect(collapsed[i], same(originals[i]));
    }
    for (var i = 0; i < 100; i++) {
      expect(collapsed[5000 + i], same(quick[i]));
    }
    expect(page.length, 10000);
    expect(merged.length, 15500);
  });

  test('story groups preserve legacy row identity, order and priority', () {
    List<List<Map<String, dynamic>>> legacy(
      List<Map<String, dynamic>> stories,
      Set<int> seen,
      Object? username,
    ) {
      final byAuthor = <String, List<Map<String, dynamic>>>{};
      int time(Map<String, dynamic> story) =>
          DateTime.tryParse(
            story['createdAt']?.toString() ?? '',
          )?.millisecondsSinceEpoch ??
          0;
      for (final story in stories) {
        (byAuthor[story['author']?.toString() ?? ''] ??= []).add(story);
      }
      final groups = byAuthor.values.toList();
      for (final group in groups) {
        group.sort((a, b) => time(a).compareTo(time(b)));
      }
      bool own(List<Map<String, dynamic>> group) =>
          group.first['author'] == username;
      bool unseen(List<Map<String, dynamic>> group) =>
          group.any((story) => !seen.contains(story['id']));
      groups.sort((a, b) {
        if (own(a) != own(b)) return own(a) ? -1 : 1;
        if (unseen(a) != unseen(b)) return unseen(a) ? -1 : 1;
        return time(b.last).compareTo(time(a.last));
      });
      return groups;
    }

    final stories = <Map<String, dynamic>>[
      {'id': 1, 'author': 'me', 'createdAt': '2026-12-31T08:00:00Z'},
      {'id': 2, 'author': 'seen', 'createdAt': '2026-12-31T10:00:00Z'},
      {'id': 3, 'author': 'unseen', 'createdAt': 'invalid'},
      {'id': 4, 'author': 'unseen', 'createdAt': '2026-12-31T09:00:00Z'},
      {'id': 5, 'author': 'me', 'createdAt': '2026-12-31T08:00:00Z'},
      {'id': 6, 'author': null, 'createdAt': null},
      {'id': 7, 'author': 7, 'createdAt': '2026-12-31T09:00:00Z'},
      {'id': 8, 'author': '7', 'createdAt': '2026-12-31T09:00:00Z'},
      {'id': 9, 'author': 'another', 'createdAt': '2026-12-31T16:00:00+07:00'},
    ];
    for (var offset = 0; offset < stories.length; offset++) {
      final rows = [...stories.skip(offset), ...stories.take(offset)];
      for (final seen in [
        <int>{},
        {1, 2, 5},
        {for (var id = 1; id <= 9; id++) id},
      ]) {
        for (final username in ['me', 7, null]) {
          final expected = legacy(rows, seen, username);
          final actual = groupFeedStories(rows, seen, username);
          expect(actual, expected);
          for (var group = 0; group < actual.length; group++) {
            for (var index = 0; index < actual[group].length; index++) {
              expect(actual[group][index], same(expected[group][index]));
            }
          }
        }
      }
    }
    expect(groupFeedStories([], {}, 'me'), isEmpty);
    expect(
      groupFeedStories([stories.first], {}, 'me').single.single,
      same(stories.first),
    );
  });

  test('direct display projection preserves prior copied list behavior', () {
    final rows = <Map<String, dynamic>>[
      for (var i = 1; i <= 10000; i++)
        if (i % 3 == 0)
          {
            'id': i,
            'repostKind': 'quick',
            'originalPost': {'id': i % 100 + 1},
          }
        else
          {'id': i, 'repostKind': i % 2 == 0 ? 'quote' : null},
    ];
    for (final size in [0, 1, 15, 1000, 10000]) {
      final input = List<Map<String, dynamic>>.unmodifiable(rows.take(size));
      final old = collapseQuickReposts(filterFeedPosts(input));
      final direct = collapseQuickReposts(input);
      expect(direct.length, old.length);
      for (var i = 0; i < direct.length; i++) {
        expect(direct[i], same(old[i]));
      }
      expect(input.length, size);
    }
  });

  test('feed row index preserves first wire key across scan and index', () {
    final rows = <Map<String, dynamic>>[
      {'id': 7},
      {'id': '7'},
      {'id': null},
      {'id': 8},
    ];
    final index = FeedRowIndex(rows);
    for (var i = 0; i < 20; i++) {
      expect(index.indexOf('feed-row-7'), 0);
      expect(index.indexOf('feed-row-null'), 2);
      expect(index.indexOf('feed-row-8'), 3);
      expect(index.indexOf('feed-row-missing'), isNull);
    }
    expect(FeedRowIndex([]).indexOf('feed-row-7'), isNull);
    expect(FeedRowIndex([rows.last]).indexOf('feed-row-8'), 0);
  });

  test('row index matches legacy lookup on reordered large snapshots', () {
    final rows = <Map<String, dynamic>>[
      for (var i = 0; i < 10000; i++) {'id': i % 7000},
    ];
    for (final snapshot in [rows, rows.reversed.toList()]) {
      final index = FeedRowIndex(snapshot);
      for (var i = 0; i < 200; i++) {
        final key = 'feed-row-${(i * 97) % 10000}';
        final expected = snapshot.indexWhere((row) => feedRowKey(row) == key);
        expect(index.indexOf(key), expected < 0 ? null : expected);
      }
    }
    expect(rows.first['id'], 0);
  });
}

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
}

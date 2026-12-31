import 'package:flutter_test/flutter_test.dart';
import 'package:soco/presentation/feed_list_presenter.dart';

void main() {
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

import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/feed/models/feed_page_rows.dart';
import 'package:soco/models/json_readers.dart';

bool strictId(Object? id) => id is int && id > 0 && id <= 9007199254740991;

List<JsonMap> legacy(
  List<JsonMap> page,
  List<JsonMap> previous, {
  required bool strict,
}) {
  final seen = previous.map((row) => row['id']).toSet();
  return page
      .where((row) => (!strict || strictId(row['id'])) && seen.add(row['id']))
      .toList();
}

void main() {
  test('keeps first wire row and original object references', () {
    final page = <JsonMap>[
      {'id': 3, 'text': 'first'},
      {'id': 3, 'text': 'second'},
      {'id': 2},
      {'id': 1},
    ];
    final rows = uniqueFeedPageRows(
      page,
      existing: [
        {'id': 2},
      ],
    );
    expect(rows.map((row) => row['id']), [3, 1]);
    expect(identical(rows.first, page.first), isTrue);
    expect(page, hasLength(4));
  });

  test('raw ID equality and strict timeline policy remain distinct', () {
    final page = <JsonMap>[
      {},
      {'id': null},
      {'id': '1'},
      {'id': 1},
      {'id': 1.0},
      {'id': 0},
      {'id': -1},
      {'id': 9007199254740992},
    ];
    expect(uniqueFeedPageRows(page).map((row) => row['id']), [
      null,
      '1',
      1,
      0,
      -1,
      9007199254740992,
    ]);
    expect(
      uniqueFeedPageRows(page, acceptsId: strictId).map((row) => row['id']),
      [1],
    );
    expect(
      uniqueFeedPageRows(
        page,
        existing: [
          {'id': null},
          {'id': 1},
        ],
      ).map((row) => row['id']),
      ['1', 0, -1, 9007199254740992],
    );
  });

  test('duplicate-only and empty pages do not mutate prior accepted rows', () {
    final previous = <JsonMap>[
      {'id': 8},
      {'id': 7},
      {'id': 7},
    ];
    final page = <JsonMap>[
      {'id': 7},
      {'id': 8},
    ];
    expect(uniqueFeedPageRows(page, existing: previous), isEmpty);
    expect(uniqueFeedPageRows(const [], existing: previous), isEmpty);
    expect(previous.map((row) => row['id']), [8, 7, 7]);
  });

  test('seeded mixed rows match legacy projection in both policies', () {
    final random = Random(42);
    const ids = <Object?>[null, '2', -1, 0, 1, 1.0, 2, 3, 9007199254740992];
    for (var i = 0; i < 200; i++) {
      final oldCount = random.nextInt(30);
      final pageCount = random.nextInt(80);
      final old = <JsonMap>[
        for (var j = 0; j < oldCount; j++)
          {'id': ids[random.nextInt(ids.length)]},
      ];
      final page = <JsonMap>[
        for (var j = 0; j < pageCount; j++)
          {'id': ids[random.nextInt(ids.length)], 'row': j},
      ];
      for (final strict in [false, true]) {
        final actual = uniqueFeedPageRows(
          page,
          existing: old,
          acceptsId: strict ? strictId : null,
        );
        final expected = legacy(page, old, strict: strict);
        expect(actual, expected);
        for (var j = 0; j < actual.length; j++) {
          expect(identical(actual[j], expected[j]), isTrue);
        }
      }
    }
  });

  test('large overlapping pages preserve exact order and row identity', () {
    final old = <JsonMap>[
      for (var id = 1; id <= 10000; id++) {'id': id},
    ];
    final page = <JsonMap>[
      for (var id = 5000; id <= 15000; id++) {'id': id},
      {'id': 15000},
    ];
    final actual = uniqueFeedPageRows(page, existing: old, acceptsId: strictId);
    final expected = legacy(page, old, strict: true);
    expect(actual, expected);
    expect(actual.length, 5000);
    expect(identical(actual.first, page[5001]), isTrue);
  });

  test('replacement skips copying snapshots with no matching ID', () {
    final rows = <JsonMap>[
      {'id': 1},
      {'id': 2},
    ];
    expect(identical(replaceFeedRows(rows, {'id': 3}), rows), isTrue);
    final empty = <JsonMap>[];
    expect(identical(replaceFeedRows(empty, {'id': 9}), empty), isTrue);
  });

  test(
    'replacement preserves raw ID equality and all matching occurrences',
    () {
      final rows = <JsonMap>[
        {'id': 7, 'content': 'a'},
        {'id': '7', 'content': 'b'},
        {'id': 7.0, 'content': 'c'},
        {'id': 9},
      ];
      final updated = <String, dynamic>{'id': 7, 'content': 'new'};
      final result = replaceFeedRows(rows, updated);
      expect(identical(result, rows), isFalse);
      expect(identical(result[0], updated), isTrue);
      expect(identical(result[2], updated), isTrue);
      expect(identical(result[1], rows[1]), isTrue);
      expect(identical(result[3], rows[3]), isTrue);
      expect(rows[0]['content'], 'a');
      result.removeAt(0);
      expect(rows, hasLength(4));
    },
  );

  test(
    'matched row still yields independent list even if the object is identical',
    () {
      final row = <String, dynamic>{'id': 1};
      final rows = <JsonMap>[row];
      final replaced = replaceFeedRows(rows, row);
      expect(identical(replaced, rows), isFalse);
      expect(identical(replaced.single, row), isTrue);
    },
  );

  test(
    'replacement matches legacy projection on large and duplicate snapshots',
    () {
      final rows = <JsonMap>[
        for (var i = 0; i < 10000; i++) {'id': i % 5000, 'row': i},
      ];
      for (final id in [0, 1000, 4999, 5000, -1]) {
        final updated = <String, dynamic>{'id': id, 'saved': true};
        final expected = <JsonMap>[
          for (final row in rows)
            if (row['id'] == id) updated else row,
        ];
        final actual = replaceFeedRows(rows, updated);
        for (var i = 0; i < rows.length; i++) {
          expect(identical(actual[i], expected[i]), isTrue);
        }
      }
      final nullRows = <JsonMap>[
        {},
        {'id': null},
        {'id': 0},
      ];
      final update = <String, dynamic>{'content': 'new'};
      expect(replaceFeedRows(nullRows, update), [update, update, nullRows[2]]);
    },
  );

  test('removals affect only overlapping reads and retain unrelated rows', () {
    final reconciliation = FeedReadReconciliation();
    final first = reconciliation.begin();
    final second = reconciliation.begin();
    expect(first.hasRemovals, isFalse);
    reconciliation.removed(7);
    reconciliation.removed(7);
    final raw = <JsonMap>[
      {'id': 8},
      {'id': 7},
      {'id': 6},
      {'id': 7},
    ];
    expect(
      uniqueFeedPageRows(raw, acceptsId: first.accepts).map((row) => row['id']),
      [8, 6],
    );
    expect(raw.last['id'], 7); // Raw cursor is not changed by projection.
    expect(second.accepts(7), isFalse);
    reconciliation.end(first);
    final next = reconciliation.begin();
    expect(next.accepts(7), isTrue);
    reconciliation.removed(8);
    expect(first.accepts(8), isTrue);
    expect(second.accepts(8), isFalse);
    expect(next.accepts(8), isFalse);
    expect(next.accepts(7), isTrue);
    reconciliation.end(second);
    reconciliation.end(next);
    final fresh = reconciliation.begin();
    expect(fresh.hasRemovals, isFalse);
    reconciliation.end(fresh);
  });
}

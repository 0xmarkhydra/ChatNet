import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/feed/models/comment_relationships.dart';
import 'package:soco/models/json_readers.dart';

void main() {
  test('empty snapshot has no objects or relationships', () {
    final index = indexFeedCommentRelationships(const []);
    expect(index.byId, isEmpty);
    expect(index.replyCounts, isEmpty);
  });

  test('counts only direct replies and preserves raw ID equality', () {
    final comments = <JsonMap>[
      {'id': 1},
      {'id': 2, 'parentId': 1},
      {'id': 3, 'parentId': 1.0},
      {'id': 4, 'parentId': 2},
      {'id': 5, 'parentId': '1'},
      {'id': 2, 'parentId': 99},
      {'id': null, 'parentId': null},
    ];
    final index = indexFeedCommentRelationships(comments);
    expect(index.replyCounts[1], 2);
    expect(index.replyCounts[2], 1);
    expect(index.replyCounts['1'], 1);
    expect(index.replyCounts[99], 1);
    expect(index.replyCounts[null], 2);
    expect(index.byId[2], same(comments[5]));
    expect(index.byId[null], same(comments.last));
    for (final comment in comments) {
      expect(
        index.replyCounts[comment['id']] ?? 0,
        comments.where((row) => row['parentId'] == comment['id']).length,
      );
    }
  });

  test('large and reversed snapshots match legacy direct counts', () {
    final comments = <JsonMap>[
      for (var id = 1; id <= 10000; id++)
        {'id': id, 'parentId': id % 5 == 0 ? null : id ~/ 5},
    ];
    for (final snapshot in [comments, comments.reversed.toList()]) {
      final index = indexFeedCommentRelationships(snapshot);
      expect(index.byId.length, 10000);
      expect(index.replyCounts.values.reduce((a, b) => a + b), 10000);
      for (var id = 1; id <= 10000; id += 97) {
        expect(index.byId[id], same(comments[id - 1]));
        expect(
          index.replyCounts[id] ?? 0,
          snapshot.where((row) => row['parentId'] == id).length,
        );
      }
    }
  });

  test('depth first order survives duplicate IDs and ancestor cycles', () {
    JsonMap row(int id) => {'id': id};
    final root = row(1);
    final children = <Object?, List<JsonMap>>{
      1: [row(2), row(3)],
      2: [row(4), row(3), row(99)],
      4: [row(1), row(5)],
      3: [row(6)],
      6: [row(2)],
    };
    final ancestors = <Object?>{99};
    final actual = flattenFeedCommentBranch(
      root,
      ancestors,
      (id) => children[id] ?? const [],
    );
    expect(actual.map((row) => row['id']), [1, 2, 4, 5, 3, 6]);
    expect(ancestors, {99});
    expect(actual.first, same(root));
  });

  test('wide and deep branches preserve exact order at 10000 replies', () {
    final root = <String, dynamic>{'id': 0};
    final replies = <JsonMap>[
      for (var id = 1; id <= 10000; id++) {'id': id},
    ];
    final wide = flattenFeedCommentBranch(
      root,
      {},
      (id) => id == 0 ? replies : const [],
    );
    expect(wide, [root, ...replies]);
    final deep = flattenFeedCommentBranch(
      root,
      {},
      (id) => id is int && id >= 0 && id < replies.length
          ? [replies[id]]
          : const [],
    );
    expect(deep, [root, ...replies]);
  });

  test('mixed child order matches legacy front-list traversal', () {
    final root = <String, dynamic>{'id': 0};
    for (var shift = 0; shift < 20; shift++) {
      final children = <Object?, List<JsonMap>>{};
      for (var id = 1; id <= 200; id++) {
        final parent = (id - 1) ~/ (2 + shift % 6);
        (children[parent] ??= []).add({'id': id});
      }
      for (final rows in children.values) {
        if (shift.isEven) {
          rows.sort((a, b) => (b['id'] as int).compareTo(a['id'] as int));
        }
      }
      List<JsonMap> ordered(Object? id) => [...(children[id] ?? const [])];
      final expected = <JsonMap>[root];
      final visited = <Object?>{root['id']};
      final pending = ordered(root['id']);
      while (pending.isNotEmpty) {
        final next = pending.removeAt(0);
        if (!visited.add(next['id'])) continue;
        expected.add(next);
        pending.insertAll(0, ordered(next['id']));
      }
      expect(flattenFeedCommentBranch(root, {}, ordered), expected);
    }
  });
}

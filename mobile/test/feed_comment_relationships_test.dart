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
}

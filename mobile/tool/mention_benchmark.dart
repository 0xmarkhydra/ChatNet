import 'dart:io';

import 'package:soco/chat_mentions.dart';

/// Measures mention filtering on deterministic group-member fixtures.
void main() {
  const queries = ['n', 'ng', 'nguy', 'nguye', 'nguyen', 'nguyen1', 'zzz'];
  for (final count in [100, 1000, 5000, 10000]) {
    final members = [
      for (var i = 0; i < count; i++)
        MentionCandidate(
          userId: i + 1,
          username: 'nguyen$i',
          displayName: 'Nguyễn Thành Viên $i',
        ),
    ];
    int run() {
      var results = 0;
      for (final query in queries) {
        final text = '@$query';
        results += matchMentionMembers(
          members,
          text,
          findMentionQuery(text, text.length)!,
        ).length;
      }
      return results;
    }

    final cold = Stopwatch()..start();
    final expected = run();
    cold.stop();
    final warm = Stopwatch()..start();
    for (var i = 0; i < 5; i++) {
      if (run() != expected) throw StateError('Unstable benchmark results');
    }
    warm.stop();
    stdout.writeln(
      '$count members: cold ${cold.elapsedMicroseconds} us, '
      'warm mean ${warm.elapsedMicroseconds ~/ 5} us',
    );
  }
}

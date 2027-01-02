import 'dart:collection';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/chat_mention_text.dart';
import 'package:soco/chat_mentions.dart';

class _CountingMembers extends ListBase<MentionCandidate> {
  _CountingMembers(this.members);
  final List<MentionCandidate> members;
  int reads = 0;

  @override
  int get length => members.length;

  @override
  set length(int value) => throw UnsupportedError('read only');

  @override
  MentionCandidate operator [](int index) {
    reads++;
    return members[index];
  }

  @override
  void operator []=(int index, MentionCandidate value) =>
      throw UnsupportedError('read only');
}

void main() {
  const members = [
    MentionCandidate(
      username: 'linhnguyen',
      displayName: 'Linh Nguyễn',
      userId: 2,
    ),
    MentionCandidate(username: 'hoangnam', displayName: 'Hoàng Nam', userId: 4),
    MentionCandidate(username: 'thao', displayName: 'Phương Thảo', userId: 5),
  ];

  test('folds Vietnamese precomposed and decomposed vowels equivalently', () {
    expect(foldMentionText('\u0110\u1eb6ng Nguy\u1ec4n'), 'dang nguyen');
    expect(
      foldMentionText('D\u0301a\u0306\u0323ng Nguye\u0302\u0303n'),
      'dang nguyen',
    );
    expect(foldMentionText('\u00c1\u1ebe\u1ec8\u1ed8\u1eee\u1ef4'), 'aeiouy');
  });

  test('folding preserves unrelated characters and combining boundaries', () {
    final combining = String.fromCharCodes(
      List.generate(0x70, (index) => 0x300 + index),
    );
    expect(foldMentionText('A${combining}B'), 'ab');
    expect(
      foldMentionText('\u02ff\u0371\u{1f600}\u{10400}'),
      '\u02ff\u0371\u{1f600}\u{10428}',
    );
    expect(foldMentionText('  @A._-  '), '  @a._-  ');
    expect(foldMentionText(''), '');
  });
  test('mention begins only after whitespace, never inside email', () {
    expect(findMentionQuery('email@example.com', 17), isNull);
    expect(findMentionQuery('hello@hoangnam', 14), isNull);
    final query = findMentionQuery('Chào @hoan', 'Chào @hoan'.length);
    expect(query, isNotNull);
    expect(query!.query, 'hoan');
    expect(query.start, 5);
  });

  test('editing a mention in the middle replaces its entire suffix', () {
    const text = 'Mời @hoangnam tham dự';
    final query = findMentionQuery(text, 'Mời @hoa'.length)!;
    expect(query.start, 4);
    expect(query.end, 13);
    final edit = insertMention(text, query, 'linhnguyen');
    expect(edit.text, 'Mời @linhnguyen tham dự');
    expect(edit.cursor, 4 + '@linhnguyen'.length);
  });

  test('Vietnamese accent-insensitive matching and @all work as React', () {
    final query = findMentionQuery(
      'Xin chào @hoang',
      'Xin chào @hoang'.length,
    )!;
    final result = matchMentionMembers(members, 'Xin chào @hoang', query);
    expect(result.map((item) => item.username), ['hoangnam']);

    final allQuery = findMentionQuery('@', 1)!;
    final all = matchMentionMembers(members, '@', allQuery);
    expect(all.first.username, 'all');

    final filtered = findMentionQuery('@all @', '@all @'.length)!;
    final choices = matchMentionMembers(members, '@all @', filtered);
    expect(choices.any((item) => item.all), isFalse);
  });

  test(
    'picker retains case-insensitive sort order and limits for tied names',
    () {
      final candidates = List.generate(
        80,
        (index) => MentionCandidate(
          username: 'user$index',
          displayName: index % 3 == 0 ? 'Alpha' : 'repeated',
          userId: index,
        ),
      ).reversed.toList();
      final sorted = candidates.where((member) => member.userId != 1).toList()
        ..sort(
          (a, b) => a.displayName.toLowerCase().compareTo(
            b.displayName.toLowerCase(),
          ),
        );
      const text = '@user1 @';
      final active = findMentionQuery(text, text.length)!;
      final all = matchMentionMembers(candidates, text, active, limit: 81);
      expect(all.first.all, isTrue);
      expect(
        all.skip(1).map((member) => member.userId),
        sorted.map((member) => member.userId),
      );
      expect(
        matchMentionMembers(
          candidates,
          text,
          active,
          limit: 8,
        ).map((member) => member.userId),
        all.take(8).map((member) => member.userId),
      );
      expect(matchMentionMembers(candidates, text, active, limit: 0), isEmpty);
      expect(
        matchMentionMembers(candidates, text, active, limit: 1).single.all,
        isTrue,
      );
    },
  );
  test('already used members do not appear twice', () {
    final active = findMentionQuery('@hoangnam xin chào @ho', 22)!;
    final choices = matchMentionMembers(
      members,
      '@hoangnam xin chào @ho',
      active,
    );
    expect(choices.any((item) => item.username == 'hoangnam'), isFalse);
  });

  test(
    'mention text preserves whitespace and does not classify unknown tags',
    () {
      final parts = splitMessageMentions(
        'Xin chào @all! \n@linhnguyen và @unknown, a@hoangnam.com',
        members,
      );
      expect(parts.where((part) => part.isMention).map((part) => part.text), [
        '@all',
        '@linhnguyen',
      ]);
      expect(
        parts.map((part) => part.text).join(),
        'Xin chào @all! \n@linhnguyen và @unknown, a@hoangnam.com',
      );
    },
  );

  test('plain text, email and @all never read the member list', () {
    final counted = _CountingMembers(members);
    for (final text in ['', 'Hello', 'x@linhnguyen.com', 'Hi @ALL!']) {
      final parts = splitMessageMentions(text, counted);
      expect(parts.map((part) => part.text).join(), text);
      expect(
        parts.where((part) => part.isMention).length,
        text.contains('@ALL') ? 1 : 0,
      );
    }
    expect(counted.reads, 0);
  });

  test('named mentions reuse one member set and preserve casing', () {
    final counted = _CountingMembers(members);
    const text = '@LINHNGUYEN @all @unknown @hoangnam @LINHNGUYEN';
    final parts = splitMessageMentions(text, counted);
    expect(parts.map((part) => part.text).join(), text);
    expect(parts.where((part) => part.isMention).map((part) => part.text), [
      '@LINHNGUYEN',
      '@all',
      '@hoangnam',
      '@LINHNGUYEN',
    ]);
    expect(counted.reads, members.length);
  });
  testWidgets('@all rendering does not look up a member profile', (
    tester,
  ) async {
    final counted = _CountingMembers(members);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ChatMentionText(
            text: '@ALL',
            members: counted,
            style: const TextStyle(),
            onMemberTap: (_) => fail('@all cannot open a member profile'),
          ),
        ),
      ),
    );
    expect(counted.reads, 0);
  });

  testWidgets('read-only mention uses only the classification member set', (
    tester,
  ) async {
    final counted = _CountingMembers(members);
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ChatMentionText(
            text: '@LINHNGUYEN',
            members: counted,
            style: const TextStyle(),
          ),
        ),
      ),
    );
    expect(counted.reads, members.length);
  });

  testWidgets('interactive mention opens the first case-insensitive profile', (
    tester,
  ) async {
    const first = MentionCandidate(
      username: 'LINHNGUYEN',
      displayName: 'First',
      userId: 7,
    );
    const later = MentionCandidate(
      username: 'linhnguyen',
      displayName: 'Later',
      userId: 8,
    );
    MentionCandidate? opened;
    await tester.pumpWidget(
      Directionality(
        textDirection: TextDirection.ltr,
        child: Center(
          child: ChatMentionText(
            text: '@LinhNguyen',
            members: const [first, later],
            style: const TextStyle(),
            onMemberTap: (candidate) => opened = candidate,
          ),
        ),
      ),
    );
    await tester.tap(find.text('@LinhNguyen'));
    expect(opened, same(first));
  });
  test('insert appends a space only when next character is not whitespace', () {
    final atEnd = findMentionQuery('Hi @', 4)!;
    final result = insertMention('Hi @', atEnd, 'all');
    expect(result.text, 'Hi @all ');
    final beforeSpace = findMentionQuery('Hi @ ', 4)!;
    expect(insertMention('Hi @ ', beforeSpace, 'all').text, 'Hi @all ');
  });

  test('mention search uses the current member name after replacement', () {
    final text = '@nguyen';
    final query = findMentionQuery(text, text.length)!;
    const old = MentionCandidate(
      userId: 9,
      username: 'member',
      displayName: 'Nguyễn',
    );
    const updated = MentionCandidate(
      userId: 9,
      username: 'member',
      displayName: 'Trần',
    );
    expect(matchMentionMembers([old], text, query), [old]);
    expect(matchMentionMembers([updated], text, query), isEmpty);
  });
}

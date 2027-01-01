import 'package:flutter_test/flutter_test.dart';
import 'package:soco/presentation/friend_list_presenter.dart';

void main() {
  test('empty and single-row lists preserve the original input', () {
    final row = <String, dynamic>{'username': 'one', 'online': true};
    for (final filter in FriendListFilter.values) {
      expect(filterFriends([], filter: filter), isEmpty);
    }
    final input = List<Map<String, dynamic>>.unmodifiable([row]);
    expect(filterFriends(input).single, same(row));
    expect(filterFriends(input, query: 'missing'), isEmpty);
  });

  test('nickname takes precedence and Unicode search is case insensitive', () {
    final nickname = <String, dynamic>{
      'username': 'fixture',
      'displayName': 'Original',
      'nickname': 'Ánh',
    };
    final fallback = <String, dynamic>{
      'username': 'fallback',
      'displayName': 'Bình',
      'nickname': '',
    };
    final usernameOnly = <String, dynamic>{'username': 'Hòa'};
    final input = [nickname, fallback, usernameOnly];
    expect(filterFriends(input, query: '  ÁNH ').single, same(nickname));
    expect(filterFriends(input, query: 'original'), isEmpty);
    expect(filterFriends(input, query: 'fixture').single, same(nickname));
    expect(filterFriends(input, query: 'BÌNH').single, same(fallback));
    expect(filterFriends(input, query: 'HÒA').single, same(usernameOnly));
  });

  test('all ordering distinguishes known activity from unknown activity', () {
    final people = <Map<String, dynamic>>[
      {'username': 'z', 'offlineSince': 100},
      {'username': 'B', 'offlineSince': 200},
      {'username': 'a', 'offlineSince': 200},
      {'username': 'f', 'offlineSince': 4102444800},
      {'username': 'g', 'offlineSince': -1},
      {'username': 'h', 'offlineSince': '200'},
      {'username': 'm'},
      {'username': 'awake', 'online': true},
    ];
    final input = List<Map<String, dynamic>>.unmodifiable(
      people.map(Map<String, dynamic>.unmodifiable),
    );
    final result = filterFriends(input);
    expect(result.map((p) => p['username']), [
      'awake',
      'a',
      'B',
      'z',
      'f',
      'g',
      'h',
      'm',
    ]);
    for (final row in result) {
      expect(
        row,
        same(input.singleWhere((p) => p['username'] == row['username'])),
      );
    }
    expect(input.map((p) => p['username']), [
      'z',
      'B',
      'a',
      'f',
      'g',
      'h',
      'm',
      'awake',
    ]);
  });

  test('online and favorite filters preserve input order and aliases', () {
    final people = <Map<String, dynamic>>[
      {'username': 'z', 'online': true, 'favorite': true},
      {'username': 'a', 'online': true, 'isFavorite': true},
      {'username': 'b', 'favorite': true, 'isFavorite': false},
      {'username': 'c', 'online': false, 'favorite': false},
    ];
    final online = filterFriends(people, filter: FriendListFilter.online);
    final favorites = filterFriends(people, filter: FriendListFilter.favorites);
    expect(online, [same(people[0]), same(people[1])]);
    expect(favorites, [same(people[0]), same(people[1]), same(people[2])]);
    expect(
      filterFriends(people, filter: FriendListFilter.favorites, query: '  B  '),
      [same(people[2])],
    );
  });

  test(
    'large list preserves every original row and deterministic distinct keys',
    () {
      final people = List<Map<String, dynamic>>.unmodifiable(
        List.generate(
          10000,
          (i) => Map<String, dynamic>.unmodifiable({
            'username': 'fixture${(9999 - i).toString().padLeft(4, '0')}',
            'offlineSince': 100,
            'isFavorite': i.isEven,
          }),
        ),
      );
      final sorted = filterFriends(people);
      final favorites = filterFriends(
        people,
        filter: FriendListFilter.favorites,
      );
      expect(sorted.length, people.length);
      expect(favorites.length, 5000);
      for (var i = 0; i < people.length; i++) {
        expect(sorted[i], same(people[people.length - 1 - i]));
        if (i.isEven) expect(favorites[i ~/ 2], same(people[i]));
      }
      expect(people.first['username'], 'fixture9999');
    },
  );
}

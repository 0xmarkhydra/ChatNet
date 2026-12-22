import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/i18n/screen_messages.dart';
import 'package:soco/models/contact_models.dart';
import 'package:soco/presentation/friend_list_presenter.dart';

void main() {
  test('active friends precede recent, older and unknown offline times', () {
    final people = <Map<String, dynamic>>[
      {'username': 'amy'},
      {'username': 'bob', 'offlineSince': 100},
      {'username': 'zoe', 'online': true},
      {'username': 'dan', 'offlineSince': 200},
      {'username': 'cam', 'offlineSince': 200},
      {'username': 'eve', 'blockedByMe': true, 'offlineSince': 300},
    ];
    expect(filterFriends(people).map((p) => p['username']), [
      'zoe',
      'cam',
      'dan',
      'bob',
      'amy',
      'eve',
    ]);
    people.first['online'] = true;
    expect(filterFriends(people).first, same(people.first));
  });

  final now = DateTime.utc(2026, 12, 17);
  final epoch = now.millisecondsSinceEpoch ~/ 1000;
  String label(Map<String, dynamic> person, [String locale = 'vi']) =>
      friendPresenceLabel(person, now, (key) => screenMessages[locale]![key]!);

  test('offline time uses elapsed units and a strict seven-day cutoff', () {
    for (final entry in {
      -1: 'Ngoại tuyến',
      0: 'Vừa xong',
      59: 'Vừa xong',
      60: '1 phút trước',
      3599: '59 phút trước',
      3600: '1 giờ trước',
      86399: '23 giờ trước',
      86400: '1 ngày trước',
      604799: '6 ngày trước',
      604800: '7 ngày trước',
      604801: 'Ngoại tuyến',
    }.entries) {
      expect(label({'offlineSince': epoch - entry.key}), entry.value);
    }
  });

  test('friend data preserves timestamps and respects visibility', () {
    final friend = FriendConnection.fromJson({
      'id': 7,
      'username': 'linh',
      'displayName': 'Linh',
      'status': 'accepted',
      'online': false,
      'offlineSince': epoch - 120,
    });
    expect(label(friend.toJson()), '2 phút trước');
    expect(label(friend.copyWith(online: true).toJson()), 'Đang hoạt động');
    expect(label(friend.copyWith(offlineSince: null).toJson()), 'Ngoại tuyến');
    expect(label(friend.copyWith(blockedByMe: true).toJson()), 'Ngoại tuyến');
    expect(
      label(friend.copyWith(blockedByOther: true).toJson()),
      'Ngoại tuyến',
    );
    for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
      expect(label(friend.toJson(), locale), contains('2'));
    }
  });
}

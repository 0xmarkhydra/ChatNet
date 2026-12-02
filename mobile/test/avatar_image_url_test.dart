import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/models/chat_models.dart';
import 'package:soco/widgets.dart';

void main() {
  test('conversation retains existing group photo and members', () {
    final data = <String, dynamic>{
      'id': 42,
      'type': 'group',
      'name': 'Group',
      'memberCount': 3,
      'unreadCount': 0,
      'lastMessage': '',
      'online': false,
      'createdAt': '2026-01-01T00:00:00Z',
      'avatarUrl': 'https://storage.example.test/group.png?sig=123',
      'avatarMembers': ['one', 'two', 'three'],
    };
    final group = Conversation.fromJson(data).copyWith(unreadCount: 1);
    expect(group.avatarUrl, data['avatarUrl']);
    expect(group.avatarMembers, data['avatarMembers']);
    expect(group.toJson()['avatarUrl'], data['avatarUrl']);
    expect(group.toJson()['avatarMembers'], data['avatarMembers']);
    expect(group.copyWith(avatarUrl: null).avatarUrl, isNull);
  });

  test('empty avatar URL falls back to the actual account username', () {
    expect(
      avatarImageUrl(name: 'Display Name', username: 'ab', imageUrl: ' '),
      profileAssetUrl('ab', 'avatar'),
    );
    expect(
      avatarImageUrl(name: 'Display Name', username: 'user.name'),
      profileAssetUrl('user.name', 'avatar'),
    );
  });

  test('signed and relative avatar URLs preserve query parameters', () {
    const signed = 'https://storage.example.test/photo.png?sig=a%2Bb';
    expect(
      avatarImageUrl(name: 'Group', group: true, imageUrl: signed),
      signed,
    );
    expect(
      resolveAvatarImageUrl('/images/group.png?v=2'),
      Uri.parse(Api.baseUrl).resolve('/images/group.png?v=2').toString(),
    );
  });

  test('missing group photo or disabled profile lookup uses fallback', () {
    expect(avatarImageUrl(name: 'Group', group: true, imageUrl: ''), isNull);
    expect(avatarImageUrl(name: 'User', fetchProfileImage: false), isNull);
    expect(resolveAvatarImageUrl('javascript:alert(1)'), isNull);
    expect(avatarImageUrl(name: ' ', username: ''), isNull);
  });

  testWidgets('avatar uses profile URL and keeps initials while loading', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: UserAvatar(name: 'Display Name', username: 'ab', imageUrl: ''),
      ),
    );
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as NetworkImage).url, profileAssetUrl('ab', 'avatar'));
    expect(find.text('DN'), findsOneWidget);
  });
}

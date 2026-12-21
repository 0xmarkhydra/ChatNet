import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/soco_story_ring.dart';
import 'package:soco/models/feed_models.dart';
import 'package:soco/presentation/chat_rich_media.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/widgets.dart';

void main() {
  testWidgets(
    'personal avatars default to circles; group shape stays unchanged',
    (tester) async {
      await tester.pumpWidget(
        const MaterialApp(
          home: Column(
            children: [
              UserAvatar(
                key: ValueKey('personal'),
                name: 'Linh',
                online: true,
                storyStatus: AvatarStoryStatus.unseen,
                fetchProfileImage: false,
              ),
              UserAvatar(
                key: ValueKey('group'),
                name: 'Team',
                group: true,
                fetchProfileImage: false,
              ),
              UserAvatar(
                key: ValueKey('round-group'),
                name: 'Team',
                group: true,
                circular: true,
                fetchProfileImage: false,
              ),
            ],
          ),
        ),
      );
      BoxDecoration background(String key) =>
          tester
                  .widget<DecoratedBox>(
                    find
                        .descendant(
                          of: find.byKey(ValueKey(key)),
                          matching: find.byType(DecoratedBox),
                        )
                        .first,
                  )
                  .decoration
              as BoxDecoration;
      expect(background('personal').shape, BoxShape.circle);
      expect(background('personal').borderRadius, isNull);
      expect(background('group').shape, BoxShape.rectangle);
      expect(background('round-group').shape, BoxShape.circle);
      // The unseen ring is now the shared gradient SocoStoryRing.
      expect(
        tester.widget(find.byKey(const ValueKey('avatar-story-unseen'))),
        isA<SocoStoryRing>(),
      );
    },
  );

  testWidgets('avatar fallback matches PWA initials and group symbol', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            UserAvatar(name: 'Alex', fetchProfileImage: false),
            UserAvatar(name: 'Nguyễn Minh Thắng', fetchProfileImage: false),
            UserAvatar(name: '', fetchProfileImage: false),
            UserAvatar(name: 'Team', group: true, fetchProfileImage: false),
          ],
        ),
      ),
    );
    expect(find.text('AL'), findsOneWidget);
    expect(find.text('NT'), findsOneWidget);
    expect(find.text('?'), findsOneWidget);
    // Groups show the Lucide "users" glyph instead of the old emoji.
    expect(
      find.byWidgetPredicate(
        (widget) => widget is AppIcon && widget.icon == LucideIcons.users,
      ),
      findsOneWidget,
    );
  });

  test('GIPHY-only previews match PWA without rewriting normal links', () {
    const gif = 'https://media1.giphy.com/media/abc/giphy.gif';
    expect(conversationMessagePreview(gif), 'Đã gửi một sticker');
    expect(conversationMessagePreview(gif, reply: true), '[Sticker]');
    expect(conversationMessagePreview('Link: $gif'), 'Link: $gif');
    const normal = 'https://example.com/a.gif';
    expect(conversationMessagePreview(normal), normal);
  });

  test('story status ignores expired items and unseen takes precedence', () {
    final now = DateTime.utc(2026, 11, 30);
    Story story(int id, String author, DateTime expiry) => Story(
      id: id,
      author: author,
      createdAt: now.toIso8601String(),
      expiresAt: expiry.toIso8601String(),
    );
    final later = now.add(const Duration(hours: 1));
    final stories = [
      story(1, 'linh', later),
      story(2, 'linh', later),
      story(3, 'alex', later),
      story(4, 'expired', now),
    ];
    expect(avatarStoryStatuses(stories, {1, 3}, now), {
      'linh': AvatarStoryStatus.unseen,
      'alex': AvatarStoryStatus.seen,
    });
    expect(
      avatarStoryStatuses(stories, {1, 2, 3}, now)['linh'],
      AvatarStoryStatus.seen,
    );
  });

  testWidgets('story ring coexists with online status and excludes groups', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Column(
          children: [
            UserAvatar(
              name: 'Linh',
              online: true,
              storyStatus: AvatarStoryStatus.unseen,
              fetchProfileImage: false,
            ),
            UserAvatar(
              name: 'Alex',
              storyStatus: AvatarStoryStatus.seen,
              fetchProfileImage: false,
            ),
            UserAvatar(
              name: 'Team',
              group: true,
              storyStatus: AvatarStoryStatus.unseen,
              fetchProfileImage: false,
            ),
          ],
        ),
      ),
    );
    expect(find.byKey(const ValueKey('avatar-story-unseen')), findsOneWidget);
    expect(find.byKey(const ValueKey('avatar-story-seen')), findsOneWidget);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/soco_story_ring.dart';
import 'package:soco/models/feed_models.dart';
import 'package:soco/presentation/conversation_avatar.dart';
import 'package:soco/presentation/chat_rich_media.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/widgets.dart';

import 'support/rendered_contrast.dart';

void main() {
  testWidgets('CH-01a inbox uses compact rows and keeps unread and topics', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    api.rooms.firstWhere((room) => room['id'] == 2)['unreadCount'] = 7;
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    final direct = find.byKey(const ValueKey('rail-room-2'));
    final group = find.byKey(const ValueKey('rail-room-1'));
    expect(tester.getSize(direct).height, 66);
    expect(tester.getSize(group).height, 73);
    expect(
      tester.getSize(
        find.descendant(
          of: direct,
          matching: find.byType(ConversationAvatarView),
        ),
      ),
      const Size.square(48),
    );
    final badge = find.byKey(const ValueKey('rail-unread-2'));
    expect(
      find.descendant(of: badge, matching: find.text('7')),
      findsOneWidget,
    );
    final topics = tester.widget<Text>(
      find.byKey(const ValueKey('rail-topic-1')),
    );
    expect(topics.data, contains('Thiết kế UI'));
    expect(topics.maxLines, 1);
    expect(topics.overflow, TextOverflow.ellipsis);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });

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
      final ring = find.byKey(const ValueKey('avatar-story-unseen'));
      expect(tester.getSize(ring), const Size.square(58));
      expect(tester.widget<SocoStoryRing>(ring).thickness, .062);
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
    // Group fallbacks use the shared Lucide icon set.
    expect(find.byIcon(LucideIcons.users), findsOneWidget);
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
  for (final dark in [false, true]) {
    testWidgets(
      'CH-01l text and unread counts are legible at 320px (dark=$dark)',
      (tester) async {
        final previous = darkModeNotifier.value;
        FlutterSecureStorage.setMockInitialValues({
          'soco.theme.dark': dark ? '1' : '0',
        });
        addTearDown(() {
          darkModeNotifier.value = previous;
          FlutterSecureStorage.setMockInitialValues({});
        });
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        tester.binding.platformDispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(
          tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
        );
        final api = DemoApi()..stories.clear();
        api.rooms.firstWhere((r) => r['id'] == 2)['unreadCount'] = 7;
        api.rooms.firstWhere((r) => r['id'] == 3)
          ..['unreadCount'] = 8
          ..['muted'] = true;
        await tester.pumpWidget(SocoApp(api: api));
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        final row = find.byKey(const ValueKey('rail-room-2'));
        final matches = find.ancestor(
          of: row,
          matching: find.byWidgetPredicate(
            (w) => w is ColorFiltered && w.colorFilter == darkModeFilter,
          ),
        );
        expect(matches, dark ? findsOneWidget : findsNothing);
        final filter = dark
            ? tester.widget<ColorFiltered>(matches).colorFilter
            : null;
        final background = tester
            .widget<Material>(
              find
                  .ancestor(
                    of: row,
                    matching: find.byWidgetPredicate(
                      (w) => w is Material && w.color != null,
                    ),
                  )
                  .first,
            )
            .color!;

        final ratios = <String, double>{};
        Future<void> readable(Color ink, Color paper, String label) async {
          final ratio = await tester.runAsync(
            () => renderedContrast(ink, paper, filter),
          );
          ratios[label] = ratio!;
        }

        final title = find.descendant(
          of: row,
          matching: find.text('Linh Nguyễn'),
        );
        expect(title, findsOneWidget);
        await readable(
          tester.widget<Text>(title).style!.color!,
          background,
          'room name',
        );
        final preview = tester.widget<Text>(
          find.byKey(const ValueKey('rail-preview-2')),
        );
        expect(preview.textSpan!.toPlainText(), contains('bảng màu mới'));
        await readable(
          preview.textSpan!.style!.color!,
          background,
          'message preview',
        );

        Future<void> checkBadges(String layout) async {
          for (final (id, count) in [(2, '7'), (3, '8')]) {
            final badge = find.byKey(ValueKey('rail-unread-$id'));
            final value = find.descendant(
              of: badge,
              matching: find.text(count),
            );
            expect(value, findsOneWidget);
            final fill =
                tester.widget<Container>(badge).decoration! as BoxDecoration;
            await readable(
              tester.widget<Text>(value).style!.color!,
              fill.color!,
              '$layout badge $id',
            );
          }
        }

        expect(
          find.descendant(
            of: find.byKey(const ValueKey('rail-room-3')),
            matching: find.byIcon(Icons.notifications_off_outlined),
          ),
          findsOneWidget,
        );
        await checkBadges('list');
        await tester.tap(find.byKey(const ValueKey('rail-room-1')));
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        expect(find.byKey(const ValueKey('mobile-channel-0')), findsOneWidget);
        await checkBadges('compact');
        expect(
          ratios.entries.where((entry) => entry.value < 4.5),
          isEmpty,
          reason: 'Inbox foreground/background pairs (dark=$dark)',
        );
        expect(tester.takeException(), isNull);
        await tester.tap(find.byKey(const ValueKey('topic-group-back')));
        await tester.pumpAndSettle();
        await tester.tap(row.hitTestable());
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('conversation-header')),
          findsOneWidget,
        );
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }
}

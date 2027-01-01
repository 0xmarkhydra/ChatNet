import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/widgets.dart' show UserAvatar;

void main() {
  Future<void> openDetail(
    WidgetTester tester, {
    bool quick = false,
    bool dark = false,
    List<Map<String, Object?>> comments = const [],
    Size size = const Size(390, 844),
  }) async {
    tester.view.physicalSize = size;
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: dark ? buildSocoDarkTheme() : null,
          home: FeedPostDetail(
            api: api,
            initialPost: {
              'id': 1,
              'author': 'alex',
              'content': 'Hello',
              'likes': 0,
              'commentCount': 42,
              'comments': comments,
              if (quick) 'repostKind': 'quick',
            },
            onUpdate: (_) {},
            onShare: (_) async {},
            onPostAction: (_, _) async {},
            onCommentAction: (_, _, _) async => null,
          ),
        ),
      ),
    );
    // DemoApi resolves preferences on a 160 ms timer; settling frames alone
    // does not drain a timer that has not scheduled a frame yet.
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'DM-13 comment metadata uses readable colors on the OLED surface',
    (tester) async {
      await openDetail(
        tester,
        dark: true,
        comments: const [
          {
            'id': 71,
            'author': 'root-user',
            'content': 'Thread root',
            'likes': 3,
          },
        ],
      );
      final row = find.byKey(const ValueKey('post-comment-71'));
      final count = tester.widget<Text>(
        find.descendant(of: row, matching: find.text('3')),
      );
      final overflow = tester.widget<PopupMenuButton<String>>(
        find.byKey(const ValueKey('post-comment-menu-71')),
      );
      expect(count.style?.color, SovoDark.text2);
      expect(overflow.style?.foregroundColor?.resolve({}), SovoDark.text2);
      final foreground = count.style!.color!.computeLuminance();
      final background = SovoDark.surface.computeLuminance();
      expect(
        (foreground + .05) / (background + .05),
        greaterThanOrEqualTo(4.5),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('thread shows total comment count and heart reaction', (
    tester,
  ) async {
    await openDetail(tester);
    expect(find.byIcon(LucideIcons.heart), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('post-detail-focus-comment')),
        matching: find.text('42'),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('post-detail-like')),
        matching: find.text('0'),
      ),
      findsNothing,
    );
  });

  testWidgets('quick repost has no separate discussion or like action', (
    tester,
  ) async {
    await openDetail(tester, quick: true);
    expect(find.byKey(const ValueKey('post-detail-share')), findsOneWidget);
    expect(find.byKey(const ValueKey('post-detail-like')), findsNothing);
    expect(
      find.byKey(const ValueKey('post-detail-comment-input')),
      findsNothing,
    );
  });
  testWidgets(
    'direct reply counts stay consistent in list and focused thread',
    (tester) async {
      await openDetail(
        tester,
        comments: const [
          {'id': 71, 'author': 'root-user', 'content': 'Root'},
          {'id': 72, 'parentId': 71, 'author': 'one', 'content': 'First'},
          {'id': 73, 'parentId': 71, 'author': 'two', 'content': 'Second'},
          {'id': 74, 'parentId': 72, 'author': 'three', 'content': 'Nested'},
        ],
      );
      Finder replyAction(int id) =>
          find.byKey(ValueKey('post-comment-reply-$id'));
      Finder count(int id, String value) =>
          find.descendant(of: replyAction(id), matching: find.text(value));
      expect(count(71, '2'), findsOneWidget);
      expect(count(72, '1'), findsOneWidget);
      await tester.ensureVisible(replyAction(71));
      await tester.tap(replyAction(71));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('comment-detail-page')), findsOneWidget);
      expect(count(71, '2'), findsOneWidget);
      expect(count(72, '1'), findsOneWidget);
      expect(
        find.descendant(of: replyAction(73), matching: find.byType(Text)),
        findsNothing,
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'collapsed reply preview restores the same order after expansion',
    (tester) async {
      await openDetail(
        tester,
        size: const Size(390, 1200),
        comments: const [
          {'id': 71, 'author': 'root', 'content': 'Root'},
          {'id': 72, 'parentId': 71, 'author': 'first', 'content': 'First'},
          {'id': 73, 'parentId': 71, 'author': 'second', 'content': 'Second'},
          {'id': 74, 'parentId': 72, 'author': 'third', 'content': 'Third'},
        ],
      );
      Finder row(int id) => find.byKey(ValueKey('post-comment-$id'));
      final toggle = find.byKey(const ValueKey('post-comment-replies-71'));
      final preview = find.byKey(
        const ValueKey('post-comment-reply-preview-71'),
      );
      expect(row(71), findsOneWidget);
      expect(row(72), findsOneWidget);
      expect(row(73), findsNothing);
      expect(row(74), findsNothing);
      expect(preview, findsOneWidget);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      expect(toggle.hitTestable(), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      for (final id in [71, 72, 73, 74]) {
        expect(row(id), findsOneWidget);
      }
      expect(
        tester.getTopLeft(row(72)).dy,
        lessThan(tester.getTopLeft(row(73)).dy),
      );
      expect(
        tester.getTopLeft(row(73)).dy,
        lessThan(tester.getTopLeft(row(74)).dy),
      );
      expect(preview, findsNothing);
      await tester.ensureVisible(toggle);
      await tester.pumpAndSettle();
      expect(toggle.hitTestable(), findsOneWidget);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(row(72), findsOneWidget);
      expect(row(73), findsNothing);
      expect(row(74), findsNothing);
      expect(preview, findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('FigCraft thread keeps the reply indented and composer usable', (
    tester,
  ) async {
    await openDetail(
      tester,
      size: const Size(320, 568),
      comments: const [
        {'id': 71, 'author': 'root-user', 'content': 'Root fixture'},
        {
          'id': 72,
          'parentId': 71,
          'author': 'reply-user',
          'content': 'Reply fixture',
        },
      ],
    );
    Finder avatar(int id) => find.descendant(
      of: find.byKey(ValueKey('post-comment-$id')),
      matching: find.byType(UserAvatar),
    );
    final root = avatar(71);
    final reply = avatar(72);
    expect(tester.widget<UserAvatar>(root).size, 32);
    expect(tester.widget<UserAvatar>(reply).size, 26);
    expect(
      tester.getTopLeft(reply).dx,
      greaterThan(tester.getTopLeft(root).dx),
    );
    expect(
      tester
          .getSize(find.byKey(const ValueKey('post-detail-composer-pill')))
          .height,
      greaterThanOrEqualTo(52),
    );
    expect(
      find.byKey(const ValueKey('post-detail-comment-input')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/widgets/feed_post_media.dart';

void main() {
  testWidgets(
    'reply opens comment detail and Back restores the previous draft',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      api.posts.first['comments'] = <Json>[
        {
          'id': 10,
          'author': 'linhnguyen',
          'authorDisplayName': 'Linh Nguyễn',
          'content': 'Bình luận gốc',
        },
        {
          'id': 11,
          'parentId': 10,
          'author': 'alexchen',
          'authorDisplayName': 'Alex Chen',
          'content': 'Phản hồi đầu tiên',
        },
        {
          'id': 12,
          'parentId': 11,
          'author': 'thao',
          'authorDisplayName': 'Phương Thảo',
          'likes': 2,
          'content': '@alexchen Phản hồi cấp sâu',
        },
        {'id': 9, 'author': 'another', 'content': 'Bình luận khác'},
      ];
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: buildSocoTheme(),
            builder: (_, child) => ShadTheme(
              data: socoShadTheme,
              child: ShadAppBuilder(child: child),
            ),
            home: FeedPostDetail(
              api: api,
              initialPost: api.posts.first,
              onUpdate: (_) {},
              onShare: (_) async {},
              onPostAction: (_, _) async {},
              onCommentAction: (_, _, _) async => null,
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final toggle = find.byKey(const ValueKey('post-comment-replies-10'));
      final preview = find.byKey(
        const ValueKey('post-comment-reply-preview-10'),
      );
      expect(preview, findsOneWidget);
      expect(find.text('Hiển thị câu trả lời'), findsOneWidget);
      expect(find.byKey(const ValueKey('post-comment-11')), findsOneWidget);
      expect(find.byKey(const ValueKey('post-comment-12')), findsNothing);
      await Scrollable.ensureVisible(tester.element(toggle), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(
        find.text('Alex Chen Phản hồi cấp sâu', findRichText: true),
        findsOneWidget,
      );
      expect(
        find.textContaining('@alexchen', findRichText: true),
        findsNothing,
      );
      expect(preview, findsNothing);
      expect(find.text('Thu gọn phản hồi'), findsOneWidget);

      await Scrollable.ensureVisible(tester.element(toggle), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('post-comment-12')), findsNothing);
      expect(preview, findsOneWidget);

      await Scrollable.ensureVisible(tester.element(toggle), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(toggle);
      await tester.pumpAndSettle();

      final input = find.byKey(const ValueKey('post-detail-comment-input'));
      await tester.enterText(input, 'Bản nháp gốc');
      final reply = find.byKey(const ValueKey('post-comment-reply-12'));
      await Scrollable.ensureVisible(tester.element(reply), alignment: .4);
      await tester.pumpAndSettle();
      await tester.tap(reply);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const PageStorageKey('post-detail-comment-12')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('post-comment-10')), findsOneWidget);
      expect(find.text('Bình luận khác'), findsNothing);
      expect(find.byKey(const ValueKey('comment-detail-page')), findsOneWidget);
      expect(
        find.byKey(const ValueKey('post-detail-original-article')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('post-detail-focus-comment')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('post-detail-reactions')), findsNothing);
      expect(find.byKey(const ValueKey('comment-detail-sort')), findsNothing);
      expect(
        find.byKey(const ValueKey('comment-detail-reactions')),
        findsOneWidget,
      );
      expect(find.text('Phương Thảo'), findsOneWidget);
      expect(find.text('Trả lời @thao'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText))
            .focusNode
            .hasFocus,
        isTrue,
      );
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).last)
            .controller
            .text,
        isEmpty,
      );
      await tester.enterText(input, 'Đồng ý');
      final parentReply = find.byKey(const ValueKey('post-comment-reply-11'));
      await Scrollable.ensureVisible(
        tester.element(parentReply),
        alignment: .4,
      );
      await tester.pumpAndSettle();
      await tester.tap(parentReply);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const PageStorageKey('post-detail-comment-11')),
        findsOneWidget,
      );
      expect(find.byKey(const ValueKey('comment-detail-sort')), findsOneWidget);

      final back = find.byKey(const ValueKey('close-post-detail'));
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const PageStorageKey('post-detail-comment-12')),
        findsOneWidget,
      );
      expect(
        tester.widget<EditableText>(find.byType(EditableText)).controller.text,
        'Đồng ý',
      );
      await tester.tap(find.byKey(const ValueKey('post-detail-send-comment')));
      await tester.pumpAndSettle();

      final submitted = (api.posts.first['comments'] as List).last as Json;
      expect(submitted['parentId'], 12);
      expect(submitted['content'], 'Đồng ý');
      expect(
        find.byKey(const PageStorageKey('post-detail-comment-12')),
        findsOneWidget,
      );
      expect(find.text('Đồng ý', findRichText: true), findsOneWidget);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const PageStorageKey('post-detail-content')),
        findsOneWidget,
      );
      expect(find.text('Bình luận khác'), findsOneWidget);
      expect(
        tester
            .widget<EditableText>(find.byType(EditableText).last)
            .controller
            .text,
        'Bản nháp gốc',
      );
    },
  );

  testWidgets(
    'image viewer opens the selected image and swipes one at a time',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Center(
              child: SizedBox(
                width: 390,
                child: FeedPostMedia(
                  items: [
                    {'kind': 'image', 'url': 'https://example.test/one.png'},
                    {'kind': 'image', 'url': 'https://example.test/two.png'},
                    {'kind': 'image', 'url': 'https://example.test/three.png'},
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      final second = find.byKey(const ValueKey('feed-media-1'));
      // TH-01: every carousel slide carries its own position pill.
      expect(find.text('1/3'), findsOneWidget);
      expect(
        find.byKey(const ValueKey('feed-media-counter-0')),
        findsOneWidget,
      );
      tester
          .state<ScrollableState>(find.byType(Scrollable))
          .position
          .jumpTo(340);
      await tester.pumpAndSettle();
      await tester.tap(second);
      await tester.pumpAndSettle();
      final image = find.byKey(const ValueKey('feed-gallery-image-1'));
      expect(image, findsOneWidget);
      expect(find.text('2 / 3'), findsOneWidget);
      await tester.dragFrom(const Offset(440, 300), const Offset(-170, 0));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('feed-gallery-image-2')),
        findsOneWidget,
      );
      expect(find.text('3 / 3'), findsOneWidget);
      await tester.dragFrom(const Offset(440, 200), const Offset(0, 170));
      await tester.pumpAndSettle();
      expect(find.byType(FeedImageViewer), findsNothing);
    },
  );
}

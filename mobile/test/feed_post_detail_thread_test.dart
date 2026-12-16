import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/feed_post_detail.dart';

void main() {
  Future<void> openDetail(WidgetTester tester, {bool quick = false}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
        home: FeedPostDetail(
          api: api,
          initialPost: {
            'id': 1,
            'author': 'alex',
            'content': 'Hello',
            'likes': 0,
            'commentCount': 42,
            'comments': [],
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
    await tester.pumpAndSettle();
    // Demo preferences finish on the fake clock, even without another frame.
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
  }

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
}
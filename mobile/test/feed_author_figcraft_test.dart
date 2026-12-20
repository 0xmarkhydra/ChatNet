import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/feed/presentation/widgets/feed_post_author_line.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/feed_visitor_profile.dart';
import 'package:soco/widgets.dart';

void main() {
  testWidgets('FD-01b stacked metadata survives large text on narrow width', (
    tester,
  ) async {
    var authorClicks = 0;
    var timeClicks = 0;
    const name = 'Tên tác giả rất dài cần thu gọn';
    const time = '14 phút trước';
    await tester.pumpWidget(
      MaterialApp(
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(
            context,
          ).copyWith(textScaler: TextScaler.linear(1.6)),
          child: child!,
        ),
        home: Scaffold(
          body: SizedBox(
            width: 160,
            child: FeedPostAuthorLine(
              name: name,
              time: time,
              visibility: null,
              stacked: true,
              onAuthorTap: () => authorClicks++,
              onTimeTap: () => timeClicks++,
            ),
          ),
        ),
      ),
    );
    final author = find.text(name);
    final timestamp = find.text(time);
    expect(
      tester.getTopLeft(timestamp).dy,
      greaterThan(tester.getTopLeft(author).dy),
    );
    expect(tester.widget<Text>(author).overflow, TextOverflow.ellipsis);
    await tester.tap(author);
    await tester.tap(timestamp);
    expect(authorClicks, 1);
    expect(timeClicks, 1);
  });

  testWidgets('FD-01b Feed card keeps actual author and detail destinations', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();

    final post = api.posts.first;
    final id = post['id'];
    final card = find.byKey(ValueKey('feed-post-$id'));
    final avatar = find.byKey(ValueKey('feed-post-author-$id'));
    final options = find.byKey(ValueKey('feed-post-options-$id'));
    final row = find.descendant(
      of: card,
      matching: find.byType(FeedPostAuthorLine),
    );
    final authorLine = tester.widget<FeedPostAuthorLine>(row);
    final author = find.descendant(of: row, matching: find.text(authorLine.name));
    final timeLabel = find.descendant(of: row, matching: find.text(authorLine.time));
    expect(tester.getTopLeft(timeLabel).dy, greaterThan(tester.getTopLeft(author).dy));
    expect(tester.getSize(avatar).width, greaterThanOrEqualTo(44));
    expect(tester.getSize(options).width, greaterThanOrEqualTo(44));
    expect(
      tester.getSize(
        find.descendant(of: avatar, matching: find.byType(UserAvatar)),
      ),
      const Size.square(38),
    );
    final timestamp = find.descendant(
      of: row,
      matching: find.text(authorLine.time),
    );
    await Scrollable.ensureVisible(tester.element(timestamp), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(timestamp.hitTestable());
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostDetail), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostDetail), findsNothing);

    await Scrollable.ensureVisible(tester.element(avatar), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(avatar.hitTestable());
    await tester.pumpAndSettle();
    final visitor = tester.widget<FeedVisitorProfile>(
      find.byType(FeedVisitorProfile),
    );
    expect(visitor.username, post['author']);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_share_sheet.dart';

Future<void> _open(
  WidgetTester tester, {
  required Json post,
  Future<void> Function(String)? onReact,
  Future<void> Function()? onToggleSave,
  Size size = const Size(390, 844),
  double textScale = 1,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(textScale)),
        child: child!,
      ),
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              builder: (_) => SingleChildScrollView(
                child: FeedPostShareSheet(
                  api: DemoApi(),
                  post: post,
                  onRepostChanged: (_) async {},
                  onReact: onReact,
                  onToggleSave: onToggleSave,
                ),
              ),
            ),
            child: const Text('open sheet'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open sheet'));
  await tester.pumpAndSettle();
}

Json _post() => {
  'id': 1,
  'author': 'maya',
  'visibility': 'public',
  'myReaction': '❤️',
  'reactions': [
    {'emoji': '❤️', 'count': 84},
    {'emoji': '👍', 'count': 19},
  ],
};

void main() {
  testWidgets('TH-06 sheet shows six reactions, repost rows and chat strip', (
    tester,
  ) async {
    final reacted = <String>[];
    var saves = 0;
    await _open(
      tester,
      post: _post(),
      onReact: (emoji) async => reacted.add(emoji),
      onToggleSave: () async => saves++,
    );
    for (final emoji in ['❤️', '👍', '😂', '😮', '😢', '😡']) {
      expect(find.byKey(ValueKey('feed-share-react-$emoji')), findsOneWidget);
    }
    expect(find.text('84'), findsOneWidget);
    expect(find.text('Đăng lại nhanh (Repost)'), findsOneWidget);
    expect(find.text('Trích dẫn bài viết (Quote)'), findsOneWidget);
    expect(find.text('Gửi qua Chat Sovo'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('feed-share-recent-more')),
      findsOneWidget,
    );
    for (final key in [
      'feed-repost-quick',
      'feed-repost-quote',
      'feed-share-to-chat',
      'feed-share-save',
      'feed-share-copy-link',
      'feed-share-native',
    ]) {
      expect(
        tester.getSize(find.byKey(ValueKey(key))).height,
        greaterThanOrEqualTo(44),
        reason: key,
      );
    }
    await tester.tap(find.byKey(const ValueKey('feed-share-react-😂')));
    await tester.pumpAndSettle();
    expect(reacted, ['😂']);
    expect(find.byType(FeedPostShareSheet), findsNothing);
    expect(saves, 0);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TH-06 sheet fits 320px at large text', (tester) async {
    await _open(
      tester,
      post: _post(),
      onReact: (_) async {},
      onToggleSave: () async {},
      size: const Size(320, 640),
      textScale: 1.6,
    );
    expect(find.byKey(const ValueKey('feed-share-reactions')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('TH-06 private posts offer no chat strip or repost', (
    tester,
  ) async {
    await _open(tester, post: {..._post(), 'visibility': 'private'});
    expect(find.byKey(const ValueKey('feed-share-to-chat')), findsNothing);
    expect(find.byKey(const ValueKey('feed-repost-quick')), findsNothing);
    expect(find.byKey(const ValueKey('feed-share-reactions')), findsNothing);
    expect(find.byKey(const ValueKey('feed-share-copy-link')), findsOneWidget);
  });
}

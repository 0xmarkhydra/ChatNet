import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/state/app_providers.dart';

class _ReactionApi extends DemoApi {
  final reactions = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path == '/api/posts/1/reactions') {
      reactions.add(body!['emoji'] as String);
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('FD-04b six accessible choices retain selection and toggle it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.4;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    final api = _ReactionApi();
    final initial = api.posts.firstWhere((post) => post['id'] == 1);
    initial.addAll({
      'likes': 3,
      'liked': true,
      'myReaction': '❤️',
      'attachments': <Json>[],
    });
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: FeedPostDetail(
            api: api,
            initialPost: initial,
            onUpdate: (_) {},
            onShare: (_) async {},
            onPostAction: (_, _) async {},
            onCommentAction: (_, _, _) async => null,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    final like = find.byKey(const ValueKey('post-detail-like'));
    Finder reaction(String emoji) =>
        find.byKey(ValueKey('post-detail-reaction-$emoji'));
    Future<void> open() async {
      await Scrollable.ensureVisible(tester.element(like), alignment: .5);
      await tester.pumpAndSettle();
      await tester.longPress(like.hitTestable());
      await tester.pumpAndSettle();
    }

    Color? background(String emoji) => tester
        .widget<TextButton>(reaction(emoji))
        .style!
        .backgroundColor
        ?.resolve({});

    await open();
    for (final item in ['👍', '❤️', '😂', '😮', '😢', '😡']) {
      final choice = reaction(item);
      expect(choice.hitTestable(), findsOneWidget);
      expect(tester.getSize(choice).width, greaterThanOrEqualTo(44));
      expect(tester.getSize(choice).height, greaterThanOrEqualTo(44));
    }
    expect(background('❤️'), isNotNull);
    expect(background('😂'), isNull);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(api.reactions, isEmpty);

    await open();
    await tester.tap(reaction('😂'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.reactions, ['😂']);
    expect(initial['myReaction'], '😂');
    expect(initial['likes'], 3);
    await open();
    expect(background('😂'), isNotNull);
    expect(background('❤️'), isNull);
    await tester.tap(reaction('😂'));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.reactions, ['😂', '😂']);
    expect(initial['myReaction'], isEmpty);
    expect(initial['likes'], 2);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });
}

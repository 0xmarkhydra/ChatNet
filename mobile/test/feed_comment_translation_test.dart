import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_post_detail.dart';
import 'package:soco/localization.dart';
import 'package:soco/state/app_providers.dart';

class _CountingTranslateApi extends DemoApi {
  final translateBodies = <Json>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (path == '/api/translate') translateBodies.add(body ?? const {});
    return super.request(method, path, body);
  }
}

class _ControlledTranslateApi extends DemoApi {
  final pending = <String, Completer<Json>>{};

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path == '/api/translate') {
      return (pending[body!['text'] as String] = Completer<Json>()).future;
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('SOC-008 an edited comment never displays an older translation', (
    tester,
  ) async {
    final api = _ControlledTranslateApi();
    const original = 'Original comment';
    const edited = 'Edited comment';
    final initial = {
      'id': 1,
      'author': 'alex',
      'content': '',
      'likes': 0,
      'commentCount': 1,
      'comments': [
        {'id': 71, 'author': api.user['username'], 'content': original},
      ],
    };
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
            onCommentAction: (post, comment, action) async {
              expect(action, 'edit');
              return {
                ...post,
                'comments': [
                  {...comment, 'content': edited},
                ],
              };
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    Future<void> select(String label) async {
      await tester.tap(find.byKey(const ValueKey('post-comment-menu-71')));
      await tester.pumpAndSettle();
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
    }

    await select('Dịch bình luận');
    expect(api.pending.keys, [original]);
    await select('Sửa bình luận');
    expect(find.text(edited), findsOneWidget);
    await select('Dịch bình luận');
    expect(api.pending.keys, [original, edited]);

    api.pending[edited]!.complete({'translatedText': 'Current translation'});
    await tester.pumpAndSettle();
    api.pending[original]!.complete({'translatedText': 'Stale translation'});
    await tester.pumpAndSettle();
    expect(find.text('Current translation'), findsOneWidget);
    expect(find.text('Stale translation'), findsNothing);
    expect(find.text(edited), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('SOC-008 comments translate on request and keep the original', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final api = _CountingTranslateApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: FeedPostDetail(
            api: api,
            initialPost: const {
              'id': 1,
              'author': 'alex',
              'content': '',
              'likes': 0,
              'commentCount': 1,
              'comments': [
                {'id': 71, 'author': 'mai', 'content': 'Xin chào mọi người'},
              ],
            },
            onUpdate: (_) {},
            onShare: (_) async {},
            onPostAction: (_, _) async {},
            onCommentAction: (_, _, _) async => null,
          ),
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 160));
    await tester.pumpAndSettle();
    expect(api.translateBodies, isEmpty);

    final options = find.byKey(const ValueKey('post-comment-menu-71'));
    expect(tester.getSize(options), const Size.square(44));
    await tester.tapAt(tester.getTopLeft(options) + const Offset(7, 7));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Dịch bình luận'));
    await tester.pumpAndSettle();

    final translation = find.byKey(
      const ValueKey('post-comment-translation-71'),
    );
    expect(translation, findsOneWidget);
    final box =
        tester.widget<Container>(translation).decoration! as BoxDecoration;
    expect((box.border! as Border).left.width, 3);
    expect(
      box.borderRadius,
      const BorderRadius.horizontal(right: Radius.circular(10)),
    );
    expect(find.text('Xin chào mọi người'), findsOneWidget);
    expect(api.translateBodies.single['text'], 'Xin chào mọi người');

    await tester.tap(find.byKey(const ValueKey('post-comment-menu-71')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ẩn bản dịch'));
    await tester.pumpAndSettle();
    expect(translation, findsNothing);
    expect(api.translateBodies, hasLength(1));
    expect(tester.takeException(), isNull);
  });

  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('SOC-008 comment translation copy exists in $locale', (
      tester,
    ) async {
      late BuildContext captured;
      await tester.pumpWidget(
        UiTranslations(
          messages: const {},
          locale: locale,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final key in [
        'feed.translateComment',
        'feed.commentOriginal',
        'feed.commentTranslateFailed',
      ]) {
        expect(tr(captured, key), isNot(key));
      }
    });
  }
}

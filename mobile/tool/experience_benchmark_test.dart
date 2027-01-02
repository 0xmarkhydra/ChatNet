import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/feed_list_presenter.dart';

import '../test/support/chat_gesture_harness.dart';

/// Opt-in debug widget workload. This is not a device frame timing benchmark.
/// The fixture deliberately returns the complete loaded history or feed.
class _FixtureApi extends DemoApi {
  List<Json> history = const [];
  int historyRequests = 0;
  int postRequests = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    final uri = Uri.parse(path);
    if (method == 'GET' &&
        uri.path == '/api/conversations/2/messages' &&
        !uri.queryParameters.containsKey('before') &&
        !uri.queryParameters.containsKey('after')) {
      historyRequests++;
      return Future.value(history);
    }
    if (method == 'GET' && uri.path == '/api/posts') {
      postRequests++;
      return Future.value(posts);
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('home workload: 100 tab switches', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FixtureApi();
    addTearDown(api.dispose);
    api.stories.clear();
    for (final post in api.posts) {
      post['attachments'] = <Json>[];
    }
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    final chat = tester.element(find.byKey(const ValueKey('chat')));
    final tabs = ['contacts', 'discover', 'feed', 'profile', 'chat'];
    final watch = Stopwatch()..start();
    for (var i = 0; i < 100; i++) {
      final tab = tabs[i % tabs.length];
      await tester.tap(find.byKey(ValueKey('nav-$tab')).first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 500));
    }
    watch.stop();
    expect(tester.element(find.byKey(const ValueKey('chat'))), same(chat));
    expect(tester.takeException(), isNull);
    stdout.writeln('home switches=100 elapsed_us=${watch.elapsedMicroseconds}');
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 1));
  }, timeout: const Timeout(Duration(minutes: 5)));
  for (final count in [50, 200, 1000, 5000, 10000]) {
    testWidgets('timeline workload: $count messages', (tester) async {
      final api = _FixtureApi();
      addTearDown(api.dispose);
      final start = DateTime(2026, 1, 1, 8);
      api.history = [
        for (var i = 1; i <= count; i++)
          row(
            api,
            i,
            i.isEven ? 1 : 2,
            start.add(Duration(minutes: i)),
            readBy: const [1, 2],
          ),
      ];
      final watch = Stopwatch()..start();
      await openChat(tester, api);
      watch.stop();
      final openMicros = watch.elapsedMicroseconds;
      expect(api.historyRequests, greaterThan(0));
      expect(message(count), findsOneWidget);
      final input = find.byKey(const ValueKey('composer-message-input'));
      watch
        ..reset()
        ..start();
      await tester.enterText(input, 'Draft');
      await tester.pump();
      watch.stop();
      stdout.writeln(
        'timeline count=$count open_us=$openMicros '
        'input_us=${watch.elapsedMicroseconds} requests=${api.historyRequests}',
      );
      await closeChat(tester);
    }, timeout: const Timeout(Duration(minutes: 3)));
  }

  for (final count in [100, 500, 1000]) {
    testWidgets('feed workload: $count posts', (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _FixtureApi();
      addTearDown(api.dispose);
      api.stories.clear();
      final template = {...api.posts.first};
      api.posts
        ..clear()
        ..addAll([
          for (var i = 1; i <= count; i++)
            {
              ...template,
              'id': i,
              'content': 'Fixture post $i',
              'attachments': <Json>[],
              'comments': <Json>[],
            },
        ]);
      final watch = Stopwatch()..start();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('nav-feed')).first);
      await tester.pumpAndSettle();
      watch.stop();
      final openMicros = watch.elapsedMicroseconds;
      expect(find.byKey(const ValueKey('feed-post-1')), findsOneWidget);
      watch
        ..reset()
        ..start();
      final filtered = collapseQuickReposts(
        filterFeedPosts(api.posts, query: 'post'),
      );
      watch.stop();
      expect(filtered.length, count);
      final filterMicros = watch.elapsedMicroseconds;
      final like = find.byKey(const ValueKey('feed-post-like-1'));
      await tester.ensureVisible(like);
      await tester.pump();
      watch
        ..reset()
        ..start();
      await tester.tap(like);
      await tester.pump();
      watch.stop();
      final reactionMicros = watch.elapsedMicroseconds;
      await tester.pumpAndSettle();
      final scrollView = tester.widget<CustomScrollView>(
        find.byType(CustomScrollView).first,
      );
      final controller = scrollView.controller!;
      watch
        ..reset()
        ..start();
      controller.jumpTo(controller.position.maxScrollExtent * .8);
      await tester.pumpAndSettle();
      watch.stop();
      final jumpMicros = watch.elapsedMicroseconds;
      final deepLike = find
          .byWidgetPredicate((widget) {
            final key = widget.key;
            return key is ValueKey<String> &&
                key.value.startsWith('feed-post-like-');
          })
          .hitTestable()
          .first;
      expect(deepLike, findsOneWidget);
      watch
        ..reset()
        ..start();
      await tester.tap(deepLike);
      await tester.pump();
      watch.stop();
      final deepReactionMicros = watch.elapsedMicroseconds;
      await tester.pumpAndSettle();
      stdout.writeln(
        'feed count=$count open_us=$openMicros '
        'filter_us=$filterMicros reaction_us=$reactionMicros jump_us=$jumpMicros deep_reaction_us=$deepReactionMicros requests=${api.postRequests}',
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    }, timeout: const Timeout(Duration(minutes: 3)));
  }
}

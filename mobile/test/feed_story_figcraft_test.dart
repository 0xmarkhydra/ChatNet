import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:soco/api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/data/chat_local_state.dart';
import 'package:soco/feed_story_viewer.dart';
import 'package:soco/localization.dart';

class _StoryReactionApi extends DemoApi {
  final reactions = <({String method, String path, String? emoji})>[];
  Completer<void>? pendingReaction;
  Completer<Json>? pendingRead;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/stories/701/like') {
      if (method == 'GET' && pendingRead != null) return pendingRead!.future;
      if (method != 'GET') {
        reactions.add((
          method: method,
          path: path,
          emoji: body?['emoji'] as String?,
        ));
        await pendingReaction?.future;
      }
      return <String, dynamic>{};
    }
    return super.request(method, path, body);
  }
}

class _StoryMenuApi extends DemoApi {
  int reports = 0;
  int highlights = 0;
  int viewerReads = 0;
  final viewers = Completer<Json>();

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/feed/reports') {
      reports++;
      return <String, dynamic>{};
    }
    if (method == 'PUT' && path == '/api/stories/701/highlight') {
      highlights++;
      return <String, dynamic>{};
    }
    if (method == 'GET' && path == '/api/stories/701/views') {
      viewerReads++;
      return viewers.future;
    }
    return super.request(method, path, body);
  }
}

class _StoryReplyFailureApi extends DemoApi {
  int recipientReads = 0;
  int messageWrites = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/conversations/direct') {
      recipientReads++;
      throw const ApiError('fixture unavailable', 503);
    }
    if (method == 'POST' && path.endsWith('/messages')) {
      messageWrites++;
      throw StateError('No message should be sent by this fixture');
    }
    return super.request(method, path, body);
  }
}

class _StoryReplyExpiryApi extends DemoApi {
  final recipient = Completer<void>();
  int recipientReads = 0;
  int messageWrites = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/conversations/direct') {
      recipientReads++;
      await recipient.future;
      return {'id': 2, 'type': 'direct', 'otherUsername': 'fixture-sender'};
    }
    if (method == 'GET' && path == '/api/conversations/2/e2ee/status') {
      return {'mode': 'legacy', 'autoEnabled': false};
    }
    if (method == 'POST' && path.endsWith('/messages')) {
      messageWrites++;
      throw StateError('No message should be sent by this fixture');
    }
    return super.request(method, path, body);
  }
}

Future<void> _showStory(
  WidgetTester tester,
  Size size,
  double scale, {
  DemoApi? fixture,
  bool pause = true,
  bool referenceMode = false,
  DateTime Function() replyNow = DateTime.now,
  String locale = 'vi',
  List<Json> stories = const [
    {
      'id': 701,
      'author': 'somebody-else',
      'authorDisplayName': 'Story author',
      'text': 'Synthetic story',
    },
  ],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final api = fixture ?? DemoApi();
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: UiTranslations(
          locale: locale,
          messages: const {},
          child: child!,
        ),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => FeedStoryViewer(
                api: api,
                stories: stories,
                replyNow: replyNow,
                referenceMode: referenceMode,
                initialIndex: 0,
                onSeen: (_) {},
                onDelete: (_) {},
                onProfile: (_) {},
              ),
            ),
            child: const Text('Open story'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open story'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  if (pause) {
    await tester.tap(find.byKey(const ValueKey('story-pause')));
  }
  await tester.pump();
}

void main() {
  testWidgets('FD-08 preserves content, dismiss, and reply availability', (
    tester,
  ) async {
    await _showStory(tester, const Size(390, 844), 1);
    expect(find.text('Synthetic story'), findsOneWidget);
    expect(find.byKey(const ValueKey('story-reply-pill')), findsOneWidget);
    expect(find.byKey(const ValueKey('story-active-progress')), findsOneWidget);
    final send = find.byKey(const ValueKey('story-reply-send'));
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    expect(tester.getSize(send).height, greaterThanOrEqualTo(44));

    await tester.enterText(find.byType(TextField), 'Local draft only');
    await tester.pump();
    expect(tester.widget<IconButton>(send).onPressed, isNotNull);
    expect(find.text('Local draft only'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('feed-story-viewer-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(FeedStoryViewer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact FD-08 leaves six reaction targets and the reply field', (
    tester,
  ) async {
    await _showStory(tester, const Size(320, 568), 1.5);
    final reactions = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith('story-reaction-'),
    );
    expect(reactions, findsNWidgets(6));
    expect(tester.getSize(reactions.first).width, greaterThanOrEqualTo(44));
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  for (final (locale, labels) in [
    ('vi', ['Thích', 'Yêu thích', 'Haha', 'Bất ngờ', 'Buồn', 'Phẫn nộ']),
    ('en', ['Like', 'Love', 'Haha', 'Wow', 'Sad', 'Angry']),
  ]) {
    testWidgets(
      'Story reaction labels and selected state stay accurate in $locale',
      (tester) async {
        final api = _StoryReactionApi();
        await _showStory(
          tester,
          const Size(320, 568),
          1.5,
          fixture: api,
          locale: locale,
        );
        const emojis = ['👍', '❤️', '😂', '😮', '😢', '😡'];
        Finder reaction(String emoji) =>
            find.byKey(ValueKey('story-reaction-$emoji'));
        for (var index = 0; index < emojis.length; index++) {
          final button = reaction(emojis[index]);
          final data = tester.getSemantics(button).getSemanticsData();
          expect(data.label, labels[index]);
          expect(data.hasAction(SemanticsAction.tap), isTrue);
          expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
          expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
        }

        final love = reaction('❤️');
        bool? selected() => tester
            .widget<Semantics>(
              find.descendant(of: love, matching: find.byType(Semantics)).first,
            )
            .properties
            .selected;
        void activate() {
          final node = tester.getSemantics(love);
          node.owner!.performAction(node.id, SemanticsAction.tap);
        }

        expect(selected(), isFalse);
        activate();
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(selected(), isTrue);
        expect(api.reactions.single, (
          method: 'PUT',
          path: '/api/stories/701/like',
          emoji: '❤️',
        ));
        expect(
          tester
              .widget<AnimatedScale>(
                find
                    .descendant(of: love, matching: find.byType(AnimatedScale))
                    .first,
              )
              .duration,
          Duration.zero,
        );
        activate();
        await tester.pump();
        expect(selected(), isFalse);
        expect(api.reactions.last, (
          method: 'DELETE',
          path: '/api/stories/701/like',
          emoji: null,
        ));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }

  testWidgets(
    'Story navigation only exposes actions for actual neighboring stories',
    (tester) async {
      final data = [
        for (var i = 0; i < 3; i++)
          <String, dynamic>{
            'id': 800 + i,
            'author': i == 2 ? 'different-author' : 'same-author',
            'authorDisplayName': i == 2 ? 'Another author' : 'Story author',
            'text': 'Story page ${i + 1}',
          },
      ];
      await _showStory(tester, const Size(320, 568), 1.5, stories: data);
      final next = find.bySemanticsLabel('Tin tiếp theo');
      final previous = find.bySemanticsLabel('Tin trước');
      final finish = find.bySemanticsLabel('Kết thúc xem tin');
      final close = find.byKey(const ValueKey('feed-story-viewer-close'));

      Future<void> activate(Finder target) async {
        expect(target, findsOneWidget);
        final node = tester.getSemantics(target);
        expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
        node.owner!.performAction(node.id, SemanticsAction.tap);
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 300));
      }

      expect(find.text('Story page 1'), findsOneWidget);
      expect(previous, findsNothing);
      expect(finish, findsNothing);
      await activate(next);
      expect(find.text('Story page 2'), findsOneWidget);
      await activate(previous);
      expect(find.text('Story page 1'), findsOneWidget);

      // Physical tapping keeps the same right-hand zone and does not depend on semantics.
      final rect = tester.getRect(
        find.byKey(const ValueKey('story-gesture-surface')),
      );
      await tester.tapAt(Offset(rect.left + rect.width * .8, rect.center.dy));
      await tester.pump();
      expect(find.text('Story page 2'), findsOneWidget);

      await activate(next);
      expect(find.text('Story page 3'), findsOneWidget);
      expect(next, findsNothing);
      expect(previous, findsOneWidget);
      expect(close, findsOneWidget);
      await activate(finish);
      expect(find.byType(FeedStoryViewer), findsNothing);
      expect(tester.takeException(), isNull);
    },
  );

  for (final expired in [false, true]) {
    testWidgets(
      'Story reply feedback matches retry availability (expired: $expired)',
      (tester) async {
        final api = _StoryReplyFailureApi();
        final now = DateTime.now();
        await _showStory(
          tester,
          const Size(320, 568),
          1.5,
          fixture: api,
          pause: !expired,
          stories: [
            {
              'id': 901,
              'author': 'fixture-sender',
              'authorDisplayName': 'Story author',
              'text': 'Synthetic reply story',
              'createdAt': now
                  .subtract(const Duration(minutes: 2))
                  .toIso8601String(),
              'expiresAt': now
                  .add(Duration(minutes: expired ? -1 : 15))
                  .toIso8601String(),
            },
          ],
        );
        if (expired) {
          expect(find.byKey(const ValueKey('story-expired')), findsOneWidget);
          expect(find.byType(TextField), findsNothing);
          expect(find.text('Synthetic reply story'), findsNothing);
          expect(api.recipientReads, 0);
          expect(api.messageWrites, 0);
          expect(find.text('Tin này không còn nhận phản hồi.'), findsOneWidget);
          await tester.pumpWidget(const SizedBox.shrink());
          return;
        }
        final field = find.byType(TextField);
        const draft = 'Nội dung phản hồi thử nghiệm';
        await tester.enterText(field, draft);
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('story-reply-send')));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final storyFeedback = find.byKey(
          const ValueKey('story-reply-feedback'),
        );
        expect(storyFeedback, findsOneWidget);
        final node = tester.getSemantics(storyFeedback);
        final data = node.getSemanticsData();
        expect(
          data.label,
          expired
              ? 'Tin này không còn nhận phản hồi.'
              : 'Chưa gửi được. Thử lại',
        );
        expect(data.hasAction(SemanticsAction.tap), !expired);
        expect(
          tester.widget<Semantics>(storyFeedback).properties.liveRegion,
          isTrue,
        );
        expect(tester.widget<TextField>(field).controller!.text, draft);
        expect(api.recipientReads, expired ? 0 : 1);
        expect(api.messageWrites, 0);

        if (!expired) {
          final state = ChatLocalState.shared(api);
          final previous = state.storyReplyDrafts[901]?.clientId;
          expect(previous, isNotNull);
          expect(
            tester.getSize(storyFeedback).height,
            greaterThanOrEqualTo(44),
          );
          node.owner!.performAction(node.id, SemanticsAction.tap);
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(api.recipientReads, 2);
          expect(api.messageWrites, 0);
          expect(state.storyReplyDrafts[901]?.clientId, previous);
          expect(tester.widget<TextField>(field).controller!.text, draft);
        }
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }

  for (final lookupSucceeds in [true, false]) {
    testWidgets(
      'Story expires during reply lookup (success: $lookupSucceeds)',
      (tester) async {
        final api = _StoryReplyExpiryApi();
        var now = DateTime(2026, 12, 19, 12);
        final expiresAt = now.add(const Duration(seconds: 1));
        await _showStory(
          tester,
          const Size(320, 568),
          1.5,
          fixture: api,
          replyNow: () => now,
          stories: [
            {
              'id': 902,
              'author': 'fixture-sender',
              'authorDisplayName': 'Story author',
              'text': 'Synthetic expiring story',
              'createdAt': now
                  .subtract(const Duration(minutes: 2))
                  .toIso8601String(),
              'expiresAt': expiresAt.toIso8601String(),
            },
          ],
        );
        final field = find.byType(TextField);
        const draft = 'Giữ phản hồi chưa gửi';
        await tester.enterText(field, draft);
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('story-reply-send')));
        await tester.pump();
        expect(api.recipientReads, 1);
        final feedback = find.byKey(const ValueKey('story-reply-feedback'));
        expect(
          tester.getSemantics(feedback).getSemanticsData().label,
          'Đang gửi...',
        );

        now = expiresAt;
        if (lookupSucceeds) {
          api.recipient.complete();
        } else {
          api.recipient.completeError(
            const ApiError('fixture lookup failure', 503),
          );
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));

        final notice = tester.getSemantics(feedback).getSemanticsData();
        expect(notice.label, 'Tin này không còn nhận phản hồi.');
        expect(notice.hasAction(SemanticsAction.tap), isFalse);
        expect(tester.widget<TextField>(field).controller!.text, draft);
        expect(api.messageWrites, 0);
        expect(ChatLocalState.shared(api).outbox, isEmpty);
        expect(api.recipientReads, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }

  for (final (referenceMode, composing) in [
    (false, false),
    (true, false),
    (false, true),
  ]) {
    testWidgets(
      'UP-08 Story expiry respects the entry point (reference: $referenceMode, draft: $composing)',
      (tester) async {
        final api = _StoryReplyExpiryApi();
        var now = DateTime(2026, 12, 22, 12);
        final expiresAt = now.add(const Duration(seconds: 1));
        Json item(int id, String text, DateTime expiry) => {
          'id': id,
          'author': 'author-$id',
          'authorDisplayName': 'Story author',
          'text': text,
          'createdAt': now.toIso8601String(),
          'expiresAt': expiry.toIso8601String(),
        };
        await _showStory(
          tester,
          const Size(390, 844),
          1,
          fixture: api,
          referenceMode: referenceMode,
          replyNow: () => now,
          stories: [
            item(901, 'Current story', expiresAt),
            if (!referenceMode) ...[
              item(902, 'Expired next story', expiresAt),
              item(
                903,
                'Next available story',
                now.add(const Duration(hours: 1)),
              ),
            ],
          ],
        );
        expect(find.text('Current story'), findsOneWidget);
        const draft = 'Unsent story reply';
        if (composing) {
          await tester.enterText(find.byType(TextField), draft);
          await tester.pump();
        }
        now = expiresAt;
        await tester.pump(const Duration(seconds: 1));
        await tester.pump();

        expect(find.text('Current story'), findsNothing);
        expect(find.text('Expired next story'), findsNothing);
        expect(
          find.byKey(const ValueKey('story-expired')),
          referenceMode || composing ? findsOneWidget : findsNothing,
        );
        expect(
          find.text('Next available story'),
          referenceMode || composing ? findsNothing : findsOneWidget,
        );
        if (composing) {
          expect(ChatLocalState.shared(api).storyReplyDrafts[901]?.text, draft);
        }
        expect(api.messageWrites, 0);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }

  testWidgets('progress notifications rebuild only the active segment', (
    tester,
  ) async {
    await _showStory(
      tester,
      const Size(390, 844),
      1,
      stories: [
        for (var i = 0; i < 10; i++)
          <String, dynamic>{
            'id': 1100 + i,
            'author': 'fixture-author',
            'text': 'Story segment $i',
          },
      ],
    );
    final active = find.byKey(const ValueKey('story-active-progress'));
    final builder = tester.widget<ValueListenableBuilder<double>>(
      find.ancestor(
        of: active,
        matching: find.byType(ValueListenableBuilder<double>),
      ),
    );
    final notifier = builder.valueListenable as ValueNotifier<double>;
    List<LinearProgressIndicator> inactive() => tester
        .widgetList<LinearProgressIndicator>(
          find.byType(LinearProgressIndicator),
        )
        .where((bar) => bar.key == null)
        .toList();
    final before = inactive();
    expect(before, hasLength(9));
    for (var frame = 1; frame <= 30; frame++) {
      final value = frame / 100;
      notifier.value = value;
      await tester.pump();
      expect(tester.widget<LinearProgressIndicator>(active).value, value);
      final after = inactive();
      expect(after, hasLength(9));
      for (var i = 0; i < before.length; i++) {
        expect(identical(before[i], after[i]), isTrue);
      }
    }
    final rect = tester.getRect(
      find.byKey(const ValueKey('story-gesture-surface')),
    );
    await tester.tapAt(Offset(rect.left + rect.width * .8, rect.center.dy));
    await tester.pump();
    expect(find.text('Story segment 1'), findsOneWidget);
    expect(inactive().first.value, 1);
    expect(inactive().skip(1).every((bar) => bar.value == 0), isTrue);
    expect(active, findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    // Drain the DemoApi response for the newly opened story.
    await tester.pump(const Duration(milliseconds: 300));
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'reaction from an inactive story visit does not start a new update',
    (tester) async {
      final api = _StoryReactionApi();
      await _showStory(tester, const Size(390, 844), 1, fixture: api);
      api.generation++;
      final love = find.byKey(const ValueKey('story-reaction-❤️'));
      final node = tester.getSemantics(love);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pump();
      expect(api.reactions, isEmpty);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'late reaction response does not change feedback in a new visit',
    (tester) async {
      final api = _StoryReactionApi();
      final pending = Completer<void>();
      api.pendingReaction = pending;
      await _showStory(tester, const Size(390, 844), 1, fixture: api);
      final love = find.byKey(const ValueKey('story-reaction-❤️'));
      final node = tester.getSemantics(love);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pump();
      expect(api.reactions, hasLength(1));
      api.generation++;
      pending.completeError(const ApiError('fixture failure'));
      await tester.pump();
      final selection = tester
          .widget<Semantics>(
            find.descendant(of: love, matching: find.byType(Semantics)).first,
          )
          .properties
          .selected;
      expect(selection, isTrue);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'reaction lookup from a previous visit cannot replace current feedback',
    (tester) async {
      final api = _StoryReactionApi();
      final pending = Completer<Json>();
      api.pendingRead = pending;
      await _showStory(tester, const Size(390, 844), 1, fixture: api);
      api.generation++;
      pending.complete({'liked': true, 'emoji': '❤️'});
      await tester.pump();
      final love = find.byKey(const ValueKey('story-reaction-❤️'));
      final selection = tester
          .widget<Semantics>(
            find.descendant(of: love, matching: find.byType(Semantics)).first,
          )
          .properties
          .selected;
      expect(selection, isFalse);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    },
  );

  Future<void> openMenu(WidgetTester tester, String action) async {
    await tester.tap(find.byKey(const ValueKey('story-owner-menu')));
    await tester.pumpAndSettle();
    final item = find.byWidgetPredicate(
      (w) => w is PopupMenuItem<String> && w.value == action,
    );
    expect(item, findsOneWidget);
    await tester.tap(item);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  for (final action in ['report', 'highlight']) {
    for (final stale in [false, true]) {
      testWidgets('story $action form preserves its visit ($stale)', (
        tester,
      ) async {
        final api = _StoryMenuApi();
        await _showStory(
          tester,
          const Size(390, 844),
          1,
          fixture: api,
          stories: [
            {
              'id': 701,
              'author': action == 'highlight'
                  ? api.user['username']
                  : 'other-fixture',
              'text': 'Story fixture',
            },
          ],
        );
        await openMenu(tester, action);
        final dialog = find.byType(AlertDialog);
        expect(dialog, findsOneWidget);
        await tester.enterText(
          find.descendant(of: dialog, matching: find.byType(TextField)),
          'Synthetic fixture text',
        );
        await tester.pump();
        if (stale) api.generation++;
        await tester.tap(
          find.descendant(of: dialog, matching: find.byType(FilledButton)),
        );
        await tester.pumpAndSettle();
        expect(api.reports + api.highlights, stale ? 0 : 1);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
        expect(tester.takeException(), isNull);
      });
    }
  }

  for (final stale in [false, true]) {
    testWidgets('story viewer list applies only a current response ($stale)', (
      tester,
    ) async {
      final api = _StoryMenuApi();
      await _showStory(
        tester,
        const Size(390, 844),
        1,
        fixture: api,
        stories: [
          {'id': 701, 'author': api.user['username'], 'text': 'Story fixture'},
        ],
      );
      await openMenu(tester, 'views');
      expect(api.viewerReads, 1);
      if (stale) api.generation++;
      api.viewers.complete({
        'viewers': [
          {
            'id': 9,
            'username': 'fixture-viewer',
            'displayName': 'Fixture viewer',
          },
        ],
        'total': 1,
      });
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(
        find.text('Fixture viewer'),
        stale ? findsNothing : findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'late reply lookup failure preserves the original draft without retry feedback',
    (tester) async {
      final api = _StoryReplyExpiryApi();
      final now = DateTime.now();
      await _showStory(
        tester,
        const Size(390, 844),
        1,
        fixture: api,
        stories: [
          {
            'id': 701,
            'author': 'fixture-sender',
            'text': 'Synthetic story reply',
            'createdAt': now.toIso8601String(),
            'expiresAt': now.add(const Duration(minutes: 15)).toIso8601String(),
          },
        ],
      );
      const draft = 'Synthetic local draft';
      final field = find.byType(TextField);
      await tester.enterText(field, draft);
      await tester.pump();
      await tester.tap(find.byKey(const ValueKey('story-reply-send')));
      await tester.pump();
      expect(api.recipientReads, 1);
      final state = ChatLocalState.shared(api);
      final original = state.storyReplyDrafts[701];
      expect(original?.text, draft);
      api.generation++;
      api.recipient.completeError(const ApiError('fixture failure'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      expect(find.bySemanticsLabel('Chưa gửi được. Thử lại'), findsNothing);
      expect(state.storyReplyDrafts[701], original);
      expect(api.messageWrites, 0);
      expect(tester.widget<TextField>(field).controller!.text, draft);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
      expect(tester.takeException(), isNull);
    },
  );
}

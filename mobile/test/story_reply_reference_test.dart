import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chat_local_state.dart';
import 'package:soco/features/chat/data/story_reply_reference_repository.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/models/story_reply_reference.dart';
import 'package:soco/features/chat/presentation/widgets/story_reply_card.dart';
import 'package:soco/features/chat/presentation/widgets/story_reply_preview_scope.dart';
import 'package:soco/models/chat_models.dart';

Map<String, dynamic> story(int id, {bool expired = false}) => {
  'id': id,
  'author': 'peer',
  'createdAt': DateTime.now().toIso8601String(),
  'expiresAt': DateTime.now()
      .add(Duration(hours: expired ? -1 : 1))
      .toIso8601String(),
  'text': 'Story fixture',
  'background': 'berry',
};

class _StoryApi extends Api {
  _StoryApi() {
    session = {
      'token':
          'test.${base64Url.encode(utf8.encode(jsonEncode({'sid': 'story-reply', 'uid': 1})))}.sig',
      'user': {'id': 1, 'username': 'me'},
    };
  }
  final batches = <List<int>>[];
  final sent = <Json>[];
  String mode = 'legacy';
  bool autoEnabled = false;
  bool wrongReceipt = false;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/conversations/direct') {
      return {'id': 2, 'type': 'direct', 'otherUsername': 'peer'};
    }
    if (path == '/api/conversations/2/e2ee/status') {
      return {'mode': mode, 'autoEnabled': autoEnabled};
    }
    if (path == '/api/conversations/2/messages') {
      final payload = body!;
      sent.add({...payload});
      return {
        'id': 42,
        'conversationId': 2,
        'clientId': payload['clientId'],
        'replyToStoryId': wrongReceipt ? 8 : payload['replyToStoryId'],
      };
    }
    if (path.startsWith('/api/stories/references?ids=')) {
      final ids = path.split('=').last.split(',').map(int.parse).toList();
      batches.add(ids);
      return [...ids.map((id) => story(id, expired: id == 2)), story(99999)];
    }
    throw StateError(path);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'reference requests deduplicate and batch, ignoring expired and unrelated records',
    () async {
      final api = _StoryApi();
      addTearDown(api.dispose);
      final result = await readStoryReplyReferences(api, [
        ...List.generate(51, (i) => i + 1),
        1,
        -1,
      ]);
      expect(api.batches.map((batch) => batch.length), [50, 1]);
      expect(result.length, 50);
      expect(result.containsKey(2), isFalse);
      expect(result.containsKey(99999), isFalse);
    },
  );

  test(
    'Story reply rejects wrong recipient and encrypted rooms; preserves exact receipt identity',
    () async {
      FlutterSecureStorage.setMockInitialValues({});
      final api = _StoryApi();
      addTearDown(api.dispose);
      final state = ChatLocalState.shared(api);
      expect(await state.resolveStoryReplyRoom('PEER'), 2);
      await expectLater(
        state.resolveStoryReplyRoom('wrong'),
        throwsA(isA<ApiError>()),
      );
      api.mode = 'e2ee';
      await expectLater(
        state.resolveStoryReplyRoom('peer'),
        throwsA(isA<ApiError>()),
      );
      api.mode = 'legacy';
      api.autoEnabled = true;
      await expectLater(
        state.resolveStoryReplyRoom('peer'),
        throwsA(isA<ApiError>()),
      );
      api.autoEnabled = false;
      final id = ChatLocalState.clientId();
      await state.enqueue({
        'clientId': id,
        'roomId': 2,
        'channelId': 0,
        'storyReply': true,
        'body': {'clientId': id, 'text': 'reply', 'replyToStoryId': 7},
      });
      api.mode = 'e2ee';
      await state.drain(foreground: () => true);
      expect(api.sent, isEmpty);
      expect(state.outbox.single['status'], 'failed');
      api.mode = 'legacy';
      api.wrongReceipt = true;
      await state.retry(state.outbox.single);
      await state.drain(foreground: () => true);
      expect(state.outbox.single['status'], 'failed');
      expect(state.outbox.single['clientId'], id);
      api.wrongReceipt = false;
      await state.retry(state.outbox.single);
      await state.drain(foreground: () => true);
      expect(state.outbox, isEmpty);
      expect(api.sent.map((row) => row['clientId']), [id, id]);
      expect(api.sent.map((row) => row['replyToStoryId']), [7, 7]);
    },
  );

  test('reference rejects deleted, expired and wrong author', () {
    expect(messageStoryReplyId({'replyToStoryId': 7}), 7);
    expect(messageStoryReplyId({'replyToStoryId': 7, 'deleted': true}), isNull);
    expect(findStoryReplyReference({7: story(7)}, 7, 'PEER'), isNotNull);
    expect(findStoryReplyReference({7: story(7)}, 7, 'other'), isNull);
    expect(
      findStoryReplyReference({7: story(7, expired: true)}, 7, 'peer'),
      isNull,
    );
    final msg = ChatMessage.fromJson({
      'id': 1,
      'conversationId': 2,
      'senderId': 3,
      'sender': 'peer',
      'text': 'reply',
      'createdAt': '2026-12-09T00:00:00Z',
      'replyToStoryId': 7,
    });
    expect(msg.toJson()['replyToStoryId'], 7);
    expect(
      msg.copyWith(replyToStoryId: null).toJson().containsKey('replyToStoryId'),
      isFalse,
    );
  });
  testWidgets('Story card checks exact reference again before opening', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    var authorized = true;
    final opened = <int>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StoryReplyPreviewScope(
            ids: const [7],
            enabled: true,
            scopeKey: 'room-2-session-1',
            load: (_) async => authorized ? {7: story(7)} : {},
            onOpen: (value) async {
              opened.add(value['id'] as int);
            },
            child: StoryReplyCard(
              storyId: 7,
              mine: true,
              author: 'peer',
              backgrounds: const {
                'berry': [Colors.red, Colors.blue],
              },
              baseUrl: Uri.parse('https://example.test'),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Story fixture'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('story-reply-thumbnail-7')));
    await tester.pumpAndSettle();
    expect(opened, [7]);
    authorized = false;
    await tester.tap(find.byKey(const ValueKey('story-reply-thumbnail-7')));
    await tester.pumpAndSettle();
    expect(opened, [7]);
    expect(find.text('Story fixture'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
  testWidgets(
    'FigCraft Story reply is readable in a narrow chat at large text',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 2.4;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final opened = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoryReplyPreviewScope(
              ids: const [7, 8],
              enabled: true,
              scopeKey: 'room-2-narrow',
              load: (_) async => {
                7: story(7)..['text'] = 'Nội dung được phép',
                8: story(8)
                  ..['author'] = 'someone-else'
                  ..['text'] = 'Không được lộ',
              },
              onOpen: (value) async => opened.add(value['id'] as int),
              child: ListView(
                children: [
                  for (final id in [7, 8])
                    StoryReplyCard(
                      storyId: id,
                      mine: true,
                      author: 'peer',
                      backgrounds: const {
                        'berry': [Colors.red, Colors.blue],
                      },
                      baseUrl: Uri.parse('https://example.test'),
                    ),
                ],
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final allowed = find.byKey(const ValueKey('story-reply-thumbnail-7'));
      final unavailable = find.byKey(const ValueKey('story-reply-thumbnail-8'));
      expect(find.text('Nội dung được phép'), findsOneWidget);
      expect(find.text('Không được lộ'), findsNothing);
      expect(find.text('Tin không còn khả dụng'), findsOneWidget);
      expect(tester.getSize(allowed).aspectRatio, closeTo(9 / 16, .01));
      expect(
        tester.getSize(unavailable).height,
        lessThan(tester.getSize(allowed).height),
      );
      expect(tester.takeException(), isNull);
      await tester.tap(allowed);
      await tester.pumpAndSettle();
      expect(opened, [7]);
      // UP-08: an unavailable story opens the expired card, never the story.
      await tester.tap(unavailable);
      await tester.pumpAndSettle();
      expect(opened, [7]);
      expect(find.byKey(const ValueKey('expired-story-card')), findsOneWidget);
      expect(find.text('Tin này đã hết hạn'), findsOneWidget);
      expect(find.byType(TextField), findsNothing);
      final close = find.byKey(const ValueKey('expired-story-close'));
      await tester.ensureVisible(close);
      await tester.pumpAndSettle();
      expect(tester.getSize(close).height, greaterThanOrEqualTo(44));
      await tester.tap(close);
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('expired-story-card')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  for (final scale in [1.0, 1.8]) {
    testWidgets('story reply keeps its timeline space while loading: $scale', (
      tester,
    ) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      tester.view.physicalSize = const Size(320, 480);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = scale;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final pending = Completer<Map<int, StoryReplyReference>>();
      final opened = <int>[];
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: StoryReplyPreviewScope(
              ids: const [7],
              enabled: true,
              scopeKey: 'room-loading-reference',
              load: (_) => pending.future,
              onOpen: (value) async => opened.add(value['id'] as int),
              child: ListView(
                children: [
                  StoryReplyCard(
                    storyId: 7,
                    mine: false,
                    author: 'peer',
                    backgrounds: const {
                      'berry': [Colors.red, Colors.blue],
                    },
                    baseUrl: Uri.parse('https://example.test'),
                  ),
                  const SizedBox(key: ValueKey('next-message'), height: 40),
                ],
              ),
            ),
          ),
        ),
      );
      final thumb = find.byKey(const ValueKey('story-reply-thumbnail-7'));
      final nextRow = find.byKey(const ValueKey('next-message'));
      expect(tester.widget<InkWell>(thumb).onTap, isNull);
      final waitingSize = tester.getSize(thumb);
      final waitingNextTop = tester.getTopLeft(nextRow).dy;
      expect(waitingSize.aspectRatio, closeTo(9 / 16, .01));

      pending.complete({7: story(7)});
      await tester.pumpAndSettle();

      expect(tester.getSize(thumb), waitingSize);
      expect(tester.getTopLeft(nextRow).dy, waitingNextTop);
      expect(tester.widget<InkWell>(thumb).onTap, isNotNull);
      expect(opened, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
    });
  }
}

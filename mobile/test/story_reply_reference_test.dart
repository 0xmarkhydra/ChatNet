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
import 'package:soco/localization.dart';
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
  Object autoEnabled = false;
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
      api.autoEnabled = 'true';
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
      api.autoEnabled = 'true';
      await state.drain(foreground: () => true);
      expect(api.sent, isEmpty);
      expect(state.outbox.single['status'], 'failed');
      api.autoEnabled = false;
      await state.retry(state.outbox.single);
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
  testWidgets('Story reply names the available author in every locale', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    final handle = tester.ensureSemantics();
    const labels = {
      'vi': ('Bạn đã trả lời tin của Linh Nguyễn', 'Xem Story: Linh Nguyễn'),
      'en': ("You replied to Linh Nguyễn's story", 'View story: Linh Nguyễn'),
      'zh': ('你回复了 Linh Nguyễn 的快拍', '查看快拍: Linh Nguyễn'),
      'ja': ('Linh Nguyễnさんのストーリーに返信しました', 'ストーリーを見る: Linh Nguyễn'),
      'ko': ('Linh Nguyễn님의 스토리에 답장했습니다', '스토리 보기: Linh Nguyễn'),
    };
    for (final entry in labels.entries) {
      await tester.pumpWidget(
        UiTranslations(
          locale: entry.key,
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: StoryReplyPreviewScope(
                ids: const [7],
                enabled: true,
                scopeKey: 'named-story',
                load: (_) async => {
                  7: {...story(7), 'authorDisplayName': '  Linh Nguyễn  '},
                },
                onOpen: (_) async {},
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
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text(entry.value.$1), findsOneWidget);
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('story-reply-thumbnail-7')))
            .label,
        contains(entry.value.$2),
      );
    }
    await tester.pumpWidget(const SizedBox.shrink());
    handle.dispose();
  });

  testWidgets(
    'Story reply falls back to username and hides unavailable names',
    (tester) async {
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      final handle = tester.ensureSemantics();
      Future<void> show({required bool enabled, required bool mine}) async {
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: StoryReplyPreviewScope(
                ids: const [7],
                enabled: enabled,
                scopeKey: 'fallback-story',
                load: (_) async => {
                  7: {...story(7), 'authorDisplayName': '   '},
                },
                onOpen: (_) async {},
                child: StoryReplyCard(
                  storyId: 7,
                  mine: mine,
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
      }

      await show(enabled: true, mine: true);
      expect(find.text('Bạn đã trả lời tin của peer'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('story-reply-thumbnail-7')))
            .label,
        contains('Xem Story: peer'),
      );
      await show(enabled: true, mine: false);
      expect(find.text('Đã trả lời tin của bạn'), findsOneWidget);
      await show(enabled: false, mine: true);
      expect(find.text('Bạn đã trả lời tin'), findsOneWidget);
      expect(find.textContaining('peer'), findsNothing);
      expect(find.text('Tin không còn khả dụng'), findsOneWidget);
      expect(
        tester
            .getSemantics(find.byKey(const ValueKey('story-reply-thumbnail-7')))
            .label,
        isNot(contains('peer')),
      );
      await tester.pumpWidget(const SizedBox.shrink());
      handle.dispose();
    },
  );

  testWidgets('Story reply localizes incoming and unavailable states', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    const labels = {
      'vi': (
        'Đã trả lời tin của bạn',
        'Bạn đã trả lời tin',
        'Tin không còn khả dụng',
      ),
      'en': (
        'Replied to your story',
        'You replied to a story',
        'Story unavailable',
      ),
      'zh': ('回复了你的快拍', '你回复了快拍', '快拍不可用'),
      'ja': ('あなたのストーリーへの返信', 'ストーリーに返信しました', 'ストーリーを表示できません'),
      'ko': ('내 스토리에 답장했습니다', '스토리에 답장했습니다', '볼 수 없는 스토리입니다'),
    };
    Future<void> show(String locale, {required bool enabled}) async {
      await tester.pumpWidget(
        UiTranslations(
          locale: locale,
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: StoryReplyPreviewScope(
                ids: const [7],
                enabled: enabled,
                scopeKey: 'localized-story',
                load: (_) async => {7: story(7)},
                onOpen: (_) async {},
                child: StoryReplyCard(
                  storyId: 7,
                  mine: !enabled,
                  author: 'peer',
                  backgrounds: const {
                    'berry': [Colors.red, Colors.blue],
                  },
                  baseUrl: Uri.parse('https://example.test'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    for (final entry in labels.entries) {
      await show(entry.key, enabled: true);
      expect(find.text(entry.value.$1), findsOneWidget);
      await show(entry.key, enabled: false);
      expect(find.text(entry.value.$2), findsOneWidget);
      expect(find.text(entry.value.$3), findsOneWidget);
    }
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('Story reply fits a narrow screen with enlarged text', (
    tester,
  ) async {
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 640);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(
            size: Size(320, 640),
            textScaler: TextScaler.linear(2),
          ),
          child: Scaffold(
            body: StoryReplyPreviewScope(
              ids: const [7],
              enabled: true,
              scopeKey: 'narrow-story',
              load: (_) async => {
                7: {
                  ...story(7),
                  'authorDisplayName':
                      'Nguyễn Thị Hồng Phương của những ngày thật dài',
                },
              },
              onOpen: (_) async {},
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
      ),
    );
    expect(tester.takeException(), isNull);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(
      find.text(
        'Bạn đã trả lời tin của Nguyễn Thị Hồng Phương của những ngày thật dài',
      ),
      findsOneWidget,
    );
    await tester.pumpWidget(const SizedBox.shrink());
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
}

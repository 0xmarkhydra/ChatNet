import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/api.dart';
import 'package:soco/feed_post_share_sheet.dart';
import 'package:soco/localization.dart';

class EncryptedShareApi extends DemoApi {
  int sends = 0;
  final clientIds = <String>[];
  Object status = {'mode': 'e2ee'};
  bool loseReply = false;
  bool validReply = false;
  bool switchOnStatus = false;
  bool switchOnRepost = false;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/posts/42/repost' && switchOnRepost) {
      generation++;
      return {'id': 42, 'myRepostId': 99};
    }
    if (path == '/api/conversations?limit=100') {
      return [
        {'id': 9, 'name': 'Secure', 'type': 'direct'},
      ];
    }
    if (path == '/api/conversations/9/e2ee/status') {
      if (switchOnStatus) generation++;
      return status;
    }
    if (method == 'POST' && path == '/api/conversations/9/messages') {
      sends++;
      clientIds.add(body!['clientId'] as String);
      if (loseReply) throw Exception('connection lost');
      if (validReply) {
        return {
          'id': 55,
          'conversationId': 9,
          'clientId': body['clientId'],
          'text': body['text'],
        };
      }
      return {};
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('repost result from old session does not update the new feed', (
    tester,
  ) async {
    final api = EncryptedShareApi()..switchOnRepost = true;
    var updates = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => FeedPostShareSheet(
                  api: api,
                  post: const {'id': 42, 'author': 'alice'},
                  onRepostChanged: (_) async {
                    updates++;
                  },
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-repost-quick')));
    await tester.pump(const Duration(milliseconds: 200));
    expect(updates, 0);
    expect(find.byType(FeedPostShareSheet), findsOneWidget);
  });
  testWidgets(
    'session change during share leaves no stale destination or stuck controls',
    (tester) async {
      final api = EncryptedShareApi()
        ..status = {'mode': 'legacy'}
        ..switchOnStatus = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => FeedPostShareSheet(
                    api: api,
                    post: const {'id': 42, 'author': 'alice'},
                    onRepostChanged: (_) async {},
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feed-share-to-chat')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('feed-share-chat-9')));
      await tester.pump(const Duration(milliseconds: 200));
      expect(api.sends, 0);
      expect(find.byKey(const ValueKey('feed-share-chat-9')), findsNothing);
      await tester.tap(find.byTooltip('Đóng'));
      await tester.pumpAndSettle();
      expect(find.byType(FeedPostShareSheet), findsNothing);
    },
  );
  testWidgets('valid share receipt closes the sheet', (tester) async {
    final api = EncryptedShareApi()
      ..status = {'mode': 'legacy'}
      ..validReply = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => FeedPostShareSheet(
                  api: api,
                  post: const {'id': 42, 'author': 'alice'},
                  onRepostChanged: (_) async {},
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-to-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-chat-9')));
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostShareSheet), findsNothing);
    expect(api.sends, 1);
  });
  testWidgets('malformed share receipt does not report success', (
    tester,
  ) async {
    final api = EncryptedShareApi()..status = {'mode': 'legacy'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => FeedPostShareSheet(
                  api: api,
                  post: const {'id': 42, 'author': 'alice'},
                  onRepostChanged: (_) async {},
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-to-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-chat-9')));
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostShareSheet), findsOneWidget);
    expect(
      find.text('Chưa xác nhận gửi. Hãy kiểm tra hội thoại trước khi gửi lại.'),
      findsOneWidget,
    );
  });
  testWidgets('lost share reply retries with the original clientId', (
    tester,
  ) async {
    final api = EncryptedShareApi()
      ..status = {'mode': 'legacy'}
      ..loseReply = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => FeedPostShareSheet(
                  api: api,
                  post: const {'id': 42, 'author': 'alice'},
                  onRepostChanged: (_) async {},
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-to-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-chat-9')));
    await tester.pumpAndSettle();
    api.status = {'mode': 'e2ee'};
    await tester.tap(find.byKey(const ValueKey('feed-share-chat-9')));
    await tester.pumpAndSettle();
    expect(api.sends, 1);
    expect(
      find.text(
        'Không thể xác minh gửi an toàn. Hãy mở hội thoại để kiểm tra.',
      ),
      findsOneWidget,
    );
    api.status = {'mode': 'legacy'};
    api.loseReply = false;
    api.validReply = true;
    await tester.tap(find.byKey(const ValueKey('feed-share-chat-9')));
    await tester.pumpAndSettle();
    expect(api.sends, 2);
    expect(api.clientIds[1], api.clientIds[0]);
    expect(find.byType(FeedPostShareSheet), findsNothing);
  });
  testWidgets('encrypted chat never receives plaintext share', (tester) async {
    final api = EncryptedShareApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                isScrollControlled: true,
                builder: (_) => FeedPostShareSheet(
                  api: api,
                  post: const {'id': 42, 'author': 'alice'},
                  onRepostChanged: (_) async {},
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-to-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-chat-9')));
    await tester.pumpAndSettle();
    expect(api.sends, 0);
    expect(find.byType(FeedPostShareSheet), findsOneWidget);
    expect(
      find.text(
        'Không thể xác minh gửi an toàn. Hãy mở hội thoại để kiểm tra.',
      ),
      findsOneWidget,
    );
  });
  testWidgets('malformed encryption status never sends plaintext', (
    tester,
  ) async {
    final api = EncryptedShareApi()
      ..status = {'mode': 'legacy', 'autoEnabled': 'true'};
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeedPostShareSheet(
            api: api,
            post: const {'id': 42, 'author': 'alice'},
            onRepostChanged: (_) async {},
          ),
        ),
      ),
    );
    await tester.tap(find.byKey(const ValueKey('feed-share-to-chat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('feed-share-chat-9')));
    await tester.pumpAndSettle();
    expect(api.sends, 0);
    expect(
      find.text(
        'Không thể xác minh gửi an toàn. Hãy mở hội thoại để kiểm tra.',
      ),
      findsOneWidget,
    );
  });
  testWidgets('clipboard failure keeps share sheet open with localized error', (
    tester,
  ) async {
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          throw PlatformException(code: 'denied');
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      UiTranslations(
        locale: 'en',
        messages: const {},
        child: MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => FeedPostShareSheet(
                    api: DemoApi(),
                    post: const {'id': 42, 'author': 'alice'},
                    onRepostChanged: (_) async {},
                  ),
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sao chép liên kết'));
    await tester.pumpAndSettle();
    expect(find.byType(FeedPostShareSheet), findsOneWidget);
    expect(find.text('Could not copy the post link.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('quick repost falls back when original id is missing', (
    tester,
  ) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'Clipboard.setData') {
          copied = (call.arguments as Map)['text'] as String?;
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showModalBottomSheet<void>(
                context: context,
                builder: (_) => FeedPostShareSheet(
                  api: DemoApi(),
                  post: const {
                    'id': 42,
                    'author': 'alice',
                    'repostKind': 'quick',
                    'originalPost': {},
                  },
                  onRepostChanged: (_) async {},
                ),
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sao chép liên kết'));
    await tester.pumpAndSettle();
    expect(copied, 'https://chat.codelocal.cloud/alice/post/42?ref=share');
    expect(tester.takeException(), isNull);
  });
}

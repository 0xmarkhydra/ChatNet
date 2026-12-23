import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/data/chat_local_state.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_story_viewer.dart';

class _ExpiringStoryFixture extends DemoApi {
  final recipient = Completer<void>();
  int lookups = 0;
  int writes = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/conversations/direct') {
      lookups++;
      await recipient.future;
      return {'id': 2, 'type': 'direct', 'otherUsername': 'fixture-sender'};
    }
    if (method == 'GET' && path == '/api/conversations/2/e2ee/status') {
      return {'mode': 'legacy', 'autoEnabled': false};
    }
    if (method == 'POST' && path.endsWith('/messages')) {
      writes++;
      throw StateError('No message write belongs in this fixture');
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final (expires, succeeds) in [
    (true, true),
    (true, false),
    (false, false),
  ]) {
    testWidgets(
      'Story reply lookup expiry: expires=$expires succeeds=$succeeds',
      (tester) async {
        final api = _ExpiringStoryFixture();
        addTearDown(api.dispose);
        var now = DateTime.now();
        final expiresAt = now.add(const Duration(minutes: 15));
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => Navigator.of(context).push<void>(
                    MaterialPageRoute(
                      builder: (_) => FeedStoryViewer(
                        api: api,
                        initialIndex: 0,
                        onSeen: (_) {},
                        onDelete: (_) {},
                        onProfile: (_) {},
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
                      ),
                    ),
                  ),
                  child: const Text('Open fixture'),
                ),
              ),
            ),
          ),
        );
        await tester.tap(find.text('Open fixture'));
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 400));
        final field = find.byType(TextField);
        const draft = 'Giữ phản hồi chưa gửi';
        await tester.enterText(field, draft);
        await tester.pump();
        await tester.tap(find.byKey(const ValueKey('story-reply-send')));
        await tester.pump();
        expect(api.lookups, 1);
        if (expires) now = expiresAt;
        if (succeeds) {
          api.recipient.complete();
        } else {
          api.recipient.completeError(
            const ApiError('fixture lookup failure', 503),
          );
        }
        await tester.pump();
        await tester.pump(const Duration(milliseconds: 350));
        expect(
          find.text(
            expires
                ? 'Tin này không còn nhận phản hồi.'
                : 'Chưa gửi được. Thử lại',
          ),
          findsOneWidget,
        );
        if (expires) expect(find.text('Chưa gửi được. Thử lại'), findsNothing);
        expect(tester.widget<TextField>(field).controller!.text, draft);
        expect(api.writes, 0);
        expect(ChatLocalState.shared(api).outbox, isEmpty);
        expect(api.lookups, 1);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 300));
      },
    );
  }
}

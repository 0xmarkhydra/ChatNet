import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/group_tools.dart';

class _HeldMediaApi extends DemoApi {
  final media = Completer<Json>();
  final calls = <Uri>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final request = Uri.parse(path);
    if (method != 'GET' || !request.path.endsWith('/shared')) {
      return super.request(method, path, body);
    }
    calls.add(request);
    if (request.queryParameters['kind'] == 'media') return media.future;
    return {
      'items': [
        {
          'attachments': [
            {'kind': 'file', 'name': 'Fixture report.pdf', 'sizeBytes': 40},
          ],
        },
      ],
    };
  }
}

void main() {
  testWidgets(
    'DM-12 switches to Files while Media is pending without losing the load',
    (tester) async {
      final api = _HeldMediaApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showSharedContent(context, api, {'id': 22}, channelId: 7),
                child: const Text('Open shared items'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open shared items'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      expect(api.calls.map((uri) => uri.queryParameters['kind']), ['media']);
      final tabs = find.byType(Tab);
      await tester.tap(tabs.at(1));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 450));
      await tester.pump();
      expect(
        api.calls.map((uri) => uri.queryParameters['kind']),
        ['media', 'files'],
        reason:
            'Files must load even while the Media request is still pending.',
      );
      expect(api.media.isCompleted, isFalse);
      expect(find.text('Fixture report.pdf'), findsOneWidget);
      api.media.complete({'items': <Json>[]});
      await tester.pumpAndSettle();
      await tester.tap(tabs.first);
      await tester.pumpAndSettle();
      await tester.tap(tabs.at(1));
      await tester.pumpAndSettle();
      expect(find.text('Fixture report.pdf'), findsOneWidget);
      expect(api.calls, hasLength(2));
      expect(
        api.calls.every((uri) => uri.queryParameters['channelId'] == '7'),
        isTrue,
      );
      expect(tester.takeException(), isNull);
    },
  );
}

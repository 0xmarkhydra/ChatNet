import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/group_tools.dart';

class _SharedFixture extends DemoApi {
  final kinds = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    expect(method, 'GET');
    expect(uri.path, '/api/conversations/22/shared');
    expect(uri.queryParameters['channelId'], '61');
    final kind = uri.queryParameters['kind']!;
    kinds.add(kind);
    if (kind != 'files') return {'items': <Json>[]};
    const sizes = <Object?>[1580, 1580.0, ' 1580 ', 1580.5, 'n/a', 0, -1, null];
    return {
      'items': [
        {
          'attachments': [
            for (final (index, size) in sizes.indexed)
              {
                'kind': 'file',
                'name': 'Fixture file $index',
                'url':
                    'https://fixture.invalid/$index.pdf?download=fixture-only',
                'sizeBytes': size,
              },
          ],
        },
      ],
    };
  }
}

class _DelayedSharedFixture extends DemoApi {
  final kinds = <String>[];
  final media = Completer<Json>();

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    expect(method, 'GET');
    expect(uri.path, '/api/conversations/22/shared');
    expect(uri.queryParameters['channelId'], '61');
    final kind = uri.queryParameters['kind']!;
    kinds.add(kind);
    if (kind == 'media') return media.future;
    expect(kind, 'files');
    return {
      'items': [
        {
          'attachments': [
            {
              'kind': 'file',
              'name': 'Independent file fixture',
              'url': 'https://fixture.invalid/file.pdf',
              'sizeBytes': 1580,
            },
          ],
        },
      ],
    };
  }
}

void main() {
  testWidgets(
    'CH-06c reports real file sizes without printing URL query data',
    (tester) async {
      tester.view.physicalSize = const Size(320, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _SharedFixture();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () =>
                    showSharedContent(context, api, {'id': 22}, channelId: 61),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tệp'));
      await tester.pumpAndSettle();
      for (var index = 0; index < 8; index++) {
        final row = find.widgetWithText(ListTile, 'Fixture file $index');
        if (row.evaluate().isEmpty) {
          await tester.scrollUntilVisible(
            row,
            70,
            scrollable: find.byType(Scrollable).last,
          );
        }
        expect(
          find.descendant(
            of: row,
            matching: find.text(
              index < 3 ? '1.6 KB · fixture.invalid' : 'fixture.invalid',
            ),
          ),
          findsOneWidget,
          reason: 'Fixture file $index',
        );
      }
      expect(find.textContaining('download=fixture-only'), findsNothing);
      expect(api.kinds, ['media', 'files']);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('CH-06c file tab loads while media is still pending', (
    tester,
  ) async {
    final api = _DelayedSharedFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showSharedContent(context, api, {'id': 22}, channelId: 61),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
    expect(api.kinds, ['media']);
    try {
      await tester.tap(find.text('Tệp'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pump(const Duration(milliseconds: 100));
      expect(api.kinds, ['media', 'files']);
      expect(find.text('Independent file fixture'), findsOneWidget);
    } finally {
      api.media.complete({'items': <Json>[]});
      await tester.pumpAndSettle();
    }
    expect(find.text('Independent file fixture'), findsOneWidget);
    await tester.tap(find.text('Ảnh & video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tệp'));
    await tester.pumpAndSettle();
    expect(api.kinds, ['media', 'files']);
    expect(find.text('Independent file fixture'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

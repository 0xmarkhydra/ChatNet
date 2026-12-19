import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/group_tools.dart';
import 'package:soco/localization.dart';

class _SharedFixture extends DemoApi {
  _SharedFixture({this.longName = false});
  final bool longName;
  static const longFileName =
      'A very long shared project attachment that should wrap to two lines only.pdf';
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
                'name': longName && index == 0
                    ? longFileName
                    : 'Fixture file $index',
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

class _RetrySharedFixture extends DemoApi {
  _RetrySharedFixture(this.status);
  final int status;
  final kinds = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    expect(method, 'GET');
    expect(uri.path, '/api/conversations/22/shared');
    expect(uri.queryParameters['channelId'], '61');
    final kind = uri.queryParameters['kind']!;
    kinds.add(kind);
    if (kind == 'media') return {'items': <Json>[]};
    expect(kind, 'files');
    if (kinds.where((kind) => kind == 'files').length == 1 || status == 403) {
      throw ApiError('internal-fixture-detail', status);
    }
    return {
      'items': [
        {
          'attachments': [
            {
              'kind': 'file',
              'name': 'Recovered file fixture',
              'url': 'https://fixture.invalid/file.pdf',
            },
          ],
        },
      ],
    };
  }
}

class _LinksFixture extends DemoApi {
  _LinksFixture({this.noLinks = false});
  final bool noLinks;
  final kinds = <String>[];
  static const link = 'https://fixture.invalid/guide?topic=demo&mode=compact';

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    expect(method, 'GET');
    expect(uri.path, '/api/conversations/22/shared');
    expect(uri.queryParameters['channelId'], '61');
    final kind = uri.queryParameters['kind']!;
    kinds.add(kind);
    if (kind != 'links') return {'items': <Json>[]};
    return {
      'items': noLinks
          ? [
              {'text': 'No URL in this message'},
            ]
          : [
              {'text': 'Guide: ($link).'},
              {'text': 'https://fixture.invalid/info', 'sender': 'a_friend'},
            ],
    };
  }
}

Future<void> _openSharedTab(
  WidgetTester tester,
  DemoApi api, {
  String tab = 'Files',
}) async {
  tester.view.physicalSize = const Size(320, 560);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.textScaleFactorTestValue = 1.3;
  addTearDown(dispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      builder: (_, child) => UiTranslations(
        locale: 'en',
        messages: demoEnglishBundle,
        child: child!,
      ),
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
  await tester.tap(find.text(tab));
  await tester.pumpAndSettle();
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
        final row = find.byKey(ValueKey('chat-shared-file-$index'));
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

  testWidgets('CH-06c retries only the failed tab after an explicit tap', (
    tester,
  ) async {
    final api = _RetrySharedFixture(503);
    await _openSharedTab(tester, api);
    expect(find.textContaining('internal-fixture-detail'), findsNothing);
    expect(find.text('Could not load shared content'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(find.text('Photos & video'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Files'));
    await tester.pumpAndSettle();
    expect(api.kinds, ['media', 'files']);
    final retry = find.widgetWithText(FilledButton, 'Try again');
    expect(retry.hitTestable(), findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(api.kinds, ['media', 'files', 'files']);
    expect(find.text('Recovered file fixture'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CH-06c does not suggest retry when files are forbidden', (
    tester,
  ) async {
    final api = _RetrySharedFixture(403);
    await _openSharedTab(tester, api);
    expect(find.textContaining('internal-fixture-detail'), findsNothing);
    expect(find.text('The shared content is unavailable.'), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(api.kinds, ['media', 'files']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CH-06c localizes the shared content sheet in Japanese', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 560);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);
    final api = _SharedFixture();
    await tester.pumpWidget(
      MaterialApp(
        builder: (_, child) =>
            UiTranslations(locale: 'ja', messages: const {}, child: child!),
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
    expect(find.text('共有コンテンツ'), findsOneWidget);
    expect(find.text('写真と動画'), findsOneWidget);
    expect(find.text('ファイル'), findsOneWidget);
    expect(find.text('リンク'), findsOneWidget);
    expect(find.text('共有コンテンツはまだありません'), findsOneWidget);
    expect(find.byTooltip('閉じる'), findsOneWidget);
    await tester.tap(find.text('ファイル'));
    await tester.pumpAndSettle();
    expect(find.text('Fixture file 0'), findsOneWidget);
    expect(api.kinds, ['media', 'files']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CH-06c file card bounds a long name and opens the original', (
    tester,
  ) async {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method != 'launch') return null;
      launched.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final api = _SharedFixture(longName: true);
    await _openSharedTab(tester, api);

    final title = find.text(_SharedFixture.longFileName);
    final text = tester.widget<Text>(title);
    expect(text.maxLines, 2);
    expect(text.overflow, TextOverflow.ellipsis);
    final first = find.byKey(const ValueKey('chat-shared-file-0'));
    final second = find.byKey(const ValueKey('chat-shared-file-1'));
    expect(tester.getSize(first).height, greaterThanOrEqualTo(58));
    expect(
      tester.getTopLeft(second).dy - tester.getBottomLeft(first).dy,
      closeTo(6, .01),
    );
    expect(find.textContaining('download=fixture-only'), findsNothing);
    expect(first.hitTestable(), findsOneWidget);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(launched, ['https://fixture.invalid/0.pdf?download=fixture-only']);
    expect(api.kinds, ['media', 'files']);
    expect(tester.takeException(), isNull);
  });

  testWidgets('CH-06c link cards preserve the original destination', (
    tester,
  ) async {
    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method != 'launch') return null;
      launched.add((call.arguments as Map)['url'] as String);
      return true;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final api = _LinksFixture();
    await _openSharedTab(tester, api, tab: 'Links');
    expect(find.text('@null'), findsNothing);
    expect(find.text('@a_friend'), findsOneWidget);
    expect(find.text(_LinksFixture.link), findsOneWidget);
    final first = find.byKey(const ValueKey('chat-shared-link-0'));
    final second = find.byKey(const ValueKey('chat-shared-link-1'));
    expect(tester.getSize(first).height, greaterThanOrEqualTo(58));
    expect(
      tester.getTopLeft(second).dy - tester.getBottomLeft(first).dy,
      closeTo(6, .01),
    );
    expect(first.hitTestable(), findsOneWidget);
    await tester.tap(first);
    await tester.pumpAndSettle();
    expect(launched, [_LinksFixture.link]);
    expect(api.kinds, ['media', 'links']);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'CH-06c shows the empty state when shared messages contain no URL',
    (tester) async {
      final api = _LinksFixture(noLinks: true);
      await _openSharedTab(tester, api, tab: 'Links');
      expect(find.text('Nothing shared yet'), findsOneWidget);
      expect(find.byKey(const ValueKey('chat-shared-link-0')), findsNothing);
      expect(api.kinds, ['media', 'links']);
      expect(tester.takeException(), isNull);
    },
  );
}

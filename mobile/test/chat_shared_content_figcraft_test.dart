import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/demo.dart';
import 'package:soco/group_tools.dart';
import 'package:soco/media_viewer.dart';
import 'package:soco/presentation/chat_information_sheet.dart';

class _RetrySharedPreviewApi extends DemoApi {
  final calls = <(String, String)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    calls.add((method, path));
    if (calls.length == 1) throw StateError('fixture preview unavailable');
    return {'items': <Json>[]};
  }
}

class _SharedApi extends DemoApi {
  final requests = <Uri>[];
  List<Json>? linkItems;
  List<Json>? fileItems;
  bool linkFailure = false;
  static const image = 'https://fixture.invalid/shared-1.png';
  static const longName =
      'Tên tài liệu rất dài của nhóm về chuyến đi cần xem trên màn hình hẹp.pdf';
  static const longUrl = 'https://fixture.invalid/long.pdf?ticket=synthetic';

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (method != 'GET' || !uri.path.endsWith('/shared')) {
      return super.request(method, path, body);
    }
    requests.add(uri);
    if (uri.queryParameters['limit'] == '24') return {'items': <Json>[]};
    if (uri.queryParameters['kind'] == 'links' && linkFailure) {
      throw StateError('fixture link request failed');
    }
    final files = fileItems;
    if (uri.queryParameters['kind'] == 'files' && files != null) {
      return {'items': files};
    }
    final items = switch (uri.queryParameters['kind']) {
      'media' => [
        {
          'attachments': [
            {'kind': 'image', 'url': image},
            {'kind': 'video', 'url': 'https://fixture.invalid/shared.mp4'},
            {'kind': 'image', 'url': 'https://fixture.invalid/shared-2.png'},
            {'kind': 'image', 'url': 'https://fixture.invalid/shared-3.png'},
          ],
        },
      ],
      'files' => [
        {
          'attachments': [
            {
              'kind': 'file',
              'name': 'Kế hoạch.pdf',
              'url': 'https://fixture.invalid/plan.pdf',
              'sizeBytes': 240000,
            },
            {'kind': 'file', 'name': longName, 'url': longUrl},
            {
              'kind': 'audio',
              'name': 'Ghi chú thoại.m4a',
              'url': 'https://fixture.invalid/note.m4a',
            },
          ],
        },
      ],
      'links' =>
        linkItems ??
            [
              {
                'text': 'https://fixture.invalid/article',
                'sender': 'linhnguyen',
              },
            ],
      _ => <Json>[],
    };
    return {'items': items};
  }
}

class _PagedSharedApi extends DemoApi {
  _PagedSharedApi({this.failFirstAppend = false});

  final bool failFirstAppend;
  final requests = <Uri>[];
  final arrival = Completer<void>();
  int appendAttempts = 0;

  static Json _message(int id, String name) => {
    'id': id,
    'attachments': [
      {'kind': 'file', 'name': name, 'url': 'https://fixture.invalid/$id.pdf'},
    ],
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    expect(method, 'GET');
    expect(uri.path, '/api/conversations/22/shared');
    expect(uri.queryParameters['channelId'], '7');
    requests.add(uri);
    if (uri.queryParameters['kind'] != 'files') return {'items': <Json>[]};
    final first = _message(100, 'Current fixture.pdf');
    final before = uri.queryParameters['before'];
    if (before == null) {
      return {
        'items': [first],
        'nextBefore': 100,
      };
    }
    expect(before, '100');
    appendAttempts++;
    if (failFirstAppend && appendAttempts == 1) {
      throw StateError('fixture-only raw diagnostic');
    }
    if (!failFirstAppend) await arrival.future;
    return {
      'items': [first, _message(99, 'Older fixture.pdf')],
      'nextBefore': 100,
    };
  }
}

Future<void> _tapSharedTab(WidgetTester tester, String kind) async {
  final tab = find.byKey(ValueKey('chat-shared-tab-$kind'));
  await tester.ensureVisible(tab);
  await tester.pumpAndSettle();
  expect(tab.hitTestable(), findsOneWidget);
  await tester.tap(tab);
  await tester.pumpAndSettle();
}

Finder _tile(int index) => find.byKey(ValueKey('chat-shared-media-$index'));

void _expectGrid(WidgetTester tester) {
  final tile0 = tester.getRect(_tile(0));
  final tile1 = tester.getRect(_tile(1));
  final tile2 = tester.getRect(_tile(2));
  final tile3 = tester.getRect(_tile(3));
  expect(tile0.top, tile1.top);
  expect(tile0.top, tile2.top);
  expect(tile1.left - tile0.right, closeTo(6, .01));
  expect(tile2.left - tile1.right, closeTo(6, .01));
  expect(tile3.top - tile0.bottom, closeTo(6, .01));
  expect(tile3.left, tile0.left);
  expect(tile0.width / tile0.height, closeTo(115 / 102, .01));
  expect(tile0.width, greaterThanOrEqualTo(44));
  expect(
    tester
        .widget<AppIcon>(
          find.descendant(of: _tile(1), matching: find.byType(AppIcon)),
        )
        .icon,
    LucideIcons.play,
  );
}

Future<void> _openLinks(
  WidgetTester tester,
  DemoApi api, {
  double height = 420,
}) async {
  tester.view.physicalSize = Size(320, height);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.textScaleFactorTestValue = 1.6;
  addTearDown(dispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () =>
                showSharedContent(context, api, {'id': 22}, channelId: 7),
            child: const Text('Open links'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open links'));
  await tester.pumpAndSettle();
  await _tapSharedTab(tester, 'links');
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('MSG-008 loads older shared files once and deduplicates', (
    tester,
  ) async {
    final api = _PagedSharedApi();
    addTearDown(api.dispose);
    await _openLinks(tester, api, height: 568);
    await _tapSharedTab(tester, 'files');
    final next = find.byKey(const ValueKey('chat-shared-load-more-files'));
    expect(find.text('Current fixture.pdf'), findsOneWidget);
    expect(next.hitTestable(), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(tester.widget<OutlinedButton>(next).onPressed, isNull);
    await tester.tap(next, warnIfMissed: false);
    expect(api.appendAttempts, 1);

    api.arrival.complete();
    await tester.pumpAndSettle();
    expect(find.text('Current fixture.pdf'), findsOneWidget);
    expect(find.text('Older fixture.pdf'), findsOneWidget);
    expect(next, findsNothing);
    await _tapSharedTab(tester, 'audio');
    await _tapSharedTab(tester, 'files');
    expect(
      api.requests.where((uri) => uri.queryParameters['kind'] == 'files'),
      hasLength(2),
    );
  });

  testWidgets('MSG-008 keeps loaded files when older paging needs retry', (
    tester,
  ) async {
    final api = _PagedSharedApi(failFirstAppend: true);
    addTearDown(api.dispose);
    await _openLinks(tester, api, height: 568);
    await _tapSharedTab(tester, 'files');
    final next = find.byKey(const ValueKey('chat-shared-load-more-files'));
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(find.text('Current fixture.pdf'), findsOneWidget);
    expect(find.text('fixture-only raw diagnostic'), findsNothing);
    expect(
      find.descendant(of: next, matching: find.text('Thử lại')),
      findsOneWidget,
    );

    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(api.appendAttempts, 2);
    expect(find.text('Older fixture.pdf'), findsOneWidget);
    expect(next, findsNothing);
  });

  testWidgets('MSG-008 scrolls the paging button into view at 320x420', (
    tester,
  ) async {
    final api = _PagedSharedApi(failFirstAppend: true);
    addTearDown(api.dispose);
    await _openLinks(tester, api);
    await _tapSharedTab(tester, 'files');

    final page = find.byKey(const ValueKey('chat-shared-page-files'));
    final next = find.byKey(const ValueKey('chat-shared-load-more-files'));
    await tester.scrollUntilVisible(
      next,
      36,
      scrollable: find.descendant(of: page, matching: find.byType(Scrollable)),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(next.hitTestable(), findsOneWidget);
    await tester.tap(next);
    await tester.pumpAndSettle();
    expect(api.appendAttempts, 1);
    expect(tester.takeException(), isNull);
  });

  for (final dark in [false, true]) {
    testWidgets('DM-12 preview status keeps the intended palette: dark=$dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _RetrySharedPreviewApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? buildSocoDarkTheme() : ThemeData.light(),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showChatInformationSheet(
                  context,
                  api: api,
                  conversation: {'id': 22, 'name': 'Fixture chat'},
                  channelId: 0,
                  isDemo: true,
                ),
                child: const Text('Open fixture'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open fixture'));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('chat-info-panel'));
      final panelColor = tester.widget<Material>(panel).color!;
      expect(panelColor, dark ? SocoDarkColors.surface : Colors.white);
      final panelTitle = tester.widget<Text>(find.text('Thông tin hội thoại'));
      final panelInk = panelTitle.style!.color!;
      expect(panelInk, dark ? SocoDarkColors.ink : const Color(0xFF1A2D4B));
      final close = find.byKey(const ValueKey('chat-info-close'));
      expect(close.hitTestable(), findsOneWidget);
      expect(
        tester.widget<IconButton>(close).style!.backgroundColor!.resolve({}),
        dark ? SocoDarkColors.surfaceSoft : const Color(0xFFF0F4FD),
      );
      final panelContrast =
          (panelInk.computeLuminance() + .05) /
          (panelColor.computeLuminance() + .05);
      if (dark) expect(panelContrast, greaterThanOrEqualTo(4.5));

      final shell = find.byKey(const ValueKey('chat-info-shared-preview'));
      final status = find.byKey(
        const ValueKey('chat-info-shared-preview-status'),
      );
      await tester.ensureVisible(status);
      await tester.pumpAndSettle();
      final container = tester.widget<Container>(status);
      final background = (container.decoration! as BoxDecoration).color!;
      final label = find.descendant(of: status, matching: find.byType(Text));
      final text = tester.widget<Text>(label);
      expect(text.data, contains('tải được ảnh xem trước'));
      final ink = text.style!.color!;
      expect(
        (tester.widget<Container>(shell).decoration! as BoxDecoration).color,
        dark ? SocoDarkColors.surface : const Color(0xFFFAFCFF),
      );
      expect(
        background,
        dark ? SocoDarkColors.surfaceSoft : const Color(0xFFF5F8FD),
      );
      expect(ink, dark ? SocoDarkColors.muted : const Color(0xFF8193AE));
      if (dark) {
        final contrast =
            (ink.computeLuminance() + .05) /
            (background.computeLuminance() + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
      expect(api.calls, hasLength(1));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('DM-12 shared-media preview retries once and stays open', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _RetrySharedPreviewApi();
    addTearDown(api.dispose);
    ChatInfoAction? chosen;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                chosen = await showChatInformationSheet(
                  context,
                  api: api,
                  conversation: {
                    'id': 22,
                    'name': 'Fixture team',
                    'type': 'group',
                  },
                  channelId: 7,
                  isDemo: true,
                );
              },
              child: const Text('Open fixture'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open fixture'));
    await tester.pumpAndSettle();
    final preview = find.byKey(const ValueKey('chat-info-shared-preview'));
    final retry = find.descendant(
      of: preview,
      matching: find.textContaining('tải được ảnh xem trước'),
    );
    expect(retry, findsOneWidget);
    await tester.ensureVisible(retry);
    await tester.pumpAndSettle();
    expect(retry.hitTestable(), findsOneWidget);
    await tester.tap(retry);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(preview, findsOneWidget);
    expect(retry, findsNothing);
    expect(chosen, isNull);
    const request = (
      'GET',
      '/api/conversations/22/shared?kind=media&limit=24&channelId=7',
    );
    expect(api.calls, [request, request]);
  });

  testWidgets('DM-12 search filters loaded files without extra requests', (
    tester,
  ) async {
    final api = _SharedApi();
    addTearDown(api.dispose);
    tester.view.physicalSize = const Size(320, 580);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.binding.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(
      tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showSharedContent(context, api, {'id': 22}, channelId: 7),
              child: const Text('Open search fixture'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open search fixture'));
    await tester.pumpAndSettle();
    await _tapSharedTab(tester, 'files');
    expect(find.byKey(const ValueKey('chat-shared-file-0')), findsOneWidget);
    final count = api.requests.length;
    final toggle = find.byKey(const ValueKey('chat-shared-search-toggle'));
    final firstFile = find.byKey(const ValueKey('chat-shared-file-0'));
    final fileTop = tester.getTopLeft(firstFile).dy;
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('chat-shared-search-field'));
    // PL-01b: the field replaces the title, so the list stays in place.
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-shared-header')),
        matching: search,
      ),
      findsOneWidget,
    );
    expect(tester.getTopLeft(firstFile).dy, fileTop);
    await tester.enterText(search, ' FIXTURE.INVALID ');
    await tester.pumpAndSettle();
    expect(find.text(_SharedApi.longName), findsOneWidget);
    await tester.enterText(search, 'missing-fixture-name');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('chat-shared-search-no-matches')),
      findsOneWidget,
    );
    expect(find.text(_SharedApi.longName), findsNothing);
    await tester.tap(toggle);
    await tester.pumpAndSettle();
    expect(find.text(_SharedApi.longName), findsOneWidget);
    expect(api.requests, hasLength(count));
    expect(
      api.requests.every((uri) => uri.queryParameters['channelId'] == '7'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });

  testWidgets('CH-06c opens shared media and keeps the four real tabs', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _SharedApi()..stories.clear();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    final entry = find.text('File phương tiện');
    await Scrollable.ensureVisible(tester.element(entry), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(entry.hitTestable());
    await tester.pumpAndSettle();
    _expectGrid(tester);
    expect(find.byType(Tab), findsNWidgets(4));

    await tester.tap(_tile(0));
    await tester.pumpAndSettle();
    final viewer = tester.widget<AttachmentView>(find.byType(AttachmentView));
    expect(viewer.attachment['url'], _SharedApi.image);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AttachmentView), findsNothing);

    await _tapSharedTab(tester, 'files');
    await tester.pumpAndSettle();
    expect(find.text('Kế hoạch.pdf'), findsOneWidget);
    expect(find.text('240 KB · fixture.invalid'), findsOneWidget);
    await _tapSharedTab(tester, 'links');
    await tester.pumpAndSettle();
    expect(find.text('https://fixture.invalid/article'), findsOneWidget);
    final collection = api.requests.where(
      (uri) => uri.queryParameters['limit'] == '48',
    );
    expect(collection.map((uri) => uri.path).toSet(), {
      '/api/conversations/2/shared',
    });
    expect(collection.map((uri) => uri.queryParameters['kind']).toList(), [
      'media',
      'files',
      'links',
    ]);
    expect(collection.map((uri) => uri.queryParameters['channelId']).toSet(), {
      '0',
    });
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.takeException(), isNull);
  });

  testWidgets('CH-06c fits three columns on a narrow channel sheet', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _SharedApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showSharedContent(context, api, {'id': 22}, channelId: 7),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    _expectGrid(tester);
    expect(api.requests.single.queryParameters['channelId'], '7');
    expect(api.requests.single.path, '/api/conversations/22/shared');
    expect(tester.takeException(), isNull);
  });

  testWidgets('CH-06c formats only positive whole file sizes', (tester) async {
    final api = _SharedApi()
      ..fileItems = [
        {
          'attachments': [
            for (final (index, size) in <(int, Object)>[
              (0, 1580),
              (1, 1580.0),
              (2, ' 1580 '),
              (3, 'n/a'),
              (4, 1580.5),
              (5, 0),
            ])
              {
                'kind': 'file',
                'name': 'Attachment $index',
                'url': 'https://fixture.invalid/$index.pdf',
                'sizeBytes': size,
              },
          ],
        },
      ];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showSharedContent(context, api, {'id': 22}),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await _tapSharedTab(tester, 'files');
    await tester.pumpAndSettle();

    for (var index = 0; index < 6; index++) {
      final row = find.byKey(ValueKey('chat-shared-file-$index'));
      if (row.evaluate().isEmpty) {
        await tester.scrollUntilVisible(
          row,
          60,
          scrollable: find.descendant(
            of: find.byKey(const ValueKey('chat-shared-page-files')),
            matching: find.byType(Scrollable),
          ),
        );
        await tester.pumpAndSettle();
      }
      expect(
        find.descendant(
          of: row,
          matching: find.text(
            index < 3 ? '1.6 KB · fixture.invalid' : 'fixture.invalid',
          ),
        ),
        findsOneWidget,
        reason: 'attachment $index',
      );
    }
  });

  testWidgets('CH-06c file rows keep long names and open the original URL', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.textScaleFactorTestValue = 1.5;
    addTearDown(dispatcher.clearTextScaleFactorTestValue);

    const launcher = MethodChannel('plugins.flutter.io/url_launcher');
    final launched = <String>[];
    final messenger = tester.binding.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(launcher, (call) async {
      if (call.method == 'launch') {
        launched.add((call.arguments as Map)['url'] as String);
        return true;
      }
      return null;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
    final api = _SharedApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () =>
                  showSharedContent(context, api, {'id': 22}, channelId: 7),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await _tapSharedTab(tester, 'files');
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('chat-shared-file-1'));
    final title = find.descendant(
      of: row,
      matching: find.text(_SharedApi.longName),
    );
    final label = tester.widget<Text>(title);
    expect(label.maxLines, 2);
    expect(label.overflow, TextOverflow.ellipsis);
    expect(tester.getSize(row).height, greaterThanOrEqualTo(58));
    expect(
      find.descendant(of: row, matching: find.text('fixture.invalid')),
      findsOneWidget,
    );
    expect(find.textContaining('ticket=synthetic'), findsNothing);
    expect(find.text('Ghi chú thoại.m4a'), findsNothing);
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(launched, [_SharedApi.longUrl]);
    final audioTab = find.byKey(const ValueKey('chat-shared-tab-audio'));
    await tester.ensureVisible(audioTab);
    await tester.pumpAndSettle();
    await tester.tap(audioTab);
    await tester.pumpAndSettle();
    expect(find.text('Ghi chú thoại.m4a'), findsOneWidget);
    expect(find.text(_SharedApi.longName), findsNothing);
    final filesRequests = api.requests.where(
      (request) => request.queryParameters['kind'] == 'files',
    );
    expect(filesRequests, hasLength(1));
    expect(filesRequests.single.queryParameters['channelId'], '7');
  });
  testWidgets(
    'CH-06c links preserve their exact destination on a narrow screen',
    (tester) async {
      const url =
          'https://fixture.invalid/a/very/long/article?view=full&next=%2Fhelp#part';
      final api = _SharedApi()
        ..linkItems = [
          {'text': 'Xem ($url).', 'sender': 'linhnguyen'},
          {'text': 'https://fixture.invalid/other'},
        ];
      final launched = <String>[];
      const launcher = MethodChannel('plugins.flutter.io/url_launcher');
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(launcher, (call) async {
        if (call.method != 'launch') return null;
        launched.add((call.arguments as Map)['url'] as String);
        return true;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(launcher, null));
      await _openLinks(tester, api);
      final row = find.byKey(const ValueKey('chat-shared-link-0'));
      expect(tester.getSize(row).height, greaterThanOrEqualTo(58));
      final label = tester.widget<Text>(find.text(url));
      expect(label.maxLines, 2);
      expect(label.overflow, TextOverflow.ellipsis);
      expect(find.text('@linhnguyen'), findsOneWidget);
      await tester.tap(row.hitTestable());
      await tester.pumpAndSettle();
      expect(launched, [url]);
      final other = find.text('https://fixture.invalid/other');
      await tester.scrollUntilVisible(
        other,
        65,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('chat-shared-links')),
          matching: find.byType(Scrollable),
        ),
      );
      await tester.pumpAndSettle();
      expect(other, findsOneWidget);
      expect(find.text('@null'), findsNothing);
      expect(api.requests.last.queryParameters['channelId'], '7');
      expect(api.requests.last.queryParameters['kind'], 'links');
      expect(tester.takeException(), isNull);
    },
  );

  for (final fails in [false, true]) {
    testWidgets(
      'CH-06c links state stays readable short and narrow (fails=$fails)',
      (tester) async {
        final api = _SharedApi()
          ..linkFailure = fails
          ..linkItems = [
            {'text': 'Không có địa chỉ', 'sender': 'linhnguyen'},
          ];
        await _openLinks(tester, api);
        final title = find.descendant(
          of: find.byKey(const ValueKey('chat-shared-page-links')),
          matching: find.text(
            fails ? 'Chưa tải được nội dung' : 'Chưa có nội dung',
          ),
        );
        expect(title, findsOneWidget);
        final viewport = tester.getRect(find.byType(TabBarView));
        final center = tester.getCenter(title);
        expect(
          viewport.contains(center),
          isTrue,
          reason: '$center in $viewport',
        );
        expect(find.byKey(const ValueKey('chat-shared-link-0')), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

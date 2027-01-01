import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/explore_screen.dart';

class _CommunityFixture extends DemoApi {
  final joined = Completer<String>();
  final requests = <String>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/groups/public?')) {
      return [
        {
          'id': 41,
          'name': 'Bảo tàng cuối tuần',
          'topic': 'Văn hóa',
          'description': 'Chia sẻ kế hoạch tham quan.',
          'visibility': 'public',
          'memberCount': 12,
        },
      ];
    }
    if (method == 'GET' && path.startsWith('/api/feed/topics?')) {
      return {
        'items': [
          {'key': 'museum', 'name': 'Bảo tàng', 'postCount': 4},
        ],
      };
    }
    if (method == 'POST' && path.startsWith('/api/groups/')) {
      requests.add(path);
      return {'status': await joined.future};
    }
    return super.request(method, path, body);
  }
}

class _FailingDirectoryFixture extends _CommunityFixture {
  int directoryReads = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/groups/public?')) {
      directoryReads++;
      if (directoryReads == 1) {
        throw StateError('fixture directory diagnostic 12345');
      }
    }
    return super.request(method, path, body);
  }
}

class _FailingJoinFixture extends _CommunityFixture {
  bool failFirstJoin = true;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/groups/41/join' && failFirstJoin) {
      failFirstJoin = false;
      requests.add(path);
      throw StateError('fixture join diagnostic 12345');
    }
    return super.request(method, path, body);
  }
}

class _MultipleTopicFixture extends _CommunityFixture {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final response = await super.request(method, path, body);
    if (method == 'GET' && path.startsWith('/api/groups/public?')) {
      return [
        ...objects(response),
        {
          'id': 42,
          'name': 'Đi xa cuối tuần',
          'topic': 'Hành trình',
          'description': 'Một nhóm gợi ý khác.',
          'visibility': 'public',
          'memberCount': 3,
        },
      ];
    }
    return response;
  }
}

class _DelayedDirectoryFixture extends _MultipleTopicFixture {
  int directoryReads = 0;
  final refreshed = Completer<List<Json>>();
  List<Json>? authoritativePage;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/groups/public?')) {
      directoryReads++;
      if (directoryReads > 2 && authoritativePage != null) {
        return authoritativePage!;
      }
      if (directoryReads > 1) return refreshed.future;
    }
    return super.request(method, path, body);
  }

  List<Json> stalePage() => [
    {
      'id': 41,
      'name': 'Bảo tàng cuối tuần',
      'topic': 'Văn hóa',
      'description': 'Chia sẻ kế hoạch tham quan.',
      'visibility': 'public',
      'memberCount': 12,
    },
    {
      'id': 42,
      'name': 'Đi xa cuối tuần',
      'topic': 'Hành trình',
      'description': 'Một nhóm gợi ý khác.',
      'visibility': 'public',
      'memberCount': 3,
    },
    {
      'id': 43,
      'name': 'Khám phá mới',
      'topic': 'Hành trình',
      'description': 'Nhóm mới từ lần tải hiện tại.',
      'visibility': 'public',
      'memberCount': 4,
    },
  ];
}

class _OverlappingDirectoryFixture extends _MultipleTopicFixture {
  int directoryReads = 0;
  final older = Completer<List<Json>>();
  final newer = Completer<List<Json>>();

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith('/api/groups/public?')) {
      directoryReads++;
      if (directoryReads == 2) return older.future;
      if (directoryReads == 3) return newer.future;
    }
    return super.request(method, path, body);
  }
}

Future<Finder> _openCommunityDirectory(
  WidgetTester tester,
  _CommunityFixture api,
) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  addTearDown(api.dispose);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: ExploreScreen(api: api, query: ''),
      ),
    ),
  );
  await tester.pumpAndSettle();
  final compact = find.byKey(const ValueKey('explore-compact-all'));
  final trending = find.byKey(const ValueKey('explore-topic-0'));
  await tester.scrollUntilVisible(
    trending,
    140,
    scrollable: find.descendant(
      of: compact,
      matching: find.byWidgetPredicate(
        (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
      ),
    ),
  );
  await Scrollable.ensureVisible(tester.element(trending), alignment: .5);
  await tester.pumpAndSettle();
  await tester.tap(trending.hitTestable());
  await tester.pumpAndSettle();
  return find.byKey(const ValueKey('explore-scroll-communities'));
}

Future<void> _refreshDirectory(WidgetTester tester, Finder list) => tester
    .widget<RefreshIndicator>(
      find.ancestor(of: list, matching: find.byType(RefreshIndicator)),
    )
    .onRefresh();

void main() {
  for (final (width, status, result) in [
    (320.0, 'member', 'Đã tham gia cộng đồng.'),
    (390.0, 'pending', 'Đã gửi yêu cầu, đang chờ quản trị viên duyệt.'),
  ]) {
    testWidgets('DC-05 retains the last join result at $width px', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatch = tester.binding.platformDispatcher;
      dispatch.textScaleFactorTestValue = 1.35;
      addTearDown(dispatch.clearTextScaleFactorTestValue);

      final api = _CommunityFixture();
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExploreScreen(api: api, query: ''),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final compact = find.byKey(const ValueKey('explore-compact-all'));
      final trending = find.byKey(const ValueKey('explore-topic-0'));
      await tester.scrollUntilVisible(
        trending,
        140,
        scrollable: find.descendant(
          of: compact,
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Scrollable &&
                widget.axisDirection == AxisDirection.down,
          ),
        ),
      );
      await Scrollable.ensureVisible(tester.element(trending), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(trending.hitTestable(), findsOneWidget);
      await tester.tap(trending);
      await tester.pumpAndSettle();
      final page = find.byKey(const ValueKey('explore-scroll-communities'));
      final join = find.descendant(
        of: page,
        matching: find.widgetWithText(OutlinedButton, 'Tham gia'),
      );
      await tester.scrollUntilVisible(
        join,
        130,
        scrollable: find
            .descendant(of: page, matching: find.byType(Scrollable))
            .first,
      );
      await Scrollable.ensureVisible(tester.element(join), alignment: 0.5);
      await tester.pumpAndSettle();
      expect(join.hitTestable(), findsOneWidget);
      await tester.tap(join);
      await tester.pump();
      expect(api.requests, ['/api/groups/41/join']);
      expect(find.text('Đang xử lý…'), findsOneWidget);
      expect(
        tester
            .widget<OutlinedButton>(
              find.widgetWithText(OutlinedButton, 'Đang xử lý…'),
            )
            .onPressed,
        isNull,
      );

      api.joined.complete(status);
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: page, matching: find.text(result)),
        findsOneWidget,
      );
      expect(
        find.ancestor(
          of: find.text(result),
          matching: find.byWidgetPredicate(
            (widget) =>
                widget is Semantics && widget.properties.liveRegion == true,
          ),
        ),
        findsOneWidget,
      );
      expect(join, findsNothing);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('DC-06 an unmatched group search explains the empty list', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _CommunityFixture();
    final query = ValueNotifier('');
    addTearDown(query.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: query,
            builder: (context, value, _) =>
                ExploreScreen(api: api, query: value),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final compact = find.byKey(const ValueKey('explore-compact-all'));
    final trending = find.byKey(const ValueKey('explore-topic-0'));
    await tester.scrollUntilVisible(
      trending,
      140,
      scrollable: find.descendant(
        of: compact,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      ),
    );
    await Scrollable.ensureVisible(tester.element(trending), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(trending.hitTestable());
    await tester.pumpAndSettle();

    final list = find.byKey(const ValueKey('explore-scroll-communities'));
    final group = find.descendant(
      of: list,
      matching: find.text('Bảo tàng cuối tuần'),
    );
    final empty = find.descendant(
      of: list,
      matching: find.text('Không có nhóm chat khớp với bộ lọc.'),
    );
    expect(group, findsOneWidget);
    query.value = 'không có nhóm này';
    await tester.pumpAndSettle();
    expect(group, findsNothing);
    expect(empty, findsOneWidget);
    query.value = '';
    await tester.pumpAndSettle();
    expect(empty, findsNothing);
    expect(group, findsOneWidget);
    expect(api.requests, isEmpty);
  });

  testWidgets('DC-05 directory failure has safe copy and a working retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FailingDirectoryFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: api, query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final compact = find.byKey(const ValueKey('explore-compact-all'));
    final trending = find.byKey(const ValueKey('explore-topic-0'));
    await tester.scrollUntilVisible(
      trending,
      140,
      scrollable: find.descendant(
        of: compact,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      ),
    );
    await Scrollable.ensureVisible(tester.element(trending), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(trending.hitTestable());
    await tester.pumpAndSettle();

    expect(api.directoryReads, 1);
    expect(
      find.text('Không tải được cộng đồng công khai. Vui lòng thử lại.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('fixture directory diagnostic 12345'),
      findsNothing,
    );
    expect(find.text('Bảo tàng cuối tuần'), findsNothing);

    final list = find.byKey(const ValueKey('explore-scroll-communities'));
    final retry = find.descendant(of: list, matching: find.text('Thử lại'));
    await Scrollable.ensureVisible(tester.element(retry), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(retry.hitTestable());
    await tester.pumpAndSettle();

    expect(api.directoryReads, 2);
    expect(find.text('Bảo tàng cuối tuần'), findsOneWidget);
    expect(retry, findsNothing);
    expect(api.requests, isEmpty);
  });

  testWidgets('DC-05 failed join retains the group until explicit retry', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _FailingJoinFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: api, query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final compact = find.byKey(const ValueKey('explore-compact-all'));
    final trending = find.byKey(const ValueKey('explore-topic-0'));
    await tester.scrollUntilVisible(
      trending,
      140,
      scrollable: find.descendant(
        of: compact,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      ),
    );
    await Scrollable.ensureVisible(tester.element(trending), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(trending.hitTestable());
    await tester.pumpAndSettle();

    final list = find.byKey(const ValueKey('explore-scroll-communities'));
    final join = find.descendant(
      of: list,
      matching: find.widgetWithText(OutlinedButton, 'Tham gia'),
    );
    await Scrollable.ensureVisible(tester.element(join), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(join.hitTestable());
    await tester.pumpAndSettle();

    expect(api.requests, ['/api/groups/41/join']);
    expect(
      find.text('Không thể tham gia cộng đồng. Vui lòng thử lại.'),
      findsOneWidget,
    );
    expect(find.textContaining('fixture join diagnostic 12345'), findsNothing);
    expect(find.text('Bảo tàng cuối tuần'), findsOneWidget);
    expect(tester.widget<OutlinedButton>(join).onPressed, isNotNull);

    await Scrollable.ensureVisible(tester.element(join), alignment: 0.5);
    await tester.pumpAndSettle();
    await tester.tap(join.hitTestable());
    await tester.pump();
    expect(api.requests, ['/api/groups/41/join', '/api/groups/41/join']);
    api.joined.complete('pending');
    await tester.pumpAndSettle();
    expect(
      find.text('Đã gửi yêu cầu, đang chờ quản trị viên duyệt.'),
      findsOneWidget,
    );
    expect(join, findsNothing);
  });

  testWidgets('DC-05 clears a selected topic after its last group is joined', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _MultipleTopicFixture();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: api, query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final compact = find.byKey(const ValueKey('explore-compact-all'));
    final trending = find.byKey(const ValueKey('explore-topic-0'));
    await tester.scrollUntilVisible(
      trending,
      140,
      scrollable: find.descendant(
        of: compact,
        matching: find.byWidgetPredicate(
          (w) => w is Scrollable && w.axisDirection == AxisDirection.down,
        ),
      ),
    );
    await Scrollable.ensureVisible(tester.element(trending), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(trending.hitTestable());
    await tester.pumpAndSettle();

    final list = find.byKey(const ValueKey('explore-scroll-communities'));
    Finder chip(String label) => find.descendant(
      of: list,
      matching: find.widgetWithText(ChoiceChip, label),
    );
    final culture = chip('Văn hóa');
    await Scrollable.ensureVisible(tester.element(culture), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(culture.hitTestable());
    await tester.pumpAndSettle();

    final second = find.text('Đi xa cuối tuần');
    expect(second, findsNothing);
    expect(tester.widget<ChoiceChip>(culture).selected, isTrue);
    final join = find.descendant(
      of: list,
      matching: find.widgetWithText(OutlinedButton, 'Tham gia'),
    );
    await Scrollable.ensureVisible(tester.element(join), alignment: .5);
    await tester.pumpAndSettle();
    await tester.tap(join.hitTestable());
    await tester.pump();
    api.joined.complete('member');
    await tester.pumpAndSettle();

    expect(api.requests, ['/api/groups/41/join']);
    expect(find.text('Đã tham gia cộng đồng.'), findsOneWidget);
    expect(culture, findsNothing);
    expect(second, findsOneWidget);
    expect(tester.widget<ChoiceChip>(chip('Tất cả')).selected, isTrue);
    expect(tester.takeException(), isNull);
  });

  for (final status in ['member', 'pending']) {
    testWidgets('directory refresh cannot restore acknowledged join: $status', (
      tester,
    ) async {
      final api = _DelayedDirectoryFixture();
      final list = await _openCommunityDirectory(tester, api);
      final join = find
          .descendant(
            of: list,
            matching: find.widgetWithText(OutlinedButton, 'Tham gia'),
          )
          .first;
      await Scrollable.ensureVisible(tester.element(join), alignment: .5);
      await tester.pumpAndSettle();
      await tester.tap(join.hitTestable());
      await tester.pump();
      expect(api.requests, ['/api/groups/41/join']);

      final refresh = _refreshDirectory(tester, list);
      await tester.pump();
      expect(api.directoryReads, 2);
      api.joined.complete(status);
      await tester.pump();
      api.refreshed.complete(api.stalePage());
      await tester.pumpAndSettle();
      await refresh;

      expect(find.text('Bảo tàng cuối tuần'), findsNothing);
      expect(find.text('Đi xa cuối tuần'), findsOneWidget);
      expect(find.text('Khám phá mới'), findsOneWidget);
      expect(api.requests, ['/api/groups/41/join']);

      // A subsequent authoritative read may legitimately offer the group
      // again (for example after leaving/cancelling). No permanent exclusion.
      api.authoritativePage = api.stalePage();
      final later = _refreshDirectory(tester, list);
      await tester.pumpAndSettle();
      await later;
      expect(api.directoryReads, 3);
      expect(find.text('Bảo tàng cuối tuần'), findsOneWidget);
      expect(api.requests, ['/api/groups/41/join']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }

  for (final failure in [false, true]) {
    testWidgets('latest directory read wins over obsolete response: $failure', (
      tester,
    ) async {
      final api = _OverlappingDirectoryFixture();
      final list = await _openCommunityDirectory(tester, api);
      final older = _refreshDirectory(tester, list);
      await tester.pump();
      final newer = _refreshDirectory(tester, list);
      await tester.pump();
      expect(api.directoryReads, 3);
      api.newer.complete([
        {
          'id': 43,
          'name': 'Khám phá mới',
          'topic': 'Hành trình',
          'description': 'Nhóm mới từ lần tải hiện tại.',
          'visibility': 'public',
          'memberCount': 4,
        },
      ]);
      await tester.pumpAndSettle();
      await newer;
      if (failure) {
        api.older.completeError(StateError('fixture obsolete directory'));
      } else {
        api.older.complete(<Json>[]);
      }
      await tester.pumpAndSettle();
      await older;
      expect(find.text('Khám phá mới'), findsOneWidget);
      expect(
        find.text('Không tải được cộng đồng công khai. Vui lòng thử lại.'),
        findsNothing,
      );
      expect(api.requests, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    });
  }
}

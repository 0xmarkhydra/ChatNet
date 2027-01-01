import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

class _Location extends GeolocatorPlatform {
  final positions = StreamController<Position>.broadcast();
  var reads = 0;

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    reads++;
    throw TimeoutException('fixture location pending');
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      positions.stream;

  void complete() => positions.add(
    Position(
      latitude: 10.77,
      longitude: 106.7,
      timestamp: DateTime.now(),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    ),
  );
}

class _PostApi extends DemoApi {
  _PostApi({this.defer = false}) {
    stories.clear();
    for (final post in posts) {
      post['attachments'] = <Json>[];
    }
  }

  final bool defer;
  final requests = <Json>[];
  final pending = Completer<Json>();

  Json get response => {
    'id': 9999,
    'author': user['username'],
    'content': 'Fixture published post',
    'likes': 0,
    'liked': false,
    'comments': <Json>[],
    'attachments': <Json>[],
    'createdAt': DateTime.now().toIso8601String(),
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path == '/api/posts') {
      requests.add({...?body});
      return defer ? pending.future : Future.value(response);
    }
    return super.request(method, path, body);
  }
}

void main() {
  const draftText = 'Fixture draft to preserve';
  final draft = find.byKey(const ValueKey('feed-post-compose-input'));
  final next = find.byKey(const ValueKey('feed-post-compose-next'));
  final confirm = find.widgetWithText(FilledButton, 'Đăng');

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.pumpAndSettle();
    expect(finder.hitTestable(), findsOneWidget);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<_Location> openComposer(
    WidgetTester tester,
    _PostApi api, {
    bool public = false,
  }) async {
    final previousLocation = GeolocatorPlatform.instance;
    final location = _Location();
    GeolocatorPlatform.instance = location;
    addTearDown(() async {
      GeolocatorPlatform.instance = previousLocation;
      await location.positions.close();
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    addTearDown(api.dispose);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: buildSocoTheme(),
          builder: (_, child) => ShadTheme(
            data: socoShadTheme,
            child: ShadAppBuilder(child: child),
          ),
          home: Scaffold(
            body: FeedScreen(api: api, query: ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tap(tester, find.byKey(const ValueKey('feed-composer-open')));
    final audience = find.byWidgetPredicate(
      (widget) =>
          widget is PopupMenuButton<String> &&
          const {'public', 'friends', 'private'}.contains(widget.initialValue),
    );
    await tap(tester, audience);
    await tap(tester, find.text(public ? 'Công khai' : 'Chỉ mình tôi').last);
    await tester.enterText(draft, draftText);
    await tester.pumpAndSettle();
    return location;
  }

  Future<void> confirmWithoutSettling(WidgetTester tester) async {
    await tester.ensureVisible(confirm);
    await tester.tap(confirm);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 350));
  }

  void expectDraft(WidgetTester tester) {
    expect(tester.widget<TextField>(draft).controller!.text, draftText);
    expect(tester.takeException(), isNull);
  }

  testWidgets('current private draft publishes once and closes', (
    tester,
  ) async {
    final api = _PostApi();
    final locator = await openComposer(tester, api);
    await tap(tester, next);
    await tap(tester, confirm);
    expect(api.requests, hasLength(1));
    expect(api.requests.single['visibility'], 'private');
    expect(api.requests.single['content'], draftText);
    expect(locator.reads, 0);
    expect(draft, findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('old composer cannot start confirmation in a new session', (
    tester,
  ) async {
    final api = _PostApi();
    await openComposer(tester, api);
    api.generation++;
    await tap(tester, next);
    expect(find.byType(AlertDialog), findsNothing);
    expect(api.requests, isEmpty);
    expectDraft(tester);
  });

  testWidgets('a changed session after confirmation opened cannot publish', (
    tester,
  ) async {
    final api = _PostApi();
    await openComposer(tester, api);
    await tap(tester, next);
    api.generation++;
    await tap(tester, confirm);
    expect(api.requests, isEmpty);
    expectDraft(tester);
  });

  testWidgets('late previous-session publish response does not clear draft', (
    tester,
  ) async {
    final api = _PostApi(defer: true);
    await openComposer(tester, api);
    await tap(tester, next);
    await confirmWithoutSettling(tester);
    expect(api.requests, hasLength(1));
    api.generation++;
    api.pending.complete(api.response);
    await tester.pumpAndSettle();
    expectDraft(tester);
    expect(api.requests, hasLength(1));
  });

  testWidgets(
    'location completed after session change cannot submit public draft',
    (tester) async {
      final api = _PostApi();
      final locator = await openComposer(tester, api, public: true);
      await tap(tester, next);
      await confirmWithoutSettling(tester);
      expect(locator.reads, 1);
      expect(api.requests, isEmpty);
      api.generation++;
      locator.complete();
      await tester.pumpAndSettle();
      expect(api.requests, isEmpty);
      expectDraft(tester);
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/discover_screen.dart';
import 'package:soco/explore_screen.dart';
import 'package:soco/features/map/presentation/soco_map_view.dart';
import 'package:soco/presentation/explore_nearby_posts.dart';

class _ExploreApi extends DemoApi {
  int directoryReads = 0;
  int friendReads = 0;
  int invitationReads = 0;
  bool missingExpiry = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path.startsWith('/api/groups/public?')) directoryReads++;
    if (path == '/api/friends') friendReads++;
    if (path == '/api/friends/requests') invitationReads++;
    final result = await super.request(method, path, body);
    if (method == 'POST' && path == '/api/users/nearby') {
      return {
        ...object(result),
        'expiresAt': missingExpiry
            ? null
            : DateTime.now().add(const Duration(seconds: 5)).toIso8601String(),
      };
    }
    return result;
  }
}

class StopFailureDemoApi extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'DELETE' && path == '/api/users/nearby') {
      throw const ApiError('Không thể tắt vị trí.', 503);
    }
    return super.request(method, path, body);
  }
}

Future<void> openDiscover(
  WidgetTester tester,
  DemoApi api, {
  ValueChanged<Json>? onOpenConversation,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: SafeArea(
          child: DiscoverScreen(
            api: api,
            query: '',
            onOpenConversation: onOpenConversation,
          ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> scanPeople(WidgetTester tester) async {
  await tester.tap(find.text('Bật và tìm người'));
  await tester.pumpAndSettle();
}

class NearbyPostsDemoApi extends DemoApi {
  final List<Json> nearbyRequests = [];
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path == '/api/posts/nearby') {
      nearbyRequests.add({...?body});
      final next = body?['cursor'] != null;
      Json post(int id, String visibility) => {
        'id': id,
        'author': 'hoang',
        'content': 'Bài viết $id',
        'visibility': visibility,
        'distanceMeters': 500,
      };
      return {
        'posts': next
            ? [post(10, 'public'), post(12, 'public')]
            : [post(10, 'public'), post(11, 'private')],
        'nextCursor': next ? null : {'id': 10, 'distanceMeters': 500},
      };
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets(
    'missing expiry keeps revocation available without retaining results',
    (tester) async {
      final api = _ExploreApi()..missingExpiry = true;
      addTearDown(api.dispose);
      await openDiscover(tester, api);
      await scanPeople(tester);
      expect(find.byKey(const ValueKey('nearby-person-2')), findsNothing);
      final toggle = find.byKey(const ValueKey('nearby-visibility-switch'));
      expect(tester.widget<Switch>(toggle).value, isTrue);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(api.nearbyEnabled, isFalse);
    },
  );

  testWidgets(
    'Explore interpretation opens without starting the microphone and unmounts on tab change',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: DemoApi()));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ambient-interpretation-screen')),
        findsNothing,
      );
      final shortcut = find.byKey(
        const ValueKey('global-interpretation-shortcut'),
      );
      expect(shortcut.hitTestable(), findsOneWidget);
      expect(tester.getSize(shortcut).shortestSide, greaterThanOrEqualTo(44));
      // The shortcut opens the live modal; Explore keeps the full interpreter.
      await tester.tap(
        find.byKey(const ValueKey('nav-discover')).hitTestable(),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('explore-fixed-tabs')), findsOneWidget);
      await tester.fling(
        find.byKey(const ValueKey('explore-compact-all')),
        const Offset(-300, 0),
        1200,
      );
      await tester.pumpAndSettle();
      final interpretationTab = find.byKey(
        const ValueKey('explore-tab-interpretation'),
      );
      await tester.dragUntilVisible(
        interpretationTab,
        find.byKey(const ValueKey('explore-horizontal-tabs')),
        const Offset(-120, 0),
      );
      await tester.pumpAndSettle();
      await tester.tap(interpretationTab);
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ambient-interpretation-screen')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('call-translation-screen')),
        findsNothing,
      );
      expect(find.text('Bắt đầu phiên dịch'), findsOneWidget);
      expect(find.text('Dừng nghe'), findsNothing);
      await tester.tap(
        find.byKey(const ValueKey('interpretation-mode-conversation')),
      );
      await tester.pumpAndSettle();
      expect(find.text('Bạn'), findsWidgets);
      expect(find.text('Đối phương'), findsWidgets);
      await tester.tap(find.byKey(const ValueKey('interpretation-tools')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.byKey(const ValueKey('interpretation-tool-fullscreen')),
      );
      await tester.pumpAndSettle();
      expect(find.byType(Dialog), findsOneWidget);
      final close = find.descendant(
        of: find.byType(Dialog),
        matching: find.byTooltip('Đóng'),
      );
      expect(close.hitTestable(), findsOneWidget);
      await tester.tap(close);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const ValueKey('explore-tab-all')));
      await tester.tap(find.byKey(const ValueKey('explore-tab-all')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('ambient-interpretation-screen')),
        findsNothing,
      );
      expect(find.byKey(const ValueKey('explore-compact-all')), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('AI-01 compact interpretation shortcut has a usable edge', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();

    final shortcut = find.byKey(
      const ValueKey('global-interpretation-shortcut'),
    );
    expect(tester.getSize(shortcut).shortestSide, greaterThanOrEqualTo(44));
    await tester.tapAt(tester.getCenter(shortcut) + const Offset(-21, 0));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ambient-interpretation-screen')),
      findsOneWidget,
    );
    expect(find.text('Dừng nghe'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Explore remains usable at 320 logical pixels', (tester) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    final requests = ValueNotifier(0);
    addTearDown(requests.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<int>(
            valueListenable: requests,
            builder: (context, request, _) => ExploreScreen(
              api: api,
              query: '',
              interpretationRequest: request,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('explore-compact-all')), findsOneWidget);
    final search = find.byKey(const ValueKey('explore-compact-search'));
    expect(search.hitTestable(), findsOneWidget);
    await tester.enterText(search, 'Linh');
    await tester.pumpAndSettle();
    expect(find.text('Linh'), findsOneWidget);
    expect(tester.takeException(), isNull);

    FocusManager.instance.primaryFocus?.unfocus();
    requests.value++;
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('ambient-interpretation-screen')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'nearby posts require explicit search, filter private and deduplicate pages',
    (tester) async {
      final api = NearbyPostsDemoApi();
      int? opened;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ExploreNearbyPosts(
                api: api,
                preview: false,
                onViewAll: () {},
                onOpenPost: (id) => opened = id,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(api.nearbyRequests, isEmpty);
      await tester.tap(find.byKey(const ValueKey('explore-locate-posts')));
      await tester.pumpAndSettle();
      expect(api.nearbyRequests.single['radiusKm'], 5);
      expect(api.nearbyRequests.single['limit'], 15);
      expect(find.text('Bài viết 10'), findsOneWidget);
      expect(find.text('Bài viết 11'), findsNothing);
      await tester.ensureVisible(find.text('Tải thêm bài viết'));
      await tester.tap(find.text('Tải thêm bài viết'));
      await tester.pumpAndSettle();
      expect(api.nearbyRequests.last['cursor'], {
        'id': 10,
        'distanceMeters': 500,
      });
      expect(find.text('Bài viết 10'), findsOneWidget);
      expect(find.text('Bài viết 12'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('explore-open-post-12')),
      );
      await tester.tap(find.byKey(const ValueKey('explore-open-post-12')));
      expect(opened, 12);
    },
  );

  testWidgets('compact filters defer group reads and reuse the directory', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _ExploreApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: api, query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.directoryReads, 0);
    expect(api.nearbyEnabled, isFalse);
    for (final label in ['Cộng đồng', 'Tất cả', 'Cộng đồng']) {
      await tester.tap(find.byKey(const ValueKey('explore-filter')));
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(PopupMenuItem<ExploreCategory>, label),
      );
      await tester.pumpAndSettle();
      expect(api.directoryReads, 1);
    }
  });

  testWidgets(
    'a scan refreshes relationships once and expires without another action',
    (tester) async {
      final api = _ExploreApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ExploreScreen(api: api, query: ''),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final reads = api.friendReads;
      final invites = api.invitationReads;
      await tester.tap(find.text('Tìm người gần đây'));
      await tester.pumpAndSettle();
      expect(api.friendReads, reads + 1);
      expect(api.invitationReads, invites + 1);
      expect(find.byKey(const ValueKey('nearby-person-2')), findsOneWidget);
      await tester.pump(const Duration(seconds: 6));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('nearby-person-2')), findsNothing);
      expect(
        tester
            .widget<Switch>(
              find.byKey(const ValueKey('nearby-visibility-switch')),
            )
            .value,
        isFalse,
      );
    },
  );

  testWidgets('Explore hero starts nearby scan only after explicit action', (
    tester,
  ) async {
    final api = DemoApi();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: api, query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.nearbyEnabled, isFalse);
    await tester.tap(find.text('Tìm người gần đây'));
    await tester.pumpAndSettle();
    expect(api.nearbyEnabled, isTrue);
    expect(
      find.byKey(const ValueKey('explore-nearby-scanner')),
      findsOneWidget,
    );
  });

  testWidgets(
    'nearby user actions reflect accepted, incoming and no relation',
    (tester) async {
      final api = DemoApi();
      await openDiscover(tester, api);
      await scanPeople(tester);

      expect(api.nearbyEnabled, isTrue);
      expect(find.byKey(const ValueKey('nearby-person-2')), findsOneWidget);
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nearby-friend-action-2')),
          matching: find.text('Nhắn tin'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nearby-friend-action-5')),
          matching: find.text('Chấp nhận'),
        ),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nearby-friend-action-4')),
          matching: find.text('Kết bạn'),
        ),
        findsOneWidget,
      );

      await tester.ensureVisible(
        find.byKey(const ValueKey('nearby-friend-action-5')),
      );
      await tester.tap(find.byKey(const ValueKey('nearby-friend-action-5')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const ValueKey('nearby-friend-action-5')),
          matching: find.text('Nhắn tin'),
        ),
        findsOneWidget,
      );
    },
  );

  testWidgets('new friend can send and cancel invitation from nearby list', (
    tester,
  ) async {
    final api = DemoApi();
    await openDiscover(tester, api);
    await scanPeople(tester);
    await tester.ensureVisible(
      find.byKey(const ValueKey('nearby-friend-action-4')),
    );
    await tester.tap(find.byKey(const ValueKey('nearby-friend-action-4')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('nearby-friend-action-4')),
        matching: find.text('Hủy lời mời'),
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('nearby-friend-action-4')));
    await tester.pumpAndSettle();
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('nearby-friend-action-4')),
        matching: find.text('Kết bạn'),
      ),
      findsOneWidget,
    );
  });

  testWidgets('accepted friend opens direct conversation via shell callback', (
    tester,
  ) async {
    Json? opened;
    await openDiscover(
      tester,
      DemoApi(),
      onOpenConversation: (room) => opened = room,
    );
    await scanPeople(tester);
    await tester.ensureVisible(
      find.byKey(const ValueKey('nearby-friend-action-2')),
    );
    await tester.tap(find.byKey(const ValueKey('nearby-friend-action-2')));
    await tester.pumpAndSettle();
    expect(opened?['type'], 'direct');
    expect(opened?['otherUserId'], 2);
  });

  testWidgets('failed privacy revoke does not falsely hide shared location', (
    tester,
  ) async {
    final api = StopFailureDemoApi();
    await openDiscover(tester, api);
    await scanPeople(tester);
    final switchFinder = find.byKey(const ValueKey('nearby-visibility-switch'));
    expect(tester.widget<Switch>(switchFinder).value, isTrue);
    await tester.ensureVisible(switchFinder);
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(switchFinder).value, isTrue);
    expect(api.nearbyEnabled, isTrue);
    expect(
      find.textContaining('Chưa xác nhận đã tắt Quanh đây'),
      findsOneWidget,
    );
  });

  testWidgets('confirmed revoke clears results and disables visibility', (
    tester,
  ) async {
    final api = DemoApi();
    await openDiscover(tester, api);
    await scanPeople(tester);
    final switchFinder = find.byKey(const ValueKey('nearby-visibility-switch'));
    await tester.ensureVisible(switchFinder);
    await tester.tap(switchFinder);
    await tester.pumpAndSettle();
    expect(api.nearbyEnabled, isFalse);
    expect(tester.widget<Switch>(switchFinder).value, isFalse);
    expect(find.byKey(const ValueKey('nearby-person-2')), findsNothing);
  });

  testWidgets('place discovery has map controls and list-to-map navigation', (
    tester,
  ) async {
    await openDiscover(tester, DemoApi());
    await tester.tap(find.text('Địa điểm'));
    await tester.pumpAndSettle();
    expect(find.text('Tìm địa điểm gần bạn'), findsOneWidget);
    await tester.tap(find.text('Dùng vị trí hiện tại'));
    await tester.pumpAndSettle();

    expect(
      find.byKey(const ValueKey('nearby-map-my-location')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('nearby-map-zoom-in')), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-map-zoom-out')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('nearby-map-marker-demo:0')),
      findsWidgets,
    );

    await tester.tap(find.byTooltip('Danh sách'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nearby-map-my-location')), findsNothing);
    await tester.ensureVisible(
      find.byKey(const ValueKey('nearby-place-demo:0')),
    );
    await tester.tap(find.byKey(const ValueKey('nearby-place-demo:0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nearby-map-zoom-in')), findsOneWidget);
  });

  testWidgets('search can filter people and be cleared in place', (
    tester,
  ) async {
    final api = DemoApi();
    final query = ValueNotifier<String>('');
    addTearDown(query.dispose);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ValueListenableBuilder<String>(
            valueListenable: query,
            builder: (_, value, _) => DiscoverScreen(api: api, query: value),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await scanPeople(tester);
    expect(find.byKey(const ValueKey('nearby-search')), findsNothing);
    query.value = 'hoang';
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nearby-person-4')), findsOneWidget);
    expect(find.byKey(const ValueKey('nearby-person-2')), findsNothing);
    query.value = '';
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('nearby-person-2')), findsOneWidget);
  });

  testWidgets('DC-01 map header exposes the actual destination at 320px', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 700);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final dispatch = tester.binding.platformDispatcher;
    dispatch.textScaleFactorTestValue = 1.35;
    addTearDown(dispatch.clearTextScaleFactorTestValue);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ExploreScreen(api: DemoApi(), query: ''),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final entry = find.byTooltip('Mở bản đồ');
    final button = find.byKey(const ValueKey('explore-map'));
    expect(entry.hitTestable(), findsOneWidget);
    expect(button.hitTestable(), findsOneWidget);
    expect(tester.getSize(button).shortestSide, greaterThanOrEqualTo(44));
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(find.byType(SocoMapView), findsOneWidget);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(SocoMapView), findsNothing);
    expect(entry.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

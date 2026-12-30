import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

/// Characterizes the location handling of the Explore nearby-posts card:
/// coordinates are only taken after the explicit button, a denied permission
/// or an off location service never reaches the nearby endpoint, and a
/// granted position flows into the POST body unchanged.
class _Location extends GeolocatorPlatform {
  bool serviceEnabled = true;
  LocationPermission permission = LocationPermission.denied;
  LocationPermission requested = LocationPermission.deniedForever;
  int requests = 0;
  int positions = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => serviceEnabled;

  @override
  Future<LocationPermission> checkPermission() async => permission;

  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    return requested;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    positions++;
    return position;
  }

  static final position = Position(
    latitude: 10.77,
    longitude: 106.70,
    timestamp: DateTime(2026),
    accuracy: 1,
    altitude: 0,
    altitudeAccuracy: 0,
    heading: 0,
    headingAccuracy: 0,
    speed: 0,
    speedAccuracy: 0,
  );
}

class _NearbyApi extends DemoApi {
  final calls = <String>[];
  final bodies = <Json>[];
  bool failPosts = false;

  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/posts/nearby') {
      calls.add(method);
      if (failPosts) throw const ApiError('Offline', 503);
      bodies.add({...?body});
      Json post(int id, String visibility, int distance) => {
        'id': id,
        'author': 'hoang',
        'authorDisplayName': 'Hoàng',
        'content': 'Bài viết $id',
        'visibility': visibility,
        'distanceMeters': distance,
      };
      return {
        'posts': [
          post(1, 'public', 500),
          post(2, 'friends', 300),
          post(3, 'public', 9000),
        ],
      };
    }
    return super.request(method, path, body);
  }
}

Future<void> _open(WidgetTester tester, _NearbyApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-discover')));
  await tester.pumpAndSettle();
  final strip = find.byKey(const ValueKey('explore-horizontal-tabs'));
  final posts = find.byKey(const ValueKey('explore-tab-posts'));
  await tester.scrollUntilVisible(
    posts,
    180,
    scrollable: find
        .descendant(of: strip, matching: find.byType(Scrollable))
        .first,
  );
  await tester.tap(posts);
  await tester.pumpAndSettle();
  expect(find.byKey(const ValueKey('explore-posts-full')), findsOneWidget);
  expect(api.calls, isEmpty);
}

void main() {
  late _Location location;
  setUp(() {
    final original = GeolocatorPlatform.instance;
    location = _Location();
    GeolocatorPlatform.instance = location;
    addTearDown(() => GeolocatorPlatform.instance = original);
  });

  const locate = ValueKey('explore-locate-posts');

  testWidgets('denied permission never reaches the nearby endpoint', (
    tester,
  ) async {
    final api = _NearbyApi();
    await _open(tester, api);
    await tester.tap(find.byKey(locate));
    await tester.pumpAndSettle();
    expect(location.requests, 1);
    expect(location.positions, 0);
    expect(api.calls, isEmpty);
    expect(
      find.textContaining('Cần quyền vị trí để tìm bài viết'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('location service off never reaches the nearby endpoint', (
    tester,
  ) async {
    location.serviceEnabled = false;
    final api = _NearbyApi();
    await _open(tester, api);
    await tester.tap(find.byKey(locate));
    await tester.pumpAndSettle();
    expect(location.requests, 0);
    expect(location.positions, 0);
    expect(api.calls, isEmpty);
    expect(find.textContaining('Dịch vụ vị trí đang tắt'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('granted position flows into the request and filters rows', (
    tester,
  ) async {
    location.permission = LocationPermission.whileInUse;
    final api = _NearbyApi();
    await _open(tester, api);
    await tester.tap(find.byKey(locate));
    await tester.pumpAndSettle();
    expect(location.positions, 1);
    expect(api.calls, ['POST']);
    expect(api.bodies.single['latitude'], 10.77);
    expect(api.bodies.single['longitude'], 106.70);
    expect(api.bodies.single['radiusKm'], 5);
    expect(api.bodies.single['limit'], 15);
    expect(api.bodies.single.containsKey('cursor'), isFalse);
    expect(find.byKey(const ValueKey('explore-open-post-1')), findsOneWidget);
    expect(find.byKey(const ValueKey('explore-open-post-2')), findsNothing);
    expect(find.byKey(const ValueKey('explore-open-post-3')), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a failed load shows the error and retrying recovers', (
    tester,
  ) async {
    location.permission = LocationPermission.whileInUse;
    final api = _NearbyApi()..failPosts = true;
    await _open(tester, api);
    await tester.tap(find.byKey(locate));
    await tester.pumpAndSettle();
    expect(api.calls, ['POST']);
    expect(
      find.textContaining('Không tải được bài viết công khai'),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('explore-open-post-1')), findsNothing);
    api.failPosts = false;
    await tester.tap(find.byKey(locate));
    await tester.pumpAndSettle();
    expect(api.calls, ['POST', 'POST']);
    expect(find.byKey(const ValueKey('explore-open-post-1')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}

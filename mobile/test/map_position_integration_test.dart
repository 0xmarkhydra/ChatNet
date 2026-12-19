import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/map/presentation/soco_map_view.dart';

class _MapPermissionFixture extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.whileInUse;
  bool failedRead = false;
  bool failedCheck = false;
  int checks = 0;
  int reads = 0;

  @override
  Future<LocationPermission> checkPermission() async {
    checks++;
    if (failedCheck) throw StateError('Fixture permission unavailable');
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async =>
      LocationPermission.deniedForever;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    reads++;
    if (permission != LocationPermission.whileInUse || failedRead) {
      throw StateError('Fixture location unavailable');
    }
    return Position(
      latitude: 10.77695,
      longitude: 106.70095,
      timestamp: DateTime.utc(2026),
      accuracy: 5,
      altitude: 0,
      altitudeAccuracy: 5,
      heading: 0,
      headingAccuracy: 5,
      speed: 0,
      speedAccuracy: 1,
    );
  }
}

void main() {
  for (final throwWhenChecking in [false, true]) {
    testWidgets(
      'Map keeps a last known marker only when permission is verified: $throwWhenChecking',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final before = GeolocatorPlatform.instance;
        final gps = _MapPermissionFixture();
        GeolocatorPlatform.instance = gps;
        addTearDown(() => GeolocatorPlatform.instance = before);
        final api = Api();
        addTearDown(api.dispose);
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SocoMapView(api: api, onBack: () {}, onOpenList: () {}),
            ),
          ),
        );
        await tester.pumpAndSettle();

        final fakePins = find.byWidgetPredicate(
          (w) =>
              w.key is ValueKey<String> &&
              (w.key as ValueKey<String>).value.startsWith('map-pin-'),
        );
        expect(fakePins, findsNothing);
        final marker = find.byKey(const ValueKey('map-own-position'));
        final locate = find.byTooltip('Vị trí của tôi');
        expect(marker, findsOneWidget);
        expect(gps.reads, 1);
        await tester.tap(locate);
        await tester.pumpAndSettle();
        final map = tester.widget<FlutterMap>(find.byType(FlutterMap));
        final camera = map.mapController!.camera.center;
        expect(camera.latitude, closeTo(10.77695, .000001));
        expect(gps.reads, 2);

        gps.failedRead = true;
        await tester.tap(locate);
        await tester.pumpAndSettle();
        expect(gps.reads, 3);
        expect(map.mapController!.camera.center, camera);
        expect(marker, findsOneWidget);
        expect(
          find.text(
            'Không lấy được vị trí hiện tại. Đang hiển thị vị trí gần nhất.',
          ),
          findsOneWidget,
        );

        if (throwWhenChecking) {
          gps.failedCheck = true;
        } else {
          gps.permission = LocationPermission.deniedForever;
        }
        await tester.tap(locate);
        await tester.pumpAndSettle();
        expect(gps.reads, 3);
        expect(map.mapController!.camera.center, camera);
        expect(marker, findsNothing);
        expect(find.text('Không lấy được vị trí hiện tại.'), findsOneWidget);
        expect(tester.takeException(), isNull);
      },
    );
  }

  testWidgets('Demo map does not read device position', (tester) async {
    final before = GeolocatorPlatform.instance;
    final gps = _MapPermissionFixture();
    GeolocatorPlatform.instance = gps;
    addTearDown(() => GeolocatorPlatform.instance = before);
    final api = DemoApi();
    addTearDown(api.dispose);
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SocoMapView(api: api, onBack: () {}, onOpenList: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(gps.checks, 0);
    expect(gps.reads, 0);
    expect(find.byKey(const ValueKey('map-own-position')), findsNothing);
  });
}

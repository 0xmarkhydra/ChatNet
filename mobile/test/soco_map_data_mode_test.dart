import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/soco_map_view.dart';

class _MapLocationFixture extends GeolocatorPlatform {
  _MapLocationFixture(this.permission);

  final LocationPermission permission;
  int checks = 0;
  int requests = 0;
  int reads = 0;

  @override
  Future<LocationPermission> checkPermission() async {
    checks++;
    return permission;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    return LocationPermission.deniedForever;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    reads++;
    if (permission != LocationPermission.whileInUse) {
      throw StateError('Denied map fixture must not read position');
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
  for (final (demo, permission) in [
    (false, LocationPermission.deniedForever),
    (false, LocationPermission.whileInUse),
    (true, LocationPermission.deniedForever),
  ]) {
    testWidgets('DC-01 map data (demo: $demo, permission: $permission)', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(320, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final previous = GeolocatorPlatform.instance;
      final locator = _MapLocationFixture(permission);
      final tracksPosition =
          !demo && permission == LocationPermission.whileInUse;
      GeolocatorPlatform.instance = locator;
      addTearDown(() => GeolocatorPlatform.instance = previous);
      var lists = 0;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SocoMapView(
              api: demo ? DemoApi() : Api(),
              onBack: () {},
              onOpenList: () => lists++,
            ),
          ),
        ),
      );
      await tester.pump();

      final sample = find.text('Alex Trần');
      final sampleFilter = find.byKey(const ValueKey('map-filter-friends'));
      if (demo) {
        expect(sample, findsOneWidget);
        expect(sampleFilter, findsOneWidget);
        expect(find.text('Bản minh họa'), findsOneWidget);
      } else {
        expect(sample, findsNothing);
        expect(sampleFilter, findsNothing);
        expect(find.text('Bản đồ Sovo'), findsOneWidget);
        expect(find.text('Đang bật'), findsNothing);
        expect(
          find.byKey(const ValueKey('map-own-position')),
          tracksPosition ? findsOneWidget : findsNothing,
        );
        expect(find.text('Chưa có dữ liệu địa điểm gần bạn.'), findsOneWidget);
      }

      final openList = find.byTooltip('Danh sách & bộ lọc');
      expect(openList.hitTestable(), findsOneWidget);
      await tester.tap(openList);
      expect(lists, 1);
      expect(locator.checks, demo ? 0 : 1);
      expect(locator.requests, 0);
      expect(locator.reads, tracksPosition ? 1 : 0);
      expect(tester.takeException(), isNull);
    });
  }
}

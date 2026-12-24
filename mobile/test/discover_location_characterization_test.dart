import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/discover_screen.dart';
import 'package:soco/nearby_places.dart';

class _Location extends GeolocatorPlatform {
  LocationPermission permission = LocationPermission.denied;
  LocationPermission requested = LocationPermission.whileInUse;
  Completer<Position>? pending;
  int requests = 0;
  int positions = 0;

  @override
  Future<bool> isLocationServiceEnabled() async => true;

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
    return pending?.future ?? position;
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
  bool failStop = false;
  String? expiresAt;

  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/users/nearby') {
      calls.add(method);
      if (method == 'DELETE' && failStop) throw const ApiError('Offline');
      return {'users': <Json>[], 'expiresAt': expiresAt};
    }
    return super.request(method, path, body);
  }
}

Future<void> _open(WidgetTester tester, _NearbyApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: DiscoverScreen(api: api, query: ''),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late _Location location;
  setUp(() {
    final original = GeolocatorPlatform.instance;
    location = _Location();
    GeolocatorPlatform.instance = location;
    addTearDown(() => GeolocatorPlatform.instance = original);
  });

  const visibility = ValueKey('nearby-visibility-switch');

  testWidgets('denied location permission never shares coordinates', (
    tester,
  ) async {
    location.requested = LocationPermission.deniedForever;
    final api = _NearbyApi();
    await _open(tester, api);
    await tester.tap(find.byKey(visibility));
    await tester.pumpAndSettle();
    expect(location.requests, 1);
    expect(location.positions, 0);
    expect(api.calls, isEmpty);
    expect(tester.widget<Switch>(find.byKey(visibility)).value, isFalse);
    expect(find.textContaining('Cần quyền vị trí'), findsOneWidget);
  });

  testWidgets('failed revoke preserves visibility until confirmed', (
    tester,
  ) async {
    final api = _NearbyApi()..failStop = true;
    await _open(tester, api);
    await tester.tap(find.byKey(visibility));
    await tester.pumpAndSettle();
    expect(location.requests, 1);
    expect(location.positions, 1);
    expect(api.calls, ['POST']);
    expect(tester.widget<Switch>(find.byKey(visibility)).value, isTrue);
    await tester.tap(find.byKey(visibility));
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(find.byKey(visibility)).value, isTrue);
    api.failStop = false;
    await tester.tap(find.byKey(visibility));
    await tester.pumpAndSettle();
    expect(api.calls, ['POST', 'DELETE', 'DELETE']);
    expect(tester.widget<Switch>(find.byKey(visibility)).value, isFalse);
  });

  testWidgets('lease expires and disposal cancels pending location', (
    tester,
  ) async {
    final api = _NearbyApi()
      ..expiresAt = DateTime.now()
          .add(const Duration(seconds: 1))
          .toIso8601String();
    await _open(tester, api);
    await tester.tap(find.byKey(visibility));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(seconds: 2));
    expect(tester.widget<Switch>(find.byKey(visibility)).value, isFalse);
    location.pending = Completer<Position>();
    await tester.tap(find.byKey(visibility));
    await tester.pump();
    await tester.pumpWidget(const SizedBox.shrink());
    location.pending!.complete(_Location.position);
    await tester.pump();
    expect(api.calls, ['POST']);
    expect(tester.takeException(), isNull);
  });

  test('Overpass fallback filters duplicates and bounds the radius', () async {
    final requests = <http.Request>[];
    final client = MockClient((request) async {
      requests.add(request);
      if (requests.length == 1) return http.Response('', 503);
      final place = {
        'type': 'node',
        'id': 1,
        'lat': 10.77,
        'lon': 106.70,
        'tags': {'name': 'Cafe', 'amenity': 'cafe'},
      };
      return http.Response(
        jsonEncode({
          'elements': [place, place],
        }),
        200,
      );
    });
    addTearDown(client.close);
    final places = await loadNearbyPlaces(
      latitude: 10.77,
      longitude: 106.70,
      radiusKm: 10,
      category: 'cafe',
      client: client,
    );
    expect(requests, hasLength(2));
    expect(requests.first.bodyFields['data'], contains('around:5000,'));
    expect(places, hasLength(1));
    expect(places.single['id'], 'node:1');
    expect(places.single['category'], 'cafe');
  });
}

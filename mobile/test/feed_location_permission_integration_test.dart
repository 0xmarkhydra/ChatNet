import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:geolocator/geolocator.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/localization.dart';
import 'package:soco/public_post_location.dart';

class _DeniedLocation extends GeolocatorPlatform {
  _DeniedLocation(this.initial);
  final LocationPermission initial;
  var checks = 0;
  var requests = 0;
  var reads = 0;

  @override
  Future<LocationPermission> checkPermission() async {
    checks++;
    return initial;
  }

  @override
  Future<LocationPermission> requestPermission() async {
    requests++;
    return LocationPermission.denied;
  }

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    reads++;
    throw StateError('Denied fixture must not read location');
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) {
    reads++;
    throw StateError('Denied fixture must not stream location');
  }
}

class _TransientLocation extends GeolocatorPlatform {
  final positions = StreamController<Position>();

  @override
  Future<LocationPermission> checkPermission() async =>
      LocationPermission.whileInUse;

  @override
  Future<Position> getCurrentPosition({
    LocationSettings? locationSettings,
  }) async {
    throw TimeoutException('fixture temporary location error');
  }

  @override
  Stream<Position> getPositionStream({LocationSettings? locationSettings}) =>
      positions.stream;
}

class _PostApi extends DemoApi {
  final publishAttempts = <Json>[];
  final updateAttempts = <({String path, Json body})>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path == '/api/posts' && body != null) {
      publishAttempts.add(Map<String, dynamic>.of(body));
    }
    if (method == 'PATCH' && path.startsWith('/api/posts/') && body != null) {
      updateAttempts.add((path: path, body: Map<String, dynamic>.of(body)));
    }
    return super.request(method, path, body);
  }
}

void main() {
  testWidgets('temporary location error retains best accepted position', (
    tester,
  ) async {
    final previous = GeolocatorPlatform.instance;
    final locator = _TransientLocation();
    GeolocatorPlatform.instance = locator;
    addTearDown(() async {
      GeolocatorPlatform.instance = previous;
      await locator.positions.close();
    });
    Position position(double latitude, double accuracy) => Position(
      latitude: latitude,
      longitude: 106.7,
      timestamp: DateTime.now(),
      accuracy: accuracy,
      altitude: 0,
      altitudeAccuracy: 0,
      heading: 0,
      headingAccuracy: 0,
      speed: 0,
      speedAccuracy: 0,
    );
    final capture = capturePublicPostLocation();
    await tester.pump();
    locator.positions.add(position(10.77, 25));
    locator.positions.addError(TimeoutException('fixture stream error'));
    locator.positions.add(position(10.78, 60));
    await tester.pump();
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    final result = await capture;
    expect(result['latitude'], 10.77);
    expect(result['longitude'], 106.7);
    expect(result['accuracy'], 25);
  });

  for (final (width, scale, permission, audience, value) in [
    (390.0, 1.0, LocationPermission.denied, 'Bạn bè', 'friends'),
    (320.0, 1.35, LocationPermission.deniedForever, 'Chỉ mình tôi', 'private'),
  ]) {
    testWidgets('Denied public location keeps draft and consent at $width px', (
      tester,
    ) async {
      final oldLocator = GeolocatorPlatform.instance;
      final locator = _DeniedLocation(permission);
      GeolocatorPlatform.instance = locator;
      addTearDown(() => GeolocatorPlatform.instance = oldLocator);
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures(disableAnimations: true);
      dispatcher.textScaleFactorTestValue = scale;
      addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = _PostApi();
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pump(const Duration(milliseconds: 350));
      await tester.pumpAndSettle();

      Future<void> tap(Finder target) async {
        await tester.ensureVisible(target);
        await tester.tap(target);
        await tester.pumpAndSettle();
      }

      Finder key(String value) => find.byKey(ValueKey(value));
      final text = find.byWidgetPredicate(
        (widget) => widget is TextField && widget.maxLength == 5000,
      );
      final audiencePicker = find.byWidgetPredicate(
        (widget) =>
            widget is PopupMenuButton<String> &&
            const {
              'public',
              'friends',
              'private',
            }.contains(widget.initialValue),
      );
      final next = find.widgetWithText(FilledButton, 'Tiếp');
      final post = find.widgetWithText(FilledButton, 'Đăng');
      await tap(key('nav-feed'));
      await tap(key('feed-composer-open').hitTestable());
      await tap(audiencePicker);
      await tap(find.text('Công khai').last);
      const draft = 'Nội dung thử, giữ lại khi vị trí bị từ chối';
      await tester.enterText(text, draft);
      await tester.pumpAndSettle();

      await tap(next);
      expect(find.text(publicPostLocationNotice), findsOneWidget);
      expect(locator.checks, 0);
      await tap(find.text('Quay lại'));
      expect(locator.checks, 0);
      expect(api.publishAttempts, isEmpty);
      await tap(next);
      await tap(post);

      final alert = key('feed-compose-location-denied');
      expect(alert, findsOneWidget);
      expect(find.textContaining('Bạn chưa cấp quyền vị trí.'), findsOneWidget);
      expect(tester.widget<TextField>(text).controller!.text, draft);
      expect(
        find.descendant(of: audiencePicker, matching: find.text('Công khai')),
        findsOneWidget,
      );
      expect(locator.checks, 1);
      expect(locator.requests, permission == LocationPermission.denied ? 1 : 0);
      expect(locator.reads, 0);
      expect(api.publishAttempts, isEmpty);

      await tap(audiencePicker);
      await tap(find.text(audience).last);
      expect(alert, findsNothing);
      await tap(next);
      expect(api.publishAttempts, isEmpty);
      await tap(post);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(api.publishAttempts.single['visibility'], value);
      expect(api.publishAttempts.single['content'], draft);
      expect(
        api.publishAttempts.single.containsKey('publishLocation'),
        isFalse,
      );
      expect(locator.checks, 1);
      expect(locator.reads, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }
}

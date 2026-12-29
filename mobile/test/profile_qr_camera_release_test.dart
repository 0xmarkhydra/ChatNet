import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:soco/profile_qr.dart';

const _camera = MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');
const _events = MethodChannel('dev.steenbakker.mobile_scanner/scanner/event');
const _orientation = MethodChannel(
  'dev.steenbakker.mobile_scanner/scanner/deviceOrientation',
);

/// Stands in for the native plugin and tracks whether the camera is on.
class _FakeCamera {
  bool on = false;
  int starts = 0;

  /// While set, the camera takes until this completes to start.
  Completer<void>? opening;

  Future<Object?> handle(MethodCall call) async {
    switch (call.method) {
      case 'state':
        return 1;
      case 'start':
        starts++;
        await opening?.future;
        on = true;
        return {
          'textureId': starts,
          'cameraDirection': 1,
          'numberOfCameras': 1,
          'currentTorchState': -1,
          'size': {'width': 640.0, 'height': 480.0},
          'initialDeviceOrientation': 'PORTRAIT_UP',
        };
      case 'stop':
        on = false;
    }
    return null;
  }
}

Future<_FakeCamera> _openScanner(
  WidgetTester tester, {
  Completer<void>? opening,
}) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final camera = _FakeCamera()..opening = opening;
  final messenger = tester.binding.defaultBinaryMessenger;
  messenger.setMockMethodCallHandler(_camera, camera.handle);
  messenger.setMockMethodCallHandler(_events, (_) async => null);
  messenger.setMockMethodCallHandler(_orientation, (_) async => null);
  addTearDown(() {
    for (final channel in [_camera, _events, _orientation]) {
      messenger.setMockMethodCallHandler(channel, null);
    }
  });
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            onPressed: () => showProfileQr(
              context,
              username: 'owner',
              displayName: 'Owner',
              onConnect: (_) {},
              initialScan: true,
            ),
            child: const Text('Open QR'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open QR'));
  await tester.pumpAndSettle();
  expect(find.byType(MobileScanner), findsOneWidget);
  expect(camera.starts, 1);
  return camera;
}

void _leavePage(WidgetTester tester) => Navigator.of(
  tester.element(find.byKey(const ValueKey('profile-qr-page'))),
).pop();

void main() {
  final ios = TargetPlatformVariant.only(TargetPlatform.iOS);

  testWidgets('leaving turns the camera off before the transition ends', (
    tester,
  ) async {
    final camera = await _openScanner(tester);
    expect(camera.on, isTrue);

    _leavePage(tester);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 20));
    expect(find.byKey(const ValueKey('profile-qr-page')), findsOneWidget);
    expect(camera.on, isFalse);

    await tester.pumpAndSettle();
    expect(camera.on, isFalse);
    expect(tester.takeException(), isNull);
  }, variant: ios);

  testWidgets('leaving while the camera starts still turns it off', (
    tester,
  ) async {
    final opening = Completer<void>();
    final camera = await _openScanner(tester, opening: opening);

    _leavePage(tester);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('profile-qr-page')), findsNothing);

    opening.complete();
    await tester.pumpAndSettle();
    expect(camera.on, isFalse);
    expect(tester.takeException(), isNull);
  }, variant: ios);

  testWidgets('switching to my code while the camera starts turns it off', (
    tester,
  ) async {
    final opening = Completer<void>();
    final camera = await _openScanner(tester, opening: opening);

    await tester.tap(find.byKey(const ValueKey('profile-qr-mode-mine')));
    await tester.pumpAndSettle();
    opening.complete();
    await tester.pumpAndSettle();
    expect(camera.on, isFalse);

    // The scanner still works after that.
    camera.opening = null;
    await tester.tap(find.byKey(const ValueKey('profile-qr-mode-scan')));
    await tester.pumpAndSettle();
    expect(camera.on, isTrue);
    expect(tester.takeException(), isNull);
  }, variant: ios);
}

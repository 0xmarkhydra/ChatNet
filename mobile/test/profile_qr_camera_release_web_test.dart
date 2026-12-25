// Run with:
// flutter test --platform chrome test/profile_qr_camera_release_web_test.dart
@TestOn('browser')
library;

import 'dart:js_interop';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
// Web tests do not register plugins, so the test sets the web scanner itself.
// ignore: implementation_imports
import 'package:mobile_scanner/src/web/mobile_scanner_web.dart';
import 'package:soco/profile_qr.dart';

@JS('eval')
external JSAny? _eval(String code);

/// Replaces the camera with a real browser video track drawn from a canvas, so
/// the test can see whether the page releases it.
void _installCamera() => _eval('''
  window.__qrTrack = null;
  window.BarcodeDetector = class {
    static async getSupportedFormats() { return ['qr_code']; }
    async detect() { return []; }
  };
  // Nobody has clicked in the test page, so Chrome would refuse to autoplay.
  HTMLMediaElement.prototype.play = async () => {};
  Object.defineProperty(navigator.mediaDevices, 'getUserMedia', {
    configurable: true,
    value: async () => {
      const canvas = document.createElement('canvas');
      canvas.getContext('2d').fillRect(0, 0, 64, 64);
      const stream = canvas.captureStream();
      const track = stream.getVideoTracks()[0];
      track.getCapabilities = () => ({
        torch: false, focusMode: [], exposureMode: [], whiteBalanceMode: [],
      });
      window.__qrTrack = track;
      return stream;
    },
  });
''');

/// `live` while the browser camera is on, `ended` once it is released.
String _cameraState() =>
    (_eval("window.__qrTrack ? window.__qrTrack.readyState : 'none'")!
            as JSString)
        .toDart;

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 20; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 50)),
    );
    await tester.pump(const Duration(milliseconds: 50));
  }
}

void main() {
  testWidgets('leaving the QR page releases the browser camera', (
    tester,
  ) async {
    _installCamera();
    MobileScannerPlatform.instance = MobileScannerWeb();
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
    await _settle(tester);
    final scanner = tester
        .widget<MobileScanner>(find.byType(MobileScanner))
        .controller!;
    expect(scanner.value.error, isNull);
    expect(scanner.value.isRunning, isTrue);
    expect(_cameraState(), 'live');

    Navigator.of(
      tester.element(find.byKey(const ValueKey('profile-qr-page'))),
    ).pop();
    await _settle(tester);
    expect(find.byKey(const ValueKey('profile-qr-page')), findsNothing);
    expect(_cameraState(), 'ended');
  });
}

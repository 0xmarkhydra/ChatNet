import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:soco/profile_qr.dart';

class _UnavailableCamera extends MobileScannerPlatform {
  @override
  Stream<BarcodeCapture?> get barcodesStream => const Stream.empty();

  @override
  Stream<TorchState> get torchStateStream => const Stream.empty();

  @override
  Stream<double> get zoomScaleStateStream => const Stream.empty();

  @override
  Future<MobileScannerViewAttributes> start(StartOptions options) async {
    throw const MobileScannerException(
      errorCode: MobileScannerErrorCode.permissionDenied,
    );
  }

  @override
  Future<void> dispose() async {}
}

void main() {
  testWidgets('editing a checked profile link requires a fresh check', (
    tester,
  ) async {
    final platform = MobileScannerPlatform.instance;
    MobileScannerPlatform.instance = _UnavailableCamera();
    addTearDown(() => MobileScannerPlatform.instance = platform);
    tester.view.physicalSize = const Size(900, 950);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);

    final connections = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => showProfileQr(
                context,
                username: 'fixture.self',
                displayName: 'Fixture Self',
                initialScan: true,
                onConnect: connections.add,
              ),
              child: const Text('Open QR dialog'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Open QR dialog'));
    await tester.pumpAndSettle();

    final input = find.byType(TextField);
    final check = find.text('Kiểm tra link');
    Future<void> tapCheck() async {
      await tester.ensureVisible(check);
      await tester.tap(check);
      await tester.pumpAndSettle();
    }

    await tester.enterText(input, 'not a profile link');
    await tapCheck();
    final badLink = find.text('Link không phải hồ sơ Sovo hợp lệ.');
    expect(badLink, findsOneWidget);

    await tester.enterText(
      input,
      'https://chat.codelocal.cloud/?connect=fixture.old',
    );
    await tester.pump();
    final staleNoticeGone = badLink.evaluate().isEmpty;
    await tapCheck();
    final previous = find.widgetWithText(FilledButton, 'Kết nối @fixture.old');
    expect(previous, findsOneWidget);
    final staleAction = tester.widget<FilledButton>(previous).onPressed!;
    expect(connections, isEmpty);

    await tester.enterText(
      input,
      'https://chat.codelocal.cloud/?connect=fixture.fresh',
    );
    await tester.pump();
    expect(previous, findsNothing);
    staleAction();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Kết nối @fixture.fresh'), findsNothing);
    expect(connections, isEmpty);
    expect(staleNoticeGone, isTrue);

    await tapCheck();
    final fresh = find.text('Kết nối @fixture.fresh');
    await tester.ensureVisible(fresh);
    await tester.tap(fresh);
    await tester.pumpAndSettle();
    expect(connections, ['fixture.fresh']);
  });
}

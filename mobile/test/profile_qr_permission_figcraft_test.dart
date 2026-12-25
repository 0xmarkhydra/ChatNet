import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/localization.dart';
import 'package:soco/profile_qr.dart';

void main() {
  for (final (size, locale, message, copy) in [
    (
      const Size(390, 844),
      'vi',
      'Bạn chưa cấp quyền camera.',
      (
        close: 'Tắt camera',
        open: 'Mở camera quét QR',
        image: 'Chọn ảnh QR',
        paste: 'Dán link',
        invalid: 'Link không phải hồ sơ Sovo hợp lệ.',
        connect: 'Kết nối @fixtureuser',
      ),
    ),
    (
      const Size(320, 640),
      'en',
      'Camera permission was denied.',
      (
        close: 'Turn camera off',
        open: 'Open camera to scan',
        image: 'Choose QR image',
        paste: 'Paste link',
        invalid: 'This is not a valid Sovo profile link.',
        connect: 'Connect @fixtureuser',
      ),
    ),
  ]) {
    testWidgets(
      'QR offers the manual fallback after camera denial in $locale',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        tester.binding.platformDispatcher.textScaleFactorTestValue =
            locale == 'en' ? 1.4 : 1.0;
        addTearDown(
          tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
        );
        debugDefaultTargetPlatformOverride = TargetPlatform.android;
        addTearDown(() => debugDefaultTargetPlatformOverride = null);
        addTearDown(tester.view.reset);

        final messenger = tester.binding.defaultBinaryMessenger;
        const camera = MethodChannel(
          'dev.steenbakker.mobile_scanner/scanner/method',
        );
        const events = MethodChannel(
          'dev.steenbakker.mobile_scanner/scanner/event',
        );
        const orientation = MethodChannel(
          'dev.steenbakker.mobile_scanner/scanner/deviceOrientation',
        );
        final calls = <String>[];
        messenger.setMockMethodCallHandler(camera, (call) async {
          calls.add(call.method);
          return switch (call.method) {
            'state' => 0,
            'request' => false,
            _ => null,
          };
        });
        messenger.setMockMethodCallHandler(events, (_) async => null);
        messenger.setMockMethodCallHandler(orientation, (_) async => null);
        var clipboard = 'https://invalid.example/?connect=fixtureuser';
        messenger.setMockMethodCallHandler(SystemChannels.platform, (
          call,
        ) async {
          if (call.method == 'Clipboard.getData') {
            return {'text': clipboard};
          }
          return null;
        });
        addTearDown(() {
          for (final channel in [
            camera,
            events,
            orientation,
            SystemChannels.platform,
          ]) {
            messenger.setMockMethodCallHandler(channel, null);
          }
        });

        final connected = <String>[];
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => UiTranslations(
              locale: locale,
              messages: const {},
              child: child!,
            ),
            home: Scaffold(
              body: Builder(
                builder: (context) => FilledButton(
                  onPressed: () => showProfileQr(
                    context,
                    username: 'owner',
                    displayName: 'Owner',
                    onConnect: connected.add,
                  ),
                  child: const Text('Open QR'),
                ),
              ),
            ),
          ),
        );

        Future<void> tap(Finder target) async {
          await tester.ensureVisible(target);
          await tester.tap(target);
          await tester.pumpAndSettle();
        }

        await tap(find.text('Open QR'));
        expect(calls.where((m) => m == 'request'), isEmpty);
        await tap(find.byKey(const ValueKey('profile-qr-mode-scan')));
        expect(find.textContaining(message), findsOneWidget);
        expect(find.textContaining('permissionDenied'), findsNothing);
        expect(calls.where((m) => m == 'request'), hasLength(1));
        expect(calls, isNot(contains('start')));

        await tap(find.byTooltip(copy.close));
        await tap(find.text(copy.open));
        expect(find.textContaining(message), findsOneWidget);
        expect(calls.where((m) => m == 'request'), hasLength(2));
        expect(calls, isNot(contains('start')));

        expect(find.text(copy.image), findsOneWidget);
        await tap(find.text(copy.paste));
        expect(find.text(copy.invalid), findsOneWidget);
        expect(connected, isEmpty);
        clipboard = '${Api.siteUrl}/?connect=fixtureuser';
        await tap(find.text(copy.paste));
        expect(connected, isEmpty);
        expect(calls.where((m) => m == 'request'), hasLength(2));
        await tap(find.text(copy.connect));
        expect(connected, ['fixtureuser']);
        expect(find.text(copy.connect), findsNothing);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

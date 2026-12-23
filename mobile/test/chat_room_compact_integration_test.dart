import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets(
    'compact chat stays inside its viewport before any wallpaper action',
    (tester) async {
      tester.view.physicalSize = const Size(320, 580);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final previousError = FlutterError.onError;
      FlutterError.onError = (details) {
        FlutterError.dumpErrorToConsole(details, forceReport: true);
        previousError?.call(details);
      };
      try {
        final api = DemoApi()..stories.clear();
        await tester.pumpWidget(SocoApp(api: api));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('rail-room-2')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('conversation-header')),
          findsOneWidget,
        );
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
      } finally {
        FlutterError.onError = previousError;
      }
    },
  );
}

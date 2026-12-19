import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/demo.dart';

Future<double> _contrast(
  Color foreground,
  Color background,
  ColorFilter? filter,
) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder);
  final renderedInk = Color.alphaBlend(foreground, background);
  for (final (x, color) in [(0.0, renderedInk), (1.0, background)]) {
    canvas.drawRect(
      Rect.fromLTWH(x, 0, 1, 1),
      Paint()
        ..color = color
        ..colorFilter = filter,
    );
  }
  final picture = recorder.endRecording();
  try {
    final sample = await picture.toImage(2, 1);
    try {
      final rgba = (await sample.toByteData())!;
      Color at(int i) => Color.fromARGB(
        rgba.getUint8(i + 3),
        rgba.getUint8(i),
        rgba.getUint8(i + 1),
        rgba.getUint8(i + 2),
      );
      final a = at(0).computeLuminance(), b = at(4).computeLuminance();
      return a >= b ? (a + .05) / (b + .05) : (b + .05) / (a + .05);
    } finally {
      sample.dispose();
    }
  } finally {
    picture.dispose();
  }
}

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'CH-02f compact composer hint has 4.5:1 contrast (dark=$dark)',
      (tester) async {
        final previous = darkModeNotifier.value;
        FlutterSecureStorage.setMockInitialValues({
          'soco.theme.dark': dark ? '1' : '0',
        });
        addTearDown(() {
          darkModeNotifier.value = previous;
          FlutterSecureStorage.setMockInitialValues({});
        });
        tester.view.physicalSize = const Size(320, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final dispatcher = tester.binding.platformDispatcher;
        dispatcher.textScaleFactorTestValue = 1.4;
        addTearDown(dispatcher.clearTextScaleFactorTestValue);
        final api = DemoApi()..stories.clear();
        api.rooms.firstWhere((room) => room['id'] == 2)['unreadCount'] = 0;
        await tester.pumpWidget(SocoApp(api: api));
        await tester.pump(const Duration(milliseconds: 450));
        await tester.pumpAndSettle();
        final entry = find.byKey(const ValueKey('rail-room-2')).hitTestable();
        expect(entry, findsOneWidget);
        await tester.tap(entry);
        await tester.pumpAndSettle();
        final input = find.byKey(const ValueKey('composer-message-input'));
        final filters = find.ancestor(
          of: input,
          matching: find.byWidgetPredicate(
            (w) => w is ColorFiltered && w.colorFilter == darkModeFilter,
          ),
        );
        expect(filters, dark ? findsOneWidget : findsNothing);
        final filter = dark
            ? tester.widget<ColorFiltered>(filters).colorFilter
            : null;
        final field = tester.widget<TextField>(input);
        final decoration = field.decoration!.applyDefaults(
          Theme.of(tester.element(input)).inputDecorationTheme,
        );
        expect(decoration.hintText, isNotEmpty);
        expect(field.controller!.text, isEmpty);
        final ratio = await tester.runAsync(
          () => _contrast(
            decoration.hintStyle!.color!,
            decoration.fillColor!,
            filter,
          ),
        );
        debugPrint('Compact hint contrast (dark=$dark): $ratio');
        expect(
          ratio,
          greaterThanOrEqualTo(4.5),
          reason: 'compact hint, dark=$dark',
        );
        expect(input.hitTestable(), findsOneWidget);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}

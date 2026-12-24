import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/theme.dart';

void main() {
  testWidgets('switching appearance on Profile and Explore animates cleanly', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    // Theme animations only run when motion is allowed.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    addTearDown(() {
      appearanceNotifier.value = SocoAppearance.light;
      darkModeNotifier.value = false;
    });
    final errors = <String>[];
    final previous = FlutterError.onError;
    FlutterError.onError = (details) {
      if (errors.isEmpty) printOnFailure(details.toString());
      errors.add(details.exceptionAsString().split('\n').first);
    };
    addTearDown(() => FlutterError.onError = previous);

    final api = DemoApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pump(const Duration(seconds: 2));

    Future<void> frames() async {
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 30));
      }
      await tester.pump(const Duration(seconds: 1));
    }

    try {
      for (final (tab, appearance) in [
        ('profile', SocoAppearance.light),
        ('profile', SocoAppearance.dark),
        ('discover', SocoAppearance.light),
        ('feed', SocoAppearance.dark),
        ('chat', SocoAppearance.light),
      ]) {
        printOnFailure('step $tab → ${appearance.name}; errors so far $errors');
        final nav = find.byKey(ValueKey('nav-$tab'));
        if (nav.hitTestable().evaluate().isEmpty) {
          // The dock slides away after scrolling; drag down to bring it back.
          await tester.dragFrom(const Offset(195, 300), const Offset(0, 300));
          await frames();
        }
        await tester.tap(nav.hitTestable().first);
        await frames();
        unawaited(setAppearance(api, appearance));
        await frames();
        if (errors.isNotEmpty) errors.add('  ↑ on $tab → ${appearance.name}');
      }
    } finally {
      FlutterError.onError = previous;
    }
    expect(errors, isEmpty);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });

  test('light and dark themes animate into each other', () {
    final light = buildSocoTheme();
    final dark = buildSocoDarkTheme();
    for (final t in [0.0, 0.25, 0.5, 0.75, 1.0]) {
      expect(() => ThemeData.lerp(light, dark, t), returnsNormally);
      expect(() => ThemeData.lerp(dark, light, t), returnsNormally);
    }
  });

  testWidgets('switching theme in an app shows no error frame', (tester) async {
    // Theme animations only run when motion is allowed.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures();
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    Widget app(bool dark) => MaterialApp(
      theme: buildSocoTheme(),
      darkTheme: buildSocoDarkTheme(),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
      home: Scaffold(
        appBar: AppBar(title: const Text('Sovo')),
        body: Column(
          children: [
            FilledButton(onPressed: () {}, child: const Text('Đăng')),
            OutlinedButton(onPressed: () {}, child: const Text('Sửa')),
            TextButton(onPressed: () {}, child: const Text('Xem')),
            IconButton(onPressed: () {}, icon: const Icon(Icons.add)),
            const TextField(),
            const Chip(label: Text('Chip')),
          ],
        ),
      ),
    );
    await tester.pumpWidget(app(false));
    await tester.pumpWidget(app(true));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }
    await tester.pumpWidget(app(false));
    for (var i = 0; i < 6; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      expect(tester.takeException(), isNull);
    }
  });
}

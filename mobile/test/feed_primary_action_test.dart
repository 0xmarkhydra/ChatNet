import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets('the feed Post button uses the primary colour in light mode', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({'soco.theme.dark': '0'});
    addTearDown(() {
      FlutterSecureStorage.setMockInitialValues({});
      appearanceNotifier.value = SocoAppearance.light;
      darkModeNotifier.value = false;
    });
    await tester.pumpWidget(SocoApp(api: DemoApi()));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();

    final publish = find.byKey(const ValueKey('feed-composer-publish'));
    final scheme = Theme.of(tester.element(publish)).colorScheme;
    expect(scheme.brightness, Brightness.light);
    final style = tester.widget<FilledButton>(publish).style!;
    expect(style.backgroundColor?.resolve({}), scheme.primary);
    expect(style.foregroundColor?.resolve({}), scheme.onPrimary);
    await tester.pumpWidget(const SizedBox());
    await tester.pump(const Duration(seconds: 2));
  });
}

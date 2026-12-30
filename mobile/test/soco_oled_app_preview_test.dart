import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets(
    'DS-007 defaults to OLED and maps Sáng, Tối and Theo hệ thống at the app root',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      addTearDown(() {
        appearanceNotifier.value = SocoAppearance.light;
        darkModeNotifier.value = false;
        tester.platformDispatcher.clearPlatformBrightnessTestValue();
      });
      final api = DemoApi();
      await tester.pumpWidget(SocoApp(api: api));
      for (var step = 0; step < 6; step++) {
        await tester.pump(const Duration(milliseconds: 200));
      }
      MaterialApp app() =>
          tester.widget<MaterialApp>(find.byType(MaterialApp).first);
      expect(app().themeMode, ThemeMode.dark);
      expect(app().darkTheme?.scaffoldBackgroundColor, SovoDark.bg);
      expect(
        find.byWidgetPredicate(
          (widget) =>
              widget is ColorFiltered && widget.colorFilter == darkModeFilter,
        ),
        findsNothing,
      );
      await setAppearance(api, SocoAppearance.light);
      await tester.pumpAndSettle();
      expect(app().themeMode, ThemeMode.light);
      tester.platformDispatcher.platformBrightnessTestValue = Brightness.dark;
      await setAppearance(api, SocoAppearance.system);
      await tester.pumpAndSettle();
      expect(app().themeMode, ThemeMode.system);
      final nav = tester.element(
        find.byKey(const ValueKey('bottom-navigation')),
      );
      expect(Theme.of(nav).brightness, Brightness.dark);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump();
    },
  );

  testWidgets('DS-007 nonlegacy preview does not filter media', (tester) async {
    darkModeNotifier.value = true;
    addTearDown(() => darkModeNotifier.value = false);
    const media = Key('media');
    await tester.pumpWidget(
      const DarkModeScope(
        legacyFilter: false,
        child: DarkImageGuard(child: SizedBox(key: media)),
      ),
    );
    expect(find.byKey(media), findsOneWidget);
    expect(find.byType(ColorFiltered), findsNothing);
  });
}

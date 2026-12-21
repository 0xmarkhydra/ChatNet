import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/settings/presentation/appearance_picker.dart';

import 'profile_settings_parity_test.dart' show tapVisible;

const _themeStorage = 'soco.theme.dark';

Future<void> _openSettings(WidgetTester tester, DemoApi api) async {
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-profile')));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
  await tapVisible(tester, find.byKey(const ValueKey('profile-settings-open')));
}

Finder _segments() => find.descendant(
  of: find.byKey(const ValueKey('profile-settings-theme')),
  matching: find.byType(AppearancePicker),
);

Set<SocoAppearance> _selection(WidgetTester tester) => {
  tester.widget<AppearancePicker>(_segments()).value,
};

Finder _option(SocoAppearance value) =>
    find.byKey(ValueKey('profile-appearance-${value.name}'));

Future<void> _unmount(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox.shrink());
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets('ST-01 applies and persists the actual appearance at $width', (
      tester,
    ) async {
      final oldDark = darkModeNotifier.value;
      final oldAppearance = appearanceNotifier.value;
      addTearDown(() {
        darkModeNotifier.value = oldDark;
        appearanceNotifier.value = oldAppearance;
      });
      FlutterSecureStorage.setMockInitialValues({_themeStorage: '0'});
      addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
      tester.view.physicalSize = Size(width, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      if (width == 320) {
        tester.binding.platformDispatcher.textScaleFactorTestValue = 1.6;
        addTearDown(
          tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
        );
      }
      final api = DemoApi();
      await _openSettings(tester, api);
      expect(_selection(tester), {SocoAppearance.light});
      // UP-05: 320px with large text stacks 52px rows; 390px keeps 3 columns.
      final light = tester.getRect(_option(SocoAppearance.light));
      final system = tester.getRect(_option(SocoAppearance.system));
      if (width == 320) {
        expect(system.top, greaterThan(light.bottom));
        expect(light.height, greaterThanOrEqualTo(52));
      } else {
        expect(system.top, light.top);
        expect(light.height, greaterThanOrEqualTo(60));
      }
      final dark = find.descendant(of: _segments(), matching: find.text('Tối'));
      await tapVisible(tester, dark);
      expect(_selection(tester), {SocoAppearance.dark});
      expect(darkModeNotifier.value, isTrue);
      expect(await api.storage.read(key: _themeStorage), '1');
      // DS-007: the third option follows the device appearance.
      expect(
        find.descendant(of: _segments(), matching: find.text('Theo hệ thống')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);

      await _unmount(tester);
      darkModeNotifier.value = false;
      appearanceNotifier.value = SocoAppearance.light;
      await _openSettings(tester, DemoApi());
      expect(_selection(tester), {SocoAppearance.dark});
      await tapVisible(
        tester,
        find.descendant(of: _segments(), matching: find.text('Sáng')),
      );
      expect(_selection(tester), {SocoAppearance.light});
      expect(darkModeNotifier.value, isFalse);
      expect(await api.storage.read(key: _themeStorage), '0');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  }

  testWidgets('DS-007 Theo hệ thống follows and persists the device setting', (
    tester,
  ) async {
    final oldDark = darkModeNotifier.value;
    final oldAppearance = appearanceNotifier.value;
    addTearDown(() {
      darkModeNotifier.value = oldDark;
      appearanceNotifier.value = oldAppearance;
    });
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    addTearDown(dispatcher.clearPlatformBrightnessTestValue);
    FlutterSecureStorage.setMockInitialValues({_themeStorage: '0'});
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    await _openSettings(tester, api);

    await tapVisible(
      tester,
      find.descendant(of: _segments(), matching: find.text('Theo hệ thống')),
    );
    expect(_selection(tester), {SocoAppearance.system});
    expect(darkModeNotifier.value, isTrue);
    expect(await api.storage.read(key: _themeStorage), 'system');

    dispatcher.platformBrightnessTestValue = Brightness.light;
    await tester.pump();
    expect(darkModeNotifier.value, isFalse);
    expect(_selection(tester), {SocoAppearance.system});

    await _unmount(tester);
    appearanceNotifier.value = SocoAppearance.light;
    dispatcher.platformBrightnessTestValue = Brightness.dark;
    await _openSettings(tester, DemoApi());
    expect(_selection(tester), {SocoAppearance.system});
    expect(darkModeNotifier.value, isTrue);
    expect(tester.takeException(), isNull);
    await _unmount(tester);
  });

  test('UP-05 stacking rule follows width and text scale', () {
    expect(appearancePickerStacks(320, 1), isTrue);
    expect(appearancePickerStacks(390, 1), isFalse);
    expect(appearancePickerStacks(390, 1.3), isTrue);
  });
}

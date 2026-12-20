import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/demo.dart';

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
  matching: find.byType(SegmentedButton<bool>),
);

Set<bool> _selection(WidgetTester tester) =>
    tester.widget<SegmentedButton<bool>>(_segments()).selected;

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
      addTearDown(() => darkModeNotifier.value = oldDark);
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
      expect(_selection(tester), {false});
      expect(tester.getSize(_segments()).height, greaterThanOrEqualTo(60));
      final dark = find.descendant(of: _segments(), matching: find.text('Tối'));
      await tapVisible(tester, dark);
      expect(_selection(tester), {true});
      expect(darkModeNotifier.value, isTrue);
      expect(await api.storage.read(key: _themeStorage), '1');
      expect(find.text('Theo máy'), findsNothing);
      expect(tester.takeException(), isNull);

      await _unmount(tester);
      darkModeNotifier.value = false;
      await _openSettings(tester, DemoApi());
      expect(_selection(tester), {true});
      await tapVisible(
        tester,
        find.descendant(of: _segments(), matching: find.text('Sáng')),
      );
      expect(_selection(tester), {false});
      expect(darkModeNotifier.value, isFalse);
      expect(await api.storage.read(key: _themeStorage), '0');
      expect(tester.takeException(), isNull);
      await _unmount(tester);
    });
  }
}

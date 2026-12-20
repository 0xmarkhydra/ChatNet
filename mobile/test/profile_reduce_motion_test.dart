import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/soco_motion_preference.dart';
import 'package:soco/demo.dart';

import 'profile_settings_parity_test.dart' show tapVisible;

void main() {
  testWidgets('DM-16 motion preference persists and never overrides the OS', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({
      SocoMotionPreference.storageKey: '1',
    });
    addTearDown(() => FlutterSecureStorage.setMockInitialValues({}));
    final dispatcher = tester.binding.platformDispatcher;
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: false,
    );
    addTearDown(dispatcher.clearAccessibilityFeaturesTestValue);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    final profile = find.byKey(const ValueKey('nav-profile'));
    bool reduced() => MediaQuery.disableAnimationsOf(tester.element(profile));
    expect(reduced(), isTrue);
    await tapVisible(tester, profile);
    await tapVisible(
      tester,
      find.byKey(const ValueKey('profile-settings-open')),
    );
    final row = find.byKey(const ValueKey('profile-settings-reduced-motion'));
    final toggle = find.descendant(of: row, matching: find.byType(Switch));
    expect(tester.widget<Switch>(toggle).value, isTrue);
    await tester.ensureVisible(toggle);
    await tester.pump(const Duration(milliseconds: 300));
    expect(toggle.hitTestable(), findsOneWidget);
    await tester.tap(toggle);
    // Check this preference after bounded frames; other cached tabs can animate.
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(await api.storage.read(key: SocoMotionPreference.storageKey), '0');
    expect(MediaQuery.disableAnimationsOf(tester.element(toggle)), isFalse);
    dispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
      disableAnimations: true,
    );
    await tester.pumpAndSettle();
    expect(tester.widget<Switch>(toggle).value, isFalse);
    expect(MediaQuery.disableAnimationsOf(tester.element(toggle)), isTrue);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

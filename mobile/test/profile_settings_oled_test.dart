import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/settings/presentation/appearance_picker.dart';
import 'package:soco/app.dart';
import 'package:soco/core/theme/dark_mode.dart';
import 'package:soco/core/theme/sovo_colors.dart';
import 'package:soco/core/widgets/sky_scene.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';

import 'profile_settings_parity_test.dart' show tapVisible;

void main() {
  testWidgets('P11 settings switch from light to OLED canvas and cards', (
    tester,
  ) async {
    FlutterSecureStorage.setMockInitialValues({'soco.theme.dark': '0'});
    addTearDown(() {
      FlutterSecureStorage.setMockInitialValues({});
      appearanceNotifier.value = SocoAppearance.light;
      darkModeNotifier.value = false;
    });
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tapVisible(tester, find.byKey(const ValueKey('nav-profile')));
    await tapVisible(
      tester,
      find.byKey(const ValueKey('profile-settings-open')),
    );
    final canvas = find.byKey(const ValueKey('profile-settings-canvas'));
    final cards = find.byKey(const ValueKey('profile-settings-group-surface'));
    expect(tester.widget<ColoredBox>(canvas).color, SovoColors.light.bg);
    expect(cards, findsWidgets);
    for (final card in tester.widgetList<Container>(cards)) {
      expect((card.decoration! as BoxDecoration).color, Colors.white);
    }
    final selector = find.descendant(
      of: find.byKey(const ValueKey('profile-settings-theme')),
      matching: find.byType(AppearancePicker),
    );
    await tapVisible(
      tester,
      find.descendant(of: selector, matching: find.text('Tối')),
    );
    await tester.pumpAndSettle();
    expect(tester.widget<ColoredBox>(canvas).color, SovoDark.bg);
    expect(cards, findsWidgets);
    for (final card in tester.widgetList<Container>(cards)) {
      final decoration = card.decoration! as BoxDecoration;
      expect(decoration.color, SovoDark.surface);
      expect((decoration.border! as Border).top.color, SovoDark.line);
    }
    expect(
      tester.widget<Text>(find.text('Cài đặt').first).style!.color,
      SkyColors.ink,
    );
    final logout = tester.widget<OutlinedButton>(
      find.byKey(const ValueKey('profile-logout')),
    );
    expect(logout.style!.backgroundColor!.resolve({}), SovoDark.surface);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

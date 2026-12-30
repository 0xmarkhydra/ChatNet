import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:soco/core/theme/sovo_hues.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/call_history_screen.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/theme/sovo_colors.dart';
import 'package:soco/demo.dart';
import 'package:soco/localization.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('P11 call history colors and filtering, dark: $dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      addTearDown(api.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: UiTranslations(
            messages: const {},
            locale: 'vi',
            child: MaterialApp(
              theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
              home: Scaffold(
                body: CallHistoryScreen(api: api, onOpenConversation: (_) {}),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final canvas = tester.widget<ColoredBox>(
        find.byKey(const ValueKey('call-history-canvas')),
      );
      expect(canvas.color, dark ? SovoDark.bg : SovoHues.canvas);
      final chips = find.byType(ChoiceChip);
      expect(tester.widget<ChoiceChip>(chips.first).selected, isTrue);
      await tester.tap(chips.at(1));
      await tester.pumpAndSettle();
      final selected = tester.widget<ChoiceChip>(chips.at(1));
      expect(selected.selected, isTrue);
      expect(
        Theme.of(
          tester.element(chips.at(1)),
        ).chipTheme.color!.resolve({WidgetState.selected}),
        tester.element(find.byType(CallHistoryScreen)).sovo.primary,
      );
      expect(tester.takeException(), isNull);
    });
  }
}

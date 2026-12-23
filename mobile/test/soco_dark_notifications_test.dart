import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/notification_sheet.dart';
import 'package:soco/presentation/notification_store.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('notification sheet surfaces and names, dark: $dark', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = DemoApi();
      final store = NotificationStore(api);
      addTearDown(store.dispose);
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: MaterialApp(
            theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () =>
                      showNotificationSheet(context, api, store: store),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();

      final sheet = tester.widget<BottomSheet>(find.byType(BottomSheet));
      expect(
        sheet.backgroundColor,
        dark ? SocoDarkColors.canvas : const Color(0xFFF5F8FF),
      );
      final card = find.byType(Card).first;
      expect(
        tester.widget<Card>(card).color,
        dark ? SocoDarkColors.surface : Colors.white,
      );
      final chip = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('notification-filter-friends')),
      );
      expect(
        chip.backgroundColor,
        dark ? SocoDarkColors.surface : Colors.white,
      );
      final title = tester.widget<Text>(find.text('Thông báo'));
      expect(
        title.style!.color,
        dark ? SovoColors.dark.text : const Color(0xFF0F172A),
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      await tester.pump(const Duration(seconds: 2));
    });
  }
}

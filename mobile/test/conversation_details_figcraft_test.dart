import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:soco/core/theme/sovo_hues.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/sky_app_bar.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/features/chat/presentation/conversation_details_screen.dart';
import 'package:soco/theme.dart';

void main() {
  testWidgets('DM-12 conversation details use OLED roles and preserve light', (
    tester,
  ) async {
    for (final dark in [false, true]) {
      var taps = 0;
      await tester.pumpWidget(
        MaterialApp(
          key: ValueKey(dark),
          theme: dark ? buildSocoDarkTheme() : ThemeData.light(),
          home: ConversationDetailsScreen(
            conversation: const {'name': 'Fixture team', 'type': 'group'},
            content: [DetailsEntry('Ảnh và tệp', '2', onTap: () => taps++)],
          ),
        ),
      );
      await tester.pumpAndSettle();
      final page = tester.widget<Scaffold>(
        find.byKey(const ValueKey('conversation-details-screen')),
      );
      expect(page.backgroundColor, dark ? SovoDark.bg : SovoHues.canvas);
      expect(find.byType(SkyAppBar), findsOneWidget);
      final row = find.byKey(const ValueKey('details-Ảnh và tệp'));
      final card = tester.widget<Material>(
        find.ancestor(of: row, matching: find.byType(Material)).first,
      );
      expect(card.color, dark ? SovoDark.surface : Colors.white);
      final value = tester.widget<Text>(
        find.descendant(of: row, matching: find.text('2')),
      );
      final ink = value.style!.color!;
      expect(ink, dark ? SovoDark.text2 : SovoHues.inkMuted);
      if (dark) {
        final contrast =
            (ink.computeLuminance() + .05) /
            (card.color!.computeLuminance() + .05);
        expect(contrast, greaterThanOrEqualTo(4.5));
      }
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(taps, 1);
      expect(tester.takeException(), isNull);
    }
  });
}

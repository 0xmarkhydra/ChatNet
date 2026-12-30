import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:soco/core/theme/sovo_hues.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/sky_app_bar.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/inbox_folders_screen.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets('DS-007 folder manager palette, dark: $dark', (tester) async {
      final api = DemoApi();
      await tester.pumpWidget(
        MaterialApp(
          theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
          home: InboxFoldersScreen(api: api),
        ),
      );
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      final scaffold = tester.widget<Scaffold>(
        find.byKey(const ValueKey('inbox-folders-screen')),
      );
      final canvas = dark ? SovoDark.bg : SovoHues.canvas;
      expect(scaffold.backgroundColor, canvas);
      expect(find.byType(SkyAppBar), findsOneWidget);
      expect(find.byKey(const ValueKey('folder-name-input')), findsOneWidget);
      expect(find.byKey(const ValueKey('folder-add')), findsOneWidget);
      final folder = find.byKey(const ValueKey('folder-1'));
      final delete = tester.widget<AppIcon>(
        find.descendant(of: folder, matching: find.byType(AppIcon)),
      );
      expect(delete.icon, LucideIcons.trash2);
      expect(delete.color, dark ? SovoDark.like : SovoLight.badge);
      expect(tester.takeException(), isNull);
    });
  }
}

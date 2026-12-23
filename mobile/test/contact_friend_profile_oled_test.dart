import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/contact_friend_profile_sheet.dart';
import 'package:soco/theme.dart';

void main() {
  for (final dark in [false, true]) {
    testWidgets(
      'P11 friend sheet palette and blocked call state, dark: $dark',
      (tester) async {
        tester.view.physicalSize = const Size(390, 844);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final api = DemoApi();
        addTearDown(api.dispose);
        var messages = 0;
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? buildSocoDarkTheme() : buildSocoTheme(),
            home: Scaffold(
              body: ContactFriendProfileSheet(
                person: const {
                  'displayName': 'Linh',
                  'username': 'linh',
                  'blockedByMe': true,
                },
                metadata: const {},
                api: api,
                onMessage: () => messages++,
                onViewProfile: () {},
                onUpdateMetadata: (_) async {},
                onUnfriend: () async {},
                onBlock: () async {},
                onReport: () async {},
              ),
            ),
          ),
        );
        final dialog = tester.widget<Dialog>(find.byType(Dialog));
        expect(
          dialog.backgroundColor,
          dark ? SocoDarkColors.surface : Colors.white,
        );
        final hero = tester.widget<Container>(
          find.byKey(const ValueKey('friend-profile-hero')),
        );
        final decoration = hero.decoration! as BoxDecoration;
        expect(
          decoration.color,
          dark ? SocoDarkColors.surfaceSoft : socoSurfaceMuted,
        );
        expect(
          (decoration.border! as Border).top.color,
          dark ? SocoDarkColors.line : socoLine,
        );
        final call = find.widgetWithIcon(IconButton, LucideIcons.phone);
        expect(tester.widget<IconButton>(call).onPressed, isNull);
        final message = find.widgetWithIcon(
          IconButton,
          LucideIcons.messageCircle,
        );
        await tester.tap(message);
        expect(messages, 1);
        expect(tester.takeException(), isNull);
      },
    );
  }
}

import 'package:soco/core/theme/sovo_palette.g.dart';
import 'package:soco/core/theme/sovo_hues.dart';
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
        expect(
          tester
              .widget<Scaffold>(
                find.byKey(const ValueKey('friend-profile-page')),
              )
              .backgroundColor,
          dark ? SovoDark.bg : SovoHues.canvas,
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

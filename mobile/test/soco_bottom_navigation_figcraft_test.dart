import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/theme/soco_dark_theme.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/mobile_shell_state.dart';
import 'package:soco/presentation/soco_bottom_navigation.dart';

const _capsule = ValueKey('nav-capsule');
const _indicator = ValueKey('nav-selection-indicator');

void main() {
  for (final compact in [false, true]) {
    testWidgets('Chat exposes the exact unread count (compact: $compact)', (
      tester,
    ) async {
      final unread = ValueNotifier(120);
      addTearDown(unread.dispose);
      var selected = SocoTab.feed;
      Future<void> show(String locale) => tester.pumpWidget(
        MaterialApp(
          home: UiTranslations(
            locale: locale,
            messages: const {'nav.chat': 'Messages'},
            child: Scaffold(
              bottomNavigationBar: StatefulBuilder(
                builder: (_, setState) => ValueListenableBuilder<int>(
                  valueListenable: unread,
                  builder: (_, value, _) => SocoBottomNavigationBar(
                    compact: compact,
                    selected: selected,
                    unreadTotal: value,
                    onSelected: (tab) => setState(() => selected = tab),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await show('en');
      await tester.pumpAndSettle();
      final chat = find.byKey(const ValueKey('nav-chat'));
      final feed = find.byKey(const ValueKey('nav-feed'));
      SemanticsData data(Finder finder) =>
          tester.getSemantics(finder).getSemanticsData();

      expect(find.text('99+'), findsOneWidget);
      expect(data(chat).value, '120 unread messages');
      expect(data(chat).label, 'Messages');
      expect(find.bySemanticsLabel(RegExp(r'99\+')), findsNothing);
      expect(data(chat).hasAction(SemanticsAction.tap), isTrue);
      expect(data(feed).value, isEmpty);

      final node = tester.getSemantics(chat);
      node.owner!.performAction(node.id, SemanticsAction.tap);
      await tester.pumpAndSettle();
      expect(selected, SocoTab.chat);

      unread.value = 1;
      await tester.pumpAndSettle();
      expect(data(chat).value, '1 unread message');
      expect(find.text('1'), findsOneWidget);

      unread.value = 0;
      await tester.pumpAndSettle();
      expect(data(chat).value, isEmpty);
      expect(data(chat).label, 'Messages');
      expect(find.text('0'), findsNothing);

      unread.value = 120;
      for (final (locale, value) in [
        ('vi', '120 tin nhắn chưa đọc'),
        ('zh', '120 条未读消息'),
        ('ja', '未読メッセージ120件'),
        ('ko', '읽지 않은 메시지 120개'),
      ]) {
        await show(locale);
        await tester.pumpAndSettle();
        expect(data(chat).value, value);
        expect(selected, SocoTab.chat);
      }
    });
  }

  for (final scenario in [
    (const Size(390, 844), Brightness.light, false, 358.0),
    (const Size(320, 568), Brightness.dark, true, 320.0),
    (const Size(390, 844), Brightness.dark, false, 358.0),
  ]) {
    final (size, brightness, highContrast, width) = scenario;
    testWidgets(
      'FigCraft dock icons and targets on ${size.width}, ${brightness.name}, contrast=$highContrast',
      (tester) async {
        tester.view.physicalSize = size;
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        var selected = SocoTab.chat;
        await tester.pumpWidget(
          MaterialApp(
            theme: ThemeData(brightness: brightness),
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(
                disableAnimations: highContrast,
                highContrast: highContrast,
                textScaler: TextScaler.linear(highContrast ? 1.6 : 1),
              ),
              child: child!,
            ),
            home: Scaffold(
              bottomNavigationBar: StatefulBuilder(
                builder: (_, setState) => SocoBottomNavigationBar(
                  compact: true,
                  selected: selected,
                  unreadTotal: 120,
                  onSelected: (tab) => setState(() => selected = tab),
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        expect(tester.getSize(find.byKey(_capsule)), Size(width, 64));
        final capsule = tester.widget<DecoratedBox>(find.byKey(_capsule));
        final decoration = capsule.decoration as BoxDecoration;
        expect(
          decoration.color,
          brightness == Brightness.dark
              ? highContrast
                    ? const Color(0xff0f172a)
                    : SocoDarkColors.navSurface
              : const Color(0xccffffff),
        );
        expect(
          find.byType(BackdropFilter),
          highContrast ? findsNothing : findsOne,
        );
        expect(find.text('99+'), findsOneWidget);
        expect(
          find.byKey(const ValueKey('nav-profile-avatar')),
          findsOneWidget,
        );

        for (final name in ['chat', 'discover', 'travel', 'feed', 'profile']) {
          final tab = find.byKey(ValueKey('nav-$name'));
          expect(
            find.descendant(of: tab, matching: find.byType(Text)),
            // One caption per tab, plus the unread badge on chat.
            name == 'chat'
                ? findsNWidgets(2)
                : name == 'profile'
                ? anything
                : findsOneWidget,
          );
          // The caption stays inside the 64px capsule, even at 160% text.
          final caption = find.descendant(
            of: tab,
            matching: find.byWidgetPredicate(
              (w) =>
                  w is Text &&
                  (w.key as ValueKey<String>?)?.value.startsWith(
                        'nav-label-',
                      ) ==
                      true,
            ),
          );
          expect(caption, findsOneWidget, reason: name);
          final box = tester.getRect(find.byKey(_capsule));
          expect(tester.getRect(caption).bottom, lessThanOrEqualTo(box.bottom));
          expect(tester.getSize(tab).height, greaterThanOrEqualTo(44));
          expect(tester.getSize(tab).width, greaterThanOrEqualTo(44));
        }

        // IA-001: Khám phá is the third tab; the market lives inside it.
        expect(find.byKey(const ValueKey('nav-market')), findsNothing);
        final discover = find.byKey(const ValueKey('nav-discover'));
        await tester.tap(discover);
        await tester.pump();
        if (!highContrast) await tester.pumpAndSettle();
        expect(selected, SocoTab.discover);
        expect(tester.getSize(find.byKey(_indicator)).height, 54);
        final indicator = tester.widget<DecoratedBox>(find.byKey(_indicator));
        final gradient =
            (indicator.decoration as BoxDecoration).gradient as LinearGradient;
        if (brightness == Brightness.dark) {
          for (final color in gradient.colors) {
            expect(
              Colors.white.computeLuminance() + .05,
              greaterThanOrEqualTo(4.5 * (color.computeLuminance() + .05)),
            );
          }
        } else {
          expect(gradient.colors, [
            const Color(0xff2563eb),
            const Color(0xff4267fd),
            const Color(0xff6366f1),
          ]);
        }
        expect(
          tester.getCenter(find.byKey(_indicator)).dx,
          closeTo(tester.getCenter(discover).dx, 0.5),
        );
        expect(tester.takeException(), isNull);
      },
    );
  }
}

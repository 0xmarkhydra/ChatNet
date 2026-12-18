import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/presentation/mobile_shell_state.dart';
import 'package:soco/presentation/soco_bottom_navigation.dart';

const _capsule = ValueKey('nav-capsule');
const _indicator = ValueKey('nav-selection-indicator');

void main() {
  for (final scenario in [
    (const Size(390, 844), Brightness.light, false, 358.0),
    (const Size(320, 568), Brightness.dark, true, 320.0),
  ]) {
    final (size, brightness, highContrast, width) = scenario;
    testWidgets('FigCraft dock labels and targets on ${size.width}', (
      tester,
    ) async {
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
        highContrast ? const Color(0xff0f172a) : const Color(0xccffffff),
      );
      expect(
        find.byType(BackdropFilter),
        highContrast ? findsNothing : findsOne,
      );
      expect(find.text('99+'), findsOneWidget);
      expect(find.byKey(const ValueKey('nav-profile-avatar')), findsOneWidget);

      for (final name in ['chat', 'contacts', 'feed', 'market', 'profile']) {
        final tab = find.byKey(ValueKey('nav-$name'));
        expect(
          find.descendant(of: tab, matching: find.byType(Text)),
          findsWidgets,
        );
        expect(tester.getSize(tab).height, greaterThanOrEqualTo(44));
        expect(tester.getSize(tab).width, greaterThanOrEqualTo(44));
      }

      final market = find.byKey(const ValueKey('nav-market'));
      await tester.tap(market);
      await tester.pump();
      if (!highContrast) await tester.pumpAndSettle();
      expect(selected, SocoTab.market);
      expect(tester.getSize(find.byKey(_indicator)).height, 54);
      expect(
        tester.getCenter(find.byKey(_indicator)).dx,
        closeTo(tester.getCenter(market).dx, 0.5),
      );
      expect(tester.takeException(), isNull);
    });
  }
}

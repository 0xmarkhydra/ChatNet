import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/soco_scroll_dock.dart';

void main() {
  testWidgets(
    'Pen hide collapses before sliding; show slides before detaching',
    (tester) async {
      // flutter_test_config turns platform "reduce motion" on for every test,
      // which also makes AnimationController run at 5% of its duration. This
      // test measures the real timings, so turn it back off here; the
      // MediaQuery below still drives the widget's own reduced-motion path.
      tester.platformDispatcher.accessibilityFeaturesTestValue =
          const FakeAccessibilityFeatures();
      addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
      var detach = 0.0;
      Widget frame(bool hidden, {bool reduced = false}) => MaterialApp(
        home: MediaQuery(
          data: MediaQueryData(disableAnimations: reduced),
          child: SocoScrollDock(
            hidden: hidden,
            travel: 84,
            builder: (_, progress) {
              detach = progress;
              return const SizedBox(width: 358, height: 74);
            },
          ),
        ),
      );
      double y() => tester
          .widget<Transform>(find.byKey(const ValueKey('scroll-dock-position')))
          .transform
          .getTranslation()
          .y;
      await tester.pumpWidget(frame(false));
      expect(detach, 1);
      expect(y(), 0);
      await tester.pumpWidget(frame(true));
      await tester.pump(const Duration(milliseconds: 80));
      expect(detach, inExclusiveRange(0, 1));
      expect(y(), 0);
      await tester.pump(const Duration(milliseconds: 80));
      await tester.pump();
      expect(detach, 0);
      await tester.pump(const Duration(milliseconds: 180));
      await tester.pumpAndSettle();
      expect(y(), 84);
      await tester.pumpWidget(frame(false));
      await tester.pump(const Duration(milliseconds: 100));
      expect(detach, 0);
      expect(y(), inExclusiveRange(0, 84));
      await tester.pump(const Duration(milliseconds: 100));
      await tester.pump();
      expect(y(), 0);
      expect(detach, 0);
      await tester.pumpAndSettle();
      expect(detach, 1);
      await tester.pumpWidget(frame(true, reduced: true));
      await tester.pump();
      expect(y(), 84);
      expect(detach, 0);
    },
  );
}

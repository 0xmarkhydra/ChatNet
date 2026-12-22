import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/core/widgets/soco_scroll_dock.dart';

void main() {
  testWidgets(
    'Pen hide collapses before sliding; show slides before detaching',
    (tester) async {
      final platform = tester.binding.platformDispatcher;
      // AnimationController reads the platform flag, not a local MediaQuery.
      platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: false,
      );
      addTearDown(platform.clearAccessibilityFeaturesTestValue);

      var detach = 0.0;
      Widget frame(bool hidden) => MaterialApp(
        home: SocoScrollDock(
          hidden: hidden,
          travel: 84,
          builder: (_, progress) {
            detach = progress;
            return const SizedBox(width: 358, height: 74);
          },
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
      // The next ticker begins on its own frame after the slide completes.
      // Sample frames through the detach phase without assuming its first tick.
      for (var step = 0; step < 8 && detach == 0; step++) {
        await tester.pump(const Duration(milliseconds: 32));
        expect(y(), 0);
      }
      expect(detach, inExclusiveRange(0, 1));
      await tester.pumpAndSettle();
      expect(detach, 1);

      platform.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(
        disableAnimations: true,
      );
      await tester.pumpWidget(frame(true));
      await tester.pump();
      expect(y(), 84);
      expect(detach, 0);
      await tester.pumpWidget(frame(false));
      await tester.pump();
      expect(y(), 0);
      expect(detach, 1);
    },
  );
}

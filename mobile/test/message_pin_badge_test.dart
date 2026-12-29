import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/message_pin_badge.dart';

void main() {
  testWidgets('new pin settles and historical pin is static', (tester) async {
    final key = GlobalKey();
    // flutter_test_config turns on reduced motion for every test; this test
    // checks the animation itself, so switch it back off here.
    tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: false);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    Widget app(DateTime? start) => MaterialApp(
      home: Center(
        child: MessagePinBadge(key: key, animationStartedAt: start),
      ),
    );
    // A future timestamp clamps the initial progress to zero, even if the
    // first frame stalls. Advance the animation with the test clock.
    await tester.pumpWidget(app(DateTime.utc(9999)));
    final opacity = find.descendant(
      of: find.byKey(key),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacity).opacity, 0);
    await tester.pump(const Duration(milliseconds: 20));
    expect(tester.widget<Opacity>(opacity).opacity, inExclusiveRange(0, 1));
    await tester.pump(MessagePinBadge.duration);
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.pumpWidget(app(DateTime.utc(2000)));
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.pumpWidget(app(null));
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    expect(tester.takeException(), isNull);
  });
}

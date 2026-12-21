import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/message_pin_badge.dart';

void main() {
  testWidgets('new pin settles and historical pin is static', (tester) async {
    final key = GlobalKey();
    // flutter_test_config turns on reduced motion for every test; this test
    // checks the animation itself, so switch it back off here.
    Widget app(DateTime? start) => MaterialApp(
      home: Builder(
        builder: (context) => MediaQuery(
          data: MediaQuery.of(context).copyWith(disableAnimations: false),
          child: Center(
            child: MessagePinBadge(key: key, animationStartedAt: start),
          ),
        ),
      ),
    );
    // The badge measures elapsed time with the real clock, and opacity is
    // already 1 after ~50ms; start slightly ahead so a slow first frame
    // can't skip the fade-in.
    await tester.pumpWidget(
      app(DateTime.now().add(const Duration(seconds: 1))),
    );
    final opacity = find.descendant(
      of: find.byKey(key),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacity).opacity, lessThan(1));
    await tester.pump(MessagePinBadge.duration);
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.pumpWidget(
      app(DateTime.now().subtract(const Duration(seconds: 2))),
    );
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.pumpWidget(app(null));
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    expect(tester.takeException(), isNull);
  });
}

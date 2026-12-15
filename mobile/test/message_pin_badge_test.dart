import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/message_pin_badge.dart';

void main() {
  testWidgets('new pin settles and historical pin is static', (tester) async {
    final key = GlobalKey();
    Widget app(DateTime? Function() start) => MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(disableAnimations: false),
        child: child!,
      ),
      home: Center(
        child: Builder(
          builder: (_) =>
              MessagePinBadge(key: key, animationStartedAt: start()),
        ),
      ),
    );
    await tester.pumpWidget(app(DateTime.now));
    final opacity = find.descendant(
      of: find.byKey(key),
      matching: find.byType(Opacity),
    );
    expect(tester.widget<Opacity>(opacity).opacity, lessThan(1));
    await tester.pump(MessagePinBadge.duration);
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.pumpWidget(
      app(() => DateTime.now().subtract(const Duration(seconds: 2))),
    );
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    await tester.pumpWidget(app(() => null));
    expect(tester.widget<Opacity>(opacity).opacity, 1);
    expect(tester.takeException(), isNull);
  });
}

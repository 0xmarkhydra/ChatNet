import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/message_pin_badge.dart';

void main() {
  testWidgets('new pin settles and historical pin is static', (tester) async {
    final key = GlobalKey();
    Widget app(DateTime? Function() start, {bool reduceMotion = false}) =>
        MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(disableAnimations: reduceMotion),
            child: child!,
          ),
          home: Center(
            child: Builder(
              builder: (_) =>
                  MessagePinBadge(key: key, animationStartedAt: start()),
            ),
          ),
        );
    double verticalOffset() {
      final translation = find
          .descendant(of: find.byKey(key), matching: find.byType(Transform))
          .first;
      return tester.widget<Transform>(translation).transform.getTranslation().y;
    }

    await tester.pumpWidget(app(DateTime.now));
    expect(verticalOffset(), lessThan(-0.01));
    await tester.pump(MessagePinBadge.duration);
    expect(verticalOffset(), closeTo(0, .001));
    await tester.pumpWidget(
      app(() => DateTime.now().subtract(const Duration(seconds: 2))),
    );
    expect(verticalOffset(), closeTo(0, .001));
    await tester.pumpWidget(app(() => null));
    expect(verticalOffset(), closeTo(0, .001));
    await tester.pumpWidget(app(DateTime.now, reduceMotion: true));
    expect(verticalOffset(), closeTo(0, .001));
    expect(tester.takeException(), isNull);
  });
}

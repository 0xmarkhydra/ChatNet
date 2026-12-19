import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/feed/presentation/widgets/story_card_stack.dart';

void main() {
  for (final reduced in [false, true]) {
    testWidgets(
      'drag keeps the current card mounted (reduced motion: $reduced)',
      (tester) async {
        final offset = ValueNotifier<double>(0);
        var builds = 0;
        await tester.pumpWidget(
          MaterialApp(
            builder: (context, child) => MediaQuery(
              data: MediaQuery.of(context).copyWith(disableAnimations: reduced),
              child: child!,
            ),
            home: Center(
              child: SizedBox(
                width: 300,
                height: 500,
                child: StoryCardStack(
                  motion: offset,
                  horizontalOffset: () => offset.value,
                  verticalOffset: () => 0,
                  previous: 0,
                  next: 2,
                  target: null,
                  previews: const {
                    0: ColoredBox(key: ValueKey('previous'), color: Colors.red),
                    2: ColoredBox(key: ValueKey('next'), color: Colors.blue),
                  },
                  child: Builder(
                    builder: (_) {
                      builds++;
                      return const ColoredBox(
                        key: ValueKey('current'),
                        color: Colors.green,
                      );
                    },
                  ),
                ),
              ),
            ),
          ),
        );
        expect(builds, 1);
        final original = tester.getRect(find.byKey(const ValueKey('current')));
        offset.value = -150;
        await tester.pump();
        expect(find.byKey(const ValueKey('next')), findsOneWidget);
        expect(find.byKey(const ValueKey('previous')), findsNothing);
        expect(
          tester.getRect(find.byKey(const ValueKey('current'))).width,
          closeTo(reduced ? 300 : 282, .01),
        );
        if (reduced) {
          expect(
            tester.getTopLeft(find.byKey(const ValueKey('current'))).dx,
            closeTo(original.left - 150, .01),
          );
        }
        offset.value = 150;
        await tester.pump();
        expect(find.byKey(const ValueKey('previous')), findsOneWidget);
        expect(find.byKey(const ValueKey('next')), findsNothing);
        offset.value = 0;
        await tester.pump();
        expect(tester.getRect(find.byKey(const ValueKey('current'))), original);
        expect(builds, 1);
        await tester.pumpWidget(const SizedBox.shrink());
        offset.dispose();
      },
    );
  }
}

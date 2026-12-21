import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/feed/presentation/widgets/story_card_stack.dart';

void main() {
  testWidgets(
    'drag displays adjacent card without rebuilding current content',
    (tester) async {
      final offset = ValueNotifier<double>(0);
      var builds = 0;
      await tester.pumpWidget(
        MaterialApp(
          // Reduced motion (on for all tests) skips the card scale this
          // test checks, so turn it off here.
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(disableAnimations: false),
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
        closeTo(282, .01),
      );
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

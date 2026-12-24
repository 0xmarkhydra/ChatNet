import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/widgets/reaction_burst.dart';
import 'package:soco/features/chat/presentation/widgets/swipe_to_reply.dart';
import 'package:soco/features/chat/presentation/widgets/viewport_gradient_bubble.dart';
import 'package:soco/theme.dart';

final _sparks = find.byKey(const ValueKey('reaction-burst-sparks'));

double _contrastOnWhite(Color color) => 1.05 / (color.computeLuminance() + .05);

List<Object?> _recordHaptics(WidgetTester tester) {
  final haptics = <Object?>[];
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
    SystemChannels.platform,
    (call) async {
      if (call.method == 'HapticFeedback.vibrate') haptics.add(call.arguments);
      return null;
    },
  );
  addTearDown(
    () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      null,
    ),
  );
  return haptics;
}

/// flutter_test_config turns motion off for every test; these need it on.
void _motionOn(WidgetTester tester) {
  tester.platformDispatcher.accessibilityFeaturesTestValue =
      const FakeAccessibilityFeatures();
  addTearDown(
    () => tester.platformDispatcher.accessibilityFeaturesTestValue =
        const FakeAccessibilityFeatures(disableAnimations: true),
  );
}

Widget _app(Widget child) => MaterialApp(
  theme: buildSocoTheme(),
  home: Scaffold(body: child),
);

void main() {
  group('screen-wide bubble gradient', () {
    test('keeps white text readable in both themes', () {
      for (final base in [SovoColors.light.primary, SovoColors.dark.primary]) {
        final colors = ViewportGradientBubble.colorsFor(base);
        expect(colors.last, base);
        expect(colors.first, isNot(base));
        for (final color in colors) {
          expect(
            _contrastOnWhite(color),
            greaterThanOrEqualTo(_contrastOnWhite(base) - .01),
          );
        }
      }
    });

    testWidgets('each bubble shows its own slice and moves with scroll', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        _app(
          ListView(
            children: [
              for (var i = 0; i < 12; i++)
                Padding(
                  padding: const EdgeInsets.all(8),
                  child: ViewportGradientBubble(
                    key: ValueKey('bubble-$i'),
                    base: SovoColors.light.primary,
                    borderRadius: BorderRadius.circular(18),
                    child: const SizedBox(height: 60),
                  ),
                ),
            ],
          ),
        ),
      );
      RenderViewportGradientBubble box(int i) =>
          tester.renderObject<RenderViewportGradientBubble>(
            find.byKey(ValueKey('bubble-$i')),
          );
      final first = box(0).gradientRect();
      final second = box(1).gradientRect();
      // One gradient for the screen, seen through two windows.
      expect(first.height, 844);
      expect(first.top - second.top, closeTo(76, .01));
      expect(box(0).localToGlobal(Offset(0, first.top)).dy, closeTo(0, .01));

      // The painted bubble takes taps even where its child does not.
      final inside = box(0).localToGlobal(const Offset(20, 30));
      expect(
        tester.hitTestOnBinding(inside).path.map((entry) => entry.target),
        contains(box(0)),
      );
      final corner = box(0).localToGlobal(const Offset(1, 1));
      expect(
        tester.hitTestOnBinding(corner).path.map((entry) => entry.target),
        isNot(contains(box(0))),
      );

      await tester.drag(find.byType(ListView), const Offset(0, -40));
      await tester.pump();
      expect(box(1).gradientRect().top, closeTo(second.top + 40, .5));
      expect(box(1).debugNeedsPaint, isFalse);
    });
  });

  group('swipe to reply', () {
    testWidgets('ticks when the drag crosses the reply point', (tester) async {
      final haptics = _recordHaptics(tester);
      var replies = 0;
      await tester.pumpWidget(
        _app(
          Center(
            child: SwipeToReply(
              label: 'Trả lời',
              onReply: () => replies++,
              child: const SizedBox(width: 300, height: 60),
            ),
          ),
        ),
      );
      final gesture = await tester.startGesture(
        tester.getCenter(find.byType(SwipeToReply)),
        kind: PointerDeviceKind.touch,
      );
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      expect(haptics, isEmpty);
      await gesture.moveBy(const Offset(40, 0));
      await tester.pump();
      expect(haptics, ['HapticFeedbackType.mediumImpact']);
      final icon = tester.widget<AnimatedScale>(
        find.byKey(const ValueKey('swipe-reply-icon')),
      );
      expect(icon.scale, greaterThan(1));

      await gesture.moveBy(const Offset(-30, 0));
      await tester.pump();
      expect(haptics.last, 'HapticFeedbackType.selectionClick');
      await gesture.moveBy(const Offset(30, 0));
      await tester.pump();
      await gesture.up();
      await tester.pumpAndSettle();
      expect(haptics.where((h) => h == 'HapticFeedbackType.mediumImpact'), [
        'HapticFeedbackType.mediumImpact',
        'HapticFeedbackType.mediumImpact',
      ]);
      expect(replies, 1);
    });
  });

  group('reaction burst', () {
    Widget burst(DateTime? start) => _app(
      Center(
        child: ReactionBurst(
          startedAt: start,
          color: SovoColors.light.like,
          child: const Text('❤️'),
        ),
      ),
    );

    testWidgets('a new reaction pops once, then rests', (tester) async {
      _motionOn(tester);
      await tester.pumpWidget(burst(DateTime.now()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_sparks, findsOneWidget);
      await tester.pump(ReactionBurst.duration);
      expect(_sparks, findsNothing);
      expect(find.text('❤️'), findsOneWidget);
    });

    testWidgets('an old reaction or reduce motion stays still', (tester) async {
      await tester.pumpWidget(burst(DateTime.now()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_sparks, findsNothing, reason: 'reduce motion');

      _motionOn(tester);
      await tester.pumpWidget(burst(null));
      await tester.pump(const Duration(milliseconds: 100));
      expect(_sparks, findsNothing);
      await tester.pumpWidget(
        burst(DateTime.now().subtract(const Duration(seconds: 2))),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(_sparks, findsNothing);
    });
  });

  testWidgets('in a chat, outgoing bubbles get the gradient and a double '
      'tap heart bursts with a tap', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final haptics = _recordHaptics(tester);
    final api = DemoApi();
    api.stories.clear();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sovo Design Team').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thảo luận chung'));
    await tester.pumpAndSettle();
    // Message 12 is the only one Minh Anh sent here.
    final bubble = find.byKey(const ValueKey('chat-bubble-width-12'));
    expect(
      find.descendant(
        of: bubble,
        matching: find.byKey(const ValueKey('chat-bubble-gradient')),
      ),
      findsOneWidget,
    );
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-bubble-width-11')),
        matching: find.byKey(const ValueKey('chat-bubble-gradient')),
      ),
      findsNothing,
    );

    final text = find.textContaining('Sẵn sàng!');
    _motionOn(tester);
    // Let the list finish settling at the bottom, so both taps land on the
    // same spot and count as a double tap.
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(text);
    await tester.pump(const Duration(milliseconds: 60));
    await tester.tap(text);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(haptics, contains('HapticFeedbackType.lightImpact'));
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('chat-reaction-badge-12')),
        matching: _sparks,
      ),
      findsOneWidget,
    );
    await tester.pump(ReactionBurst.duration);
    expect(_sparks, findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });
}

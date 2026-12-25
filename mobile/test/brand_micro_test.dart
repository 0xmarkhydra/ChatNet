import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shadcn_ui/shadcn_ui.dart';
import 'package:soco/api.dart';
import 'package:soco/core/theme/soco_shad_theme.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/core/widgets/sovo_burst.dart';
import 'package:soco/core/widgets/sovo_refresh.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_screen.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';
import 'package:soco/widgets.dart';

final _plane = find.byKey(const ValueKey('sovo-refresh-plane'));
final _floating = find.byKey(const ValueKey('sovo-empty-floating'));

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

Widget _list(Future<void> Function() onRefresh) => _app(
  SovoRefresh(
    onRefresh: onRefresh,
    child: ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [
        for (var i = 0; i < 20; i++)
          SizedBox(height: 60, child: Text('Hàng $i')),
      ],
    ),
  ),
);

Offset _planeOffset(WidgetTester tester) =>
    tester.getCenter(find.byKey(const ValueKey('sovo-refresh-aircraft')));

double _planeScale(WidgetTester tester) => tester
    .widget<Transform>(
      find
          .ancestor(
            of: find.byKey(const ValueKey('sovo-refresh-aircraft')),
            matching: find.byType(Transform),
          )
          .first,
    )
    .transform
    .entry(0, 0);

void main() {
  group('pull to refresh', () {
    testWidgets('a globe pops up, a plane circles it, then both '
        'leave', (tester) async {
      _motionOn(tester);
      final done = Completer<void>();
      var calls = 0;
      await tester.pumpWidget(
        _list(() {
          calls++;
          return done.future;
        }),
      );
      expect(_plane, findsNothing);

      final gesture = await tester.startGesture(const Offset(200, 150));
      await gesture.moveBy(const Offset(0, 40));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 100));
      expect(_plane, findsOneWidget, reason: 'pulling shows the globe');
      expect(_planeScale(tester), 0, reason: 'the plane is still inside');
      await gesture.moveBy(const Offset(0, 200));
      await tester.pump();
      await gesture.up();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(calls, 1);
      expect(_plane, findsOneWidget);
      final a = _planeOffset(tester);
      await tester.pump(SovoRefresh.flight ~/ 4);
      final b = _planeOffset(tester);
      expect(b, isNot(a), reason: 'the plane is flying');
      expect(_planeScale(tester), greaterThan(.5));

      done.complete();
      await tester.pump();
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 200));
      expect(_planeScale(tester), lessThan(.5), reason: 'the plane shrinks');
      await tester.pumpAndSettle();
      expect(_plane, findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('with reduce motion the plane stays still', (tester) async {
      final done = Completer<void>();
      await tester.pumpWidget(_list(() => done.future));
      await tester.fling(find.text('Hàng 0'), const Offset(0, 400), 1000);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 300));
      expect(_plane, findsOneWidget);
      final a = _planeOffset(tester);
      await tester.pump(SovoRefresh.flight ~/ 4);
      expect(_planeOffset(tester), a);
      done.complete();
      await tester.pumpAndSettle();
      expect(_plane, findsNothing);
    });
  });

  group('heart burst', () {
    Widget burst(DateTime? start) => _app(
      Center(
        child: SovoBurst(
          startedAt: start,
          color: SovoColors.light.like,
          sparksKey: const ValueKey('sparks'),
          child: const SizedBox.square(dimension: 24),
        ),
      ),
    );

    testWidgets('a fresh heart pops once', (tester) async {
      _motionOn(tester);
      await tester.pumpWidget(burst(DateTime.now()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('sparks')), findsOneWidget);
      await tester.pump(SovoBurst.duration);
      expect(find.byKey(const ValueKey('sparks')), findsNothing);
    });

    testWidgets('reduce motion and old hearts stay still', (tester) async {
      await tester.pumpWidget(burst(DateTime.now()));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('sparks')), findsNothing);
      _motionOn(tester);
      await tester.pumpWidget(
        burst(DateTime.now().subtract(const Duration(seconds: 3))),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const ValueKey('sparks')), findsNothing);
    });
  });

  group('empty state', () {
    Widget empty() => _app(
      const EmptyState(
        icon: LucideIcons.inbox,
        title: 'Chưa có gì',
        description: 'Kéo xuống để làm mới.',
      ),
    );

    Offset badge(WidgetTester tester) => tester.getCenter(
      find.descendant(of: _floating, matching: find.byType(Icon)),
    );

    testWidgets('the badge breathes gently', (tester) async {
      _motionOn(tester);
      await tester.pumpWidget(empty());
      final start = badge(tester);
      await tester.pump(const Duration(milliseconds: 1400));
      final mid = badge(tester);
      expect(mid.dy, lessThan(start.dy));
      expect(start.dy - mid.dy, lessThanOrEqualTo(4.01));
      // Swap the screen out, so the endless breath stops with it.
      await tester.pumpWidget(const SizedBox.shrink());
    });

    testWidgets('with reduce motion it is still and settles', (tester) async {
      await tester.pumpWidget(empty());
      final start = badge(tester);
      await tester.pump(const Duration(milliseconds: 1400));
      expect(badge(tester), start);
      // Nothing keeps animating, so tests can settle.
      await tester.pumpAndSettle();
      expect(find.text('Chưa có gì'), findsOneWidget);
    });
  });

  testWidgets('a heart turned on in the feed pops and taps', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final haptics = <Object?>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
      SystemChannels.platform,
      (call) async {
        if (call.method == 'HapticFeedback.vibrate') {
          haptics.add(call.arguments);
        }
        return null;
      },
    );
    addTearDown(
      () => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        null,
      ),
    );
    final api = DemoApi();
    final post = {
      ...api.posts.first,
      'id': 1,
      'liked': false,
      'myReaction': null,
      'likes': 2,
      'attachments': <Json>[],
      'reactions': <Json>[],
    };
    api.posts
      ..clear()
      ..add(post);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          theme: buildSocoTheme(),
          builder: (_, child) => ShadTheme(
            data: socoShadTheme,
            child: ShadAppBuilder(child: child),
          ),
          home: Scaffold(
            body: FeedScreen(api: api, query: ''),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final like = find.byKey(const ValueKey('feed-post-like-1'));
    await tester.ensureVisible(like);
    await tester.pumpAndSettle();
    _motionOn(tester);
    await tester.pump();

    await tester.tap(like);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(haptics, ['HapticFeedbackType.lightImpact']);
    expect(find.byKey(const ValueKey('feed-like-burst-1')), findsOneWidget);
    await tester.pump(SovoBurst.duration);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('feed-like-burst-1')), findsNothing);

    // Taking the heart back is quiet.
    await tester.tap(like);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.byKey(const ValueKey('feed-like-burst-1')), findsNothing);
    expect(haptics, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
  });
}

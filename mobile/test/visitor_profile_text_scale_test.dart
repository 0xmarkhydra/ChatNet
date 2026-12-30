import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_visitor_profile.dart';
import 'package:soco/theme.dart';

void main() {
  for (final scale in [1.0, 1.3, 2.0]) {
    testWidgets('visitor header fits its text at $scale', (tester) async {
      tester.view.physicalSize = const Size(360, 780);
      tester.view.devicePixelRatio = 1;
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.view.reset);
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await tester.pumpWidget(
        MaterialApp(
          theme: buildSocoTheme(),
          home: FeedVisitorProfile(
            api: DemoApi(),
            username: 'linh.nguyen',
            onOpenConversation: (_) {},
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('visitor-tab-posts')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  }
}

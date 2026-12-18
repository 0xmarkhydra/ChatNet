import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_story_viewer.dart';

Future<void> _showStory(WidgetTester tester, Size size, double scale) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final api = DemoApi();
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
        child: child!,
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => FeedStoryViewer(
                api: api,
                stories: const [
                  {
                    'id': 701,
                    'author': 'somebody-else',
                    'authorDisplayName': 'Story author',
                    'text': 'Synthetic story',
                  },
                ],
                initialIndex: 0,
                onSeen: (_) {},
                onDelete: (_) {},
                onProfile: (_) {},
              ),
            ),
            child: const Text('Open story'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open story'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 300));
  await tester.tap(find.byKey(const ValueKey('story-pause')));
  await tester.pump();
}

void main() {
  testWidgets('FD-08 preserves content, dismiss, and reply availability', (
    tester,
  ) async {
    await _showStory(tester, const Size(390, 844), 1);
    expect(find.text('Synthetic story'), findsOneWidget);
    expect(find.byKey(const ValueKey('story-reply-pill')), findsOneWidget);
    expect(find.byKey(const ValueKey('story-active-progress')), findsOneWidget);
    final send = find.byKey(const ValueKey('story-reply-send'));
    expect(tester.widget<IconButton>(send).onPressed, isNull);
    expect(tester.getSize(send).height, greaterThanOrEqualTo(44));

    await tester.enterText(find.byType(TextField), 'Local draft only');
    await tester.pump();
    expect(tester.widget<IconButton>(send).onPressed, isNotNull);
    expect(find.text('Local draft only'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('feed-story-viewer-close')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(FeedStoryViewer), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('compact FD-08 leaves six reaction targets and the reply field', (
    tester,
  ) async {
    await _showStory(tester, const Size(320, 568), 1.5);
    final reactions = find.byWidgetPredicate(
      (widget) =>
          widget.key is ValueKey<String> &&
          (widget.key! as ValueKey<String>).value.startsWith('story-reaction-'),
    );
    expect(reactions, findsNWidgets(6));
    expect(tester.getSize(reactions.first).width, greaterThanOrEqualTo(44));
    expect(find.byType(TextField), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}

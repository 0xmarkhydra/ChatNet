import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_story_viewer.dart';
import 'package:soco/localization.dart';

Future<void> _showStory(
  WidgetTester tester,
  String locale, {
  int initial = 0,
}) async {
  tester.view.physicalSize = const Size(320, 568);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final api = DemoApi();
  final data = <Json>[
    for (var i = 0; i < 3; i++)
      {
        'id': 800 + i,
        'author': i == 2 ? 'different-author' : 'same-author',
        'authorDisplayName': i == 2 ? 'Another author' : 'Story author',
        'text': 'Story page ${i + 1}',
      },
  ];
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(
          context,
        ).copyWith(textScaler: TextScaler.linear(1.5), disableAnimations: true),
        child: UiTranslations(
          locale: locale,
          messages: const {},
          child: child!,
        ),
      ),
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            onPressed: () => showDialog<void>(
              context: context,
              builder: (_) => FeedStoryViewer(
                api: api,
                stories: data,
                initialIndex: initial,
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

Future<void> _activate(WidgetTester tester, Finder target) async {
  expect(target, findsOneWidget);
  final node = tester.getSemantics(target);
  expect(node.getSemanticsData().hasAction(SemanticsAction.tap), isTrue);
  node.owner!.performAction(node.id, SemanticsAction.tap);
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 350));
}

void main() {
  testWidgets('screen-reader story zones match pointer actions at both ends', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await _showStory(tester, 'vi');
      final next = find.bySemanticsLabel('Tin tiếp theo');
      final previous = find.bySemanticsLabel('Tin trước');
      final finish = find.bySemanticsLabel('Kết thúc xem tin');
      expect(find.text('Story page 1'), findsOneWidget);
      expect(previous, findsNothing);
      expect(finish, findsNothing);
      await _activate(tester, next);
      expect(find.text('Story page 2'), findsOneWidget);
      await _activate(tester, previous);
      expect(find.text('Story page 1'), findsOneWidget);
      final zone = tester.getRect(
        find.byKey(const ValueKey('story-gesture-surface')),
      );
      await tester.tapAt(Offset(zone.left + zone.width * .8, zone.center.dy));
      await tester.pump();
      expect(find.text('Story page 2'), findsOneWidget);
      await _activate(tester, next);
      expect(find.text('Story page 3'), findsOneWidget);
      expect(next, findsNothing);
      expect(previous, findsOneWidget);
      await _activate(tester, finish);
      expect(find.byType(FeedStoryViewer), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });

  testWidgets('last story exposes a localized finish action in English', (
    tester,
  ) async {
    final semantics = tester.ensureSemantics();
    try {
      await _showStory(tester, 'en', initial: 2);
      expect(find.bySemanticsLabel('Previous story'), findsOneWidget);
      expect(find.bySemanticsLabel('Next story'), findsNothing);
      await _activate(tester, find.bySemanticsLabel('Finish watching stories'));
      expect(find.byType(FeedStoryViewer), findsNothing);
      expect(tester.takeException(), isNull);
    } finally {
      semantics.dispose();
    }
  });
}

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/feed_story_viewer.dart';
import 'package:soco/localization.dart';

class _StoryReactionApi extends DemoApi {
  final reactions = <({String method, String path, String? emoji})>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path == '/api/stories/701/like') {
      if (method != 'GET') {
        reactions.add((
          method: method,
          path: path,
          emoji: body?['emoji'] as String?,
        ));
      }
      return <String, dynamic>{};
    }
    return super.request(method, path, body);
  }
}

Future<void> _showStory(
  WidgetTester tester,
  Size size,
  double scale, {
  DemoApi? fixture,
  DateTime Function() replyNow = DateTime.now,
  String locale = 'vi',
  List<Json> stories = const [
    {
      'id': 701,
      'author': 'somebody-else',
      'authorDisplayName': 'Story author',
      'text': 'Synthetic story',
    },
  ],
}) async {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = size;
  addTearDown(tester.view.reset);
  final api = fixture ?? DemoApi();
  await tester.pumpWidget(
    MaterialApp(
      builder: (context, child) => MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(scale),
          disableAnimations: true,
        ),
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
                stories: stories,
                replyNow: replyNow,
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
  for (final (locale, labels) in [
    ('vi', ['Thích', 'Yêu thích', 'Haha', 'Bất ngờ', 'Buồn', 'Phẫn nộ']),
    ('en', ['Like', 'Love', 'Haha', 'Wow', 'Sad', 'Angry']),
  ]) {
    testWidgets(
      'Story reaction labels and selected state stay accurate in $locale',
      (tester) async {
        final semantics = tester.ensureSemantics();
        try {
          final api = _StoryReactionApi();
          await _showStory(
            tester,
            const Size(320, 568),
            1.5,
            fixture: api,
            locale: locale,
          );
          const emojis = ['👍', '❤️', '😂', '😮', '😢', '😡'];
          Finder reaction(String emoji) =>
              find.byKey(ValueKey('story-reaction-$emoji'));
          for (var index = 0; index < emojis.length; index++) {
            final button = reaction(emojis[index]);
            final data = tester.getSemantics(button).getSemanticsData();
            expect(data.label, labels[index]);
            expect(data.hasAction(SemanticsAction.tap), isTrue);
            expect(tester.getSize(button).width, greaterThanOrEqualTo(44));
            expect(tester.getSize(button).height, greaterThanOrEqualTo(44));
          }

          final love = reaction('❤️');
          bool? selected() => tester
              .widget<Semantics>(
                find
                    .descendant(of: love, matching: find.byType(Semantics))
                    .first,
              )
              .properties
              .selected;
          void activate() {
            final node = tester.getSemantics(love);
            node.owner!.performAction(node.id, SemanticsAction.tap);
          }

          expect(selected(), isFalse);
          activate();
          await tester.pump();
          await tester.pump(const Duration(milliseconds: 350));
          expect(selected(), isTrue);
          expect(api.reactions.single, (
            method: 'PUT',
            path: '/api/stories/701/like',
            emoji: '❤️',
          ));
          expect(
            tester
                .widget<AnimatedScale>(
                  find
                      .descendant(
                        of: love,
                        matching: find.byType(AnimatedScale),
                      )
                      .first,
                )
                .duration,
            Duration.zero,
          );
          activate();
          await tester.pump();
          expect(selected(), isFalse);
          expect(api.reactions.last, (
            method: 'DELETE',
            path: '/api/stories/701/like',
            emoji: null,
          ));
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox.shrink());
          await tester.pump(const Duration(milliseconds: 300));
        } finally {
          semantics.dispose();
        }
      },
    );
  }
}

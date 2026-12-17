import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/feed_post_links.dart';
import 'package:soco/features/feed/presentation/widgets/topic_onboarding.dart';
import 'package:soco/features/feed/presentation/widgets/topic_links.dart';
import 'package:soco/presentation/explore_topic_communities.dart';
import 'package:soco/presentation/post_topic_picker.dart';

class _Api extends Fake implements Api {
  @override
  Json get user => {'id': 12};
  @override
  bool get isDemo => false;
  final writes = <String>[];
  Json? lastBody;
  bool reject = false;
  final hiking = {
    'key': 'hike',
    'name': 'Hiking',
    'category': 'travel',
    'postCount': 1,
    'authorCount': 1,
  };
  final muted = {
    'key': 'camp',
    'name': 'Camping',
    'preference': 'mute',
    'postCount': 0,
    'authorCount': 0,
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method != 'GET') {
      writes.add('$method $path');
      lastBody = body;
      if (reject) throw StateError('offline');
      return {};
    }
    if (path.endsWith('/onboarding')) {
      return {
        'completed': false,
        'choices': [hiking, muted],
      };
    }
    if (path.contains('exact=1') || path.contains('suggest=1')) return [hiking];
    if (path.contains('category=')) return [hiking, muted];
    if (path.startsWith('/api/posts?')) {
      return [
        {'id': 42, 'content': 'Trip'},
      ];
    }
    throw StateError(path);
  }
}

Widget _screen(Widget child) => MaterialApp(
  home: Scaffold(body: ListView(children: [child])),
);

void main() {
  test('topic route accepts only local or trusted links', () {
    const path = '/discover?tab=topics&topic=Du%20l%E1%BB%8Bch';
    expect(topicFromSharedUri(Uri.parse(path)), 'Du lịch');
    expect(
      topicFromSharedUri(Uri.parse('https://chat.codelocal.cloud$path')),
      'Du lịch',
    );
    for (final value in [
      'https://other.test$path',
      'http://chat.codelocal.cloud$path',
      '$path&topic=more',
      '/discover?topic=test',
    ]) {
      expect(topicFromSharedUri(Uri.parse(value)), isNull);
    }
  });

  testWidgets('closing interests on a small screen does not skip or save', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _Api();
    await tester.pumpWidget(_screen(TopicOnboarding(api: api)));
    await tester.pumpAndSettle();
    final open = find.byKey(const ValueKey('feed-interests-open'));
    await tester.tap(open);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hiking'));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(IconButton));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(open, findsOneWidget);
    expect(api.writes, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('skip never follows or refreshes, muted choices stay hidden', (
    tester,
  ) async {
    final api = _Api();
    await tester.pumpWidget(_screen(TopicOnboarding(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Hiking'), findsNothing);
    await tester.tap(find.text('Bạn quan tâm điều gì?'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    expect(find.text('Camping'), findsNothing);
    await tester.tap(find.text('Bỏ qua'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsNothing);
    expect(find.text('Bạn quan tâm điều gì?'), findsNothing);
    expect(api.lastBody, {'keys': []});
    expect(api.topicRevision.value, 0);
    expect(find.text('Hiking'), findsNothing);
  });

  testWidgets('failed save keeps selection, successful retry refreshes once', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 480);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    tester.platformDispatcher.textScaleFactorTestValue = 1.6;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final api = _Api()..reject = true;
    await tester.pumpWidget(_screen(TopicOnboarding(api: api)));
    await tester.pumpAndSettle();
    expect(find.text('Hiking'), findsNothing);
    await tester.tap(find.text('Bạn quan tâm điều gì?'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.ensureVisible(find.text('Hiking'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hiking'));
    await tester.pumpAndSettle();
    final save = find.text('Lưu sở thích');
    expect(save.hitTestable(), findsOneWidget);
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.topicRevision.value, 0);
    expect(api.lastBody, {
      'keys': ['hike'],
    });
    expect(find.text('Không thể cập nhật chủ đề.'), findsOneWidget);
    expect(tester.widget<FilterChip>(find.byType(FilterChip)).selected, isTrue);
    expect(save.hitTestable(), findsOneWidget);
    api.reject = false;
    await tester.tap(save);
    await tester.pumpAndSettle();
    expect(api.writes, hasLength(2));
    expect(find.byType(AlertDialog), findsNothing);
    expect(tester.takeException(), isNull);
    expect(api.lastBody, {
      'keys': ['hike'],
    });
    expect(api.topicRevision.value, 1);
  });

  testWidgets(
    'alias resolves, has related topics and updates canonical preference',
    (tester) async {
      final api = _Api();
      int? opened;
      await tester.pumpWidget(
        _screen(
          ExploreTopicCommunities(
            api: api,
            query: '',
            initialTopic: 'old',
            onOpenPost: (id) => opened = id,
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('# Hiking'), findsOneWidget);
      expect(find.text('# Camping'), findsOneWidget);
      await tester.tap(find.text('Theo dõi chủ đề'));
      await tester.pumpAndSettle();
      expect(
        api.writes.single,
        'PUT /api/feed/topics/preference?key=hike&preference=follow',
      );
      await tester.tap(find.text('Bỏ theo dõi'));
      await tester.pumpAndSettle();
      expect(api.writes.last, 'DELETE /api/feed/topics/preference?key=hike');
      expect(api.topicRevision.value, 2);
      await tester.tap(find.text('Trip'));
      expect(opened, 42);
    },
  );

  testWidgets(
    'legacy link and keyboard topic creation work on a narrow screen',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      String? name;
      List<String>? selected;
      await tester.pumpWidget(
        _screen(
          Column(
            children: [
              TopicLinks(post: const {'topic': 'Old'}, onOpen: (s) => name = s),
              PostTopicPicker(
                api: _Api(),
                selected: const [],
                disabled: false,
                onChanged: (items) => selected = items,
              ),
            ],
          ),
        ),
      );
      await tester.tap(find.text('# Old'));
      expect(name, 'Old');
      await tester.enterText(find.byType(TextField), '# Du  lịch');
      await tester.pump(const Duration(milliseconds: 350));
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();
      expect(selected, ['Du lịch']);
      expect(find.text('# Hiking'), findsNothing);
    },
  );
}

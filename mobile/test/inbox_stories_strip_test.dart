import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/sky_scene.dart';
import 'package:soco/features/chat/presentation/inbox_stories_strip.dart';
import 'package:soco/models/feed_models.dart';
import 'package:soco/state/app_providers.dart';

void main() {
  testWidgets('empty inbox retains only the FigCraft add-story shortcut', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(DemoApi()),
          frequentContactsProvider.overrideWith((ref) async => []),
          storiesProvider.overrideWith((ref) async => []),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: InboxStoriesStrip(onOpen: () {}, onOpenChat: (_) {}),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(InboxStoriesStrip)).height, 92);
    expect(find.byKey(const ValueKey('inbox-story-add')), findsOneWidget);
    expect(find.byType(InkWell), findsOneWidget);
  });

  testWidgets('inbox deduplicates story authors alongside the add shortcut', (
    tester,
  ) async {
    var opened = false;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(DemoApi()),
          frequentContactsProvider.overrideWith((ref) async => []),
          avatarStoryStatusesProvider.overrideWith((ref) => const {}),
          storiesProvider.overrideWith(
            (ref) async => [
              for (final id in [1, 2])
                Story(
                  id: id,
                  author: 'linh',
                  createdAt: '2026-01-01T00:00:00Z',
                  expiresAt: '2099-01-02T00:00:00Z',
                ),
            ],
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: InboxStoriesStrip(
              onOpen: () => opened = true,
              onOpenChat: (_) {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inbox-story-add')), findsOneWidget);
    expect(find.byType(InkWell), findsNWidgets(2));
    expect(find.text('linh'), findsOneWidget);
    await tester.tap(find.text('linh'));
    expect(opened, isTrue);
  });

  testWidgets('people with a story lead, then the most contacted people', (
    tester,
  ) async {
    Json room(int id, String username, String name) => {
      'id': id,
      'type': 'direct',
      'name': name,
      'otherUsername': username,
    };
    Json? chat;
    var opened = 0;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          apiProvider.overrideWithValue(DemoApi()),
          avatarStoryStatusesProvider.overrideWith(
            (ref) => const {
              'mai': AvatarStoryStatus.seen,
              'linh': AvatarStoryStatus.unseen,
            },
          ),
          storiesProvider.overrideWith(
            (ref) async => [
              for (final (id, author) in const [(1, 'mai'), (2, 'linh')])
                Story(
                  id: id,
                  author: author,
                  createdAt: '2026-01-01T00:00:00Z',
                  expiresAt: '2099-01-02T00:00:00Z',
                ),
            ],
          ),
          frequentContactsProvider.overrideWith(
            (ref) async => [
              room(7, 'an', 'An Trần'),
              room(8, 'linh', 'Linh Nguyễn'),
              room(9, 'bao', 'Bảo Lê'),
            ],
          ),
        ],
        child: MaterialApp(
          home: Scaffold(
            body: InboxStoriesStrip(
              onOpen: () => opened++,
              onOpenChat: (value) => chat = value,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final labels = [
      for (final text in tester.widgetList<Text>(
        find.descendant(
          of: find.byType(InkWell),
          matching: find.byWidgetPredicate(
            (widget) => widget is Text && widget.style?.color == SkyColors.ink,
          ),
        ),
      ))
        text.data,
    ];
    expect(labels.skip(1), ['linh', 'mai', 'An Trần', 'Bảo Lê']);
    await tester.tap(find.byKey(const ValueKey('inbox-contact-an')));
    expect(chat?['id'], 7);
    expect(opened, 0, reason: 'a person without a story opens the chat');
  });
}

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/inbox_stories_strip.dart';
import 'package:soco/models/feed_models.dart';
import 'package:soco/state/app_providers.dart';

void main() {
  testWidgets('empty inbox retains only the FigCraft add-story shortcut', (
    tester,
  ) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [storiesProvider.overrideWith((ref) async => [])],
        child: MaterialApp(
          home: Scaffold(body: InboxStoriesStrip(onOpen: () {})),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(find.byType(InboxStoriesStrip)).height, 136);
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
          home: Scaffold(body: InboxStoriesStrip(onOpen: () => opened = true)),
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
}

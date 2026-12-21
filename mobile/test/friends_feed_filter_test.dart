import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/feed/presentation/widgets/friends_feed_filter.dart';

void main() {
  const all = ValueKey('feed-scope-all');
  const friends = ValueKey('feed-scope-friends');

  testWidgets('SOC-001 changes scope only when the other choice is selected', (
    tester,
  ) async {
    final calls = <bool>[];
    var friendsOnly = false;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, update) => FriendsFeedFilter(
              friendsOnly: friendsOnly,
              allLabel: 'All posts',
              friendsLabel: 'Friends',
              onChanged: (value) {
                calls.add(value);
                update(() => friendsOnly = value);
              },
            ),
          ),
        ),
      ),
    );
    expect(tester.widget<ChoiceChip>(find.byKey(all)).selected, isTrue);
    await tester.tap(find.byKey(all));
    await tester.pumpAndSettle();
    expect(calls, isEmpty);

    await tester.tap(find.byKey(friends));
    await tester.pumpAndSettle();
    expect(tester.widget<ChoiceChip>(find.byKey(friends)).selected, isTrue);
    expect(tester.widget<ChoiceChip>(find.byKey(all)).selected, isFalse);
    await tester.tap(find.byKey(friends));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(all));
    await tester.pumpAndSettle();
    expect(calls, [true, false]);
  });

  testWidgets('SOC-001 filter stays tappable at 320 px and 180% text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final calls = <bool>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: MediaQuery(
            data: const MediaQueryData(textScaler: TextScaler.linear(1.8)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: FriendsFeedFilter(
                friendsOnly: false,
                allLabel: 'Tất cả bài viết',
                friendsLabel: 'Bài viết của bạn bè',
                onChanged: calls.add,
              ),
            ),
          ),
        ),
      ),
    );
    expect(tester.takeException(), isNull);
    expect(
      tester.getSize(find.byKey(friends)).height,
      greaterThanOrEqualTo(44),
    );
    await tester.tap(find.byKey(friends));
    await tester.pumpAndSettle();
    expect(calls, [true]);
  });
}

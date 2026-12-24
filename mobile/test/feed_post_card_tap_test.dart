import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets('Tapping empty space of a feed post card opens the post', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    addTearDown(api.dispose);
    api.posts.first['attachments'] = <Map<String, dynamic>>[];
    final id = api.posts.first['id'];
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-feed')));
    await tester.pumpAndSettle();
    final card = find.byKey(ValueKey('feed-post-$id'));
    final save = find.byKey(ValueKey('feed-post-save-$id'));
    await tester.ensureVisible(save);
    await tester.pumpAndSettle();

    await tester.tapAt(
      Offset(tester.getRect(card).right - 24, tester.getCenter(save).dy),
    );
    await tester.pumpAndSettle();

    expect(find.byKey(ValueKey('post-detail-$id')), findsOneWidget);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump();
  });
}

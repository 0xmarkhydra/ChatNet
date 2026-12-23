import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

void main() {
  testWidgets('Search filters use app locale on the integration branch', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi()..preferences['appLocale'] = 'en';
    api.stories.clear();
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('chat-more-actions')));
    await tester.pumpAndSettle();
    final open = find.text('Search messages');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await tester.pump(const Duration(milliseconds: 350));
    await tester.pumpAndSettle();

    final sender = find.byKey(const ValueKey('conversation-search-sender'));
    // refactor/solid keeps the FigCraft outlined date filter.
    final date = find.widgetWithText(OutlinedButton, 'Time');
    expect(
      find.descendant(of: sender, matching: find.text('All senders')),
      findsOneWidget,
    );
    expect(date, findsOneWidget);
    expect(tester.widget<OutlinedButton>(date).onPressed, isNotNull);
    expect(
      find.textContaining(RegExp(r'^[0-9]+ matching messages$')),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });
}

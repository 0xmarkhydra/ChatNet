import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/call_history_screen.dart';
import 'package:soco/demo.dart';
import 'package:soco/localization.dart';
import 'package:soco/state/app_providers.dart';

void main() {
  testWidgets('Call detail uses locale while blocked call stays disabled', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 760);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    addTearDown(api.dispose);
    api.rooms.firstWhere((room) => room['id'] == 2)['blockedByMe'] = true;
    final opened = <Json>[];
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: UiTranslations(
          locale: 'en',
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: CallHistoryScreen(api: api, onOpenConversation: opened.add),
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('call-history-row-demo-call-1'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final detail = find.byKey(const ValueKey('call-details-dialog'));
    for (final label in [
      'Call details',
      'Start time',
      'Duration',
      'Participants',
      'Call type',
    ]) {
      expect(
        find.descendant(of: detail, matching: find.text(label)),
        findsOneWidget,
      );
    }
    expect(find.byTooltip('Voice call'), findsOneWidget);
    expect(find.byTooltip('Video call'), findsOneWidget);
    for (final key in ['call-details-audio', 'call-details-video']) {
      expect(
        tester.widget<IconButton>(find.byKey(ValueKey(key))).onPressed,
        isNull,
      );
    }
    await tester.tap(find.byKey(const ValueKey('call-details-close')));
    await tester.pumpAndSettle();
    expect(detail, findsNothing);
    expect(opened, isEmpty);
    expect(tester.takeException(), isNull);
  });
}

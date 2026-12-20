import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

// refactor/solid uses the FigCraft inline pin panel instead of the pinned
// messages sheet, so these checks cover the same behaviour on that panel.
Future<void> _openRoomWithPins(
  WidgetTester tester,
  DemoApi api,
  List<(int, int, String)> pins,
) async {
  api.stories.clear();
  final prototype = api.messages[2]!.first;
  for (final (id, channel, text) in pins) {
    api.messages[2]!.add({
      ...prototype,
      'id': id,
      'channelId': channel,
      'text': text,
    });
    api.pinnedMessageIds.add(id);
  }
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('rail-room-2')));
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Pinned panel users see localized count for current channel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi()..preferences['appLocale'] = 'en';
    await _openRoomWithPins(tester, api, [
      (70, 0, ''),
      (71, 0, ''),
      (72, 7, ''),
    ]);
    expect(find.text('View all 2 pinned messages'), findsOneWidget);
    expect(find.text('Message with attachment'), findsOneWidget);
    expect(api.pinnedMessageIds.containsAll([70, 71, 72]), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.8)]) {
    testWidgets('pinned panel scrolls to the last pin: $width / $scale', (
      tester,
    ) async {
      tester.view.physicalSize = Size(width, 720);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = scale;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = DemoApi()..preferences['appLocale'] = 'en';
      await _openRoomWithPins(tester, api, [
        for (var id = 101; id <= 130; id++) (id, 0, 'Pinned fixture $id'),
      ]);
      await tester.tap(find.byKey(const ValueKey('conversation-pins-toggle')));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('conversation-pinned-panel'));
      final target = find.byKey(const ValueKey('pinned-message-130'));
      await tester.scrollUntilVisible(
        target,
        120,
        scrollable: find
            .descendant(of: panel, matching: find.byType(Scrollable))
            .first,
      );
      await tester.pumpAndSettle();
      expect(target.hitTestable(), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }
}

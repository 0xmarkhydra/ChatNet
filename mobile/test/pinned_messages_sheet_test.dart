import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/widgets/pinned_messages_sheet.dart';

void main() {
  testWidgets('Pinned panel users see localized count for current channel', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 720);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi()..preferences['appLocale'] = 'en';
    api.stories.clear();
    final prototype = api.messages[2]!.first;
    for (final (id, channel) in [(70, 0), (71, 0), (72, 7)]) {
      api.messages[2]!.add({
        ...prototype,
        'id': id,
        'channelId': channel,
        'text': '',
      });
      api.pinnedMessageIds.add(id);
    }
    await tester.pumpWidget(SocoApp(api: api));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('rail-room-2')));
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(find.byTooltip('View all 2 pinned messages'), findsOneWidget);
    expect(find.text('Message with attachment'), findsOneWidget);
    expect(api.pinnedMessageIds.containsAll([70, 71, 72]), isTrue);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });

  for (final (width, scale) in [(390.0, 1.0), (320.0, 1.8)]) {
    testWidgets(
      'pinned sheet scrolls and returns exact message: $width / $scale',
      (tester) async {
        tester.view.physicalSize = Size(width, 560);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        final dispatcher = tester.binding.platformDispatcher;
        dispatcher.textScaleFactorTestValue = scale;
        addTearDown(dispatcher.clearTextScaleFactorTestValue);
        final messages = [
          for (var id = 101; id <= 130; id++)
            <String, dynamic>{
              'id': id,
              'channelId': 17,
              'senderId': 2,
              'sender': 'test-author',
              'createdAt': '2026-12-19T11:30:00Z',
              'text': 'Pinned fixture $id',
            },
        ];
        Map<String, dynamic>? selected;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () async {
                    selected = await showModalBottomSheet<Map<String, dynamic>>(
                      context: context,
                      isScrollControlled: true,
                      useSafeArea: true,
                      showDragHandle: true,
                      builder: (context) => PinnedMessagesSheet(
                        pins: [
                          for (final message in messages) {'message': message},
                        ],
                        authorLabel: (_) => 'Fixture Author With Long Name',
                        directUsername: null,
                        viewerId: 1,
                        fetchProfileImage: false,
                      ),
                    );
                  },
                  child: const Text('Open pinned'),
                ),
              ),
            ),
          ),
        );

        await tester.tap(find.text('Open pinned'));
        await tester.pumpAndSettle();
        final sheet = find.byType(PinnedMessagesSheet);
        expect(sheet, findsOneWidget);
        expect(selected, isNull);
        final target = find.byKey(const ValueKey('pinned-sheet-message-130'));
        final scrollable = find.descendant(
          of: sheet,
          matching: find.byType(Scrollable),
        );
        await tester.scrollUntilVisible(target, 260, scrollable: scrollable);
        await Scrollable.ensureVisible(tester.element(target), alignment: .5);
        await tester.pumpAndSettle();
        expect(target.hitTestable(), findsOneWidget);
        await tester.tap(target);
        await tester.pumpAndSettle();

        expect(sheet, findsNothing);
        expect(selected, equals(messages.last));
        expect(tester.takeException(), isNull);
      },
    );
  }
}

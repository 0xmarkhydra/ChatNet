import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/demo.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/features/chat/presentation/widgets/chat_message_interactions.dart';
import 'package:soco/features/chat/presentation/widgets/chat_peek_dialog.dart';
import 'package:soco/features/chat/presentation/widgets/inbox_swipe_row.dart';
import 'package:soco/localization.dart';
import 'package:soco/state/app_providers.dart';
import 'package:soco/theme.dart';

void main() {
  test('CH-02b/c clusterBubbleRadius tightens joined inner edges', () {
    final single = clusterBubbleRadius(
      mine: true,
      joinsPrevious: false,
      joinsNext: false,
    );
    expect(single.topRight.x, 18);
    expect(single.bottomRight.x, 6);
    expect(single.topLeft.x, 18);
    expect(single.bottomLeft.x, 18);

    final incomingSingle = clusterBubbleRadius(
      mine: false,
      joinsPrevious: false,
      joinsNext: false,
    );
    expect(incomingSingle.bottomLeft.x, 6);
    expect(incomingSingle.topLeft.x, 18);
    expect(incomingSingle.bottomRight.x, 18);

    final last = clusterBubbleRadius(
      mine: true,
      joinsPrevious: true,
      joinsNext: false,
    );
    expect(last.topRight.x, 6);
    expect(last.bottomRight.x, 18);

    final middle = clusterBubbleRadius(
      mine: true,
      joinsPrevious: true,
      joinsNext: true,
    );
    expect(middle.topRight.x, 6);
    expect(middle.bottomRight.x, 6);
    expect(middle.topLeft.x, 18);

    final incomingFirst = clusterBubbleRadius(
      mine: false,
      joinsPrevious: false,
      joinsNext: true,
    );
    expect(incomingFirst.topLeft.x, 18);
    expect(incomingFirst.bottomLeft.x, 6);
  });

  testWidgets('CH-04a DoubleTapHeartBurst triggers on double tap', (
    tester,
  ) async {
    var reacted = false;
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: MaterialApp(
          theme: buildSocoTheme(),
          home: Scaffold(
            body: DoubleTapHeartBurst(
              onDoubleTap: () => reacted = true,
              child: const SizedBox(
                key: ValueKey('bubble'),
                width: 120,
                height: 48,
                child: Text('hello'),
              ),
            ),
          ),
        ),
      ),
    );
    final center = tester.getCenter(find.byKey(const ValueKey('bubble')));
    await tester.tapAt(center);
    await tester.pump(const Duration(milliseconds: 50));
    await tester.tapAt(center);
    await tester.pumpAndSettle();
    expect(reacted, isTrue);
  });

  testWidgets('CH-05a/c SocoTypingIndicator renders single and group labels', (
    tester,
  ) async {
    await tester.pumpWidget(
      MediaQuery(
        data: const MediaQueryData(disableAnimations: true),
        child: UiTranslations(
          messages: uiSourceMessages,
          locale: 'vi',
          child: MaterialApp(
            theme: buildSocoTheme(),
            home: const Scaffold(
              body: Column(
                children: [
                  SocoTypingIndicator(names: ['Maya']),
                  SocoTypingIndicator(names: ['Maya', 'Linh']),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.pump();
    expect(find.text('Maya đang nhập...'), findsOneWidget);
    expect(find.text('2 người đang nhập...'), findsOneWidget);
  });

  testWidgets('CH-01d/e InboxSwipeRow, MultiSelectBar and Peek dialog work', (
    tester,
  ) async {
    var pinned = false;
    var copied = false;
    var peekPinned = false;
    final api = DemoApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: UiTranslations(
          messages: uiSourceMessages,
          locale: 'vi',
          child: MaterialApp(
            theme: buildSocoTheme(),
            home: Scaffold(
              body: Column(
                children: [
                  InboxSwipeRow(
                    rowKey: const ValueKey('swipe-1'),
                    rightLabel: 'Ghim',
                    leftLabel: 'Tắt báo',
                    onSwipeRight: () => pinned = true,
                    onSwipeLeft: () {},
                    child: const SizedBox(
                      key: ValueKey('row-1'),
                      width: 360,
                      height: 60,
                      child: Text('Maya'),
                    ),
                  ),
                  MultiSelectActionBar(
                    count: 2,
                    onCancel: () {},
                    onCopy: () => copied = true,
                    onForward: () {},
                    onRecall: () {},
                  ),
                  Builder(
                    builder: (context) => TextButton(
                      onPressed: () => showChatPeekDialog(
                        context,
                        api: api,
                        room: const {'id': 1, 'name': 'Maya', 'unreadCount': 2},
                        preview: 'Hello there',
                        onOpen: () {},
                        actions: [
                          (
                            id: 'pin',
                            icon: LucideIcons.pin,
                            label: 'Pin',
                            onTap: () => peekPinned = true,
                          ),
                        ],
                      ),
                      child: const Text('peek'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
    await tester.drag(
      find.byKey(const ValueKey('row-1')),
      const Offset(160, 0),
    );
    await tester.pumpAndSettle();
    expect(pinned, isTrue);

    await tester.tap(find.byTooltip('Sao chép'));
    expect(copied, isTrue);

    await tester.tap(find.text('peek'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('chat-peek-dialog')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('chat-peek-pin')));
    await tester.pumpAndSettle();
    expect(peekPinned, isTrue);
    expect(find.byKey(const ValueKey('chat-peek-dialog')), findsNothing);
    await tester.pump(const Duration(milliseconds: 300));
    await tester.pumpAndSettle();
  });
}

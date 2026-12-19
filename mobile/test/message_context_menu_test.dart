import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/message_context_menu.dart';

import 'package:soco/localization.dart';

void main() {
  const recallCopy = <String, String>{
    'vi': 'Thu hồi',
    'en': 'Unsend',
    'zh': '撤回',
    'ja': '送信を取り消す',
    'ko': '보내기 취소',
  };
  for (final entry in recallCopy.entries) {
    testWidgets('recall visibility and copy match ${entry.key}', (
      tester,
    ) async {
      var mine = true;
      await tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => UiTranslations(
            messages: const {},
            locale: entry.key,
            child: child!,
          ),
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showMessageContextMenu(
                  context,
                  preview: const Text('Fixture'),
                  position: const Offset(300, 220),
                  canCopy: true,
                  isPinned: false,
                  mine: mine,
                ),
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );
      Future<void> openMore() async {
        await tester.tap(find.text('Open'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('message-context-more')));
        await tester.pumpAndSettle();
      }

      final recall = find.byKey(const ValueKey('message-context-recall'));
      await openMore();
      expect(
        find.descendant(of: recall, matching: find.text(entry.value)),
        findsOneWidget,
      );
      await tester.tapAt(const Offset(4, 4));
      await tester.pumpAndSettle();

      mine = false;
      await openMore();
      expect(recall, findsNothing);
      expect(
        find.byKey(const ValueKey('message-context-forward')),
        findsOneWidget,
      );
    });
  }

  testWidgets('blank layout and preview taps dismiss the context menu', (
    tester,
  ) async {
    String? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                result = await showMessageContextMenu(
                  context,
                  preview: const SizedBox(
                    width: 60,
                    height: 40,
                    child: Text('Preview'),
                  ),
                  position: const Offset(180, 300),
                  canCopy: true,
                  isPinned: false,
                );
              },
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    );
    final menu = find.byKey(const ValueKey('message-context-menu'));
    Future<void> open() async {
      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();
      expect(menu, findsOneWidget);
    }

    await open();
    final bounds = tester.getRect(menu);
    await tester.tapAt(Offset(bounds.right - 8, bounds.bottom - 20));
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
    expect(result, isNull);

    await open();
    await tester.tapAt(tester.getCenter(find.text('Preview')));
    await tester.pumpAndSettle();
    expect(menu, findsNothing);

    await open();
    await tester.tap(find.byKey(const ValueKey('message-context-more')));
    await tester.pumpAndSettle();
    expect(menu, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('message-context-pin')));
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
    expect(result, 'pin');
  });
  testWidgets(
    'own message uses overlay and exposes edit and recall only in More',
    (tester) async {
      String? result;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () async {
                  result = await showMessageContextMenu(
                    context,
                    preview: const Text('My message'),
                    position: const Offset(300, 200),
                    canCopy: true,
                    isPinned: false,
                    mine: true,
                  );
                },
                child: const Text('Open own'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open own'));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('message-context-menu')),
        findsOneWidget,
      );
      expect(find.byType(BottomSheet), findsNothing);
      await tester.tap(find.byKey(const ValueKey('message-context-more')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('message-context-edit')),
        findsOneWidget,
      );
      expect(
        find.byKey(const ValueKey('message-context-recall')),
        findsOneWidget,
      );
      await tester.tap(find.byKey(const ValueKey('message-context-edit')));
      await tester.pumpAndSettle();
      expect(result, 'edit');
    },
  );
}

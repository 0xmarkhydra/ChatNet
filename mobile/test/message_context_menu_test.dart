import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/features/chat/presentation/widgets/message_context_menu.dart';

void main() {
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

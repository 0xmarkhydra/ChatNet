import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../lib/presentation/mobile_edge_back.dart';

void main() {
  const panel = ValueKey('mobile-swipe-back-panel');
  const inbox = ValueKey('inbox');

  Future<void> mount(
    WidgetTester tester, {
    required VoidCallback onBack,
    Widget? child,
  }) async {
    tester.view.physicalSize = const Size(400, 800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var showConversation = true;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => MobileSwipeBack(
              onBack: () {
                onBack();
                setState(() => showConversation = false);
              },
              background: ListView(
                key: inbox,
                children: List.generate(
                  40,
                  (i) => SizedBox(height: 60, child: Text('Chat $i')),
                ),
              ),
              conversationKey: showConversation
                  ? const ValueKey('chat-1')
                  : null,
              conversation: !showConversation
                  ? null
                  : child ??
                        ListView(
                          children: List.generate(
                            40,
                            (i) =>
                                SizedBox(height: 60, child: Text('Message $i')),
                          ),
                        ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('a left edge swipe previews the inbox and commits on release', (
    tester,
  ) async {
    var backs = 0;
    await mount(tester, onBack: () => backs++);
    expect(find.byKey(inbox), findsNothing);
    final gesture = await tester.startGesture(const Offset(20, 220));
    await gesture.moveBy(const Offset(180, 0));
    await tester.pump();
    expect(tester.getTopLeft(find.byKey(panel)).dx, closeTo(180, 3));
    expect(find.byKey(inbox), findsOneWidget);
    expect(backs, 0);
    await gesture.up();
    await tester.pumpAndSettle();
    expect(backs, 1);
    expect(find.byKey(panel), findsNothing);
    expect(find.byKey(inbox), findsOneWidget);
  });

  testWidgets('a swipe starting away from the left edge stays put', (
    tester,
  ) async {
    var backs = 0;
    await mount(tester, onBack: () => backs++);
    await tester.dragFrom(const Offset(60, 220), const Offset(300, 0));
    await tester.pumpAndSettle();
    expect(backs, 0);
    expect(tester.getTopLeft(find.byKey(panel)).dx, 0);
  });

  testWidgets('short, leftward and vertical drags do not go back', (
    tester,
  ) async {
    var backs = 0;
    await mount(tester, onBack: () => backs++);
    await tester.dragFrom(const Offset(20, 220), const Offset(25, 0));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(panel)).dx, 0);
    expect(find.byKey(inbox), findsNothing);
    await tester.dragFrom(const Offset(230, 220), const Offset(-150, 0));
    await tester.pumpAndSettle();
    await tester.dragFrom(const Offset(20, 400), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(backs, 0);
  });

  testWidgets('a cancelled pointer restores the chat', (tester) async {
    var backs = 0;
    await mount(tester, onBack: () => backs++);
    final gesture = await tester.startGesture(const Offset(20, 220));
    await gesture.moveBy(const Offset(200, 0));
    await tester.pump();
    expect(find.byKey(inbox), findsOneWidget);
    await gesture.cancel();
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(find.byKey(panel)).dx, 0);
    expect(backs, 0);
  });

  testWidgets('child horizontal gestures keep priority over back', (
    tester,
  ) async {
    var backs = 0;
    var drags = 0;
    await mount(
      tester,
      onBack: () => backs++,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragEnd: (_) => drags++,
        child: const SizedBox.expand(),
      ),
    );
    await tester.dragFrom(const Offset(20, 200), const Offset(200, 0));
    await tester.pumpAndSettle();
    expect(drags, 1);
    expect(backs, 0);
  });
}

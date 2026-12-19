import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/reaction_participants_sheet.dart';

class _ReactionApi extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async => {
    'items': [
      {'username': 'linh', 'displayName': 'Linh', 'emoji': '👍'},
    ],
    'hasMore': false,
  };
}

void main() {
  testWidgets('reaction row offers profile and message actions', (
    tester,
  ) async {
    final opened = <String>[];
    final messaged = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ReactionParticipantsSheet(
            api: _ReactionApi(),
            id: 1,
            isPost: true,
            reactions: const [
              {'emoji': '👍', 'count': 1},
            ],
            onOpenProfile: opened.add,
            onMessage: messaged.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Nhắn tin'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('reaction-message-linh')));
    expect(messaged, ['linh']);
    await tester.tap(find.text('Linh'));
    expect(opened, ['linh']);
  });
  testWidgets('FigCraft chat sheet shows the actual count in a compact dock', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final messages = <String>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: ThemeData.dark(useMaterial3: true),
        home: Scaffold(
          body: ReactionParticipantsSheet(
            api: _ReactionApi(),
            id: 1,
            isPost: false,
            reactions: const [
              {'emoji': '❤️', 'count': 7},
              {'emoji': '👍', 'count': 3},
            ],
            onMessage: messages.add,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final sheet = find.byKey(const ValueKey('chat-reaction-sheet'));
    expect(tester.getSize(sheet).height, closeTo(550, 0.1));
    expect(
      tester
          .widget<Text>(find.byKey(const ValueKey('chat-reaction-total')))
          .data,
      '10',
    );
    await tester.tap(find.text('👍 3'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, '👍 3'))
          .selected,
      isTrue,
    );
    await tester.tap(find.byKey(const ValueKey('reaction-message-linh')));
    expect(messages, ['linh']);
    expect(tester.takeException(), isNull);
  });
}

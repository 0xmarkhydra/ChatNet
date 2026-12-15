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
}

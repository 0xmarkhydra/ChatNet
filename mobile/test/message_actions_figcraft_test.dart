import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _ReactionApi extends DemoApi {
  final reactions = <(String, Json?)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path.endsWith('/reactions')) {
      reactions.add((path, body));
    }
    return super.request(method, path, body);
  }
}

Future<void> _open(WidgetTester tester, DemoApi api, Size size) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('rail-room-2')));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets(
    'CH-03a incoming message keeps six reactions and allowed actions',
    (tester) async {
      final api = _ReactionApi();
      await _open(tester, api, const Size(390, 844));
      await tester.longPress(find.byKey(const ValueKey('chat-message-20')));
      await tester.pumpAndSettle();
      final sheet = find.byKey(const ValueKey('message-actions-sheet'));
      final bar = find.byKey(const ValueKey('message-actions-reactions'));
      expect(tester.getSize(bar).height, 50);
      final allowed = find.descendant(of: bar, matching: find.byType(InkWell));
      expect(allowed, findsNWidgets(6));
      for (var i = 0; i < 6; i++) {
        expect(tester.getSize(allowed.at(i)), const Size.square(44));
      }

      for (final label in [
        'Ghim / Bỏ ghim tin nhắn',
        'Chuyển tiếp',
        'Trả lời',
        'Sao chép',
      ]) {
        expect(
          find.descendant(of: sheet, matching: find.text(label)),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: sheet, matching: find.text('Thu hồi')),
        findsNothing,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Sửa')),
        findsNothing,
      );

      await tester.tap(
        find.byKey(const ValueKey('message-action-reaction-👍')),
      );
      await tester.pumpAndSettle();
      expect(sheet, findsNothing);
      expect(api.reactions.single.$1, '/api/messages/20/reactions');
      expect(api.reactions.single.$2, {'emoji': '👍'});
    },
  );

  testWidgets('CH-03a short viewport keeps own edit and recall scrollable', (
    tester,
  ) async {
    final api = DemoApi();
    api.messages[2]!.add({
      ...api.messages[2]!.first,
      'id': 21,
      'senderId': api.user['id'],
      'sender': api.user['displayName'],
      'text': 'Tin nhắn của tôi',
    });
    await _open(tester, api, const Size(320, 480));
    await tester.longPress(find.byKey(const ValueKey('chat-message-21')));
    await tester.pumpAndSettle();

    final sheet = find.byKey(const ValueKey('message-actions-sheet'));
    final edit = find.descendant(of: sheet, matching: find.text('Sửa'));
    final recall = find.descendant(of: sheet, matching: find.text('Thu hồi'));
    expect(edit, findsOneWidget);
    await tester.ensureVisible(recall);
    await tester.pumpAndSettle();
    expect(recall.hitTestable(), findsOneWidget);
    expect(tester.getSize(sheet).height, lessThanOrEqualTo(480 * .76));
  });
}

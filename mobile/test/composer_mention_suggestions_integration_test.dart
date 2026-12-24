import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

class _MentionApi extends DemoApi {
  final sends = <Json>[];

  _MentionApi() {
    stories.clear();
    preferences['autoTranslate'] = false;
    rooms.firstWhere((room) => room['id'] == 1)['hasTopics'] = false;
    channels[1]!.removeWhere((channel) => channel['id'] != 0);
    messages[1] = [message(51, 1, 1, 'Minh Anh', 'Tin của mình')];
    groupMembers[1] = [
      {
        'id': 1,
        'username': 'minhanh',
        'displayName': 'Minh Anh',
        'role': 'owner',
      },
      for (var i = 1; i <= 6; i++)
        {'id': 10 + i, 'username': 'ban$i', 'displayName': 'Bạn 0$i'},
      {'id': 2, 'username': 'linhnguyen', 'displayName': 'Linh Nguyễn'},
    ];
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path == '/api/conversations/1/messages') {
      sends.add({...body!});
    }
    return super.request(method, path, body);
  }
}

Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _open(WidgetTester tester, _MentionApi api) async {
  tester.view.physicalSize = const Size(320, 740);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.textScaleFactorTestValue = 1.6;
  addTearDown(dispatcher.clearTextScaleFactorTestValue);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(_key('rail-room-1').hitTestable());
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 220));
  }
  await tester.pumpAndSettle();
  expect(_key('composer-message-input'), findsOneWidget);
}

void main() {
  testWidgets('CH-05d scrolls real mention candidates above a short composer', (
    tester,
  ) async {
    final api = _MentionApi();
    await _open(tester, api);
    final input = _key('composer-message-input');
    await tester.enterText(input, 'Mời @');
    tester.view.viewInsets = const FakeViewPadding(bottom: 240);
    await tester.pumpAndSettle();
    final list = _key('composer-mention-list');
    expect(list, findsOneWidget);
    expect(tester.getSize(list).height, lessThanOrEqualTo(170));
    expect(_key('composer-mention-all'), findsOneWidget);
    expect(_key('composer-mention-minhanh'), findsNothing);
    final member = _key('composer-mention-linhnguyen');
    await tester.scrollUntilVisible(
      member,
      100,
      scrollable: find.descendant(of: list, matching: find.byType(Scrollable)),
    );
    await tester.pumpAndSettle();
    expect(tester.getSize(member).height, greaterThanOrEqualTo(44));
    expect(
      find.descendant(of: member, matching: find.text('@linhnguyen')),
      findsOneWidget,
    );
    expect(
      find.descendant(of: member, matching: find.text('Linh Nguyễn')),
      findsOneWidget,
    );
    await tester.tap(member.hitTestable());
    await tester.pumpAndSettle();
    expect(
      tester.widget<TextField>(input).controller!.text,
      'Mời @linhnguyen ',
    );
    expect(list, findsNothing);
    expect(api.sends, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets(
    'CH-05d replaces the whole edited token and sends the exact text',
    (tester) async {
      final api = _MentionApi();
      await _open(tester, api);
      final input = _key('composer-message-input');
      await tester.showKeyboard(input);
      const draft = 'Mời @linhcu tham dự';
      tester.testTextInput.updateEditingValue(
        TextEditingValue(
          text: draft,
          selection: TextSelection.collapsed(offset: 'Mời @linh'.length),
        ),
      );
      await tester.pumpAndSettle();
      expect(_key('composer-mention-all'), findsNothing);
      await tester.tap(_key('composer-mention-linhnguyen').hitTestable());
      await tester.pumpAndSettle();
      final controller = tester.widget<TextField>(input).controller!;
      expect(controller.text, 'Mời @linhnguyen tham dự');
      expect(controller.selection.baseOffset, 'Mời @linhnguyen'.length);
      await tester.tap(_key('composer-primary-action').hitTestable());
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(api.sends.single['text'], 'Mời @linhnguyen tham dự');
      expect(controller.text, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));
    },
  );
}

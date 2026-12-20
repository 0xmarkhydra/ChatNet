import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

const _quote =
    'Mình đã tìm được một quán có sân thượng rất đẹp để cả nhóm cùng gặp nhau vào cuối tuần này.';

class _ReplyApi extends DemoApi {
  final sends = <Json>[];

  _ReplyApi() {
    stories.clear();
    preferences['autoTranslate'] = false;
    rooms.firstWhere((room) => room['id'] == 2)['unreadCount'] = 0;
    messages[2] = [
      message(20, 2, 2, 'linhnguyen', _quote)
        ..['senderDisplayName'] = 'Linh Nguyễn',
    ];
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path == '/api/conversations/2/messages') {
      sends.add({...body!});
    }
    return super.request(method, path, body);
  }
}

Finder _key(String value) => find.byKey(ValueKey(value));

Future<void> _reply(WidgetTester tester) async {
  await tester.longPress(_key('chat-message-20').hitTestable());
  await tester.pumpAndSettle();
  // refactor/solid opens the FigCraft message actions sheet on long press.
  final reply = find.descendant(
    of: _key('message-actions-sheet'),
    matching: find.widgetWithText(ListTile, 'Trả lời'),
  );
  await tester.ensureVisible(reply);
  await tester.pumpAndSettle();
  await tester.tap(reply.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets(
      'CH-02e existing reply preview preserves draft and message ID at $width',
      (tester) async {
        tester.view.physicalSize = Size(width, 700);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.reset);
        if (width == 320) {
          tester.binding.platformDispatcher.textScaleFactorTestValue = 1.6;
          addTearDown(
            tester.binding.platformDispatcher.clearTextScaleFactorTestValue,
          );
        }
        final api = _ReplyApi();
        await tester.pumpWidget(SocoApp(api: api));
        await tester.pumpAndSettle();
        await tester.tap(_key('rail-room-2').hitTestable());
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();

        final preview = _key('composer-reply-preview');
        final clear = _key('composer-reply-clear');
        final input = _key('composer-message-input');
        const draft = 'Cuối tuần mình đến được';
        await _reply(tester);
        expect(preview, findsOneWidget);
        expect(tester.getSize(preview).height, greaterThanOrEqualTo(48));
        expect(tester.getSize(clear).shortestSide, greaterThanOrEqualTo(44));
        expect(find.byTooltip('Bỏ trả lời'), findsOneWidget);
        expect(
          tester.widget<Text>(_key('composer-reply-title')).data,
          'Trả lời Linh Nguyễn',
        );
        final quote = tester.widget<Text>(_key('composer-reply-quote'));
        expect(quote.data, _quote);
        expect(quote.maxLines, 1);
        expect(quote.overflow, TextOverflow.ellipsis);

        await tester.enterText(input, draft);
        await tester.pumpAndSettle();
        await tester.tap(clear.hitTestable());
        await tester.pumpAndSettle();
        expect(preview, findsNothing);
        expect(tester.widget<TextField>(input).controller!.text, draft);
        expect(api.sends, isEmpty);
        await _reply(tester);
        expect(tester.widget<TextField>(input).controller!.text, draft);
        await tester.tap(_key('composer-primary-action').hitTestable());
        await tester.pump(const Duration(milliseconds: 400));
        await tester.pumpAndSettle();
        expect(api.sends.single['replyToMessageId'], 20);
        expect(api.sends.single['text'], draft);
        expect(preview, findsNothing);
        expect(tester.widget<TextField>(input).controller!.text, isEmpty);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pump(const Duration(milliseconds: 400));
      },
    );
  }
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/widgets/pinned_messages_sheet.dart';

class _PinApi extends DemoApi {
  final mutations = <(String, String)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if ((method == 'DELETE' || method == 'PUT') &&
        path.startsWith('/api/messages/') &&
        path.endsWith('/pin')) {
      mutations.add((method, path));
    }
    return super.request(method, path, body);
  }
}

Future<void> _openRoom(WidgetTester tester, DemoApi api) async {
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('rail-room-2')));
  // DemoApi's independent pins read can outlast the route animation.
  await tester.pump(const Duration(milliseconds: 400));
  await tester.pumpAndSettle();
}

void main() {
  for (final (locale, viewAll, title, attachment) in [
    (
      'en',
      'View all pinned messages',
      'Pinned messages',
      'Message with attachment',
    ),
    ('zh', '查看全部置顶消息', '置顶消息', '带附件的消息'),
    ('ja', 'ピン留めをすべて表示', 'ピン留めメッセージ', '添付ファイル付きメッセージ'),
    ('ko', '고정 메시지 모두 보기', '고정된 메시지', '첨부파일이 있는 메시지'),
  ]) {
    testWidgets('CH-02d pin controls follow $locale', (tester) async {
      tester.view.physicalSize = const Size(390, 650);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _PinApi()..preferences['appLocale'] = locale;
      final prototype = api.messages[2]!.first;
      for (final (id, label, channel) in [
        (70, '', 0),
        (71, 'Visible fixture pin', 0),
        (72, 'Other channel pin', 7),
      ]) {
        api.messages[2]!.add({
          ...prototype,
          'id': id,
          'text': label,
          'channelId': channel,
        });
        api.pinnedMessageIds.add(id);
      }
      await _openRoom(tester, api);
      final panel = find.byKey(const ValueKey('conversation-pinned-panel'));
      expect(
        find.descendant(of: panel, matching: find.text(attachment)),
        findsOneWidget,
      );
      await tester.tap(find.byTooltip(viewAll));
      await tester.pumpAndSettle();
      final sheet = find.byType(PinnedMessagesSheet);
      expect(
        find.descendant(of: sheet, matching: find.text(title)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: sheet, matching: find.text('Other channel pin')),
        findsNothing,
      );
      expect(api.mutations, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }

  testWidgets('CH-02d pinned sheet jumps to a message and unpins it', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = _PinApi();
    final prototype = api.messages[2]!.first;
    for (var i = 0; i < 3; i++) {
      api.messages[2]!.add({
        ...prototype,
        'id': 70 + i,
        'text': 'Ghim thử ${i + 1}',
        'channelId': 0,
      });
      api.pinnedMessageIds.add(70 + i);
    }
    await _openRoom(tester, api);

    final banner = tester.widget<Text>(
      find.descendant(
        of: find.byKey(const ValueKey('conversation-pinned-panel')),
        matching: find.byType(Text),
      ),
    );
    expect(banner.maxLines, 1);
    expect(banner.overflow, TextOverflow.ellipsis);
    await tester.tap(find.byKey(const ValueKey('pinned-messages-expand')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('pinned-sheet-message-71')));
    await tester.pumpAndSettle();
    expect(find.byType(PinnedMessagesSheet), findsNothing);
    final message = find.byKey(const ValueKey('chat-message-71'));
    expect(message.hitTestable(), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-pin-icon-71')), findsOneWidget);
    // Jumping to a pin must not move the unread divider onto it.
    expect(find.text('Tin nhắn chưa đọc'), findsNothing);

    await tester.longPress(message);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('message-context-more')));
    await tester.pumpAndSettle();
    final unpin = find.byKey(const ValueKey('message-context-pin'));
    expect(
      find.descendant(of: unpin, matching: find.text('Bỏ ghim')),
      findsOneWidget,
    );
    await tester.ensureVisible(unpin);
    await tester.tap(unpin);
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pumpAndSettle();
    expect(api.mutations, [('DELETE', '/api/messages/71/pin')]);
    expect(api.pinnedMessageIds, {70, 72});
    expect(find.byKey(const ValueKey('chat-pin-icon-71')), findsNothing);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 300));
  });
}

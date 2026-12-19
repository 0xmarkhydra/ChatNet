import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/app.dart';
import 'package:soco/demo.dart';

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

void main() {
  for (final (locale, expand, collapse, attachment, unpin) in [
    (
      'en',
      'View all 2 pinned messages',
      'Collapse',
      'Message with attachment',
      'Unpin',
    ),
    ('zh', '查看全部 2 条置顶消息', '收起', '带附件的消息', '取消置顶'),
    ('ja', 'ピン留めした2件のメッセージをすべて表示', '折りたたむ', '添付ファイル付きメッセージ', 'ピン留めを解除'),
    ('ko', '고정 메시지 2개 모두 보기', '접기', '첨부파일이 있는 메시지', '고정 해제'),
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
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      final panel = find.byKey(const ValueKey('conversation-pinned-panel'));
      Finder inPanel(Finder target) =>
          find.descendant(of: panel, matching: target);
      expect(inPanel(find.text(expand)), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('conversation-pins-toggle')));
      await tester.pumpAndSettle();
      expect(inPanel(find.text(collapse)), findsOneWidget);
      expect(inPanel(find.text(attachment)), findsOneWidget);
      expect(inPanel(find.text('Other channel pin')), findsNothing);
      expect(inPanel(find.byTooltip(unpin)), findsNWidgets(2));
      expect(api.mutations, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    });
  }

  testWidgets(
    'CH-02d pinned panel expands, scrolls, and unpins real messages',
    (tester) async {
      tester.view.physicalSize = const Size(320, 520);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final api = _PinApi();
      final prototype = api.messages[2]!.first;
      for (var i = 0; i < 9; i++) {
        api.messages[2]!.add({
          ...prototype,
          'id': 70 + i,
          'text': i == 8 ? 'Ghim của kênh khác' : 'Ghim thử ${i + 1}',
          'channelId': i == 8 ? 7 : 0,
        });
        api.pinnedMessageIds.add(70 + i);
      }
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('rail-room-2')));
      // DemoApi's independent pins read can outlast the route animation.
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      final panel = find.byKey(const ValueKey('conversation-pinned-panel'));
      final toggle = find.byKey(const ValueKey('conversation-pins-toggle'));
      Finder inPanel(String label) =>
          find.descendant(of: panel, matching: find.text(label));
      expect(inPanel('Xem tất cả 8 tin đã ghim'), findsOneWidget);
      expect(inPanel('Ghim thử 1'), findsOneWidget);
      expect(inPanel('Ghim thử 8'), findsNothing);

      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(inPanel('Ghim của kênh khác'), findsNothing);
      expect(tester.getSize(panel).height, lessThanOrEqualTo(520 * .36));
      final last = inPanel('Ghim thử 8');
      await tester.ensureVisible(last);
      await tester.pumpAndSettle();
      final row = find.ancestor(of: last, matching: find.byType(ListTile));
      final unpin = find.descendant(
        of: row,
        matching: find.byTooltip('Bỏ ghim'),
      );
      expect(unpin.hitTestable(), findsOneWidget);
      expect(tester.getSize(unpin).height, greaterThanOrEqualTo(44));
      await tester.tap(unpin);
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(api.mutations, [('DELETE', '/api/messages/77/pin')]);
      expect(api.pinnedMessageIds.contains(77), isFalse);
      expect(api.pinnedMessageIds.contains(78), isTrue);
      expect(last, findsNothing);

      await tester.ensureVisible(toggle);
      await tester.tap(toggle);
      await tester.pumpAndSettle();
      expect(inPanel('Xem tất cả 7 tin đã ghim'), findsOneWidget);
      expect(inPanel('Ghim thử 2'), findsNothing);
      expect(
        find.byKey(const ValueKey('composer-message-input')),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 300));
    },
  );
}

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/chat_rich_actions.dart';

class _ScheduleApi extends DemoApi {
  final creates = <(String, Json)>[];
  final deletes = <String>[];
  bool rejectFirst = true;

  _ScheduleApi() {
    scheduledChats[1] = [
      {
        'id': 777,
        'channelId': 0,
        'text': 'Lịch của kênh chung',
        'sendAt': DateTime.now()
            .add(const Duration(hours: 2))
            .toUtc()
            .toIso8601String(),
      },
    ];
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && path.endsWith('/scheduled-messages')) {
      creates.add((path, {...body!}));
      if (rejectFirst) {
        rejectFirst = false;
        throw StateError('fixture retry');
      }
    }
    if (method == 'DELETE' && path.contains('/scheduled-messages/')) {
      deletes.add(path);
    }
    return super.request(method, path, body);
  }
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  if (target.evaluate().isEmpty) {
    await tester.scrollUntilVisible(
      target,
      110,
      scrollable: find.byType(Scrollable).first,
    );
  } else {
    await tester.ensureVisible(target);
  }
  await tester.pumpAndSettle();
  await tester.tap(target.hitTestable());
  await tester.pumpAndSettle();
}

void main() {
  for (final (locale, title, create, cancel, failed) in [
    (
      'en',
      'Schedule a message',
      'Schedule message',
      'Cancel scheduled message',
      'Could not update scheduled messages. Try again.',
    ),
    ('zh', '定时发送', '创建定时消息', '取消定时消息', '无法更新定时消息，请重试。'),
    ('ja', 'メッセージの送信予約', '送信を予約', '送信予約を取り消す', '送信予約を更新できませんでした。もう一度お試しください。'),
    (
      'ko',
      '메시지 예약 전송',
      '메시지 예약',
      '예약 전송 취소',
      '예약 메시지를 업데이트하지 못했습니다. 다시 시도해 주세요.',
    ),
  ]) {
    testWidgets('CH-05f schedule controls and error follow $locale', (
      tester,
    ) async {
      final api = _ScheduleApi();
      await tester.pumpWidget(
        UiTranslations(
          locale: locale,
          messages: const {},
          child: MaterialApp(
            home: Scaffold(
              body: Builder(
                builder: (context) => TextButton(
                  onPressed: () => showScheduledChat(
                    context,
                    api: api,
                    roomId: 1,
                    channelId: 0,
                    draft: 'Fixture draft',
                  ),
                  child: const Text('Open schedule'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open schedule'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 250));
      await tester.pumpAndSettle();

      expect(find.text(title), findsOneWidget);
      expect(find.byTooltip(cancel), findsOneWidget);
      await _tap(tester, find.widgetWithText(FilledButton, create));
      expect(find.text(failed), findsOneWidget);
      expect(find.textContaining('fixture retry'), findsNothing);
      expect(find.text('Fixture draft'), findsOneWidget);
      expect(api.creates, hasLength(1));
      expect(api.deletes, isEmpty);
    });
  }

  testWidgets(
    'CH-05f compact schedule retries in the same channel and confirms cancellation',
    (tester) async {
      tester.view.physicalSize = const Size(320, 590);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      final dispatcher = tester.binding.platformDispatcher;
      dispatcher.textScaleFactorTestValue = 1.6;
      addTearDown(dispatcher.clearTextScaleFactorTestValue);
      final api = _ScheduleApi();
      const text =
          'Nội dung cần gửi đúng thời gian đã chọn trong kênh Thiết kế';
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: Builder(
              builder: (context) => TextButton(
                onPressed: () => showScheduledChat(
                  context,
                  api: api,
                  roomId: 1,
                  channelId: 5,
                  draft: text,
                ),
                child: const Text('Open schedule'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('Open schedule'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(milliseconds: 200));
      await tester.pumpAndSettle();
      expect(find.text('Lịch của kênh chung'), findsNothing);
      final create = find.widgetWithText(FilledButton, 'Tạo lịch gửi');
      await _tap(tester, create);
      expect(api.creates, hasLength(1));
      expect(api.scheduledChats[1], hasLength(1));
      expect(tester.getSize(create).height, greaterThanOrEqualTo(48));

      await _tap(tester, create);
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 220));
      }
      await tester.pumpAndSettle();
      expect(api.creates, hasLength(2));
      final first = api.creates.first;
      final retry = api.creates.last;
      expect(first.$1, '/api/conversations/1/scheduled-messages');
      expect(retry.$1, first.$1);
      expect(retry.$2, first.$2);
      expect(retry.$2['clientId'], isNotEmpty);
      expect(retry.$2['channelId'], 5);
      expect(retry.$2['text'], text);
      expect(DateTime.parse(retry.$2['sendAt'] as String).isUtc, isTrue);

      final schedule = api.scheduledChats[1]!.singleWhere(
        (row) => row['channelId'] == 5,
      );
      final item = find.byKey(ValueKey("scheduled-message-${schedule['id']}"));
      await tester.scrollUntilVisible(
        item,
        140,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.pumpAndSettle();
      expect(
        find.descendant(of: item, matching: find.text(text)),
        findsOneWidget,
      );
      expect(
        find.descendant(
          of: item,
          matching: find.text(
            chatDateTime(
              tester.element(item),
              DateTime.parse(schedule['sendAt'] as String),
            ),
          ),
        ),
        findsOneWidget,
      );
      final cancel = find.descendant(
        of: item,
        matching: find.byTooltip('Hủy lịch gửi'),
      );
      expect(tester.getSize(cancel).shortestSide, greaterThanOrEqualTo(44));
      await _tap(tester, cancel);
      await tester.tap(find.text('Không'));
      await tester.pumpAndSettle();
      expect(api.deletes, isEmpty);
      await _tap(tester, cancel);
      await tester.tap(find.text('Hủy lịch'));
      for (var i = 0; i < 3; i++) {
        await tester.pump(const Duration(milliseconds: 220));
      }
      await tester.pumpAndSettle();
      expect(api.deletes, [
        '/api/conversations/1/scheduled-messages/${schedule['id']}',
      ]);
      expect(api.scheduledChats[1]!.single['id'], 777);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(milliseconds: 400));
    },
  );
}

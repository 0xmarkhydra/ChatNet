import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/call_history_screen.dart';
import 'package:soco/demo.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/chat_information_sheet.dart';
import 'package:soco/state/app_providers.dart';

class _TwoRoomCallsApi extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final result = await super.request(method, path, body);
    if (method != 'GET' || Uri.parse(path).path != '/api/calls/history') {
      return result;
    }
    final calls = objects(result);
    return [
      ...calls,
      {...calls.single, 'id': 'other-room-call', 'conversationId': 99},
    ];
  }
}

Future<void> _pump(
  WidgetTester tester,
  Api api,
  int? conversationId, {
  String? title,
  VoidCallback? onBack,
  VoidCallback? onStartCall,
}) => tester.pumpWidget(
  ProviderScope(
    overrides: [apiProvider.overrideWithValue(api)],
    child: MaterialApp(
      home: Scaffold(
        body: CallHistoryScreen(
          api: api,
          conversationId: conversationId,
          conversationTitle: title,
          onBack: onBack,
          onStartCall: onStartCall,
          onOpenConversation: (_) {},
        ),
      ),
    ),
  ),
);

void main() {
  testWidgets('MSG-012 call history can be scoped to one conversation', (
    tester,
  ) async {
    final api = _TwoRoomCallsApi();
    await _pump(tester, api, null);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('call-history-row-demo-call-1')),
      findsOne,
    );
    expect(
      find.byKey(const ValueKey('call-history-row-other-room-call')),
      findsOne,
    );

    await tester.pumpWidget(const SizedBox.shrink());
    await _pump(tester, api, 2);
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('call-history-row-demo-call-1')),
      findsOne,
    );
    expect(
      find.byKey(const ValueKey('call-history-row-other-room-call')),
      findsNothing,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('UP-07 scoped history has a page header and two filters', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    var backs = 0;
    final api = _TwoRoomCallsApi();
    await _pump(tester, api, 2, title: 'Maya Chen', onBack: () => backs++);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('call-history-scope-header')), findsOne);
    expect(find.byKey(const ValueKey('calls-statistics')), findsNothing);
    expect(find.text('Trong hội thoại · Maya Chen'), findsOne);
    final back = find.byKey(const ValueKey('call-history-scope-back'));
    expect(tester.getSize(back), const Size.square(44));
    for (final key in ['all', 'missed']) {
      final chip = find.byKey(ValueKey('call-history-scope-filter-$key'));
      expect(tester.getSize(chip).height, greaterThanOrEqualTo(44));
    }
    expect(find.textContaining('Nhỡ ('), findsOne);
    await tester.tap(back);
    expect(backs, 1);
    expect(tester.takeException(), isNull);
  });

  testWidgets('UP-07 an empty conversation offers the first call', (
    tester,
  ) async {
    var calls = 0;
    final api = _TwoRoomCallsApi();
    await _pump(
      tester,
      api,
      404,
      title: 'Maya Chen',
      onStartCall: () => calls++,
    );
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Chưa có cuộc gọi nào với Maya Chen. Lịch sử sẽ xuất hiện tại đây sau cuộc gọi đầu tiên.',
      ),
      findsOne,
    );
    await tester.tap(find.byKey(const ValueKey('call-history-scope-call')));
    expect(calls, 1);
    expect(tester.takeException(), isNull);
  });

  test('MSG-012 chat information offers call history', () {
    expect(ChatInfoAction.values, contains(ChatInfoAction.callHistory));
  });

  for (final locale in ['vi', 'en', 'zh', 'ja', 'ko']) {
    testWidgets('MSG-012 call history label exists in $locale', (tester) async {
      late BuildContext captured;
      await tester.pumpWidget(
        UiTranslations(
          messages: const {},
          locale: locale,
          child: Builder(
            builder: (context) {
              captured = context;
              return const SizedBox();
            },
          ),
        ),
      );
      for (final key in [
        'chat.callHistory',
        'calls.history.inConversation',
        'calls.history.filterAll',
        'calls.history.filterMissed',
        'calls.history.emptyWith',
        'calls.history.emptyConversation',
        'calls.history.callNow',
      ]) {
        expect(tr(captured, key), isNot(key));
      }
    });
  }
}

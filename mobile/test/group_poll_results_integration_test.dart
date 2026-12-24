import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/chat_rich_actions.dart';
import 'package:soco/state/app_providers.dart';

class _PollApi extends DemoApi {
  _PollApi({required bool voted, List<num>? counts}) {
    groupActivities[1] = [
      {
        'id': 401,
        'kind': 'poll',
        'body': 'Tối nay cả nhóm ăn ở đâu?',
        'options': <String>[
          'Một lựa chọn có tên dài để đọc được trên màn hình rất hẹp',
          'Quán B',
          'Quán C',
        ],
        'counts': counts ?? (voted ? <int>[4, 2, 0] : <int>[0, 0, 0]),
        'myVote': voted ? 0 : null,
      },
    ];
  }

  final votes = <(String, Json?)>[];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && path.endsWith('/vote')) votes.add((path, body));
    return super.request(method, path, body);
  }
}

Finder _row(int index) => find.byKey(ValueKey('group-poll-401-$index'));
Finder _within(int index, Finder child) =>
    find.descendant(of: _row(index), matching: child);

Future<void> _open(WidgetTester tester, _PollApi api) async {
  tester.view.physicalSize = const Size(320, 600);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final dispatcher = tester.binding.platformDispatcher;
  dispatcher.textScaleFactorTestValue = 1.6;
  addTearDown(dispatcher.clearTextScaleFactorTestValue);

  await tester.pumpWidget(
    ProviderScope(
      overrides: [apiProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => showGroupActivities(
                context,
                api: api,
                roomId: 1,
                focusId: 401,
              ),
              child: const Text('Open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('Open'));
  await tester.pumpAndSettle();
  await tester.pump(const Duration(milliseconds: 240));
  await tester.pumpAndSettle();
  await tester.scrollUntilVisible(
    _row(0),
    140,
    scrollable: find.byType(Scrollable).last,
  );
  await tester.pumpAndSettle();
}

void _expectResult(
  WidgetTester tester,
  int index,
  int count,
  int percent,
  double ratio,
) {
  expect(_within(index, find.text('$count phiếu')), findsOneWidget);
  expect(_within(index, find.text('$percent%')), findsOneWidget);
  final indicator = tester.widget<LinearProgressIndicator>(
    _within(index, find.byType(LinearProgressIndicator)),
  );
  expect(indicator.value, closeTo(ratio, .0001));
  expect(tester.getSize(_row(index)).height, greaterThanOrEqualTo(44));
}

void main() {
  testWidgets('CH-06d uses true shares and keeps single-vote replacement', (
    tester,
  ) async {
    final api = _PollApi(voted: true);
    await _open(tester, api);
    expect(find.text('Tối nay cả nhóm ăn ở đâu?'), findsOneWidget);
    _expectResult(tester, 0, 4, 67, 4 / 6);
    _expectResult(tester, 1, 2, 33, 2 / 6);
    _expectResult(tester, 2, 0, 0, 0);
    expect(
      tester
          .widget<OutlinedButton>(_within(0, find.byType(OutlinedButton)))
          .onPressed,
      isNull,
    );
    expect(find.text('6 lượt bình chọn'), findsOneWidget);
    await tester.ensureVisible(_row(1));
    await tester.pumpAndSettle();
    await tester.tap(_row(1).hitTestable());
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pump(const Duration(milliseconds: 200));
    await tester.pumpAndSettle();
    expect(api.votes.single.$1, '/api/conversations/1/activities/401/vote');
    expect(api.votes.single.$2, {'optionIndex': 1});
    _expectResult(tester, 0, 3, 50, .5);
    _expectResult(tester, 1, 3, 50, .5);
    _expectResult(tester, 2, 0, 0, 0);
    expect(
      tester
          .widget<OutlinedButton>(_within(1, find.byType(OutlinedButton)))
          .onPressed,
      isNull,
    );
    expect(find.text('6 lượt bình chọn'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('CH-06d a poll with no votes does not manufacture percentages', (
    tester,
  ) async {
    final api = _PollApi(voted: false);
    await _open(tester, api);
    for (var i = 0; i < 3; i++) {
      _expectResult(tester, i, 0, 0, 0);
    }
    expect(find.text('0 lượt bình chọn'), findsOneWidget);
    expect(api.votes, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('CH-06d invalid counts do not affect the valid result', (
    tester,
  ) async {
    final api = _PollApi(voted: false, counts: [double.nan, 3, -1, 50]);
    await _open(tester, api);
    _expectResult(tester, 0, 0, 0, 0);
    _expectResult(tester, 1, 3, 100, 1);
    _expectResult(tester, 2, 0, 0, 0);
    expect(find.text('3 lượt bình chọn'), findsOneWidget);
    expect(api.votes, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });
}

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';

import 'mobile_parity_test.dart' show openDirectChat, openMobile;

class _PaginationApi extends DemoApi {
  _PaginationApi() {
    preferences['autoTranslate'] = false;
    rooms.singleWhere((room) => room['id'] == 2)['unreadCount'] = 0;
    messages[2] = List.generate(
      203,
      (i) => message(1000 + i, 2, 2, 'Linh Nguyễn', 'History ${1000 + i}'),
    );
  }

  bool captureOlder = false;
  final olderReads = <String>[];
  final olderResponse = Completer<List<Json>>();

  Json row(int id) =>
      messages[2]!.singleWhere((message) => message['id'] == id);

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final uri = Uri.parse(path);
    if (captureOlder &&
        method == 'GET' &&
        uri.path == '/api/conversations/2/messages' &&
        uri.queryParameters.containsKey('before')) {
      olderReads.add(path);
      return olderResponse.future;
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final noProgress in [false, true]) {
    testWidgets(
      'older history merges by ID and stops: no progress=$noProgress',
      (tester) async {
        final api = _PaginationApi();
        addTearDown(api.dispose);
        tester.binding.platformDispatcher.accessibilityFeaturesTestValue =
            const FakeAccessibilityFeatures(disableAnimations: true);
        addTearDown(
          tester.binding.platformDispatcher.clearAccessibilityFeaturesTestValue,
        );
        await openMobile(tester, api);
        await openDirectChat(tester);
        api.captureOlder = true;
        final timeline = find.byKey(const ValueKey('timeline-2-0-latest'));
        expect(timeline, findsOneWidget);

        // Reach the oldest edge while the page response remains pending.
        for (
          var attempt = 0;
          attempt < 35 && api.olderReads.isEmpty;
          attempt++
        ) {
          await tester.drag(timeline, const Offset(0, 2200));
          await tester.pump(const Duration(milliseconds: 160));
        }
        expect(api.olderReads, hasLength(1));
        final query = Uri.parse(api.olderReads.single).queryParameters;
        expect(query['before'], '1003');
        expect(query['limit'], '80');
        expect(query['channelId'], '0');
        for (var attempt = 0; attempt < 3; attempt++) {
          await tester.drag(timeline, const Offset(0, -150));
          await tester.pump(const Duration(milliseconds: 160));
          await tester.drag(timeline, const Offset(0, 2200));
          await tester.pump(const Duration(milliseconds: 160));
        }
        expect(api.olderReads, hasLength(1));
        final loading = find.text('Đang tải…');
        expect(loading, findsOneWidget);
        await tester.tap(loading);
        await tester.pump(const Duration(milliseconds: 160));
        expect(api.olderReads, hasLength(1));

        api.olderResponse.complete(
          noProgress
              ? List.generate(
                  80,
                  (_) => {...api.row(1003), 'text': 'Stale overlap'},
                )
              : [
                  api.row(1002),
                  api.row(1000),
                  {...api.row(1003), 'text': 'Stale overlap'},
                  api.row(1001),
                  api.row(1001),
                ],
        );
        await tester.pumpAndSettle();
        await tester.drag(timeline, const Offset(0, 2200));
        await tester.pumpAndSettle();

        final firstId = noProgress ? 1003 : 1000;
        final visibleRows = [
          for (var id = firstId; id <= 1004; id++)
            find.byKey(ValueKey('chat-message-$id')),
        ];
        for (final row in visibleRows) {
          expect(row, findsOneWidget);
        }
        for (var i = 1; i < visibleRows.length; i++) {
          expect(
            tester.getCenter(visibleRows[i - 1]).dy,
            lessThan(tester.getCenter(visibleRows[i]).dy),
          );
        }
        expect(find.text('History 1003'), findsOneWidget);
        expect(find.text('Stale overlap'), findsNothing);
        expect(find.text('Tải thêm tin nhắn cũ'), findsNothing);
        for (var attempt = 0; attempt < 3; attempt++) {
          await tester.drag(timeline, const Offset(0, -150));
          await tester.pumpAndSettle();
          await tester.drag(timeline, const Offset(0, 2200));
          await tester.pumpAndSettle();
        }
        expect(api.olderReads, hasLength(1));
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox.shrink());
        await tester.pumpAndSettle();
      },
    );
  }
}

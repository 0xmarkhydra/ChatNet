import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/presentation/conversation_list_presenter.dart';

import 'message_screen_parity_test.dart' show openChatParityDemo;

const _firstPage = '/api/conversations?limit=25';
const _nextPage = '/api/conversations?limit=25&offset=25';

class _PagingApi extends DemoApi {
  final inboxRequests = <String>[];
  final failNextPage = Completer<void>();
  bool _waitingForFailure = true;

  final first = [
    for (var index = 1; index <= 25; index++)
      <String, dynamic>{
        'id': 100 + index,
        'type': 'direct',
        'name': 'Fixture room $index',
        'memberCount': 2,
        'unreadCount': 0,
        'online': false,
        'createdAt': '2026-12-15T12:00:00Z',
        'lastMessage': 'Preview $index',
        'lastMessageAt': DateTime.utc(
          2026,
          12,
          15,
          12,
          0,
          30 - index,
        ).toIso8601String(),
      },
  ];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path.startsWith(_firstPage)) {
      inboxRequests.add(path);
      if (path == _firstPage) return first;
      if (path != _nextPage) throw StateError('Unexpected inbox path: $path');
      if (_waitingForFailure) {
        _waitingForFailure = false;
        await failNextPage.future;
        throw const ApiError('Synthetic paging failure', 503);
      }
      return [
        {...first.first, 'name': 'Page must not overwrite room one'},
        {
          ...first.first,
          'id': 201,
          'name': 'Next page fixture',
          'pinnedAt': '2026-12-15T12:00:00Z',
        },
      ];
    }
    return super.request(method, path, body);
  }
}

void main() {
  test('inbox merge keeps raw room metadata and cached overlaps', () {
    final cached = <Json>[
      {
        'id': 1,
        'name': 'Cached group',
        'avatarUrl': 'https://example.invalid/one.png?sig=abc',
        'avatarMembers': ['one', 'two'],
        'pinnedAt': '2026-12-11T12:00:00Z',
        'lastMessageAt': '2026-12-11T12:00:00Z',
        'manualUnread': true,
        'serverExtension': {'futureField': 7},
      },
      {'id': 2, 'name': 'Old room', 'lastMessageAt': '2026-12-12T12:00:00Z'},
    ];
    final replaced = <String, dynamic>{
      'id': 2,
      'name': 'Fresh room',
      'lastMessageAt': '2026-12-15T12:00:00Z',
    };
    final fresh = [replaced];
    final refreshed = mergeInboxRefresh(cached, fresh);
    expect(refreshed, [cached.first, replaced]);
    expect(refreshed.first, same(cached.first));
    expect(refreshed.first['avatarUrl'], cached.first['avatarUrl']);
    expect(refreshed.first['avatarMembers'], ['one', 'two']);
    expect(refreshed.first['manualUnread'], isTrue);
    expect(refreshed.first['serverExtension'], {'futureField': 7});
    expect(cached[1]['name'], 'Old room');

    final newer = <String, dynamic>{
      'id': 3,
      'name': 'More recent fourth-page fixture',
      'lastMessageAt': '2026-12-16T12:00:00Z',
    };
    final page = [
      {...replaced, 'name': 'Overlap must not replace fresh row'},
      newer,
    ];
    final next = appendInboxPage(refreshed, page);
    expect(next, [cached.first, newer, replaced]);
    expect(next.last, same(replaced));
    expect(page.first['name'], 'Overlap must not replace fresh row');
  });

  testWidgets('inbox paging keeps visible rooms and retries the same offset', (
    tester,
  ) async {
    final api = _PagingApi();
    await openChatParityDemo(tester, api);
    final rail = find.byKey(const ValueKey('mobile-avatar-rail'));
    final scrollable = find.descendant(
      of: rail,
      matching: find.byType(Scrollable),
    );
    final position = tester.state<ScrollableState>(scrollable).position;
    expect(api.inboxRequests, [_firstPage]);
    expect(find.text('Fixture room 1'), findsOneWidget);

    position.jumpTo(position.maxScrollExtent);
    await tester.pump();
    expect(api.inboxRequests, [_firstPage, _nextPage]);

    // Leave the scroll threshold while the response is pending so the
    // existing near-end listener cannot immediately retry after failure.
    position.jumpTo(0);
    await tester.pump();
    api.failNextPage.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 250));
    expect(api.inboxRequests, [_firstPage, _nextPage]);
    expect(find.textContaining('Synthetic paging failure'), findsOneWidget);
    expect(find.text('Fixture room 1'), findsOneWidget);
    expect(find.text('Next page fixture'), findsNothing);

    position.jumpTo(position.maxScrollExtent);
    await tester.pumpAndSettle();
    expect(api.inboxRequests, [_firstPage, _nextPage, _nextPage]);

    position.jumpTo(0);
    await tester.pumpAndSettle();
    expect(find.text('Next page fixture'), findsOneWidget);
    expect(find.text('Fixture room 1'), findsOneWidget);
    expect(find.text('Page must not overwrite room one'), findsNothing);
    expect(api.inboxRequests, [_firstPage, _nextPage, _nextPage]);
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
  });
}

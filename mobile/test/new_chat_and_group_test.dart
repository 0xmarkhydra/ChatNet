import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/group_members_screen.dart';
import 'package:soco/features/chat/presentation/new_chat_screen.dart';

class _Api extends DemoApi {
  final writes = <(String, String, Json?)>[];
  String myRole = 'owner';
  bool failDelete = false;
  late final members = <Json>[
    {'id': user['id'], 'username': 'me', 'displayName': 'Me', 'role': myRole},
    {
      'id': 902,
      'username': 'minhanh',
      'displayName': 'Minh Anh',
      'role': 'admin',
      'online': true,
    },
    {'id': 903, 'username': 'maya', 'displayName': 'Maya', 'role': 'member'},
  ];

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method != 'GET') writes.add((method, path, body));
    if (path == '/api/friends') return members.skip(1).toList();
    if (path == '/api/conversations/direct' ||
        path == '/api/conversations/groups') {
      return {'id': 50, 'name': 'New', 'type': 'group'};
    }
    if (path.startsWith('/api/conversations/7/members')) {
      if (method == 'DELETE' && failDelete) throw const ApiError('offline');
      return method == 'GET' ? members : <String, dynamic>{};
    }
    return super.request(method, path, body);
  }
}

void main() {
  Object? result;

  Future<void> open(WidgetTester tester, Widget page, {double w = 390}) async {
    result = null;
    tester.view.physicalSize = Size(w, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async => result = await Navigator.of(
              context,
            ).push<Object?>(MaterialPageRoute(builder: (_) => page)),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
  }

  Finder k(String key) => find.byKey(ValueKey(key));

  Future<void> tap(WidgetTester tester, String key) async {
    // Rows far down the list are built only when scrolled to.
    if (k(key).evaluate().isEmpty) {
      await tester.scrollUntilVisible(
        k(key),
        200,
        scrollable: find.byType(Scrollable).first,
      );
    }
    await tester.ensureVisible(k(key));
    await tester.pumpAndSettle();
    await tester.tap(k(key));
    await tester.pumpAndSettle();
  }

  testWidgets('a friend row starts a direct chat and returns the room', (
    tester,
  ) async {
    final api = _Api();
    await open(tester, NewChatScreen(api: api));
    await tester.enterText(k('new-chat-search'), 'may');
    await tester.pumpAndSettle();
    expect(k('new-chat-minhanh'), findsNothing);
    await tap(tester, 'new-chat-maya');
    expect(api.writes.single.$2, '/api/conversations/direct');
    expect(api.writes.single.$3, {'username': 'maya'});
    expect((result! as Json)['id'], 50);
  });

  testWidgets('an unknown username can be messaged directly', (tester) async {
    final api = _Api();
    await open(tester, NewChatScreen(api: api));
    await tester.enterText(k('new-chat-search'), '@Kenji');
    await tester.pumpAndSettle();
    await tap(tester, 'new-chat-username');
    expect(api.writes.single.$3, {'username': 'Kenji'});
  });

  for (final width in [320.0, 390.0]) {
    testWidgets('creating a group needs a name and a member at $width', (
      tester,
    ) async {
      final api = _Api();
      await open(tester, NewChatScreen(api: api), w: width);
      await tap(tester, 'new-chat-group');
      FilledButton submit() =>
          tester.widget<FilledButton>(k('create-group-submit'));
      expect(submit().onPressed, isNull);
      await tap(tester, 'create-group-maya');
      await tap(tester, 'create-group-minhanh');
      await tap(tester, 'create-group-picked-minhanh');
      expect(submit().onPressed, isNull);
      await tester.enterText(k('create-group-name'), ' Kyoto ');
      await tester.pumpAndSettle();
      await tap(tester, 'create-group-submit');
      expect(api.writes.single.$2, '/api/conversations/groups');
      expect(api.writes.single.$3, {
        'name': 'Kyoto',
        'usernames': ['maya'],
      });
      expect((result! as Json)['id'], 50);
      expect(tester.takeException(), isNull);
    });
  }

  GroupMembersScreen group(_Api api) =>
      GroupMembersScreen(api: api, conversation: {'id': 7, 'name': 'Tokyo'});

  testWidgets('removing a member asks first', (tester) async {
    final api = _Api();
    await open(tester, group(api));
    await tap(tester, 'group-member-options-903');
    await tap(tester, 'group-member-action-remove');
    expect(k('group-confirm-sheet'), findsOneWidget);
    expect(api.writes, isEmpty);
    await tap(tester, 'group-confirm-action');
    expect(api.writes.single.$1, 'DELETE');
    expect(api.writes.single.$2, '/api/conversations/7/members/903');
  });

  testWidgets('a plain member can only leave', (tester) async {
    final api = _Api()..myRole = 'member';
    await open(tester, group(api));
    expect(k('group-invites-open'), findsNothing);
    expect(k('group-member-options-903'), findsNothing);
    await tap(tester, 'group-leave');
    expect(api.writes, isEmpty);
    await tap(tester, 'group-confirm-action');
    expect(
      api.writes.single.$2,
      '/api/conversations/7/members/${api.user['id']}',
    );
    expect(result, isTrue);
  });

  testWidgets('opened to leave, it asks at once and cancelling goes back', (
    tester,
  ) async {
    final api = _Api()..myRole = 'member';
    final page = GroupMembersScreen(
      api: api,
      conversation: const {'id': 7, 'name': 'Tokyo'},
      leaveOnOpen: true,
    );
    await open(tester, page);
    expect(k('group-confirm-sheet'), findsOneWidget);
    await tester.tapAt(const Offset(20, 20));
    await tester.pumpAndSettle();
    expect(find.byType(GroupMembersScreen), findsNothing);
    expect(result, isNull);
    expect(api.writes, isEmpty);

    await open(tester, page);
    await tap(tester, 'group-confirm-action');
    expect(api.writes.single.$1, 'DELETE');
    expect(find.byType(GroupMembersScreen), findsNothing);
    expect(result, isTrue);
  });

  testWidgets('an owner picks an heir before leaving', (tester) async {
    final api = _Api();
    await open(tester, group(api));
    await tap(tester, 'group-leave');
    expect(
      tester.widget<FilledButton>(k('group-confirm-action')).onPressed,
      isNull,
    );
    await tap(tester, 'group-heir-902');
    await tap(tester, 'group-confirm-action');
    expect(api.writes.map((write) => write.$1), ['PATCH', 'DELETE']);
    expect(api.writes.first.$2, '/api/conversations/7/members/902');
    expect(api.writes.first.$3, {'role': 'owner'});
    expect(result, isTrue);
  });

  testWidgets('a failed leave keeps the screen and shows the error', (
    tester,
  ) async {
    final api = _Api()
      ..myRole = 'member'
      ..failDelete = true;
    await open(tester, group(api));
    await tap(tester, 'group-leave');
    await tap(tester, 'group-confirm-action');
    expect(result, isNull);
    expect(find.textContaining('offline'), findsOneWidget);
  });
}

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:soco/app.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/localization.dart';
import 'package:soco/presentation/friend_list_presenter.dart';
import 'package:soco/state/app_providers.dart';

class ManySearchResultsApi extends DemoApi {
  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' && path.startsWith('/api/users/search?')) {
      return Future.value([
        for (var i = 1; i <= 6; i++)
          {
            'id': i + 10,
            'username': 'person$i',
            'displayName': 'Person $i',
            'online': false,
          },
      ]);
    }
    return super.request(method, path, body);
  }
}

class LostFriendResponseApi extends DemoApi {
  bool failRefresh = false;
  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (failRefresh && method == 'GET' && path == '/api/friends/requests') {
      throw StateError('refresh unavailable');
    }
    if (method == 'POST' && path == '/api/friends/4') {
      await super.request(method, path, body);
      throw StateError('connection lost after write');
    }
    return super.request(method, path, body);
  }
}

class BlockedChatApi extends DemoApi {
  final calls = <String>[];
  bool hasExisting = true;

  BlockedChatApi() {
    friends.firstWhere((p) => p['id'] == 2)['blockedByMe'] = true;
  }

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (path.startsWith('/api/conversations?type=direct&q=')) {
      calls.add('$method $path');
      return hasExisting
          ? [
              {'id': 88, 'type': 'direct', 'otherUserId': 99, 'name': 'Wrong'},
              {
                'id': 42,
                'type': 'direct',
                'otherUserId': 2,
                'name': 'Linh Nguyễn',
              },
            ]
          : <Json>[];
    }
    if (path == '/api/conversations/direct') calls.add('$method $path');
    return super.request(method, path, body);
  }
}

class UnavailableMetadataApi extends DemoApi {
  int writes = 0;
  bool malformed = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' && path == '/api/contacts') {
      if (malformed) {
        return Future.value([
          {'id': 2, 'nickname': 'Saved', 'favorite': false},
        ]);
      }
      return Future.error(StateError('metadata unavailable'));
    }
    if (method == 'PUT' && path.startsWith('/api/contacts/')) writes++;
    return super.request(method, path, body);
  }
}

class LostMetadataResponseApi extends DemoApi {
  bool failReads = false;
  int writes = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'GET' && path == '/api/contacts' && failReads) {
      throw StateError('metadata unavailable');
    }
    if (method == 'PUT' && path.startsWith('/api/contacts/')) {
      writes++;
      await super.request(method, path, body);
      failReads = true;
      throw StateError('response lost');
    }
    return super.request(method, path, body);
  }
}

class MissingMetadataApi extends UnavailableMetadataApi {
  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' && path == '/api/contacts') {
      return Future.value(<Json>[]);
    }
    return super.request(method, path, body);
  }
}

class MetadataRefreshApi extends DemoApi {
  bool failReads = false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' && path == '/api/contacts' && failReads) {
      return Future.error(StateError('metadata unavailable'));
    }
    return super.request(method, path, body);
  }
}

class PendingFriendActionsApi extends ManySearchResultsApi {
  final pending = <int, Completer<dynamic>>{};

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'POST' && RegExp(r'^/api/friends/\d+$').hasMatch(path)) {
      return pending
          .putIfAbsent(int.parse(path.split('/').last), Completer.new)
          .future;
    }
    return super.request(method, path, body);
  }
}

class OverlappingFriendRefreshApi extends ManySearchResultsApi {
  final actions = <int, Completer<void>>{};
  final sent = <int>{};
  final refreshStarted = Completer<void>();
  final releaseRefresh = Completer<void>();

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    if (method == 'POST' && RegExp(r'^/api/friends/\d+$').hasMatch(path)) {
      final id = int.parse(path.split('/').last);
      await actions.putIfAbsent(id, Completer.new).future;
      sent.add(id);
      return <String, dynamic>{};
    }
    if (method == 'GET' && path == '/api/friends/requests') {
      final snapshot = [
        for (final id in sent)
          {
            'id': id,
            'username': 'person${id - 10}',
            'displayName': 'Person ${id - 10}',
            'online': false,
            'status': 'pending',
            'direction': 'outgoing',
          },
      ];
      if (sent.length == 1 && !refreshStarted.isCompleted) {
        refreshStarted.complete();
        await releaseRefresh.future;
      }
      return snapshot;
    }
    return super.request(method, path, body);
  }
}

Future<void> openContacts(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-contacts')));
  await tester.pumpAndSettle();
  for (
    var i = 0;
    i < 30 && find.byKey(const ValueKey('friend-row-2')).evaluate().isEmpty;
    i++
  ) {
    await tester.pump(const Duration(milliseconds: 100));
  }
  expect(find.byKey(const ValueKey('friend-row-2')), findsOneWidget);
}

void main() {
  testWidgets('contacts navigation remains usable with large text', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 568);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(
              context,
            ).copyWith(textScaler: const TextScaler.linear(2)),
            child: child!,
          ),
          home: ContactsScreen(
            api: api,
            query: '',
            onOpenConversation: (_) {},
            onAddFriend: () {},
            onCreateGroup: () {},
            onScanQr: () {},
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    await tester.ensureVisible(find.byKey(const ValueKey('contacts-tab-3')));
    await tester.tap(find.byKey(const ValueKey('contacts-tab-3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('calls-statistics')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('metadata draft survives a failed pre-save refresh', (
    tester,
  ) async {
    final api = MetadataRefreshApi();
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đặt biệt danh'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('contact-edit-nickname')),
      'Bản nháp',
    );
    api.failReads = true;
    await tester.tap(find.text('Lưu').last);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    api.failReads = false;
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đặt biệt danh'));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('contact-edit-nickname')),
          )
          .initialValue,
      'Bản nháp',
    );
  });

  testWidgets('conflicting nickname keeps server value and draft', (
    tester,
  ) async {
    final api = DemoApi();
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đặt biệt danh'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('contact-edit-nickname')),
      'Bản nháp',
    );
    api.contactMetadata[2]!['nickname'] = 'Tên từ web';
    await tester.tap(find.text('Lưu').last);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.contactMetadata[2]?['nickname'], 'Tên từ web');
    expect(
      find.text(
        'Thông tin đã thay đổi. Bản nháp được giữ; hãy kiểm tra rồi thử lại.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đặt biệt danh'));
    await tester.pumpAndSettle();
    expect(
      tester
          .widget<TextFormField>(
            find.byKey(const ValueKey('contact-edit-nickname')),
          )
          .initialValue,
      'Bản nháp',
    );
  });

  testWidgets('editing a nickname preserves a note changed while editing', (
    tester,
  ) async {
    final api = DemoApi();
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đặt biệt danh'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('contact-edit-nickname')),
      'Tên mới',
    );
    api.contactMetadata[2]!['note'] = 'Ghi chú từ web';
    await tester.tap(find.text('Lưu').last);
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.contactMetadata[2]?['nickname'], 'Tên mới');
    expect(api.contactMetadata[2]?['note'], 'Ghi chú từ web');
  });

  testWidgets('pinning does not undo a pin made on the web', (tester) async {
    final api = DemoApi();
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    api.contactMetadata[2] = {...api.contactMetadata[2]!, 'favorite': true};
    await tester.tap(find.text('Ghim'));
    for (var i = 0; i < 30; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.contactMetadata[2]?['favorite'], isTrue);
  });

  testWidgets(
    'missing real contact metadata is not overwritten with defaults',
    (tester) async {
      final api = MissingMetadataApi();
      await openContacts(tester, api);
      await tester.tap(find.byKey(const ValueKey('friend-row-2')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ghim'));
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(api.writes, 0);
    },
  );

  testWidgets('incomplete metadata cannot overwrite missing fields', (
    tester,
  ) async {
    final api = UnavailableMetadataApi()..malformed = true;
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghim'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.writes, 0);
  });

  testWidgets(
    'lost metadata response blocks repeat writes until reconciliation',
    (tester) async {
      final api = LostMetadataResponseApi();
      await openContacts(tester, api);
      for (var attempt = 0; attempt < 2; attempt++) {
        await tester.tap(find.byKey(const ValueKey('friend-row-2')));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Ghim'));
        for (var i = 0; i < 20; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
      }
      expect(api.writes, 1);
    },
  );

  testWidgets('metadata load failure prevents overwriting contact details', (
    tester,
  ) async {
    final api = UnavailableMetadataApi();
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghim'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.writes, 0);
    expect(find.text('Không thể cập nhật danh bạ'), findsOneWidget);
  });

  testWidgets('contacts can create a story without online friends', (
    tester,
  ) async {
    final api = DemoApi();
    for (final friend in api.friends) {
      friend['online'] = false;
    }
    await openContacts(tester, api);
    await tester.tap(find.text('Thêm tin'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('story-text-choice')), findsOneWidget);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 200));
    }
  });

  testWidgets('contacts add story opens the story editor', (tester) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.text('Thêm tin'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('story-text-choice')), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    Navigator.of(
      tester.element(find.byKey(const ValueKey('story-text-choice'))),
    ).pop();
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('nav-contacts')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Thêm tin'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('story-text-choice')), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
  });

  testWidgets('blocked friend without a conversation cannot create one', (
    tester,
  ) async {
    final api = BlockedChatApi()..hasExisting = false;
    Json? opened;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Scaffold(
            body: ContactsScreen(
              api: api,
              query: 'linh',
              connectionSearchRequest: 1,
              onOpenConversation: (room) => opened = room,
              onAddFriend: () {},
              onCreateGroup: () {},
              onScanQr: () {},
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.widgetWithText(TextButton, 'Nhắn tin'));
    await tester.pump(const Duration(milliseconds: 500));
    expect(opened, isNull);
    expect(api.calls, [
      'GET /api/conversations?type=direct&q=linhnguyen&limit=100',
    ]);
    expect(find.text('Chưa tìm thấy hội thoại cũ để mở.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('blocked friend opens only the matching existing conversation', (
    tester,
  ) async {
    final api = BlockedChatApi();
    Json? opened;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Scaffold(
            body: ContactsScreen(
              api: api,
              query: 'linh',
              connectionSearchRequest: 1,
              onOpenConversation: (room) => opened = room,
              onAddFriend: () {},
              onCreateGroup: () {},
              onScanQr: () {},
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.widgetWithText(TextButton, 'Nhắn tin'));
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pump();
    expect(opened?['id'], 42);
    expect(api.calls, [
      'GET /api/conversations?type=direct&q=linhnguyen&limit=100',
    ]);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('favorite filter survives language changes', (tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    final api = DemoApi();
    api.contactMetadata[2]!['favorite'] = true;
    for (final (locale, label) in [
      ('vi', 'Yêu thích'),
      ('en', 'Favorite'),
      ('zh', '收藏'),
      ('ja', 'お気に入り'),
      ('ko', '즐겨찾기'),
    ]) {
      await tester.pumpWidget(
        ProviderScope(
          overrides: [apiProvider.overrideWithValue(api)],
          child: UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(
              home: ContactsScreen(
                api: api,
                query: '',
                onOpenConversation: (_) {},
                onAddFriend: () {},
                onCreateGroup: () {},
                onScanQr: () {},
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final filter = find.widgetWithText(FilterChip, label);
      expect(filter, findsOneWidget, reason: locale);
      if (locale == 'vi') {
        await tester.tap(filter);
        await tester.pumpAndSettle();
      }
      expect(
        tester.widget<FilterChip>(filter).selected,
        isTrue,
        reason: locale,
      );
      expect(
        find.byKey(const ValueKey('friend-row-2')),
        findsOneWidget,
        reason: locale,
      );
      expect(
        find.byKey(const ValueKey('friend-row-3')),
        findsNothing,
        reason: locale,
      );
    }
  });

  testWidgets('contact refresh failure is localized', (tester) async {
    for (final (locale, title) in [
      ('vi', 'Không thể cập nhật danh bạ'),
      ('en', 'Could not refresh contacts'),
      ('zh', '无法更新联系人'),
      ('ja', '連絡先を更新できません'),
      ('ko', '연락처를 새로고침할 수 없습니다'),
    ]) {
      final api = LostFriendResponseApi()..failRefresh = true;
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(locale),
          overrides: [apiProvider.overrideWithValue(api)],
          child: UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(
              home: ContactsScreen(
                api: api,
                query: 'hoang',
                connectionSearchRequest: 1,
                onOpenConversation: (_) {},
                onAddFriend: () {},
                onCreateGroup: () {},
                onScanQr: () {},
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(find.text(title), findsOneWidget, reason: locale);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('failed reconciliation blocks a repeated write until refresh', (
    tester,
  ) async {
    final api = LostFriendResponseApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Scaffold(
            body: ContactsScreen(
              api: api,
              query: 'hoang',
              connectionSearchRequest: 1,
              onOpenConversation: (_) {},
              onAddFriend: () {},
              onCreateGroup: () {},
              onScanQr: () {},
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    api.failRefresh = true;
    await tester.tap(find.widgetWithText(TextButton, 'Kết bạn'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.widgetWithText(TextButton, 'Kết bạn'), findsNothing);
    expect(find.text('Thử lại'), findsOneWidget);
    api.failRefresh = false;
    await tester.tap(find.text('Thử lại'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Hủy lời mời'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('friend state is reconciled after a lost write response', (
    tester,
  ) async {
    final api = LostFriendResponseApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: Scaffold(
            body: ContactsScreen(
              api: api,
              query: 'hoang',
              connectionSearchRequest: 1,
              onOpenConversation: (_) {},
              onAddFriend: () {},
              onCreateGroup: () {},
              onScanQr: () {},
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.tap(find.widgetWithText(TextButton, 'Kết bạn'));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Hủy lời mời'), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Kết bạn'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('overlapping friend updates refresh both server results', (
    tester,
  ) async {
    final api = OverlappingFriendRefreshApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: ContactsScreen(
            api: api,
            query: 'person',
            connectionSearchRequest: 1,
            onOpenConversation: (_) {},
            onAddFriend: () {},
            onCreateGroup: () {},
            onScanQr: () {},
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    Finder action(String name) {
      final row = find
          .ancestor(of: find.text(name), matching: find.byType(InkWell))
          .first;
      return find.descendant(of: row, matching: find.byType(TextButton));
    }

    await tester.tap(action('Person 1'));
    await tester.pump();
    await tester.tap(action('Person 2'));
    await tester.pump();
    api.actions[11]!.complete();
    for (var i = 0; i < 20 && !api.refreshStarted.isCompleted; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.refreshStarted.isCompleted, isTrue);
    api.actions[12]!.complete();
    await tester.pump();
    api.releaseRefresh.complete();
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Hủy lời mời'), findsNWidgets(2));
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('concurrent friend requests keep both actions disabled', (
    tester,
  ) async {
    final api = PendingFriendActionsApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: ContactsScreen(
            api: api,
            query: 'person',
            connectionSearchRequest: 1,
            onOpenConversation: (_) {},
            onAddFriend: () {},
            onCreateGroup: () {},
            onScanQr: () {},
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    Finder action(String name) {
      final row = find
          .ancestor(of: find.text(name), matching: find.byType(InkWell))
          .first;
      return find.descendant(of: row, matching: find.byType(TextButton));
    }

    await tester.tap(action('Person 1'));
    await tester.pump();
    await tester.tap(action('Person 2'));
    await tester.pump();
    expect(tester.widget<TextButton>(action('Person 1')).onPressed, isNull);
    expect(tester.widget<TextButton>(action('Person 2')).onPressed, isNull);
    await tester.pumpWidget(const SizedBox());
    for (final request in api.pending.values) {
      request.completeError(StateError('test'));
    }
    await tester.pump();
  });

  testWidgets('outgoing search result offers localized cancellation', (
    tester,
  ) async {
    for (final (locale, label) in [
      ('vi', 'Hủy lời mời'),
      ('en', 'Cancel invitation'),
      ('zh', '取消邀请'),
      ('ja', '招待を取り消す'),
      ('ko', '초대 취소'),
    ]) {
      final api = DemoApi();
      api.friends.add({
        ...api.people.firstWhere((p) => p['id'] == 4),
        'status': 'pending',
        'direction': 'outgoing',
      });
      await tester.pumpWidget(
        ProviderScope(
          key: ValueKey(locale),
          overrides: [apiProvider.overrideWithValue(api)],
          child: UiTranslations(
            locale: locale,
            messages: const {},
            child: MaterialApp(
              home: ContactsScreen(
                api: api,
                query: 'hoang',
                connectionSearchRequest: 1,
                onOpenConversation: (_) {},
                onAddFriend: () {},
                onCreateGroup: () {},
                onScanQr: () {},
              ),
            ),
          ),
        ),
      );
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      final cancel = find.text(label);
      expect(cancel, findsOneWidget, reason: locale);
      await tester.ensureVisible(cancel);
      await tester.tap(cancel);
      for (var i = 0; i < 20; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      expect(api.friends.any((p) => p['id'] == 4), isFalse, reason: locale);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('friend search shows results beyond the first four', (
    tester,
  ) async {
    final api = ManySearchResultsApi();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [apiProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: ContactsScreen(
            api: api,
            query: 'person',
            connectionSearchRequest: 1,
            onOpenConversation: (_) {},
            onAddFriend: () {},
            onCreateGroup: () {},
            onScanQr: () {},
          ),
        ),
      ),
    );
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('Person 1', skipOffstage: false), findsOneWidget);
    final sixth = find.text('Person 6', skipOffstage: false);
    expect(sixth, findsOneWidget);
    await tester.ensureVisible(sixth);
    expect(find.text('Person 6'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('mobile contacts keeps compact rows and search controls', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    final tab = find.byKey(const ValueKey('contacts-tab-0'));
    final row = find.byKey(const ValueKey('friend-row-2'));
    final add = find.byKey(const ValueKey('friends-add-button'));
    expect(tester.getSize(tab).height, lessThanOrEqualTo(36));
    expect(tester.getSize(row).height, lessThanOrEqualTo(56));
    expect(tester.getSize(add).height, lessThanOrEqualTo(32));
    expect(find.byKey(const ValueKey('friends-local-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-open')));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('shell-global-search'));
    expect(tester.getSize(search).height, lessThanOrEqualTo(48));
    await tester.enterText(search, 'hoang');
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, 'hoang');
    expect(
      tester.widget<ContactsScreen>(find.byType(ContactsScreen)).query,
      'hoang',
    );
    expect(row, findsNothing);
    expect(find.byKey(const ValueKey('contact-search-4')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
    expect(row, findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('online and favorite filters preserve PWA server order', () {
    final people = [
      <String, dynamic>{
        'displayName': 'Z',
        'username': 'z',
        'online': true,
        'favorite': true,
      },
      <String, dynamic>{
        'displayName': 'A',
        'username': 'a',
        'online': true,
        'favorite': true,
      },
    ];
    expect(filterFriends(people, filter: FriendListFilter.online), people);
    expect(filterFriends(people, filter: FriendListFilter.favorites), people);
    expect(filterFriends(people), people.reversed.toList());
  });

  testWidgets('contacts subpages omit redundant page headers', (tester) async {
    await openContacts(tester, DemoApi());
    final headers = [
      'Danh sách bạn bè',
      'Danh sách nhóm',
      'Lời mời kết bạn',
      'Lịch sử cuộc gọi',
      'Kết nối, trò chuyện và gọi cho mọi người',
      'Dịch AI cuộc gọi',
    ];
    for (var tab = 0; tab < 6; tab++) {
      final target = find.byKey(ValueKey('contacts-tab-$tab'));
      await tester.ensureVisible(target);
      await tester.tap(target);
      await tester.pumpAndSettle();
      for (final header in headers) {
        // Discovery intentionally retains its invitation section heading.
        if (tab == 4 && header == 'Lời mời kết bạn') continue;
        expect(find.text(header), findsNothing, reason: 'tab $tab: $header');
      }
      expect(tester.takeException(), isNull);
    }
  });

  testWidgets('friend profile opens a centered PWA dialog', (tester) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(find.text('Xem hồ sơ'), findsOneWidget);
    expect(
      tester.getSize(find.byKey(const ValueKey('friend-profile-dialog'))).width,
      lessThanOrEqualTo(354),
    );
  });
  testWidgets('PWA contacts navigation shows incoming invitation badge', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    final badge = find.byKey(const ValueKey('contacts-invitation-count'));
    expect(badge, findsOneWidget);
    expect(
      find.descendant(of: badge, matching: find.text('1')),
      findsOneWidget,
    );
  });

  testWidgets('group directory exposes voice and video shortcuts', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('contacts-tab-1')));
    await tester.pumpAndSettle();
    final voice = find.byKey(const ValueKey('contact-group-call-1-audio'));
    final video = find.byKey(const ValueKey('contact-group-call-1-video'));
    expect(find.textContaining('Nhóm của bạn ·'), findsOneWidget);
    expect(voice, findsOneWidget);
    expect(video, findsOneWidget);
    expect(tester.widget<IconButton>(voice).onPressed, isNotNull);
    expect(tester.widget<IconButton>(video).onPressed, isNotNull);
  });

  testWidgets('directory has all six PWA subpages, including AI calls', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    for (var tab = 0; tab < 6; tab++) {
      expect(find.byKey(ValueKey('contacts-tab-$tab')), findsOneWidget);
    }
    await tester.ensureVisible(find.byKey(const ValueKey('contacts-tab-5')));
    await tester.tap(find.byKey(const ValueKey('contacts-tab-5')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('call-translation-screen')),
      findsOneWidget,
    );
    expect(find.text('Dịch thời gian thực'), findsOneWidget);
    expect(find.text('Chế độ phụ đề'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-translation-save')), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Xem trước phụ đề'),
      250,
      scrollable: find.descendant(
        of: find.byKey(const ValueKey('call-translation-screen')),
        matching: find.byType(Scrollable),
      ),
    );
    expect(find.text('Xem trước phụ đề'), findsOneWidget);
  });

  testWidgets('Live interpretation is no longer a Contacts tab', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    expect(find.byKey(const ValueKey('contacts-tab-6')), findsNothing);
    expect(
      find.byKey(const ValueKey('ambient-interpretation-screen')),
      findsNothing,
    );
  });

  testWidgets(
    'tap friend opens icon-only contact profile, never jumps to chat',
    (tester) async {
      await openContacts(tester, DemoApi());
      await tester.tap(find.byKey(const ValueKey('friend-row-2')));
      await tester.pumpAndSettle();
      expect(find.text('Thông tin bạn bè'), findsWidgets);
      expect(
        find.byKey(const ValueKey('friend-profile-content')),
        findsOneWidget,
      );
      expect(find.byTooltip('Nhắn tin'), findsOneWidget);
      expect(find.byTooltip('Gọi thoại'), findsOneWidget);
      expect(find.text('Đặt biệt danh'), findsOneWidget);
      expect(find.text('Ghim'), findsOneWidget);
      expect(find.text('Chặn'), findsOneWidget);
      expect(find.text('Báo cáo'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('Hủy kết bạn'),
        180,
        scrollable: find.descendant(
          of: find.byKey(const ValueKey('friend-profile-content')),
          matching: find.byType(Scrollable),
        ),
      );
      expect(find.text('Hủy kết bạn'), findsOneWidget);
      expect(find.byKey(const ValueKey('mobile-avatar-rail')), findsNothing);
      await tester.tap(find.byKey(const ValueKey('friend-profile-close')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const ValueKey('friend-profile-content')),
        findsNothing,
      );
    },
  );

  testWidgets('nickname saves to server and favorite filter uses metadata', (
    tester,
  ) async {
    final api = DemoApi();
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Đặt biệt danh'));
    await tester.tap(find.text('Đặt biệt danh'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('contact-edit-nickname')),
      'Bạn Linh',
    );
    await tester.tap(find.text('Lưu').last);
    for (
      var i = 0;
      i < 30 && api.contactMetadata[2]?['nickname'] != 'Bạn Linh';
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(api.contactMetadata[2]?['nickname'], 'Bạn Linh');
    expect(find.text('Bạn Linh'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ghim'));
    await tester.tap(find.text('Ghim'));
    for (
      var i = 0;
      i < 30 && api.contactMetadata[2]?['favorite'] != true;
      i++
    ) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    await tester.pumpAndSettle();
    expect(api.contactMetadata[2]?['favorite'], isTrue);
    await tester.tap(find.text('Yêu thích'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-3')), findsNothing);
  });

  testWidgets('invitation subpage has incoming, sent, QR, and own QR card', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('contacts-tab-2')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('friend-invitation-screen')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('invitation-incoming')), findsOneWidget);
    expect(find.byKey(const ValueKey('contacts-own-qr')), findsNothing);
    expect(find.byKey(const ValueKey('invitation-sent')), findsOneWidget);
    expect(find.byKey(const ValueKey('invitation-qr')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('invitation-sent')));
    await tester.pumpAndSettle();
    expect(find.text('Đã gửi'), findsWidgets);
    await tester.tap(find.byKey(const ValueKey('invitation-qr')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('contacts-own-qr')), findsOneWidget);
    expect(find.byKey(const ValueKey('invitations-scan-qr')), findsOneWidget);
    expect(find.byKey(const ValueKey('contacts-copy-qr-link')), findsOneWidget);
  });

  testWidgets('friend discovery has stats and invitation summary', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await tester.ensureVisible(find.byKey(const ValueKey('contacts-tab-4')));
    await tester.tap(find.byKey(const ValueKey('contacts-tab-4')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('contacts-discovery-stats')),
      findsOneWidget,
    );
    expect(find.text('Gợi ý kết nối hiện có'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('discover-open-invitations')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('discover-open-invitations')));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('friend-invitation-screen')),
      findsOneWidget,
    );
  });

  testWidgets('group directory can open search on mobile', (tester) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('contacts-tab-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shell-global-search')),
      'không có nhóm nào',
    );
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('contacts-groups-screen')),
      findsOneWidget,
    );
    expect(find.text('không có nhóm nào'), findsOneWidget);
  });

  testWidgets('header search stays in the active contact subpage', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('shell-global-search'));
    await tester.enterText(search, 'không có ai');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);
    final groups = find.byKey(const ValueKey('contacts-tab-1'));
    await tester.ensureVisible(groups);
    await tester.tap(groups);
    await tester.pumpAndSettle();
    expect(search, findsNothing);
    expect(find.byKey(const ValueKey('contacts-group-search')), findsNothing);
    expect(
      find.byKey(const ValueKey('contacts-groups-screen')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await tester.enterText(search, 'không có nhóm nào');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('contacts-groups-screen')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
  });

  testWidgets('call history has statistics, search and details', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await tester.ensureVisible(find.byKey(const ValueKey('contacts-tab-3')));
    await tester.tap(find.byKey(const ValueKey('contacts-tab-3')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('calls-statistics')), findsOneWidget);
    expect(find.text('Cuộc gọi tháng này'), findsOneWidget);
    expect(find.text('Thời lượng cuộc gọi gần nhất'), findsOneWidget);
    expect(find.text('Cuộc gọi nhỡ'), findsWidgets);
    expect(find.byKey(const ValueKey('calls-local-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shell-global-search')),
      'không có ai',
    );
    await tester.pumpAndSettle();
    expect(find.text('Không có kết quả phù hợp'), findsOneWidget);
    expect(find.text('Mở danh bạ'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('header-search-close')));
    await tester.pumpAndSettle();
    expect(find.text('Cuộc gọi gần đây'), findsOneWidget);
  });

  testWidgets('tapping a call opens a centered PWA popup', (tester) async {
    await openContacts(tester, DemoApi());
    await tester.ensureVisible(find.byKey(const ValueKey('contacts-tab-3')));
    await tester.tap(find.byKey(const ValueKey('contacts-tab-3')));
    await tester.pumpAndSettle();
    final row = find
        .byWidgetPredicate(
          (widget) =>
              widget is ListTile &&
              widget.key is ValueKey<String> &&
              (widget.key as ValueKey<String>).value.startsWith(
                'call-history-row-',
              ),
        )
        .first;
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
    final dialog = find.byKey(const ValueKey('call-details-dialog'));
    expect(dialog, findsOneWidget);
    expect(find.byType(Dialog), findsOneWidget);
    expect(find.byType(BottomSheet), findsNothing);
    expect(tester.getSize(dialog).width, lessThanOrEqualTo(354));
    expect(tester.getCenter(dialog), const Offset(195, 422));
    expect(find.text('Chi tiết cuộc gọi'), findsOneWidget);
    expect(find.text('Thời điểm bắt đầu'), findsOneWidget);
    expect(find.text('Thời lượng'), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-audio')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-video')), findsOneWidget);
    expect(find.byKey(const ValueKey('call-details-chat')), findsOneWidget);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const ValueKey('call-details-close')));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
    await tester.tap(row);
    await tester.pumpAndSettle();
    await tester.tapAt(const Offset(5, 5));
    await tester.pumpAndSettle();
    expect(dialog, findsNothing);
  });
}

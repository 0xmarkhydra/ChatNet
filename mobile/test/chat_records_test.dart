import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/data/chat_lock_store.dart';
import 'package:soco/features/chat/data/chat_records.dart';
import 'package:soco/features/chat/presentation/archived_chats_screen.dart';
import 'package:soco/features/chat/presentation/chat_lock_screens.dart';
import 'package:soco/features/chat/presentation/group_members_screen.dart';
import 'package:soco/features/chat/presentation/group_nicknames_screen.dart';
import 'package:soco/features/chat/presentation/saved_messages_screen.dart';
import 'package:soco/features/chat/presentation/widgets/card_pickers.dart';
import 'package:soco/features/chat/presentation/widgets/conversation_translation_section.dart';
import 'package:soco/features/chat/presentation/widgets/report_sheet.dart';
import 'package:soco/features/chat/presentation/widgets/structured_message_card.dart';
import 'package:soco/localization.dart';
import 'package:soco/theme.dart';

/// Answers from [replies] by "METHOD path"; an [ApiError] is thrown.
class _Api extends DemoApi {
  final replies = <String, Object?>{};
  final calls = <String>[];
  final bodies = <String, Json?>{};

  @override
  bool get isDemo => false;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    final key = '$method $path';
    calls.add(key);
    bodies[key] = body;
    if (!replies.containsKey(key)) throw ApiError('no reply: $key', 503);
    final reply = replies[key];
    if (reply is ApiError) throw reply;
    return reply is Function ? reply() : reply;
  }
}

Finder _key(String id) => find.byKey(ValueKey(id));

Future<void> _pump(WidgetTester tester, Widget child) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: buildSocoTheme(),
      builder: (_, page) => UiTranslations(
        messages: uiSourceMessages,
        locale: 'vi',
        child: page!,
      ),
      home: child,
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _tap(WidgetTester tester, Finder item) async {
  await tester.ensureVisible(item);
  await tester.pumpAndSettle();
  await tester.tap(item);
  await tester.pumpAndSettle();
}

/// A button that opens [open], for sheets and pages that return a value.
Widget _launcher(Future<void> Function(BuildContext context) open) => Scaffold(
  body: Builder(
    builder: (context) =>
        TextButton(onPressed: () => open(context), child: const Text('open')),
  ),
);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('chat lock on the server', () {
    test('reads the state and unlocks with the server PIN', () async {
      final api = _Api();
      final store = ChatLockStore(api);
      addTearDown(store.dispose);
      api.replies['GET /api/chat-lock'] = {
        'enabled': true,
        'unlocked': false,
        'lockedConversationIds': <int>[],
      };
      await store.load();
      expect(store.state.value.hasPin, isTrue);
      expect(store.state.value.unlocked, isFalse);

      api.replies['POST /api/chat-lock/unlock'] = const ApiError('no', 403);
      expect(await store.unlock('000000'), PinCheckResult.wrong);

      api.replies['POST /api/chat-lock/unlock'] = const ApiError('x', 500);
      expect(await store.unlock('123456'), PinCheckResult.failed);

      api.replies['POST /api/chat-lock/unlock'] = {'unlocked': true};
      api.replies['GET /api/chat-lock'] = {
        'enabled': true,
        'unlocked': true,
        'unlockExpiresAt': DateTime.now()
            .add(const Duration(minutes: 5))
            .toUtc()
            .toIso8601String(),
        'lockedConversationIds': [7],
      };
      expect(await store.unlock('123456'), PinCheckResult.ok);
      expect(store.state.value.lockedRoomIds, {7});
      expect(store.state.value.isRoomHidden(7), isFalse);

      api.replies['POST /api/chat-lock/lock'] = null;
      await store.lockNow();
      expect(store.state.value.isRoomHidden(7), isTrue);
    });

    test('waits as long as the server says', () async {
      final api = _Api();
      final store = ChatLockStore(api);
      addTearDown(store.dispose);
      api.replies['GET /api/chat-lock'] = {'enabled': true, 'unlocked': false};
      await store.load();
      api.replies['POST /api/chat-lock/unlock'] = const ApiError('x', 429, 90);
      final now = DateTime.now();
      expect(await store.unlock('000000', now: now), PinCheckResult.lockedOut);
      expect(store.state.value.remainingLockSeconds(now), 90);
    });

    test('a refused change is not shown as done', () async {
      final api = _Api();
      final store = ChatLockStore(api);
      addTearDown(store.dispose);
      api.replies['PUT /api/conversations/7/lock'] = const ApiError('x', 428);
      await expectLater(
        store.toggleRoomLock(7, true),
        throwsA(isA<ApiError>()),
      );
      expect(store.state.value.lockedRoomIds, isEmpty);
    });

    testWidgets('the first PIN is stored with the account password', (
      tester,
    ) async {
      final api = _Api();
      final store = ChatLockStore(api);
      addTearDown(store.dispose);
      bool? result;
      await _pump(
        tester,
        _launcher((context) async {
          result = await Navigator.of(context).push<bool>(
            MaterialPageRoute(
              builder: (_) => ChatLockPinScreen(store: store, setupMode: true),
            ),
          );
        }),
      );
      await _tap(tester, find.text('open'));
      for (final digit in '123456123456'.split('')) {
        await tester.tap(_key('pin-key-$digit'));
        await tester.pump();
      }
      await tester.pumpAndSettle();

      api.replies['PUT /api/chat-lock/pin'] = const ApiError('x', 403);
      await tester.enterText(_key('chat-lock-password'), 'wrong');
      await _tap(tester, _key('chat-lock-password-confirm'));
      expect(find.text('Mật khẩu chưa đúng.'), findsOneWidget);
      expect(store.state.value.hasPin, isFalse);

      api.replies['PUT /api/chat-lock/pin'] = {'enabled': true};
      api.replies['GET /api/chat-lock'] = {'enabled': true, 'unlocked': true};
      await tester.enterText(_key('chat-lock-password'), 'right');
      await _tap(tester, _key('chat-lock-password-confirm'));
      expect(api.bodies['PUT /api/chat-lock/pin'], {
        'pin': '123456',
        'password': 'right',
      });
      expect(result, isTrue);
      expect(store.state.value.hasPin, isTrue);
    });
  });

  group('saved messages', () {
    Json row(int id, String text, {String kind = 'note', int? source}) => {
      'id': id,
      'text': text,
      'savedKind': kind,
      'savedSourceId': ?source,
      'createdAt': '2026-12-20T08:00:00Z',
    };

    test('moves the notes of this device once, oldest first', () async {
      final api = _Api();
      // Three-byte characters without a space, then words.
      final long = '${'あ' * 1500} ${'word ' * 1000}end';
      final key = 'sovo.saved.${api.user['id']}';
      FlutterSecureStorage.setMockInitialValues({
        key: jsonEncode(['new', long, 'old']),
      });
      api.replies['POST /api/conversations/saved/import'] = {'imported': 2};
      await ChatRecords(api).importDeviceNotes();
      final items = objects(
        api.bodies['POST /api/conversations/saved/import']!['items'],
      );
      final texts = [for (final item in items) '${item['text']}'];
      expect(texts.first, 'old');
      expect(texts.last, 'new');
      // The server refuses notes over 4000 bytes, so the long one is split.
      final parts = texts.sublist(1, texts.length - 1).reversed.toList();
      expect(parts.length, greaterThan(1));
      for (final (index, part) in parts.indexed) {
        expect(part, startsWith('(${index + 1}/${parts.length}) '));
        expect(utf8.encode(part).length, lessThanOrEqualTo(4000));
      }
      String plain(String text) => text.replaceAll(RegExp(r'\s'), '');
      expect(
        plain(
          parts.map((part) => part.substring(part.indexOf(' ') + 1)).join(),
        ),
        plain(long),
      );
      expect({for (final item in items) item['id']}.length, items.length);
      expect(await api.storage.read(key: key), isNull);
    });

    test('keeps the notes on the device when the server fails', () async {
      final api = _Api();
      final key = 'sovo.saved.${api.user['id']}';
      FlutterSecureStorage.setMockInitialValues({key: '["note"]'});
      await expectLater(
        ChatRecords(api).importDeviceNotes(),
        throwsA(isA<ApiError>()),
      );
      expect(await api.storage.read(key: key), '["note"]');
    });

    testWidgets('lists, filters, adds and opens the source', (tester) async {
      final api = _Api();
      const list = 'GET /api/conversations/40/messages?limit=50';
      api.replies['GET /api/conversations/saved'] = {'id': 40};
      api.replies[list] = [row(1, 'first'), row(2, 'second', source: 9)];
      api.replies['$list&kind=file'] = <Json>[];
      SavedSource? source;
      await _pump(
        tester,
        _launcher((context) async {
          source = await Navigator.of(context).push<SavedSource>(
            MaterialPageRoute(builder: (_) => SavedMessagesScreen(api: api)),
          );
        }),
      );
      await _tap(tester, find.text('open'));
      expect(
        tester.getTopLeft(find.text('second')).dy,
        lessThan(tester.getTopLeft(find.text('first')).dy),
      );
      expect(_key('saved-source-1'), findsNothing);

      await _tap(tester, _key('saved-kind-file'));
      expect(find.text('first'), findsNothing);
      expect(find.textContaining('Chưa có gì ở đây'), findsOneWidget);
      await _tap(tester, _key('saved-kind-'));

      // A failed note stays in the field and is sent again with the same id.
      const post = 'POST /api/conversations/40/messages';
      await tester.enterText(_key('saved-note-field'), 'third');
      await _tap(tester, _key('saved-add'));
      final firstId = api.bodies[post]!['clientId'];
      expect(find.text('third'), findsOneWidget);
      api.replies[post] = row(3, 'third');
      await _tap(tester, _key('saved-add'));
      expect(api.bodies[post]!['clientId'], firstId);

      api.replies['GET /api/conversations/saved/messages/2/source'] =
          const ApiError('gone', 404);
      await _tap(tester, _key('saved-source-2'));
      expect(find.text('Không còn xem được tin gốc.'), findsOneWidget);
      api.replies['GET /api/conversations/saved/messages/2/source'] = {
        'conversationId': 5,
        'messageId': 9,
      };
      await _tap(tester, _key('saved-source-2'));
      expect(source, (conversationId: 5, messageId: 9));
    });
  });

  testWidgets('archived chats return to the inbox', (tester) async {
    final api = _Api();
    api.replies['GET /api/conversations?archived=true&limit=100'] = [
      {'id': 5, 'type': 'group', 'name': 'Đà Lạt', 'archived': true},
    ];
    await _pump(tester, ArchivedChatsScreen(api: api));
    await _tap(tester, _key('archived-restore-5'));
    expect(find.text('Đà Lạt'), findsOneWidget);
    expect(find.text('Chưa cập nhật được lưu trữ.'), findsOneWidget);
    api.replies['DELETE /api/conversations/5/archive'] = {'archived': false};
    await _tap(tester, _key('archived-restore-5'));
    expect(find.text('Đà Lạt'), findsNothing);
  });

  testWidgets('admins rename members but not the owner', (tester) async {
    final api = _Api();
    api.replies['GET /api/conversations/5/members'] = [
      {'id': 1, 'username': 'me', 'displayName': 'Minh Anh', 'role': 'admin'},
      {'id': 2, 'username': 'boss', 'displayName': 'Linh', 'role': 'owner'},
      {'id': 3, 'username': 'nam', 'displayName': 'Nam', 'role': 'member'},
    ];
    api.replies['PUT /api/conversations/5/members/3/nickname'] = null;
    await _pump(
      tester,
      GroupNicknamesScreen(api: api, conversationId: 5, groupName: 'G'),
    );
    await _tap(tester, _key('group-nickname-2'));
    expect(_key('group-nickname-field'), findsNothing);
    await _tap(tester, _key('group-nickname-3'));
    await tester.enterText(_key('group-nickname-field'), 'Tài xế');
    await _tap(tester, _key('group-nickname-save'));
    expect(api.bodies['PUT /api/conversations/5/members/3/nickname'], {
      'nickname': 'Tài xế',
    });
    expect(find.text('Tài xế'), findsOneWidget);
  });

  testWidgets('group settings archive the group and report it', (tester) async {
    final api = _Api();
    api.replies['GET /api/conversations/5/members'] = [
      {'id': 1, 'username': 'me', 'displayName': 'Minh Anh', 'role': 'member'},
    ];
    bool? left;
    await _pump(
      tester,
      _launcher((context) async {
        left = await Navigator.of(context).push<bool>(
          MaterialPageRoute(
            builder: (_) => GroupMembersScreen(
              api: api,
              conversation: {'id': 5, 'name': 'G', 'type': 'group'},
            ),
          ),
        );
      }),
    );
    await _tap(tester, find.text('open'));
    await tester.scrollUntilVisible(
      _key('group-report'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await _tap(tester, _key('group-report'));
    api.replies['POST /api/conversations/5/report'] = {'ok': true};
    await _tap(tester, _key('chat-report-send'));
    expect(find.text('Đã gửi báo cáo.'), findsOneWidget);
    api.replies['PUT /api/conversations/5/archive'] = {'archived': true};
    await _tap(tester, _key('group-archive'));
    expect(left, isTrue);
  });

  testWidgets('a report stays open at the daily limit', (tester) async {
    final api = _Api();
    bool? sent;
    await _pump(
      tester,
      _launcher((context) async {
        sent = await showReportSheet(
          context,
          title: 'T',
          send: (reason, details) =>
              ChatRecords(api).reportMessage(9, reason, details),
        );
      }),
    );
    await _tap(tester, find.text('open'));
    await _tap(tester, _key('chat-report-harassment'));
    await tester.enterText(find.byType(TextField), 'x');
    api.replies['POST /api/messages/9/report'] = const ApiError('x', 429);
    await _tap(tester, _key('chat-report-send'));
    expect(find.textContaining('quá nhiều báo cáo'), findsOneWidget);
    api.replies['POST /api/messages/9/report'] = null;
    await _tap(tester, _key('chat-report-send'));
    expect(sent, isTrue);
    expect(api.bodies['POST /api/messages/9/report'], {
      'reason': 'harassment: x',
    });
  });

  testWidgets('a conversation has its own translation setting', (tester) async {
    final api = _Api();
    const path = '/api/conversations/5/translation-settings';
    api.replies['GET $path'] = {'mode': 'account', 'targetLanguage': null};
    Json? saved;
    await _pump(
      tester,
      Scaffold(
        body: ConversationTranslationSection(
          api: api,
          roomId: 5,
          accountTarget: 'vi',
          pickLanguage: (_) async => 'ja',
          languageName: (code) => code,
          onSaved: (settings) => saved = settings,
        ),
      ),
    );
    expect(_key('chat-translate-language'), findsNothing);
    api.replies['PUT $path'] = () => {...?api.bodies['PUT $path']};
    await _tap(tester, _key('chat-translate-on'));
    await _tap(tester, _key('chat-translate-language'));
    expect(saved, {'mode': 'on', 'targetLanguage': 'ja'});
    await _tap(tester, _key('chat-translate-off'));
    expect(saved, {'mode': 'off', 'targetLanguage': null});
  });

  group('cards', () {
    Widget card(_Api api, String kind, {int sender = 1}) => Scaffold(
      body: StructuredMessageCard(
        api: api,
        message: {'id': 9, 'kind': kind, 'senderId': sender},
      ),
    );

    testWidgets('a live location can be stopped by its sender only', (
      tester,
    ) async {
      final api = _Api();
      final live = {
        'kind': 'live_location',
        'active': true,
        'coordinates': {'latitude': 11.9, 'longitude': 108.4},
        'expiresAt': DateTime.now()
            .add(const Duration(minutes: 9))
            .toUtc()
            .toIso8601String(),
      };
      api.replies['GET /api/messages/9/location'] = live;
      await _pump(tester, card(api, 'live_location', sender: 2));
      expect(_key('location-open-9'), findsOneWidget);
      expect(_key('location-stop-9'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      await _pump(tester, card(api, 'live_location'));
      api.replies['DELETE /api/messages/9/location'] = null;
      api.replies['GET /api/messages/9/location'] = {
        'kind': 'live_location',
        'active': false,
      };
      await _tap(tester, _key('location-stop-9'));
      expect(find.text('Đã kết thúc'), findsOneWidget);
      expect(_key('location-open-9'), findsNothing);
    });

    testWidgets('a trip shows its plan only with access', (tester) async {
      final api = _Api();
      final trip = {
        'available': true,
        'ownerId': 2,
        'tripId': 't',
        'title': 'Đà Lạt 3 ngày',
        'destination': 'Đà Lạt',
        'canViewItinerary': false,
      };
      api.replies['GET /api/messages/9/trip-card'] = trip;
      await _pump(tester, card(api, 'trip_card', sender: 2));
      expect(find.text('Đà Lạt 3 ngày'), findsOneWidget);
      expect(_key('trip-card-open-9'), findsNothing);

      await tester.pumpWidget(const SizedBox());
      api.replies['GET /api/messages/9/trip-card'] = {
        ...trip,
        'canViewItinerary': true,
        'stages': [
          {'id': 's', 'day': '2027-01-02', 'name': 'Hồ Xuân Hương'},
        ],
      };
      await _pump(tester, card(api, 'trip_card', sender: 2));
      await _tap(tester, _key('trip-card-open-9'));
      expect(find.text('Hồ Xuân Hương'), findsOneWidget);
    });

    testWidgets('a card that is gone or fails says so', (tester) async {
      final api = _Api();
      await _pump(tester, card(api, 'contact_card'));
      expect(find.text('Không tải được dữ liệu.'), findsOneWidget);
      api.replies['GET /api/messages/9/contact-card'] = {'available': false};
      await _tap(tester, find.byType(TextButton));
      expect(find.text('Không còn xem được nội dung này.'), findsOneWidget);
    });

    testWidgets('the position sheet returns the chosen time', (tester) async {
      int? minutes;
      await _pump(
        tester,
        _launcher((context) async {
          minutes = await pickLocationShare(context);
        }),
      );
      await _tap(tester, find.text('open'));
      await _tap(tester, _key('location-share-60'));
      expect(minutes, 60);
    });

    test('sends what the server expects', () async {
      final api = _Api();
      api.replies['POST /api/conversations/5/locations'] = {'id': 1};
      await ChatRecords(api).sendLocation(5, 11.9, 108.4, minutes: 15);
      expect(
        api.bodies['POST /api/conversations/5/locations'],
        allOf(
          containsPair('kind', 'live_location'),
          containsPair('durationMinutes', 15),
          contains('clientId'),
        ),
      );
      api.replies['GET /api/friends'] = [
        {'id': 2, 'username': 'linh'},
      ];
      api.replies['POST /api/conversations/5/contact-cards'] = {'id': 2};
      await ChatRecords(api).sendContact(5, 'linh');
      expect(
        api.bodies['POST /api/conversations/5/contact-cards'],
        containsPair('userId', 2),
      );
    });
  });
}

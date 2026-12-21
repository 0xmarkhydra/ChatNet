import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/core/widgets/app_icon.dart';
import 'package:soco/presentation/friend_list_presenter.dart';

Future<void> openContacts(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-contacts')));
  await settleDemo(tester);
}

/// flutter_test_config turns motion off, so nothing animates while DemoApi's
/// simulated 160ms latency runs and pumpAndSettle can return before the data
/// arrives. Let the latency elapse, then settle.
Future<void> settleDemo(WidgetTester tester) async {
  await tester.pumpAndSettle();
  await tester.pump(const Duration(seconds: 1));
  await tester.pumpAndSettle();
}

/// Phone contacts show only "Bạn bè" (0) and "Lời mời" (2) as segments; the
/// other subpages (1 Nhóm chat, 3 Cuộc gọi, 4 Khám phá, 5 Dịch AI) live in the
/// "Các mục danh bạ" menu, and a subpage's back button returns to friends.
const contactSections = [
  'Bạn bè',
  'Nhóm chat',
  'Lời mời',
  'Cuộc gọi',
  'Khám phá',
  'Dịch AI',
];

Future<void> openContactSection(WidgetTester tester, int index) async {
  if (index == 0 || index == 2) {
    final segment = find.byKey(ValueKey('contacts-tab-$index'));
    if (segment.evaluate().isEmpty) {
      await tester.tap(find.byTooltip('Quay lại').first);
      await tester.pumpAndSettle();
    }
    await tester.tap(segment);
  } else {
    await tester.tap(find.byTooltip('Các mục danh bạ'));
    await tester.pumpAndSettle();
    await tester.tap(
      find.widgetWithText(PopupMenuItem<int>, contactSections[index]),
    );
  }
  await settleDemo(tester);
}

class PresenceDemo extends DemoApi {
  final eventsController = StreamController<void>();
  @override
  Stream<void> events() => eventsController.stream;
}

class InvitationDemo extends DemoApi {
  final reply = Completer<dynamic>();
  int calls = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method != 'GET' && path.startsWith('/api/friends/5')) {
      calls++;
      return reply.future;
    }
    return super.request(method, path, body);
  }
}

class _DelayedInvites extends DemoApi {
  final first = Completer<dynamic>();
  bool delay = false;
  int reads = 0;
  int friendReads = 0;

  @override
  Future<dynamic> request(String method, String path, [Json? body]) {
    if (method == 'GET' && path == '/api/friends') friendReads++;
    // The shell's notification store also reads invitations (at startup and
    // on every tab switch, before Contacts mounts); only count Contacts' reads.
    final fromNotifications = StackTrace.current.toString().contains(
      'NotificationStore',
    );
    if (delay &&
        !fromNotifications &&
        method == 'GET' &&
        path == '/api/friends/requests') {
      reads++;
      if (reads == 1) return first.future;
    }
    return super.request(method, path, body);
  }
}

void main() {
  for (final empty in [false, true]) {
    testWidgets('friends empty=$empty render before invite retry', (
      tester,
    ) async {
      final api = _DelayedInvites();
      if (empty) api.friends.removeWhere((f) => f['status'] == 'accepted');
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(SocoApp(api: api));
      await tester.pumpAndSettle();
      // From here, hold Contacts' first invitation read (not the shell's).
      api.delay = true;
      Finder key(String name) => find.byKey(ValueKey(name));
      await tester.tap(key('nav-contacts'));
      final result = empty
          ? find.textContaining('Bạn chưa có bạn bè.')
          : key('friend-row-2');
      // Friends arrive after three sequential DemoApi requests (friends,
      // suggestions, contact metadata); nothing animates meanwhile, so step
      // time until they render. The first invitation read stays pending.
      for (var i = 0; i < 20 && result.evaluate().isEmpty; i++) {
        await tester.pump(const Duration(milliseconds: 100));
      }
      await tester.pumpAndSettle();
      expect(result, findsOneWidget);
      expect(api.reads, 1);
      final friendReads = api.friendReads;
      await tester.tap(key('contacts-tab-2'));
      await tester.pump();
      expect(key('invitations-loading'), findsOneWidget);
      if (empty) {
        await tester.pump(const Duration(seconds: 21));
      } else {
        api.first.completeError(const ApiError('offline', 503));
      }
      await tester.pumpAndSettle();
      expect(find.text('Chưa có lời mời kết bạn đến.'), findsNothing);
      expect(key('invitations-retry'), findsOneWidget);
      await tester.tap(key('contacts-tab-0'));
      await tester.pumpAndSettle();
      expect(result, findsOneWidget);
      await tester.tap(key('contacts-tab-2'));
      await tester.pumpAndSettle();
      await tester.tap(key('invitations-retry'));
      await tester.pumpAndSettle();
      expect(api.reads, 2);
      expect(api.friendReads, friendReads);
      expect(find.text('Chấp nhận'), findsOneWidget);
      if (empty) {
        api.first.complete(<Json>[]);
        await tester.pumpAndSettle();
        expect(find.text('Chấp nhận'), findsOneWidget);
      }
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
    });
  }

  for (final accept in [true, false]) {
    for (final success in [true, false]) {
      testWidgets('pending invitation accept=$accept success=$success', (
        tester,
      ) async {
        final api = InvitationDemo();
        await openContacts(tester, api);
        await tester.pump(const Duration(seconds: 1));
        await tester.tap(find.byKey(const ValueKey('contacts-tab-2')));
        await tester.pumpAndSettle();
        final action = find.text(accept ? 'Chấp nhận' : 'Từ chối');
        await tester.ensureVisible(action);
        await tester.tap(action);
        await tester.pump();
        expect(action, findsNothing);
        expect(api.calls, 1);
        if (success) {
          api.reply.complete(<String, dynamic>{});
        } else {
          api.reply.completeError(const ApiError('Offline'));
        }
        await tester.pump();
        await tester.pump(const Duration(seconds: 1));
        await tester.pumpAndSettle();
        expect(action, success ? findsNothing : findsOneWidget);
        await tester.tap(find.byKey(const ValueKey('contacts-tab-0')));
        await tester.pumpAndSettle();
        expect(
          find.byKey(const ValueKey('friend-row-5')),
          accept && success ? findsOneWidget : findsNothing,
        );
      });
    }
  }

  testWidgets(
    'long invitation list builds on demand and reaches the last row',
    (tester) async {
      final api = DemoApi();
      api.friends.addAll(
        List.generate(
          100,
          (index) => {
            'id': index + 100,
            'username': 'invite$index',
            'displayName': 'Invite $index',
            'online': false,
            'status': 'pending',
            'direction': 'incoming',
          },
        ),
      );
      await openContacts(tester, api);
      await tester.pump(const Duration(seconds: 1));
      await tester.tap(find.byKey(const ValueKey('contacts-tab-2')));
      await tester.pumpAndSettle();
      final last = find.text('Invite 99');
      expect(last, findsNothing);
      final scroll = find
          .descendant(
            of: find.byKey(const ValueKey('friend-invitation-screen')),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        last,
        400,
        scrollable: scroll,
        maxScrolls: 80,
      );
      await tester.pumpAndSettle();
      expect(last.hitTestable(), findsOneWidget);
      expect(find.byKey(const ValueKey('contacts-online-all')), findsNothing);
    },
  );

  testWidgets('friends reorder on presence changes without a separate strip', (
    tester,
  ) async {
    final api = PresenceDemo();
    addTearDown(api.eventsController.close);
    api.friends[0]['displayName'] = 'Zoe';
    api.friends[1]['displayName'] = 'Amy';
    await openContacts(tester, api);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    Finder byKey(String name) => find.byKey(ValueKey(name));
    double top(int id) => tester.getTopLeft(byKey('friend-row-$id')).dy;
    void checkHeader() {
      expect(byKey('contacts-online-all'), findsNothing);
      expect(byKey('contacts-online-2'), findsNothing);
      expect(find.textContaining('Đang hoạt động ('), findsNothing);
    }

    checkHeader();
    expect(top(3), lessThan(top(2)));
    api.friends[1]['online'] = false;
    api.friends[1]['offlineSince'] =
        DateTime.now().millisecondsSinceEpoch ~/ 1000 - 150;
    api.lastRealtimeEvent = const {'type': 'presence.changed'};
    api.eventsController.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(top(2), lessThan(top(3)));
    expect(find.text('2 phút trước'), findsOneWidget);

    await tester.tap(byKey('contacts-tab-2'));
    await tester.pumpAndSettle();
    expect(byKey('friend-invitation-screen'), findsOneWidget);
    checkHeader();
    await tester.tap(byKey('invitation-sent'));
    await tester.pumpAndSettle();
    checkHeader();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    api.friends[1]['online'] = true;
    api.friends[1].remove('offlineSince');
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    await tester.tap(byKey('contacts-tab-0'));
    await tester.pumpAndSettle();
    expect(top(3), lessThan(top(2)));
    expect(find.text('2 phút trước'), findsNothing);
  });

  testWidgets('compact Contacts actions open sections and the chat chooser', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    tester.view.physicalSize = const Size(320, 844);
    tester.platformDispatcher.textScaleFactorTestValue = 1.3;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();

    final sections = find.byTooltip('Các mục danh bạ');
    final startChat = find.byTooltip('Bắt đầu trò chuyện');
    expect(sections.hitTestable(), findsOneWidget);
    expect(
      find.descendant(of: sections, matching: find.byIcon(LucideIcons.users)),
      findsOneWidget,
    );
    expect(startChat.hitTestable(), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.tap(sections);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Nhóm chat'));
    await tester.pumpAndSettle();
    expect(find.byTooltip('Quay lại'), findsOneWidget);

    await tester.tap(startChat);
    await tester.pumpAndSettle();
    // Finish the delayed DemoApi refresh triggered by switching to Chat.
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(ListTile, 'Chat riêng'), findsOneWidget);
    expect(find.widgetWithText(ListTile, 'Tạo nhóm'), findsOneWidget);
  });

  test('friend search preserves names, presence and filter ordering', () {
    final offline = {
      'displayName': 'Phương Thảo',
      'nickname': 'Đặng',
      'username': 'bluebird',
      'offlineSince': 123,
      'favorite': true,
    };
    final online = {
      'displayName': 'Phu\u031bo\u031bng Tha\u0309o',
      'online': true,
      'favorite': true,
    };
    final people = [offline, online];
    for (final query in ['dang', 'đẶNG', ' BLUEbird ']) {
      expect(filterFriends(people, query: query).single, same(offline));
    }
    List<Map<String, dynamic>> search(FriendListFilter filter) =>
        filterFriends(people, query: 'phuong thao', filter: filter);
    expect(search(FriendListFilter.all), [online, offline]);
    expect(search(FriendListFilter.online), [online]);
    expect(search(FriendListFilter.favorites), people);
    expect(offline['offlineSince'], 123);
    expect(offline['nickname'], 'Đặng');
    expect(offline['displayName'], 'Phương Thảo');
  });

  testWidgets('friend search shows the original Vietnamese spelling', (
    tester,
  ) async {
    final api = DemoApi();
    api.friends[0]['displayName'] = 'Phương Thảo';
    await openContacts(tester, api);
    await tester.tap(find.byKey(const ValueKey('header-search-open')));
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byKey(const ValueKey('shell-global-search')),
      'phuong thao',
    );
    await tester.pumpAndSettle();
    expect(find.text('Phương Thảo'), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-3')), findsNothing);
  });

  testWidgets('mobile contacts keeps compact rows and search controls', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    final tab = find.byKey(const ValueKey('contacts-tab-0'));
    final invitations = find.byKey(const ValueKey('contacts-tab-2'));
    final row = find.byKey(const ValueKey('friend-row-2'));
    expect(tester.getSize(tab).height, lessThanOrEqualTo(36));
    expect(tester.getSize(invitations).height, lessThanOrEqualTo(36));
    // Phone rows: 48px avatar + 8px vertical padding.
    expect(tester.getSize(row).height, lessThanOrEqualTo(64));
    // Adding friends goes through the "Lời mời" segment on phones.
    expect(find.byKey(const ValueKey('friends-add-button')), findsNothing);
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

  test('friends show online first and sort each group by name', () {
    final people = [
      for (final name in ['Ben', 'Zoe', 'Amy', 'Tom'])
        <String, dynamic>{
          'displayName': name,
          'online': name == 'Zoe' || name == 'Tom',
        },
    ];
    expect(filterFriends(people).map((f) => f['displayName']), [
      'Tom',
      'Zoe',
      'Amy',
      'Ben',
    ]);
    people.first['online'] = true;
    expect(filterFriends(people).first, people.first);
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
      await openContactSection(tester, tab);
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
    await openContactSection(tester, 1);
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
    // Phone: two segments, and the other four subpages in the sections menu.
    expect(find.byKey(const ValueKey('contacts-tab-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('contacts-tab-2')), findsOneWidget);
    await tester.tap(find.byTooltip('Các mục danh bạ'));
    await tester.pumpAndSettle();
    for (final index in const [1, 3, 4, 5]) {
      expect(
        find.widgetWithText(PopupMenuItem<int>, contactSections[index]),
        findsOneWidget,
      );
    }
    await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Dịch AI'));
    await settleDemo(tester);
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
    await tester.pumpAndSettle();
    expect(api.contactMetadata[2]?['nickname'], 'Bạn Linh');
    expect(find.text('Bạn Linh'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('friend-row-2')));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Ghim'));
    await tester.tap(find.text('Ghim'));
    await tester.pumpAndSettle();
    expect(api.contactMetadata[2]?['favorite'], isTrue);
    // The A–Z / online / favourites filter is part of the wide layout.
    tester.view.physicalSize = const Size(1280, 900);
    await settleDemo(tester);
    await tester.tap(find.widgetWithText(TextButton, 'Yêu thích'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-3')), findsNothing);
  });

  testWidgets('invitation subpage has incoming, sent, QR, and own QR card', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await openContactSection(tester, 2);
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
    await openContactSection(tester, 4);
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

  testWidgets('header search stays in the active contact subpage', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('header-search-open')));
    await tester.pumpAndSettle();
    final search = find.byKey(const ValueKey('shell-global-search'));
    await tester.enterText(search, 'không có ai');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);
    // While searching, the header is the search field but the segments stay;
    // switching subpage closes and resets the search.
    await openContactSection(tester, 2);
    expect(search, findsNothing);
    expect(
      find.byKey(const ValueKey('friend-invitation-screen')),
      findsOneWidget,
    );
    await tester.tap(find.byKey(const ValueKey('header-search-open')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await tester.enterText(search, 'không có lời mời nào');
    await tester.pumpAndSettle();
    expect(
      find.byKey(const ValueKey('friend-invitation-screen')),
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
    await openContactSection(tester, 3);
    expect(find.byKey(const ValueKey('calls-statistics')), findsOneWidget);
    expect(find.text('Cuộc gọi tháng này'), findsOneWidget);
    expect(find.text('Thời lượng cuộc gọi gần nhất'), findsOneWidget);
    expect(find.text('Cuộc gọi nhỡ'), findsWidgets);
    expect(find.byKey(const ValueKey('calls-local-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('header-search-open')));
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
    await openContactSection(tester, 3);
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

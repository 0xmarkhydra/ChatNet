import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/app.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/contacts_screen.dart';
import 'package:soco/presentation/friend_list_presenter.dart';

Future<void> openContacts(WidgetTester tester, DemoApi api) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(SocoApp(api: api));
  await tester.pumpAndSettle();
  await tester.tap(find.byKey(const ValueKey('nav-contacts')));
  await tester.pumpAndSettle();
  final friend = find.byKey(const ValueKey('friend-row-2'));
  // The directory awaits friends, suggestions, invitations and metadata.
  for (var step = 0; step < 12 && friend.evaluate().isEmpty; step++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
  expect(friend, findsOneWidget);
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pumpAndSettle();
}

Future<void> selectContactSection(WidgetTester tester, int index) async {
  const moreLabels = {
    1: 'Nhóm chat',
    3: 'Cuộc gọi',
    4: 'Khám phá',
    5: 'Dịch AI',
  };
  if (moreLabels.containsKey(index)) {
    final more = find.byWidgetPredicate(
      (widget) => widget is PopupMenuButton<int> && widget.tooltip == 'Thêm',
    );
    await tester.tap(more);
    await tester.pumpAndSettle();
    final option = find.widgetWithText(PopupMenuItem<int>, moreLabels[index]!);
    expect(option.hitTestable(), findsOneWidget);
    await tester.tap(option);
  } else {
    final segment = find.byKey(ValueKey('contacts-tab-$index'));
    expect(segment.hitTestable(), findsOneWidget);
    await tester.tap(segment);
  }
  await tester.pump(const Duration(milliseconds: 250));
  await tester.pumpAndSettle();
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

void main() {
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
      expect(find.byKey(const ValueKey('contacts-online-all')), findsOneWidget);
    },
  );

  testWidgets('online friends update across tabs without a manual refresh', (
    tester,
  ) async {
    final api = PresenceDemo();
    addTearDown(api.eventsController.close);
    await openContacts(tester, api);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    final strip = find.byKey(const ValueKey('contacts-online-all'));
    expect(strip, findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('contacts-tab-2')));
    await tester.pumpAndSettle();
    for (final person in api.friends) {
      person['online'] = false;
    }
    api.lastRealtimeEvent = const {'type': 'presence.changed'};
    api.eventsController.add(null);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(strip, findsNothing);
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
    api.friends.first['online'] = true;
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('contacts-online-2')), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('contacts-tab-0')));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('contacts-online-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('contacts-online-3')), findsNothing);
  });

  testWidgets('invitations share online friends and open the online filter', (
    tester,
  ) async {
    final api = DemoApi();
    api.friends.add({...api.people[2], 'status': 'accepted'});
    await openContacts(tester, api);
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();

    Finder byKey(String name) => find.byKey(ValueKey(name));
    void checkOnlineFriends() {
      expect(byKey('contacts-online-2'), findsOneWidget);
      expect(byKey('contacts-online-3'), findsOneWidget);
      expect(byKey('contacts-online-4'), findsNothing);
      expect(byKey('contacts-online-5'), findsNothing);
    }

    checkOnlineFriends();
    await tester.tap(byKey('contacts-tab-2'));
    await tester.pumpAndSettle();
    expect(byKey('friend-invitation-screen'), findsOneWidget);
    checkOnlineFriends();
    await tester.tap(byKey('invitation-sent'));
    await tester.pumpAndSettle();
    checkOnlineFriends();
    await tester.tap(byKey('contacts-online-all'));
    await tester.pumpAndSettle();
    expect(byKey('friend-invitation-screen'), findsNothing);
    expect(byKey('friend-row-2'), findsOneWidget);
    expect(byKey('friend-row-4'), findsNothing);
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

  testWidgets('FigCraft contact rows preserve actions and fit at 390 px', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    // The shell can settle before DemoApi has returned the contacts.
    await tester.pump(const Duration(milliseconds: 500));
    await tester.pumpAndSettle();
    final row = find.byKey(const ValueKey('friend-row-2'));
    expect(find.byKey(const ValueKey('contacts-search-open')), findsOneWidget);
    expect(tester.getSize(row), const Size(355, 60));
    for (final action in ['chat', 'call']) {
      expect(
        tester.getSize(find.byKey(ValueKey('friend-$action-2'))),
        const Size.square(44),
      );
    }
    await tester.tap(row);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-profile-dialog')), findsOneWidget);
  });

  testWidgets('mobile contacts keeps compact rows and search controls', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    final tab = find.byKey(const ValueKey('contacts-tab-0'));
    final row = find.byKey(const ValueKey('friend-row-2'));
    final add = find.byKey(const ValueKey('contacts-add-friend'));
    expect(tester.getSize(tab).height, 36);
    expect(tester.getSize(row), const Size(355, 60));
    expect(tester.getSize(add), const Size.square(40));
    expect(find.byKey(const ValueKey('friends-local-search')), findsNothing);
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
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
      if ([0, 2].contains(tab) &&
          find.byKey(ValueKey('contacts-tab-$tab')).evaluate().isEmpty) {
        // A secondary page replaces the compact segments with Back.
        await tester.tap(find.byTooltip('Quay lại'));
        await tester.pumpAndSettle();
      }
      await selectContactSection(tester, tab);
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
    // Advance the demo reads for friends, invitations and metadata.
    await tester.pump(const Duration(milliseconds: 3 * 160));
    await tester.pumpAndSettle();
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
    await selectContactSection(tester, 1);
    final voice = find.byKey(const ValueKey('contact-group-call-1-audio'));
    final video = find.byKey(const ValueKey('contact-group-call-1-video'));
    expect(find.textContaining('Nhóm của bạn ·'), findsOneWidget);
    expect(voice, findsOneWidget);
    expect(video, findsOneWidget);
    expect(tester.widget<IconButton>(voice).onPressed, isNotNull);
    expect(tester.widget<IconButton>(video).onPressed, isNotNull);
  });

  testWidgets('mobile directory opens AI call settings from the More menu', (
    tester,
  ) async {
    await openContacts(tester, DemoApi()..stories.clear());
    for (var i = 0; i < 5; i++) {
      await tester.pump(const Duration(milliseconds: 250));
    }
    await tester.pumpAndSettle();
    for (final tab in [0, 2]) {
      expect(find.byKey(ValueKey('contacts-tab-$tab')), findsOneWidget);
    }
    await tester.tap(
      find.byWidgetPredicate(
        (w) => w is PopupMenuButton<int> && w.tooltip == 'Thêm',
      ),
    );
    await tester.pumpAndSettle();
    for (final label in ['Nhóm chat', 'Cuộc gọi', 'Khám phá', 'Dịch AI']) {
      expect(find.widgetWithText(PopupMenuItem<int>, label), findsOneWidget);
    }
    await tester.tap(find.widgetWithText(PopupMenuItem<int>, 'Dịch AI'));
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
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(milliseconds: 400));
  });

  testWidgets('Live interpretation is no longer a Contacts tab', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    // Advance the demo's sequential friends, invitations and Contacts loads.
    await tester.pump(const Duration(milliseconds: 3 * 160));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('contacts-tab-0')), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-2')), findsOneWidget);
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
      // Advance the demo reads for friends, invitations and metadata.
      await tester.pump(const Duration(milliseconds: 3 * 160));
      await tester.pumpAndSettle();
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
    // Favorites filtering is exposed by the wide directory, not the mobile header.
    tester.view.physicalSize = const Size(1024, 844);
    await tester.pumpAndSettle();
    final favorites = find.widgetWithText(TextButton, 'Yêu thích');
    expect(favorites.hitTestable(), findsOneWidget);
    await tester.tap(favorites);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-3')), findsNothing);
  });

  testWidgets('invitation subpage has incoming, sent, QR, and own QR card', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await selectContactSection(tester, 2);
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
    await selectContactSection(tester, 4);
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

  testWidgets('Contacts search resets on subpage change and filters Groups', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await tester.tap(find.byKey(const ValueKey('contacts-search-open')));
    await tester.pumpAndSettle();
    final compactSearch = find.byKey(const ValueKey('shell-global-search'));
    await tester.enterText(compactSearch, 'không có ai');
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);

    await selectContactSection(tester, 1);
    expect(compactSearch, findsNothing);
    expect(find.byKey(const ValueKey('contacts-group-search')), findsNothing);
    expect(
      find.byKey(const ValueKey('contacts-groups-screen')),
      findsOneWidget,
    );
    expect(find.text('Sovo Design Team'), findsOneWidget);

    // The wide shell offers a shared search while the Groups page is active.
    tester.view.physicalSize = const Size(1024, 844);
    await tester.pumpAndSettle();
    final search = find.descendant(
      of: find.byKey(const ValueKey('web-appbar')),
      matching: find.byType(TextField),
    );
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    await tester.enterText(search, 'không có nhóm nào');
    await tester.pumpAndSettle();
    expect(find.text('Sovo Design Team'), findsNothing);
    expect(find.text('Không có kết quả phù hợp'), findsOneWidget);
    expect(find.byKey(const ValueKey('friend-row-2')), findsNothing);
  });

  testWidgets('call history shows mobile stats and filters from wide search', (
    tester,
  ) async {
    await openContacts(tester, DemoApi());
    await selectContactSection(tester, 3);
    expect(find.byKey(const ValueKey('calls-statistics')), findsOneWidget);
    expect(find.text('Cuộc gọi tháng này'), findsOneWidget);
    expect(find.text('Thời lượng cuộc gọi gần nhất'), findsOneWidget);
    expect(find.text('Cuộc gọi nhỡ'), findsWidgets);
    expect(find.byKey(const ValueKey('calls-local-search')), findsNothing);

    tester.view.physicalSize = const Size(1024, 844);
    await tester.pumpAndSettle();
    final header = find.byKey(const ValueKey('web-appbar'));
    final search = find.descendant(
      of: header,
      matching: find.byType(TextField),
    );
    await tester.enterText(search, 'không có ai');
    await tester.pumpAndSettle();
    expect(find.text('Không có kết quả phù hợp'), findsOneWidget);
    expect(find.text('Mở danh bạ'), findsOneWidget);
    await tester.tap(
      find.descendant(of: header, matching: find.byIcon(Icons.close_rounded)),
    );
    await tester.pumpAndSettle();
    expect(find.text('Cuộc gọi gần đây'), findsOneWidget);
  });

  testWidgets('tapping a call opens a centered PWA popup', (tester) async {
    await openContacts(tester, DemoApi());
    await selectContactSection(tester, 3);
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

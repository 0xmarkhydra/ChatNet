import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:soco/api.dart';
import 'package:soco/demo.dart';
import 'package:soco/features/chat/presentation/group_settings_panel.dart';
import 'package:soco/language_picker.dart';
import 'package:soco/presentation/chat_information_sheet.dart';
import 'package:soco/widgets.dart';

class _GroupSettingsApi extends DemoApi {
  final requests = <(String, String, Json?)>[];
  bool failSettingsPatch = false;
  String? e2eeMode = 'legacy';
  int sharedTotal = 48;
  int pendingCount = 3;
  Json settings = {
    'requireApproval': true,
    'adminCanInvite': true,
    'adminCanApprove': false,
    'adminCanEditInfo': false,
  };

  @override
  Future<dynamic> request(String method, String path, [Json? body]) async {
    requests.add((method, path, body));
    if (path.endsWith('/members')) {
      return [
        {
          'id': 1,
          'username': 'minhanh',
          'displayName': 'Minh Anh',
          'role': 'owner',
          'nickname': 'Sếp',
          'online': true,
        },
        {
          'id': 2,
          'username': 'linh',
          'displayName': 'Linh',
          'role': 'admin',
          'online': true,
        },
        {
          'id': 3,
          'username': 'nam',
          'displayName': 'Nam',
          'role': 'member',
          'online': false,
        },
        {
          'id': 4,
          'username': 'thao',
          'displayName': 'Thao',
          'role': 'member',
          'online': false,
        },
      ];
    }
    if (path.endsWith('/activities')) {
      return {
        'activities': [
          {'id': 1, 'kind': 'poll', 'closed': false},
          {'id': 2, 'kind': 'poll', 'closed': true},
          {'id': 3, 'kind': 'note', 'closed': false},
        ],
      };
    }
    if (path.endsWith('/channels')) {
      return [
        {'id': 0, 'name': 'general'},
        {'id': 5, 'name': 'food'},
        {'id': 6, 'name': 'hotel'},
      ];
    }
    if (path.endsWith('/translation-settings')) {
      return {'mode': 'on', 'targetLanguage': 'ja'};
    }
    if (path.endsWith('/join-requests')) {
      return [
        for (var i = 1; i <= pendingCount; i++)
          {'id': i, 'username': 'user$i', 'displayName': 'User $i'},
      ];
    }
    if (path.contains('/shared/stats')) {
      return {
        'timeZone': 'UTC',
        'total': {'count': sharedTotal, 'bytes': 4096},
        'byKind': <String, dynamic>{},
        'months': <Json>[],
      };
    }
    if (path.contains('/shared?')) {
      return {'items': <Json>[]};
    }
    if (path.endsWith('/group-settings')) {
      if (method == 'PATCH') {
        if (failSettingsPatch) throw const ApiError('failed', 500);
        settings = {...?body};
      }
      return {...settings};
    }
    if (path.endsWith('/e2ee/status')) {
      if (e2eeMode == null) throw const ApiError('unavailable', 503);
      return {'mode': e2eeMode, 'epoch': e2eeMode == 'e2ee' ? 1 : 0};
    }
    return super.request(method, path, body);
  }
}

Json _groupRoom({String wallpaper = 'blue', bool muted = false}) => {
  'id': 7,
  'type': 'group',
  'name': 'Tokyo Trip 2026',
  'memberCount': 4,
  'wallpaper': wallpaper,
  'muted': muted,
};

void main() {
  Future<void> pump(WidgetTester tester, Widget child) async {
    tester.view
      ..physicalSize = const Size(390, 900)
      ..devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(child: MaterialApp(home: child)));
    await tester.pumpAndSettle();
  }

  Future<void> scrollTo(WidgetTester tester, Finder target) async {
    await tester.ensureVisible(target);
    await tester.pumpAndSettle();
  }

  testWidgets('owner sees all rows and loaded values', (tester) async {
    final api = _GroupSettingsApi();
    await pump(
      tester,
      Scaffold(
        body: GroupSettingsPanel(
          api: api,
          conversation: _groupRoom(),
          isDemo: true,
          canEditPhoto: true,
          canManage: true,
          isOwner: true,
          pinnedCount: 3,
          onChoose: (_) {},
          onClose: () {},
        ),
      ),
    );

    expect(find.text('Cài đặt nhóm'), findsOneWidget);
    expect(find.text('Tokyo Trip 2026'), findsOneWidget);
    expect(find.text('4 thành viên · 2 đang hoạt động'), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-info-close')), findsOneWidget);
    expect(find.byKey(const ValueKey('chat-info-avatar')), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chat-info-shortcut-call')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chat-info-shortcut-video')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chat-info-shortcut-manageGroup')),
      findsOneWidget,
    );
    expect(
      find.byKey(const ValueKey('chat-info-shortcut-notifications')),
      findsOneWidget,
    );

    expect(find.text('Tùy chỉnh'), findsOneWidget);
    expect(find.text('Đổi tên và ảnh nhóm'), findsOneWidget);
    expect(find.text('Chủ đề'), findsOneWidget);
    expect(find.text('Xanh dương'), findsOneWidget);
    expect(find.text('Biệt danh'), findsOneWidget);
    expect(find.text('1 người'), findsOneWidget);
    expect(tester.widget<UserAvatar>(find.byType(UserAvatar)).circular, isTrue);
    expect(
      find.byKey(const ValueKey('group-settings-compact-bar')),
      findsNothing,
    );

    await scrollTo(tester, find.text('Chủ đề thảo luận'));
    expect(find.text('Thông tin đoạn chat'), findsOneWidget);
    expect(find.text('Xem thành viên'), findsOneWidget);
    expect(find.text('4'), findsOneWidget);
    expect(find.text('Link mời và yêu cầu'), findsOneWidget);
    expect(find.text('3 chờ'), findsOneWidget);
    expect(find.text('Bình chọn và ghi chú ghim'), findsOneWidget);
    expect(find.text('1 mở'), findsOneWidget);
    expect(find.text('Chủ đề thảo luận'), findsOneWidget);

    await scrollTo(tester, find.text('Lịch sử cuộc gọi'));
    expect(find.text('Hành động khác'), findsOneWidget);
    expect(find.text('Ảnh, tệp và liên kết'), findsOneWidget);
    expect(find.text('48 mục'), findsOneWidget);
    expect(find.text('Tìm trong đoạn chat'), findsOneWidget);
    expect(find.text('Thông báo và âm thanh'), findsOneWidget);
    expect(find.text('Đang bật'), findsOneWidget);
    expect(find.text('2'), findsOneWidget);
    expect(find.text('Tin nhắn đã ghim'), findsOneWidget);
    expect(find.text('3 tin'), findsOneWidget);
    expect(find.text('Tự dịch nhóm'), findsOneWidget);
    expect(find.text(languageName('ja')), findsOneWidget);
    expect(
      find.descendant(
        of: find.byKey(const ValueKey('group-settings-compact-bar')),
        matching: find.text('Tokyo Trip 2026'),
      ),
      findsOneWidget,
    );
    expect(find.text('Lịch sử cuộc gọi'), findsOneWidget);

    await scrollTo(tester, find.text('Nhật ký quản trị'));
    expect(find.text('Quyền riêng tư và hỗ trợ'), findsOneWidget);
    expect(find.text('Duyệt thành viên mới'), findsOneWidget);
    final toggle = tester.widget<Switch>(
      find.byKey(const ValueKey('group-settings-approve-switch')),
    );
    expect(toggle.value, isTrue);
    expect(toggle.onChanged, isNotNull);
    expect(
      tester
          .getSize(find.byKey(const ValueKey('group-settings-approve-members')))
          .height,
      48,
    );
    expect(find.text('Quyền trong nhóm'), findsOneWidget);
    expect(find.text('Mã hóa đầu cuối'), findsOneWidget);
    expect(find.text('Đang tắt'), findsOneWidget);
    expect(find.text('Nhật ký quản trị'), findsOneWidget);

    final quickReaction = find.byKey(
      const ValueKey('group-settings-quick-reaction'),
    );
    await scrollTo(tester, quickReaction);
    await Scrollable.ensureVisible(
      tester.element(quickReaction),
      alignment: 0.4,
    );
    await tester.pumpAndSettle();
    await tester.tap(quickReaction);
    await tester.pumpAndSettle();
    expect(
      find.text(
        'Nhấn đúp vào tin nhắn để thả tim. Nhấn giữ để chọn cảm xúc khác.',
      ),
      findsOneWidget,
    );
    await tester.tap(find.text('Đóng'));
    await tester.pumpAndSettle();
    await scrollTo(tester, find.text('Rời khỏi nhóm'));
    expect(find.text('Lưu trữ đoạn chat'), findsOneWidget);
    expect(find.text('Báo cáo nhóm'), findsOneWidget);
    expect(find.text('Rời khỏi nhóm'), findsOneWidget);
  });

  testWidgets('plain member does not see manage-only rows', (tester) async {
    final api = _GroupSettingsApi();
    await pump(
      tester,
      Scaffold(
        body: GroupSettingsPanel(
          api: api,
          conversation: _groupRoom(),
          isDemo: true,
          canEditPhoto: false,
          canManage: false,
          isOwner: false,
          onChoose: (_) {},
          onClose: () {},
        ),
      ),
    );

    expect(
      find.byKey(const ValueKey('group-settings-rename-photo')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('group-settings-invites')), findsNothing);
    expect(find.byKey(const ValueKey('group-settings-topics')), findsOneWidget);

    await scrollTo(tester, find.text('Rời khỏi nhóm'));
    expect(
      find.byKey(const ValueKey('group-settings-approve-members')),
      findsNothing,
    );
    expect(
      find.byKey(const ValueKey('group-settings-permissions')),
      findsNothing,
    );
    expect(find.byKey(const ValueKey('group-settings-audit')), findsNothing);
    expect(find.text('Mã hóa đầu cuối'), findsOneWidget);
    expect(find.text('Rời khỏi nhóm'), findsOneWidget);

    expect(api.requests.any((r) => r.$2.endsWith('/join-requests')), isFalse);
    expect(api.requests.any((r) => r.$2.endsWith('/group-settings')), isFalse);
  });

  testWidgets(
    'row returns the right ChatInfoAction via showChatInformationSheet',
    (tester) async {
      final api = _GroupSettingsApi();
      ChatInfoAction? picked;
      await pump(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: const ValueKey('open-sheet'),
              onPressed: () async {
                picked = await showChatInformationSheet(
                  context,
                  api: api,
                  conversation: _groupRoom(),
                  channelId: 0,
                  isDemo: true,
                  canEditPhoto: true,
                  canManageChannel: true,
                );
              },
              child: const Text('open'),
            ),
          ),
        ),
      );

      await tester.tap(find.byKey(const ValueKey('open-sheet')));
      await tester.pumpAndSettle();

      expect(find.byType(GroupSettingsPanel), findsOneWidget);
      await scrollTo(
        tester,
        find.byKey(const ValueKey('group-settings-board')),
      );
      await tester.tap(find.byKey(const ValueKey('group-settings-board')));
      await tester.pumpAndSettle();

      expect(picked, ChatInfoAction.groupBoard);
    },
  );

  testWidgets(
    'failed settings save sends all four fields and rolls switch back',
    (tester) async {
      final api = _GroupSettingsApi()..failSettingsPatch = true;
      await pump(
        tester,
        Scaffold(
          body: GroupSettingsPanel(
            api: api,
            conversation: _groupRoom(),
            isDemo: true,
            canManage: true,
            isOwner: true,
            onChoose: (_) {},
            onClose: () {},
          ),
        ),
      );

      final switchFinder = find.byKey(
        const ValueKey('group-settings-approve-switch'),
      );
      await scrollTo(tester, switchFinder);
      expect(tester.widget<Switch>(switchFinder).value, isTrue);

      await tester.tap(switchFinder);
      await tester.pumpAndSettle();

      final patch = api.requests.where((r) => r.$1 == 'PATCH').single;
      expect(patch.$2, '/api/conversations/7/group-settings');
      expect(patch.$3, {
        'requireApproval': false,
        'adminCanInvite': true,
        'adminCanApprove': false,
        'adminCanEditInfo': false,
      });
      expect(tester.widget<Switch>(switchFinder).value, isTrue);
      expect(find.byType(SnackBar), findsOneWidget);
      expect(find.text('Chưa lưu được. Thử lại sau.'), findsOneWidget);
    },
  );

  testWidgets('direct chat still shows the old panel', (tester) async {
    final api = _GroupSettingsApi();
    await pump(
      tester,
      Scaffold(
        body: Builder(
          builder: (context) => TextButton(
            key: const ValueKey('open-direct-sheet'),
            onPressed: () {
              showChatInformationSheet(
                context,
                api: api,
                conversation: {
                  'id': 2,
                  'type': 'direct',
                  'name': 'Linh Nguyễn',
                  'otherUserId': 2,
                  'otherUsername': 'linhnguyen',
                  'online': true,
                },
                channelId: 0,
                isDemo: true,
              );
            },
            child: const Text('open'),
          ),
        ),
      ),
    );

    await tester.tap(find.byKey(const ValueKey('open-direct-sheet')));
    await tester.pumpAndSettle();

    expect(find.byType(GroupSettingsPanel), findsNothing);
    expect(find.text('Thông tin hội thoại'), findsOneWidget);
    expect(
      find.byKey(const ValueKey('chat-info-shared-preview')),
      findsOneWidget,
    );
    expect(find.byKey(const ValueKey('chat-info-details')), findsOneWidget);
  });

  testWidgets('e2ee row shows active only for e2ee and hides unknown mode', (
    tester,
  ) async {
    final activeApi = _GroupSettingsApi()..e2eeMode = 'e2ee';
    await pump(
      tester,
      Scaffold(
        body: GroupSettingsPanel(
          api: activeApi,
          conversation: _groupRoom(wallpaper: 'unknown_theme', muted: true),
          isDemo: true,
          onChoose: (_) {},
          onClose: () {},
        ),
      ),
    );

    expect(find.text('chat.wallpaper.unknown_theme'), findsNothing);
    final e2eeRow = find.byKey(const ValueKey('group-settings-e2ee'));
    await scrollTo(tester, e2eeRow);
    expect(e2eeRow, findsOneWidget);
    expect(
      find.descendant(of: e2eeRow, matching: find.text('Đang bật')),
      findsOneWidget,
    );

    final unknownApi = _GroupSettingsApi()..e2eeMode = 'pilot';
    await pump(
      tester,
      Scaffold(
        body: GroupSettingsPanel(
          key: const ValueKey('unknown-e2ee'),
          api: unknownApi,
          conversation: _groupRoom(),
          isDemo: true,
          onChoose: (_) {},
          onClose: () {},
        ),
      ),
    );

    expect(find.byKey(const ValueKey('group-settings-e2ee')), findsNothing);
  });
}
